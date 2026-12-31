// The fixture is independent of every client implementation. Build replies
// before accepting the client and reuse identical plaintext TDS packets.
package main

import (
	"encoding/binary"
	"errors"
	"strconv"
	"strings"
	"unicode/utf16"
)

const (
	packetSize   = 8000
	packetHeader = 8
	sessionID    = 51
	queryCount   = 28
	intType      = 0x38
	bigIntType   = 0x7f
	nvarcharType = 0xe7
	doneCount    = 0x0010
	doneError    = 0x0002
)

type column struct {
	name string
	tag  byte
}

func wide(text string) []byte {
	units := utf16.Encode([]rune(text))
	data := make([]byte, 0, len(units)*2)
	for _, unit := range units {
		data = binary.LittleEndian.AppendUint16(data, unit)
	}
	return data
}

// B_VARCHAR in the fixed fixture below contains only short ASCII names.
func shortName(buf []byte, name string) []byte {
	buf = append(buf, byte(len(name)))
	return append(buf, wide(name)...)
}

func metadata(columns ...column) []byte {
	data := binary.LittleEndian.AppendUint16([]byte{0x81}, uint16(len(columns)))
	for _, c := range columns {
		data = append(data, 0, 0, 0, 0, 0, 0, c.tag) // UserType and Flags
		if c.tag == nvarcharType {
			data = append(data, 0, 2, 9, 4, 0xd0, 0, 52) // 512 bytes and a SQL collation
		}
		data = shortName(data, c.name)
	}
	return data
}

func done(data []byte, status uint16, count uint64) []byte {
	data = binary.LittleEndian.AppendUint16(append(data, 0xfd), status)
	data = append(data, 0xc1, 0) // SELECT
	return binary.LittleEndian.AppendUint64(data, count)
}

func probeReply() []byte {
	data := metadata(column{"sid", intType}, column{"protocol", intType}, column{"packet", intType}, column{"encrypted", intType})
	data = append(data, 0xd1)
	for _, v := range []uint32{sessionID, 0x08000000, packetSize, 1} {
		data = binary.LittleEndian.AppendUint32(data, v)
	}
	return packets(done(data, doneCount, 1))
}

func dataReply(shape string) ([]byte, error) {
	data, count, err := dataRows(shape)
	if err != nil {
		return nil, err
	}
	return packets(done(data, doneCount, count)), nil
}

func dataRows(shape string) ([]byte, uint64, error) {
	var count uint64
	var value column
	switch shape {
	case "Numeric":
		count, value = 65536, column{"v", bigIntType}
	case "Unicode":
		count, value = 8192, column{"v", nvarcharType}
	default:
		return nil, 0, errors.New("unknown shape")
	}
	text := wide(strings.Repeat("λz", 128))
	data := metadata(column{"n", intType}, value)
	for n := uint64(1); n <= count; n++ {
		data = binary.LittleEndian.AppendUint32(append(data, 0xd1), uint32(n))
		if value.tag == bigIntType {
			data = binary.LittleEndian.AppendUint64(data, n*n)
		} else {
			data = append(binary.LittleEndian.AppendUint16(data, uint16(len(text))), text...)
		}
	}
	return data, count, nil
}

// MS-TDS packet IDs wrap modulo 256, including during the Unicode reply.
func packets(data []byte) []byte {
	const payload = packetSize - packetHeader
	count := (len(data) + payload - 1) / payload
	out := make([]byte, 0, len(data)+count*packetHeader)
	for seq := byte(1); len(data) > 0; seq++ {
		n := min(payload, len(data))
		var flags byte
		if n == len(data) {
			flags = 1
		}
		out = binary.BigEndian.AppendUint16(append(out, 4, flags), uint16(n+packetHeader))
		out = append(out, 0, sessionID, seq, 0)
		out = append(out, data[:n]...)
		data = data[n:]
	}
	return out
}

func preloginReply() []byte {
	// VERSION (six bytes), ENCRYPTION (ON), MARS (off).
	return packets([]byte{0, 0, 16, 0, 6, 1, 0, 22, 0, 1, 4, 0, 23, 0, 1, 0xff, 17, 0, 0, 1, 0, 0, 1, 0})
}

func environment(data, change []byte) []byte {
	return append(binary.LittleEndian.AppendUint16(append(data, 0xe3), uint16(len(change))), change...)
}

func loginReply() []byte {
	env := shortName([]byte{4}, strconv.Itoa(packetSize))
	env = shortName(env, "4096")
	database := shortName(shortName([]byte{1}, "blood_lab"), "master")
	data := environment(nil, database)
	data = environment(data, []byte{7, 5, 9, 4, 0xd0, 0, 0x34, 0})
	data = environment(data, env)
	// LOGINACK negotiates TDS 7.4 token formats inside the TDS 8 TLS envelope.
	ack := shortName([]byte{1, 0x74, 0, 0, 4}, "Replay")
	ack = append(ack, 17, 0, 0, 1)
	data = append(binary.LittleEndian.AppendUint16(append(data, 0xad), uint16(len(ack))), ack...)
	return packets(append(data, 0xfd, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
}
