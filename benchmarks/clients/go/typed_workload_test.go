package main

import (
	"bytes"
	"database/sql/driver"
	"encoding/hex"
	"math"
	"strings"
	"testing"
	"time"
)

func clockValue(t *testing.T, value string) time.Time {
	t.Helper()
	parsed, err := time.Parse(time.RFC3339Nano, value)
	if err != nil {
		t.Fatal(err)
	}
	return parsed
}

func hexBytes(t *testing.T, wire string) []byte {
	t.Helper()
	value, err := hex.DecodeString(wire)
	if err != nil {
		t.Fatal(err)
	}
	return value
}

type fieldCase struct {
	name, kind string
	count      int64
	odd, even  driver.Value
}

func fieldCases(t *testing.T) []fieldCase {
	a, b := []byte{0, 127, 128, 255}, []byte{255, 128, 127, 0}
	return []fieldCase{
		{"Bit", "BIT", 16384, true, false},
		{"TinyInt", "TINYINT", 16384, int64(7), int64(251)},
		{"SmallInt", "SMALLINT", 16384, int64(-12345), int64(23456)},
		{"Int", "INT", 16384, int64(-123456789), int64(1234567890)},
		{"BigInt", "BIGINT", 16384, int64(-1234567890123), int64(4567890123456)},
		{"Real", "REAL", 16384, -123.125, 456.5},
		{"Float", "FLOAT", 16384, -1234567.625, 987654.125},
		{"Decimal", "DECIMAL", 16384, []byte("-12345.6250"), []byte("98765.1250")},
		{"Decimal38", "DECIMAL", 16384, []byte("-123456789012345678901234567890.12345678"), []byte("234567890123456789012345678901.23456789")},
		{"SmallMoney", "SMALLMONEY", 16384, []byte("-123.1250"), []byte("5432.8750")},
		{"Money", "MONEY", 16384, []byte("-1234567.6250"), []byte("987654.1250")},
		{"Date", "DATE", 16384, clockValue(t, "2000-02-29T00:00:00Z"), clockValue(t, "2024-12-31T00:00:00Z")},
		{"Time", "TIME", 16384, clockValue(t, "0001-01-01T01:02:03.125Z"), clockValue(t, "0001-01-01T21:22:23.875Z")},
		{"DateTime2", "DATETIME2", 16384, clockValue(t, "2000-02-29T01:02:03.125Z"), clockValue(t, "2024-12-31T21:22:23.875Z")},
		{"DateTimeOffset", "DATETIMEOFFSET", 16384, clockValue(t, "2000-02-29T01:02:03.125+05:30"), clockValue(t, "2024-12-31T21:22:23.875-03:30")},
		{"SmallDateTime", "SMALLDATETIME", 16384, clockValue(t, "2000-02-29T01:02:00Z"), clockValue(t, "2024-12-31T21:22:00Z")},
		{"DateTime", "DATETIME", 16384, clockValue(t, "2000-02-29T01:02:03.120Z"), clockValue(t, "2024-12-31T21:22:23.480Z")},
		{"Guid", "UNIQUEIDENTIFIER", 16384, hexBytes(t, "33221100554477668899aabbccddeeff"), hexBytes(t, "98badcfe547610320123456789abcdef")},
		{"Binary", "BINARY", 16384, bytes.Repeat(a, 8), bytes.Repeat(b, 8)},
		{"VarBinary", "VARBINARY", 16384, bytes.Repeat(a, 32), bytes.Repeat(b, 48)},
		{"VarChar", "VARCHAR", 16384, strings.Repeat("café £", 16), strings.Repeat("naïve €", 24)},
		{"Variant", "SQL_VARIANT", 16384, int64(-123456789), int64(1234567890)},
		{"Udt", "PACKETBYTES", 16384, bytes.Repeat(a, 8), bytes.Repeat(b, 8)},
		{"LegacyText", "TEXT", 1024, strings.Repeat("café £", 32), strings.Repeat("naïve €", 48)},
		{"NText", "NTEXT", 1024, strings.Repeat("λz", 96), strings.Repeat("東京🌍", 64)},
		{"Image", "IMAGE", 1024, bytes.Repeat(a, 64), bytes.Repeat(b, 128)},
		{"Xml", "XML", 1024, "<r id=\"1\">café</r>", "<r id=\"2\">東京</r>"},
		{"Char", "CHAR", 16384, strings.Repeat("Aé€ñ", 8), strings.Repeat("BÅ£ø", 8)},
		{"NChar", "NCHAR", 16384, strings.Repeat("λ雪🌿", 8), strings.Repeat("β水🚲", 8)},
		{"RowVersion", "BINARY", 16384, hexBytes(t, "0102030405060708"), hexBytes(t, "fffefdfcfbfaf9f8")},
		{"BinaryPlp", "VARBINARY", 256, bytes.Repeat(a, 2500), bytes.Repeat(b, 3500)},
		{"UnicodePlp", "NVARCHAR", 256, strings.Repeat("λz", 2500), strings.Repeat("東京🌍", 1750)},
		{"BinaryMax", "VARBINARY", 256, bytes.Repeat(a, 2500), bytes.Repeat(b, 3500)},
		{"UnicodeMax", "NVARCHAR", 256, strings.Repeat("λz", 2500), strings.Repeat("東京🌍", 1750)},
	}
}

func TestTypedFields(t *testing.T) {
	for _, test := range fieldCases(t) {
		t.Run(test.name, func(t *testing.T) {
			job, err := selectWorkload(test.name)
			if err != nil || len(job.fields) != 1 || job.rows != test.count ||
				job.fields[0].kind != test.kind || job.fields[0].label != "v" {
				t.Fatal("incorrect workload contract")
			}
			odd, even := []driver.Value{test.odd}, []driver.Value{test.even}
			checkAlternatingRows(t, job, odd, even)
		})
	}
}

