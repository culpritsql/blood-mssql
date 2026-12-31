// The fixture accepts one fixed exchange on a single
// TLS session started by this runner and only the specified batch order.
package main

import (
	"bytes"
	"crypto/tls"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"time"
)

const (
	prelogin   = 0x12
	login7     = 0x10
	sqlBatch   = 0x01
	maxRequest = 65536
)

var invalidFrame = errors.New("unexpected request framing")

func readMessage(reader io.Reader, kind, first byte) ([]byte, error) {
	var header [packetHeader]byte
	var data []byte
	for sequence := first; ; sequence++ {
		if _, err := io.ReadFull(reader, header[:]); err != nil {
			return nil, invalidFrame
		}
		n := int(binary.BigEndian.Uint16(header[2:4])) - packetHeader
		// Some clients mark the first SQL batch RESETCONNECTION.
		const endOfMessage, resetConnection = 1, 8
		allowed := byte(endOfMessage)
		if kind == sqlBatch && sequence == first {
			allowed |= resetConnection
		}
		if header[0] != kind || header[1]&^allowed != 0 || header[6] != sequence || header[7] != 0 ||
			n <= 0 || n > packetSize-packetHeader || n > maxRequest-len(data) {
			return nil, invalidFrame
		}
		at := len(data)
		data = append(data, make([]byte, n)...)
		if _, err := io.ReadFull(reader, data[at:]); err != nil {
			return nil, invalidFrame
		}
		if header[1]&endOfMessage != 0 {
			return data, nil
		}
	}
}

func send(writer io.Writer, reply []byte) error {
	n, err := writer.Write(reply)
	if err != nil || n != len(reply) {
		return errors.New("incomplete reply")
	}
	return nil
}

// Tiberius counts requests across the TLS session from zero.
// The other clients begin each message with packet ID one.
func (e exchange) firstPacket(request int) byte {
	if e.connectionIDs {
		return byte(request)
	}
	return 1
}

func (e exchange) openSession(conn io.ReadWriter) error {
	if _, err := readMessage(conn, prelogin, e.firstPacket(0)); err != nil {
		return errors.New("prelogin envelope")
	}
	if err := send(conn, preloginReply()); err != nil {
		return err
	}
	login, err := readMessage(conn, login7, e.firstPacket(1))
	if err != nil {
		return errors.New("login envelope")
	}
	// The client uses a disposable fixture identity. Read only the size fields.
	valid := len(login) >= 94 && int(binary.LittleEndian.Uint32(login)) == len(login)
	packetOK := valid && binary.LittleEndian.Uint32(login[8:]) == packetSize
	clear(login)
	if !valid {
		return errors.New("login size")
	}
	if !packetOK {
		return errors.New("packet size")
	}
	return send(conn, loginReply())
}

func batchText(data []byte) ([]byte, error) {
	// Each tested client sends the transaction descriptor in ALL_HEADERS.
	if len(data) < 4 {
		return nil, invalidFrame
	}
	size := int(binary.LittleEndian.Uint32(data))
	if size < 4 || size > len(data) || size > 1024 {
		return nil, invalidFrame
	}
	return data[size:], nil
}

type exchange struct {
	query, probe     []byte
	rows, status     []byte
	fault            []byte
	connectionIDs    bool
	initialSettings  bool
	beforeFinalReply func() error
}

// Tedious sets session options before sending user batches. Acknowledge
// that one initialization message without running its SQL.
func acknowledgeSettings(conn io.ReadWriter) error {
	batch, err := readMessage(conn, sqlBatch, 1)
	if err != nil {
		return errors.New("initialization envelope")
	}
	text, err := batchText(batch)
	if err != nil || len(text) == 0 {
		return errors.New("missing settings")
	}
	for _, line := range bytes.Split(text, wide("\n")) {
		if !bytes.HasPrefix(line, wide("set ")) {
			return errors.New("unexpected settings")
		}
	}
	return send(conn, packets([]byte{0xfd, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}))
}

func (e exchange) run(conn io.ReadWriter) error {
	if e.initialSettings {
		if err := acknowledgeSettings(conn); err != nil {
			return err
		}
	}
	for i := 0; i < queryCount+2; i++ {
		batch, err := readMessage(conn, sqlBatch, e.firstPacket(2+i))
		if err != nil {
			return errors.New("SQL batch envelope")
		}
		text, err := batchText(batch)
		if err != nil {
			return errors.New("SQL batch headers")
		}
		expected, response := e.query, e.rows
		if i == 0 || i == queryCount+1 {
			expected, response = e.probe, e.status
		}
		if !bytes.Equal(text, expected) {
			if i == 0 {
				return errors.New("initial probe batch")
			}
			return errors.New("unexpected query or batch count")
		}
		if i == queryCount+1 && e.beforeFinalReply != nil {
			if err := e.beforeFinalReply(); err != nil {
				return err
			}
		}
		if i == queryCount && len(e.fault) != 0 {
			if err := send(conn, e.fault); err != nil {
				return err
			}
			// Do not turn a client that accepts bad data into a false pass
			// by closing the socket before its final probe.
			return finishRejection(conn)
		}
		if err := send(conn, response); err != nil {
			return err
		}
	}
	// The client owns shutdown. Closing here can race its final TLS write
	// and would also conceal a query sent after the final probe.
	return expectClosure(conn)
}

// Some drivers cancel a cursor on Close even if its final ERROR and DONE
// were just delivered. Only a single empty ATTENTION may precede EOF.
func finishRejection(conn io.ReadWriter) error {
	var header [packetHeader]byte
	n, err := io.ReadFull(conn, header[:])
	if n == 0 && errors.Is(err, io.EOF) {
		return nil
	}
	if err != nil || header != [packetHeader]byte{0x06, 1, 0, 8, 0, 0, 1, 0} {
		return errors.New("unexpected request after control")
	}
	const doneAttention = 0x20
	if err := send(conn, packets([]byte{0xfd, doneAttention, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0})); err != nil {
		return err
	}
	return expectClosure(conn)
}

func expectClosure(reader io.Reader) error {
	var b [1]byte
	n, err := reader.Read(b[:])
	if n != 0 || !errors.Is(err, io.EOF) {
		return errors.New("expected client shutdown")
	}
	return nil
}

type peerResult struct {
	version, cipher uint16
	err             error
}

func serve(listener net.Listener, config *tls.Config, script exchange, deadline time.Time) peerResult {
	raw, err := listener.Accept()
	if err != nil {
		return peerResult{err: errors.New("accept")}
	}
	defer raw.Close()
	if err = raw.SetDeadline(deadline); err != nil {
		return peerResult{err: errors.New("socket deadline")}
	}
	conn := tls.Server(raw, config)
	if err = conn.Handshake(); err != nil {
		return peerResult{err: errors.New("TLS handshake")}
	}
	defer conn.Close()
	state := conn.ConnectionState()
	if err = script.openSession(conn); err != nil {
		return peerResult{err: err}
	}
	return peerResult{state.Version, state.CipherSuite, script.run(conn)}
}
