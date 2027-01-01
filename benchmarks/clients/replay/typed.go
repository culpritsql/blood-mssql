package main

import (
	"bytes"
	"encoding/binary"
	"errors"
	"slices"
)

const (
	typedCount      = 16_384
	lobCount        = 1_024
	largeValueCount = 256
)

// Include each field's length bytes. Even when a PLP crosses a packet
// boundary, all rows reuse one of two complete encodings.
type valuePair struct {
	info      []byte // TYPE_INFO
	odd, even []byte
	userType  uint32
}

type typedColumn struct {
	name string
	valuePair
}

type typedFixture struct {
	count   uint64
	columns []typedColumn
}

func single(count uint64, values valuePair) typedFixture {
	return typedFixture{count, []typedColumn{{"v", values}}}
}

func typedShape(shape string) (typedFixture, error) {
	switch shape {
	case "Bit":
		return single(typedCount, bitValues()), nil
	case "TinyInt":
		return single(typedCount, fixed(0x30, []byte{7}, []byte{251})), nil
	case "SmallInt":
		return single(typedCount, fixed(0x34, smallInt(-12345), smallInt(23456))), nil
	case "Int":
		return single(typedCount, intValues()), nil
	case "BigInt":
		return single(typedCount, bigIntValues()), nil
	case "Real":
		return single(typedCount, fixed(0x3b, realValue(-123.125), realValue(456.5))), nil
	case "Float":
		return single(typedCount, fixed(0x3e, floatValue(-1234567.625), floatValue(987654.125))), nil
	case "Decimal":
		return single(typedCount, decimalValues()), nil
	case "Decimal38":
		return single(typedCount, numericValues()), nil
	case "SmallMoney":
		return single(typedCount, fixed(0x7a, intValue(-1_231_250), intValue(54_328_750))), nil
	case "Money":
		return single(typedCount, fixed(0x3c, money(-12_345_676_250), money(9_876_541_250))), nil
	case "Date":
		return single(typedCount, dateValues()), nil
	case "Time":
		return single(typedCount, timeValues()), nil
	case "DateTime2":
		return single(typedCount, dateTime2Values()), nil
	case "DateTimeOffset":
		return single(typedCount, offsetValues()), nil
	case "SmallDateTime":
		return single(typedCount, smallDateTimeValues()), nil
	case "DateTime":
		return single(typedCount, dateTimeValues()), nil
	case "Guid":
		return single(typedCount, guidValues()), nil
	case "Binary":
		return single(typedCount, binaryValues()), nil
	case "VarBinary":
		return single(typedCount, varBinaryValues()), nil
	case "VarChar":
		return single(typedCount, varcharValues()), nil
	case "Utf8":
		return single(typedCount, utf8Values()), nil
	case "Variant":
		return single(typedCount, variantValues()), nil
	case "Udt":
		return single(typedCount, udtValues()), nil
	case "Json":
		return single(typedCount, jsonValues()), nil
	case "Vector":
		return single(typedCount, vectorValues()), nil
	case "LegacyText":
		return single(lobCount, textValues()), nil
	case "NText":
		return single(lobCount, ntextValues()), nil
	case "Image":
		return single(lobCount, imageValues()), nil
	case "Xml":
		return single(lobCount, xmlValues()), nil
	case "BinaryMax":
		return single(largeValueCount, binaryMaxValues()), nil
	case "UnicodeMax":
		return single(largeValueCount, unicodeMaxValues()), nil
	case "MixedRow":
		return typedFixture{typedCount, []typedColumn{
			{"k", bigIntValues()}, {"enabled", bitValues()}, {"amount", decimalValues()},
			{"changed", dateTime2Values()}, {"id", guidValues()}, {"payload", varBinaryValues()}, {"label", labelValues()},
		}}, nil
	default:
		return typedFixture{}, errors.New("unknown shape")
	}
}

func (fixture typedFixture) metadata() []byte {
	data := metadata(column{"n", intType})
	binary.LittleEndian.PutUint16(data[1:], uint16(1+len(fixture.columns)))
	for _, c := range fixture.columns {
		data = binary.LittleEndian.AppendUint32(data, c.userType)
		data = append(data, 0, 0) // NOT NULL
		data = append(data, c.info...)
		data = shortName(data, c.name)
	}
	return data
}

func (fixture typedFixture) suffixes() (odd, even []byte) {
	if len(fixture.columns) == 1 {
		return fixture.columns[0].odd, fixture.columns[0].even
	}
	for _, c := range fixture.columns {
		odd = append(odd, c.odd...)
		even = append(even, c.even...)
	}
	return odd, even
}

func typedRows(shape string) ([]byte, uint64, error) {
	fixture, err := typedShape(shape)
	if err != nil {
		return nil, 0, err
	}
	const rowPrefix, doneBytes = 1 + 4, 1 + 2 + 2 + 8
	odd, even := fixture.suffixes()
	pairSize := 2*rowPrefix + len(odd) + len(even)
	data := slices.Grow(fixture.metadata(), int(fixture.count/2)*pairSize+doneBytes)
	for n := uint64(1); n <= fixture.count; n++ {
		data = binary.LittleEndian.AppendUint32(append(data, rowToken), uint32(n))
		if n%2 == 1 {
			data = append(data, odd...)
		} else {
			data = append(data, even...)
		}
	}
	return data, fixture.count, nil
}

// Counts are even. Change only the last column of the last row, including
// its length markers. The first six values of a MixedRow remain untouched.
func replaceLastValue(shape string, data []byte) ([]byte, error) {
	fixture, err := typedShape(shape)
	if err != nil {
		return nil, err
	}
	last := fixture.columns[len(fixture.columns)-1]
	prefix, ok := bytes.CutSuffix(data, last.even)
	if !ok {
		return nil, errors.New("unexpected last value")
	}
	return append(prefix, last.odd...), nil
}