func TestNullableFields(t *testing.T) {
	fields := make(map[string]fieldCase)
	for _, field := range fieldCases(t) {
		fields[field.name] = field
	}
	for _, name := range []string{"Bit", "TinyInt", "SmallInt", "Int", "BigInt", "Real", "Float", "SmallMoney", "Money", "SmallDateTime", "DateTime"} {
		t.Run(name, func(t *testing.T) {
			spec := fields[name]
			job, err := selectWorkload("Nullable" + name)
			if err != nil || len(job.fields) != 1 || job.rows != spec.count || job.fields[0].kind != spec.kind || !job.fields[0].nullable {
				t.Fatal("nullable metadata mismatch")
			}
			var result sample
			for i, want := range []driver.Value{spec.odd, nil, spec.odd, spec.even} {
				ordinal := int64(i + 1)
				var wrong driver.Value
				if want == nil {
					wrong = spec.even
				}
				before := result
				if result.acceptTyped(job, []driver.Value{ordinal, wrong}) || result != before {
					t.Fatalf("wrong NULL pattern committed row %d", ordinal)
				}
				if !result.acceptTyped(job, []driver.Value{ordinal, want}) {
					t.Fatalf("rejected row %d", ordinal)
				}
			}
			if result.Rows != 4 || result.Digest != 16 {
				t.Fatal("wrong nullable tally")
			}
		})
	}
	for _, invalid := range []string{"NullableNullableInt", "NullableXml", "NullableMixedRow", "NullableVariant"} {
		if _, err := selectWorkload(invalid); err == nil {
			t.Fatalf("accepted %q", invalid)
		}
	}
}

func TestMixedRow(t *testing.T) {
	job, err := selectWorkload("MixedRow")
	if err != nil || len(job.fields) != 7 || job.rows != 16384 {
		t.Fatal("incorrect MixedRow contract")
	}
	fields := map[string]fieldCase{"Label": {kind: "NVARCHAR", odd: "café λ", even: "東京🌍"}}
	for _, field := range fieldCases(t) {
		fields[field.name] = field
	}
	names := []string{"k", "enabled", "amount", "changed", "id", "payload", "label"}
	var odd, even []driver.Value
	for i, key := range []string{"BigInt", "Bit", "Decimal", "DateTime2", "Guid", "VarBinary", "Label"} {
		field := fields[key]
		if job.fields[i].label != names[i] || job.fields[i].kind != field.kind {
			t.Fatalf("field %d differs", i)
		}
		odd = append(odd, field.odd)
		even = append(even, field.even)
	}
	checkAlternatingRows(t, job, odd, even)
}

func checkAlternatingRows(t *testing.T, job workload, odd, even []driver.Value) {
	t.Helper()
	row := make([]driver.Value, 1+len(odd))
	row[0] = int64(1)
	copy(row[1:], odd)
	allocs := testing.AllocsPerRun(100, func() {
		var probe sample
		if !probe.acceptTyped(job, row) {
			t.Fatal("failed first row")
		}
	})
	if allocs != 0 {
		t.Fatalf("%v allocations per row", allocs)
	}
	var result sample
	for n := int64(1); n <= job.rows; n++ {
		row[0] = n
		if n%2 == 1 {
			copy(row[1:], odd)
		} else {
			copy(row[1:], even)
		}
		if n == job.rows {
			before := result
			for i := range even {
				for _, wrong := range []driver.Value{odd[i], nil} {
					row[i+1] = wrong
					if result.acceptTyped(job, row) || result != before {
						t.Fatalf("accepted wrong field %d or changed progress", i)
					}
				}
				row[i+1] = even[i]
			}
		}
		if !result.acceptTyped(job, row) {
			t.Fatalf("rejected row %d", n)
		}
	}
	if result.Rows != job.rows || result.Digest != job.rows*(job.rows+4)/2 {
		t.Fatalf("incorrect aggregate: %+v", result)
	}
	row[0] = job.rows + 1
	copy(row[1:], odd)
	if result.acceptTyped(job, row) {
		t.Fatal("accepted extra row")
	}
}

func TestTypedValueBoundaries(t *testing.T) {
	for _, test := range fieldCases(t) {
		job, err := selectWorkload(test.name)
		if err != nil {
			t.Fatal(err)
		}
		var wrong driver.Value
		switch x := test.odd.(type) {
		case []byte:
			altered := bytes.Clone(x)
			altered[len(altered)-1] ^= 1
			wrong = altered
		case string:
			wrong = x[:len(x)-1] + "x"
		case time.Time:
			wrong = x.Add(100 * time.Nanosecond)
			if test.name == "DateTimeOffset" {
				// Same physical instant, different local clock and offset.
				wrong = x.UTC()
			}
		case float64:
			wrong = math.Nextafter(x, math.Inf(1))
		case int64:
			wrong = x + 1
		case bool:
			wrong = !x
		}
		row := []driver.Value{int64(1), wrong}
		var s sample
		if s.acceptTyped(job, row) {
			t.Errorf("%s accepted a changed value", test.name)
		}
	}
}

func TestUnavailableWorkloads(t *testing.T) {
	for _, name := range []string{"Utf8", "Json", "Vector", "int", "Mixedrow", "DateTime ", ""} {
		if _, err := selectWorkload(name); err == nil {
			t.Fatalf("accepted %q", name)
		}
	}
}
