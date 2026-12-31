package main

import (
	"database/sql"
	"encoding/json"
	"strings"
	"testing"
)

func number(value int64) sql.NullInt64 {
	return sql.NullInt64{Int64: value, Valid: true}
}

func TestWorkloads(t *testing.T) {
	mixed := [...]string{
		strings.Repeat("North ", 24), "", "caf\u00e9", "A\x00B",
		strings.Repeat("東京港", 24), strings.Repeat("orbit \U0001f30d/", 16),
		strings.Repeat("é|ß", 24), strings.Repeat("q", 255),
	}
	unicode := strings.Repeat("λz", 128)
	for name, want := range map[string]int64{
		"Numeric": 93829287247872, "Unicode": 36704256,
		"Nullable": 75063000308122, "MixedText": 34524160,
	} {
		job, err := selectWorkload(name)
		if err != nil {
			t.Fatal(err)
		}
		var s sample
		for i := int64(1); i <= job.rows; i++ {
			integer := number(i * i)
			text := unicode
			if name == "Nullable" && i%5 == 0 {
				integer = sql.NullInt64{}
			}
			if name == "MixedText" {
				text = mixed[i%8]
			}
			if err := s.accept(job, i, integer, text); err != nil {
				t.Fatalf("%s row %d: %v", name, i, err)
			}
		}
		if s.Digest != want || s.Rows != job.rows {
			t.Fatalf("%s: incorrect digest", name)
		}
		if s.accept(job, job.rows+1, number(0), unicode) == nil {
			t.Fatal("extra row")
		}
		s = sample{}
		if s.accept(job, 2, number(4), "café") == nil || s.accept(job, 1, number(2), strings.Repeat("zλ", 128)) == nil || s.Rows != 0 {
			t.Fatal("value error advanced the cursor")
		}
	}
	if _, err := selectWorkload("Other"); err == nil {
		t.Fatal("unknown workload")
	}
}

func TestUnacceptableValues(t *testing.T) {
	for _, test := range []struct {
		name  string
		n     int64
		value sql.NullInt64
		text  string
	}{
		{"Nullable", 1, sql.NullInt64{}, ""},
		{"Nullable", 5, number(0), ""},
		{"Nullable", 10, number(100), ""},
		{"Numeric", 5, sql.NullInt64{}, ""},
		{"MixedText", 1, number(0), " "},
		{"MixedText", 3, number(0), "AB"},
		{"MixedText", 6, number(0), strings.Repeat("é|ß", 24)},
		{"MixedText", 8, number(0), strings.Repeat("North ", 23) + "Northx"},
	} {
		job, err := selectWorkload(test.name)
		if err != nil {
			t.Fatal(err)
		}
		s := sample{Rows: test.n - 1, Digest: 17}
		before := s
		if s.accept(job, test.n, test.value, test.text) == nil || s != before {
			t.Fatalf("%s accepted bad row %d", test.name, test.n)
		}
	}
}

func TestReceipt(t *testing.T) {
	b, err := json.Marshal(report{session: session{ID: 5, Protocol: 134217728, Packet: 8000}})
	if err != nil || !strings.HasPrefix(string(b), `{"session":5,"protocol":134217728,"packet":8000,"cpu_ns":0,"samples":[`) || strings.Count(string(b), "duration_ns") != 25 {
		t.Fatal("invalid receipt")
	}
}
