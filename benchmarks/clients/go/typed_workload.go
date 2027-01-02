package main

import (
	"bytes"
	"errors"
	"reflect"
	"strings"
	"time"
)

const (
	scalarRows = 16_384
	legacyRows = 1_024
	maxRows    = 256
)

func singleValue(rows int64, field typedField) workload {
	return workload{rows: rows, fields: []typedField{field.named("v")}}
}

func bitField() typedField       { return exact("BIT", true, false) }
func bigIntField() typedField    { return exact[int64]("BIGINT", -1234567890123, 4567890123456) }
func decimal18Field() typedField { return decimalField(18, 4, "-12345.6250", "98765.1250") }

func binaryValue(kind string, length int64, odd, even int) typedField {
	return rawBytes(kind, length, bytes.Repeat([]byte{0, 0x7f, 0x80, 0xff}, odd), bytes.Repeat([]byte{0xff, 0x80, 0x7f, 0}, even))
}

func varBinaryField() typedField { return binaryValue("VARBINARY", 256, 32, 48) }

func mixedRow() workload {
	return workload{rows: scalarRows, fields: []typedField{
		bigIntField().named("k"), bitField().named("enabled"), decimal18Field().named("amount"),
		dateTime2Field().named("changed"), identifier().named("id"), varBinaryField().named("payload"),
		text("NVARCHAR", 64, "café λ", "東京🌍").named("label"),
	}}
}

func selectTypedWorkload(name string) (workload, error) {
	base, nullable := strings.CutPrefix(name, "Nullable")
	if !nullable {
		return typedValues(name)
	}
	switch base {
	case "Bit", "TinyInt", "SmallInt", "Int", "BigInt", "Real", "Float",
		"SmallMoney", "Money", "SmallDateTime", "DateTime":
		job, err := typedValues(base)
		if err != nil {
			return workload{}, err
		}
		job.fields[0].nullable = true
		return job, nil
	default:
		return workload{}, errors.New("unknown nullable scalar")
	}
}

func typedValues(name string) (workload, error) {
	switch name {
	case "Bit":
		return singleValue(scalarRows, bitField()), nil
	case "TinyInt":
		return singleValue(scalarRows, exact[int64]("TINYINT", 7, 251)), nil
	case "SmallInt":
		return singleValue(scalarRows, exact[int64]("SMALLINT", -12345, 23456)), nil
	case "Int", "Variant":
		field := exact[int64]("INT", -123456789, 1234567890)
		if name == "Variant" {
			field.kind, field.scan = "SQL_VARIANT", reflect.TypeFor[any]()
		}
		return singleValue(scalarRows, field), nil
	case "BigInt":
		return singleValue(scalarRows, bigIntField()), nil
	case "Real":
		return singleValue(scalarRows, exact("REAL", -123.125, 456.5)), nil
	case "Float":
		return singleValue(scalarRows, exact("FLOAT", -1234567.625, 987654.125)), nil
	case "Decimal":
		return singleValue(scalarRows, decimal18Field()), nil
	case "Decimal38":
		return singleValue(scalarRows, decimalField(38, 8,
			"-123456789012345678901234567890.12345678", "234567890123456789012345678901.23456789")), nil
	case "SmallMoney":
		return singleValue(scalarRows, rawBytes("SMALLMONEY", 0, []byte("-123.1250"), []byte("5432.8750"))), nil
	case "Money":
		return singleValue(scalarRows, rawBytes("MONEY", 0, []byte("-1234567.6250"), []byte("987654.1250"))), nil
	case "Guid":
		return singleValue(scalarRows, identifier()), nil
	case "MixedRow":
		return mixedRow(), nil
	default:
		if field, ok := temporalField(name); ok {
			return singleValue(scalarRows, field), nil
		}
		return variableWorkload(name)
	}
}

func dateTime2Field() typedField {
	return instant("DATETIME2", 7, time.Date(2000, 2, 29, 1, 2, 3, 125_000_000, time.UTC),
		time.Date(2024, 12, 31, 21, 22, 23, 875_000_000, time.UTC))
}

