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

// Include each field's length bytes and any PLP chunk markers. Encode
// both non-NULL alternatives just once, before starting the client.
type valuePair struct {
	info      []byte // TYPE_INFO
	odd, even []byte
	userType  uint32
	nullable  bool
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
	if values, ok := fixedScalar(shape); ok {
		return single(typedCount, values), nil
	}
	switch shape {
	case "Decimal":
		return single(typedCount, decimalValues()), nil
	case "Decimal38":
		return single(typedCount, numericValues()), nil
	case "Date":
		return single(typedCount, dateValues()), nil
	case "Time":
		return single(typedCount, timeValues()), nil
	case "DateTime2":
		return single(typedCount, dateTime2Values()), nil
	case "DateTimeOffset":
		return single(typedCount, offsetValues()), nil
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
		return single(largeValueCount, binaryMaxValues(knownTotal)), nil
	case "UnicodeMax":
		return single(largeValueCount, unicodeMaxValues(knownTotal)), nil
	case "MixedRow":
		return typedFixture{typedCount, []typedColumn{
			{"k", bigIntValues()}, {"enabled", bitValues()}, {"amount", decimalValues()},
			{"changed", dateTime2Values()}, {"id", guidValues()}, {"payload", varBinaryValues()}, {"label", labelValues()},
		}}, nil
	case "Char":
		return single(typedCount, charValues()), nil
	case "NChar":
		return single(typedCount, ncharValues()), nil
	case "RowVersion":
		return single(typedCount, rowVersionValues()), nil
	case "BinaryPlp":
		return single(largeValueCount, binaryMaxValues(unknownTotal)), nil
	case "UnicodePlp":
		return single(largeValueCount, unicodeMaxValues(unknownTotal)), nil
	default:
		return typedFixture{}, errors.New("unknown shape")
	}
}

func (fixture typedFixture) metadata() []byte {
	data := metadata(column{"n", intType})
	binary.LittleEndian.PutUint16(data[1:], uint16(1+len(fixture.columns)))
	for _, c := range fixture.columns {
		data = binary.LittleEndian.AppendUint32(data, c.userType)
		var flags byte
		if c.nullable {
			flags = 1
		}
		data = append(data, flags, 0)
		data = append(data, c.info...)
		data = shortName(data, c.name)
	}
	return data
}

// Nullable fields use ROW and zero length on the second row in each
// group of four. The last row still carries the even non-NULL value.
type rowCycle [4][]byte

func (v valuePair) cycle() rowCycle {
	second := v.even
	if v.nullable {
		second = []byte{0}
	}
	return rowCycle{v.odd, second, v.odd, v.even}
}

func (fixture typedFixture) suffixes() rowCycle {
	if len(fixture.columns) == 1 {
		return fixture.columns[0].cycle()
	}
	var suffixes rowCycle
	for _, c := range fixture.columns {
		for i, field := range c.cycle() {
			suffixes[i] = append(suffixes[i], field...)
		}
	}
	return suffixes
}

func typedRows(shape string) ([]byte, uint64, error) {
	fixture, err := typedShape(shape)
	if err != nil {
		return nil, 0, err
	}
	const rowPrefix, doneBytes = 1 + 4, 1 + 2 + 2 + 8
	cycle := fixture.suffixes()
	size := rowPrefix * len(cycle)
	for _, field := range cycle {
		size += len(field)
	}
	data := slices.Grow(fixture.metadata(), int(fixture.count)/len(cycle)*size+doneBytes)
	for i := 0; i < int(fixture.count); i++ {
		data = binary.LittleEndian.AppendUint32(append(data, rowToken), uint32(i+1))
		data = append(data, cycle[i%len(cycle)]...)
	}
	return data, fixture.count, nil
}

// Change only the final field, including its length markers. Keep the
// first six fields of a MixedRow unchanged.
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
