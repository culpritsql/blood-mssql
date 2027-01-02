package main

import (
	"bytes"
	"database/sql/driver"
	"reflect"
	"time"

	mssql "github.com/microsoft/go-mssqldb"
)

// go-mssqldb v1.12.0 reports these bounds through ColumnTypeLength.
const (
	legacyBytes  = 1<<31 - 1
	maxBytes     = legacyBytes - 2
	opaqueLength = -1
)

type typedField struct {
	label            string
	kind             string
	nullable         bool
	scan             reflect.Type
	length           int64
	precision, scale int64
	matches          func(driver.Value, int64) bool
}

func (job workload) matchesColumns(rows typedRows) bool {
	labels := rows.Columns()
	ordinal := typedField{label: "n", kind: "INT", scan: reflect.TypeFor[int64]()}
	if len(labels) != len(job.fields)+1 || !ordinal.accepts(rows, labels[0], 0) {
		return false
	}
	for i, field := range job.fields {
		if !field.accepts(rows, labels[i+1], i+1) {
			return false
		}
	}
	return true
}

func (f typedField) accepts(rows typedRows, label string, i int) bool {
	if label != f.label || rows.ColumnTypeDatabaseTypeName(i) != f.kind || rows.ColumnTypeScanType(i) != f.scan {
		return false
	}
	if nullable, known := rows.ColumnTypeNullable(i); !known || nullable != f.nullable {
		return false
	}
	// The pinned driver panics in ColumnTypeLength on a custom UDT.
	// Check its actual type name above and the full payload on every row.
	if f.length != opaqueLength {
		length, ok := rows.ColumnTypeLength(i)
		if ok != (f.length > 0) || length != f.length {
			return false
		}
	}
	precision, scale, ok := rows.ColumnTypePrecisionScale(i)
	return ok == (f.precision > 0 || f.scale > 0) && precision == f.precision && scale == f.scale
}

func (f typedField) matchesRow(cell driver.Value, ordinal, choice int64) bool {
	// Every second row of four carries a zero-length scalar.
	if f.nullable && ordinal%4 == 2 {
		return cell == nil
	}
	return f.matches(cell, choice)
}

func (f typedField) named(label string) typedField {
	f.label = label
	return f
}

func exact[T comparable](kind string, odd, even T) typedField {
	pair := [2]T{odd, even}
	return typedField{kind: kind, scan: reflect.TypeFor[T](), matches: func(cell driver.Value, i int64) bool {
		value, ok := cell.(T)
		return ok && value == pair[i]
	}}
}

func text(kind string, length int64, odd, even string) typedField {
	field := exact(kind, odd, even)
	field.length = length
	return field
}

func rawBytes(kind string, length int64, odd, even []byte) typedField {
	pair := [2][]byte{odd, even}
	return typedField{kind: kind, length: length, scan: reflect.TypeFor[[]byte](), matches: func(cell driver.Value, i int64) bool {
		value, ok := cell.([]byte)
		return ok && bytes.Equal(value, pair[i])
	}}
}

// DECIMAL and NUMERIC both expose DECIMAL metadata and exact, scaled
// ASCII bytes. MONEY and SMALLMONEY expose the same bytes without scale metadata.
func decimalField(precision, scale int64, odd, even string) typedField {
	field := rawBytes("DECIMAL", 0, []byte(odd), []byte(even))
	field.precision, field.scale = precision, scale
	return field
}

func instant(kind string, scale int64, odd, even time.Time) typedField {
	pair := [2]time.Time{odd, even}
	return typedField{kind: kind, scale: scale, scan: reflect.TypeFor[time.Time](), matches: func(cell driver.Value, i int64) bool {
		value, ok := cell.(time.Time)
		if !ok || !value.Equal(pair[i]) {
			return false
		}
		_, actual := value.Zone()
		_, expected := pair[i].Zone()
		return actual == expected
	}}
}

// UniqueIdentifier.Scan interprets the first three SQL Server fields in
// little-endian order. Compare all sixteen decoded bytes in UUID order.
func identifier() typedField {
	pair := [2]mssql.UniqueIdentifier{
		{0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff},
		{0xfe, 0xdc, 0xba, 0x98, 0x76, 0x54, 0x32, 0x10, 0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef},
	}
	return typedField{kind: "UNIQUEIDENTIFIER", scan: reflect.TypeFor[[]byte](), matches: func(cell driver.Value, i int64) bool {
		_, ok := cell.([]byte)
		var value mssql.UniqueIdentifier
		return ok && value.Scan(cell) == nil && value == pair[i]
	}}
}
