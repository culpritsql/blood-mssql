package main

import (
	"bytes"
	"encoding/binary"
	"strings"
)

func shortValues(info, odd, even []byte) valuePair {
	field := func(payload []byte) []byte {
		size := binary.LittleEndian.AppendUint16(nil, uint16(len(payload)))
		return append(size, payload...)
	}
	return valuePair{info: info, odd: field(odd), even: field(even)}
}

type plpMode uint8

const (
	knownTotal plpMode = iota
	unknownTotal
	plpUnknownLength = 0xfffffffffffffffe
	// An odd byte count splits UTF-16 code units across chunks.
	plpChunkBytes = 4095
)

func (mode plpMode) field(payload []byte) []byte {
	total := uint64(len(payload))
	limit := len(payload)
	if mode == unknownTotal {
		total = plpUnknownLength
		limit = plpChunkBytes
	}
	data := binary.LittleEndian.AppendUint64(nil, total)
	for len(payload) > 0 {
		n := min(len(payload), limit)
		data = binary.LittleEndian.AppendUint32(data, uint32(n))
		data = append(data, payload[:n]...)
		payload = payload[n:]
	}
	return binary.LittleEndian.AppendUint32(data, 0)
}

func (mode plpMode) values(info, odd, even []byte) valuePair {
	return valuePair{info: info, odd: mode.field(odd), even: mode.field(even)}
}

func binaryPair(a, b int) ([]byte, []byte) {
	return bytes.Repeat([]byte{0, 0x7f, 0x80, 0xff}, a), bytes.Repeat([]byte{0xff, 0x80, 0x7f, 0}, b)
}

func binaryValues() valuePair {
	odd, even := binaryPair(8, 8)
	return shortValues([]byte{0xad, 32, 0}, odd, even)
}

func rowVersionValues() valuePair {
	values := shortValues([]byte{0xad, 8, 0},
		[]byte{1, 2, 3, 4, 5, 6, 7, 8},
		[]byte{0xff, 0xfe, 0xfd, 0xfc, 0xfb, 0xfa, 0xf9, 0xf8})
	values.userType = 0x50
	return values
}

func varBinaryValues() valuePair {
	odd, even := binaryPair(32, 48)
	return shortValues([]byte{0xa5, 0, 1}, odd, even)
}

func binaryMaxValues(mode plpMode) valuePair {
	odd, even := binaryPair(2500, 3500)
	return mode.values([]byte{0xa5, 0xff, 0xff}, odd, even)
}

func udtValues() valuePair {
	info := []byte{0xf0, 32, 0}
	for _, name := range []string{"blood_lab", "dbo", "PacketBytes"} {
		info = shortName(info, name)
	}
	info = append(info, 0, 0) // empty assembly-qualified name
	odd, even := binaryPair(8, 8)
	// CLR metadata identifies the type. Its UserType field stays zero.
	return knownTotal.values(info, odd, even)
}

func sqlCollation(info []byte) []byte {
	return append(info, 9, 4, 0xd0, 0, 52)
}

func cp1252Pair(a, b int) ([]byte, []byte) {
	// café £ and naïve € in Windows-1252.
	return bytes.Repeat([]byte("caf\xe9 \xa3"), a), bytes.Repeat([]byte("na\xefve \x80"), b)
}

func charValues() valuePair {
	// Aé€ñ and BÅ£ø in Windows-1252.
	return shortValues(sqlCollation([]byte{0xaf, 32, 0}),
		bytes.Repeat([]byte("A\xe9\x80\xf1"), 8), bytes.Repeat([]byte("B\xc5\xa3\xf8"), 8))
}

func ncharValues() valuePair {
	return shortValues(sqlCollation([]byte{0xef, 64, 0}),
		wide(strings.Repeat("λ雪🌿", 8)), wide(strings.Repeat("β水🚲", 8)))
}

func varcharValues() valuePair {
	odd, even := cp1252Pair(16, 24)
	return shortValues(sqlCollation([]byte{0xa7, 0, 1}), odd, even)
}

func utf8Values() valuePair {
	info := []byte{0xa7, 0, 2, 9, 4, 0xd0, 0x24, 0}
	return shortValues(info, []byte(strings.Repeat("café λ", 16)), []byte(strings.Repeat("東京🌍", 24)))
}

func labelValues() valuePair {
	return shortValues(sqlCollation([]byte{nvarcharType, 128, 0}), wide("café λ"), wide("東京🌍"))
}

func unicodeMaxValues(mode plpMode) valuePair {
	return mode.values(sqlCollation([]byte{nvarcharType, 0xff, 0xff}),
		wide(strings.Repeat("λz", 2500)), wide(strings.Repeat("東京🌍", 1750)))
}

func jsonValues() valuePair {
	return knownTotal.values([]byte{0xf4}, []byte("{\"id\":1,\"s\":\"café\"}"), []byte("{\"id\":2,\"s\":\"東京\"}"))
}

func xmlValues() valuePair {
	return knownTotal.values([]byte{0xf1, 0}, wide("<r id=\"1\">café</r>"), wide("<r id=\"2\">東京</r>"))
}

func legacyValues(info, odd, even []byte) valuePair {
	field := func(payload []byte) []byte {
		// 16-byte text pointer and 8-byte timestamp before the data length.
		prefix := make([]byte, 1+16+8)
		prefix[0] = 16
		size := binary.LittleEndian.AppendUint32(prefix, uint32(len(payload)))
		return append(size, payload...)
	}
	return valuePair{info: append(info, 0), odd: field(odd), even: field(even)} // zero table-name parts
}

func textValues() valuePair {
	odd, even := cp1252Pair(32, 48)
	return legacyValues(sqlCollation([]byte{0x23, 0xff, 0xff, 0xff, 0x7f}), odd, even)
}

func ntextValues() valuePair {
	return legacyValues(sqlCollation([]byte{0x63, 0xfe, 0xff, 0xff, 0x7f}),
		wide(strings.Repeat("λz", 96)), wide(strings.Repeat("東京🌍", 64)))
}

func imageValues() valuePair {
	odd, even := binaryPair(64, 128)
	return legacyValues([]byte{0x22, 0xff, 0xff, 0xff, 0x7f}, odd, even)
}
