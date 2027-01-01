// The fixture is independent of every client implementation. Build replies
// before accepting the client and reuse identical plaintext TDS packets.
package main

import (
	"encoding/binary"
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
	intNType     = 0x26
	rowToken     = 0xd1
	nbcRowToken  = 0xd2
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
		var flags byte
		if c.tag == intNType {
			flags = 1 // fNullable
		}
		data = append(data, 0, 0, 0, 0, flags, 0, c.tag)
		switch c.tag {
		case intNType:
			data = append(data, 8)
		case nvarcharType:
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
	data = append(data, rowToken)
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
	const numberCount, textCount = 65536, 8192
	switch shape {
	case "Numeric":
		return numberRows(numberCount, bigIntType), numberCount, nil
	case "Nullable":
		return numberRows(numberCount, intNType), numberCount, nil
	case "Unicode":
		return textRows(textCount, strings.Repeat("λz", 128)), textCount, nil
	case "MixedText":
		return textRows(textCount,
			strings.Repeat("North ", 24), "", "café", "A\x00B",
			strings.Repeat("東京港", 24), strings.Repeat("orbit 🌍/", 16),
			strings.Repeat("e\u0301|ß", 24), strings.Repeat("q", 255),
		), textCount, nil
	default:
		return typedRows(shape)
	}
}

// An INTN NULL has a zero length in ROW. In NBCROW the second bitmap
// bit carries the NULL and there is no length or value for that field.
func numberRows(count uint64, valueType byte) []byte {
	data := metadata(column{"n", intType}, column{"v", valueType})
	for n := uint64(1); n <= count; n++ {
		compressed := valueType == intNType && n%2 == 0
		null := valueType == intNType && n%5 == 0
		if compressed {
			var bitmap byte
			if null {
				bitmap = 2
			}
			data = append(data, nbcRowToken, bitmap)
		} else {
			data = append(data, rowToken)
		}
		data = binary.LittleEndian.AppendUint32(data, uint32(n))
		if null {
			if !compressed {
				data = append(data, 0)
			}
			continue
		}
		if valueType == intNType {
			data = append(data, 8)
		}
		data = binary.LittleEndian.AppendUint64(data, n*n)
	}
	return data
}

func textRows(count uint64, values ...string) []byte {
	fields := make([][]byte, len(values))
	for i, value := range values {
		text := wide(value)
		fields[i] = append(binary.LittleEndian.AppendUint16(nil, uint16(len(text))), text...)
	}
	data := metadata(column{"n", intType}, column{"v", nvarcharType})
	for n := uint64(1); n <= count; n++ {
		data = binary.LittleEndian.AppendUint32(append(data, rowToken), uint32(n))
		data = append(data, fields[n%uint64(len(fields))]...)
	}
	return data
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

func loginReply(features []byte) []byte {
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
	data = append(data, features...)
	return packets(append(data, 0xfd, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
}
