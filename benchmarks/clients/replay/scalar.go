package main

import (
	"encoding/binary"
	"math"
	"strings"
)

const (
	bitNType      = 0x68
	floatNType    = 0x6d
	moneyNType    = 0x6e
	dateTimeNType = 0x6f
)

func fixed(tag byte, odd, even []byte) valuePair {
	return valuePair{info: []byte{tag}, odd: odd, even: even}
}

func byteLength(info, odd, even []byte) valuePair {
	return valuePair{info: info, odd: append([]byte{byte(len(odd))}, odd...), even: append([]byte{byte(len(even))}, even...)}
}

// Fixed and nullable columns share exact payloads. The nullable family
// adds its byte width to TYPE_INFO and a length octet to each non-NULL value.
func fixedScalar(shape string) (valuePair, bool) {
	base, nullable := strings.CutPrefix(shape, "Nullable")
	var values valuePair
	var family byte
	switch base {
	case "Bit":
		values, family = bitValues(), bitNType
	case "TinyInt":
		values, family = fixed(0x30, []byte{7}, []byte{251}), intNType
	case "SmallInt":
		values, family = fixed(0x34, smallInt(-12345), smallInt(23456)), intNType
	case "Int":
		values, family = intValues(), intNType
	case "BigInt":
		values, family = bigIntValues(), intNType
	case "Real":
		values, family = fixed(0x3b, realValue(-123.125), realValue(456.5)), floatNType
	case "Float":
		values, family = fixed(0x3e, floatValue(-1234567.625), floatValue(987654.125)), floatNType
	case "SmallMoney":
		values, family = fixed(0x7a, intValue(-1_231_250), intValue(54_328_750)), moneyNType
	case "Money":
		values, family = fixed(0x3c, money(-12_345_676_250), money(9_876_541_250)), moneyNType
	case "SmallDateTime":
		values, family = smallDateTimeValues(), dateTimeNType
	case "DateTime":
		values, family = dateTimeValues(), dateTimeNType
	default:
		return valuePair{}, false
	}
	if nullable {
		info := []byte{family, byte(len(values.odd))}
		values = byteLength(info, values.odd, values.even)
		values.nullable = true
	}
	return values, true
}

func smallInt(v int16) []byte {
	return binary.LittleEndian.AppendUint16(nil, uint16(v))
}

func intValue(v int32) []byte {
	return binary.LittleEndian.AppendUint32(nil, uint32(v))
}

func bigInt(v int64) []byte {
	return binary.LittleEndian.AppendUint64(nil, uint64(v))
}

func bitValues() valuePair {
	return fixed(0x32, []byte{1}, []byte{0})
}

func intValues() valuePair {
	return fixed(intType, intValue(-123456789), intValue(1234567890))
}

func bigIntValues() valuePair {
	return fixed(bigIntType, bigInt(-1234567890123), bigInt(4567890123456))
}

func realValue(v float32) []byte {
	return binary.LittleEndian.AppendUint32(nil, math.Float32bits(v))
}

func floatValue(v float64) []byte {
	return binary.LittleEndian.AppendUint64(nil, math.Float64bits(v))
}

// MONEY stores the high word first. Each 32-bit word is little endian.
func money(units int64) []byte {
	high := binary.LittleEndian.AppendUint32(nil, uint32(units>>32))
	return binary.LittleEndian.AppendUint32(high, uint32(units))
}

// SQL decimal has a sign octet followed by the unsigned scaled magnitude.
func decimalValues() valuePair {
	odd := binary.LittleEndian.AppendUint64([]byte{0}, 123_456_250)
	even := binary.LittleEndian.AppendUint64([]byte{1}, 987_651_250)
	return byteLength([]byte{0x6a, 9, 18, 4}, odd, even)
}

func numericValues() valuePair {
	const a = 123456789012345678901234567890_12345678
	const b = 234567890123456789012345678901_23456789
	odd := binary.LittleEndian.AppendUint64([]byte{0}, a&math.MaxUint64)
	even := binary.LittleEndian.AppendUint64([]byte{1}, b&math.MaxUint64)
	odd = binary.LittleEndian.AppendUint64(odd, a>>64)
	even = binary.LittleEndian.AppendUint64(even, b>>64)
	return byteLength([]byte{0x6c, 17, 38, 8}, odd, even)
}

// The first 4, 2 and 2 octets of a GUID use SQL Server byte order.
func guidValues() valuePair {
	return byteLength([]byte{0x24, 16},
		[]byte{0x33, 0x22, 0x11, 0, 0x55, 0x44, 0x77, 0x66, 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff},
		[]byte{0x98, 0xba, 0xdc, 0xfe, 0x54, 0x76, 0x10, 0x32, 0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef})
}

func variantValues() valuePair {
	// Four-byte length, INT tag, zero property bytes, fixed-width INT.
	value := func(v []byte) []byte { return append([]byte{6, 0, 0, 0, intType, 0}, v...) }
	base := intValues()
	return valuePair{info: binary.LittleEndian.AppendUint32([]byte{0x62}, 8009), odd: value(base.odd), even: value(base.even)}
}

func vectorValues() valuePair {
	dense := func(elements [4]float32) []byte {
		data := []byte{0xa9, 1, 4, 0, 0, 0, 0, 0}
		for _, x := range elements {
			data = append(data, realValue(x)...)
		}
		return data
	}
	values := shortValues([]byte{0xf5, 24, 0, 0}, dense([4]float32{1, -2, 3.5, 0}), dense([4]float32{-0.125, 8, 2, 4.25}))
	values.userType = 255 // SQL Server 2025 system vector
	return values
}