func temporalField(name string) (typedField, bool) {
	var field typedField
	switch name {
	case "Date":
		field = instant("DATE", 0, time.Date(2000, 2, 29, 0, 0, 0, 0, time.UTC), time.Date(2024, 12, 31, 0, 0, 0, 0, time.UTC))
	case "Time":
		field = instant("TIME", 7, time.Date(1, 1, 1, 1, 2, 3, 125_000_000, time.UTC), time.Date(1, 1, 1, 21, 22, 23, 875_000_000, time.UTC))
	case "DateTime2":
		field = dateTime2Field()
	case "DateTimeOffset":
		field = instant("DATETIMEOFFSET", 7,
			time.Date(2000, 2, 29, 1, 2, 3, 125_000_000, time.FixedZone("", 330*60)),
			time.Date(2024, 12, 31, 21, 22, 23, 875_000_000, time.FixedZone("", -210*60)))
	case "SmallDateTime":
		field = instant("SMALLDATETIME", 0, time.Date(2000, 2, 29, 1, 2, 0, 0, time.UTC), time.Date(2024, 12, 31, 21, 22, 0, 0, time.UTC))
	case "DateTime":
		field = instant("DATETIME", 0, time.Date(2000, 2, 29, 1, 2, 3, 120_000_000, time.UTC), time.Date(2024, 12, 31, 21, 22, 23, 480_000_000, time.UTC))
	default:
		return typedField{}, false
	}
	return field, true
}

func variableWorkload(name string) (workload, error) {
	switch name {
	case "Char":
		return singleValue(scalarRows, text("CHAR", 32, strings.Repeat("Aé€ñ", 8), strings.Repeat("BÅ£ø", 8))), nil
	case "NChar":
		return singleValue(scalarRows, text("NCHAR", 32, strings.Repeat("λ雪🌿", 8), strings.Repeat("β水🚲", 8))), nil
	case "RowVersion":
		return singleValue(scalarRows, rawBytes("BINARY", 8, []byte{1, 2, 3, 4, 5, 6, 7, 8}, []byte{255, 254, 253, 252, 251, 250, 249, 248})), nil
	case "Binary":
		return singleValue(scalarRows, binaryValue("BINARY", 32, 8, 8)), nil
	case "VarBinary":
		return singleValue(scalarRows, varBinaryField()), nil
	case "VarChar":
		return singleValue(scalarRows, text("VARCHAR", 256, strings.Repeat("café £", 16), strings.Repeat("naïve €", 24))), nil
	case "Udt":
		return singleValue(scalarRows, binaryValue("PACKETBYTES", opaqueLength, 8, 8)), nil
	case "LegacyText":
		return singleValue(legacyRows, text("TEXT", legacyBytes, strings.Repeat("café £", 32), strings.Repeat("naïve €", 48))), nil
	case "NText":
		return singleValue(legacyRows, text("NTEXT", legacyBytes/2, strings.Repeat("λz", 96), strings.Repeat("東京🌍", 64))), nil
	case "Image":
		return singleValue(legacyRows, binaryValue("IMAGE", legacyBytes, 64, 128)), nil
	case "Xml":
		return singleValue(legacyRows, text("XML", maxBytes/2, "<r id=\"1\">café</r>", "<r id=\"2\">東京</r>")), nil
	case "BinaryMax", "BinaryPlp":
		return singleValue(maxRows, binaryValue("VARBINARY", maxBytes, 2500, 3500)), nil
	case "UnicodeMax", "UnicodePlp":
		return singleValue(maxRows, text("NVARCHAR", maxBytes/2, strings.Repeat("λz", 2500), strings.Repeat("東京🌍", 1750))), nil
	case "Utf8":
		return workload{}, errors.New("go-mssqldb v1.12.0 decodes the UTF-8 collation as Windows-1252")
	case "Json", "Vector":
		return workload{}, errors.New("go-mssqldb v1.12.0 has no native JSON or VECTOR result reader")
	default:
		return workload{}, errors.New("unknown workload")
	}
}
