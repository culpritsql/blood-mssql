package main

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestWorkloads(t *testing.T) {
	for name, want := range map[string]int64{"Numeric": 93829287247872, "Unicode": 36704256} {
		job, err := selectWorkload(name)
		if err != nil {
			t.Fatal(err)
		}
		var s sample
		for i := int64(1); i <= job.rows; i++ {
			if err := s.accept(job, i, i*i, job.text); err != nil {
				t.Fatal(err)
			}
		}
		if s.Digest != want || s.Rows != job.rows {
			t.Fatal("incorrect digest")
		}
		if s.accept(job, job.rows+1, 0, job.text) == nil {
			t.Fatal("extra row")
		}
		s = sample{}
		if s.accept(job, 2, 4, job.text) == nil || s.accept(job, 1, 2, strings.Repeat("zλ", 128)) == nil || s.Rows != 0 {
			t.Fatal("value error advanced the cursor")
		}
	}
	if _, err := selectWorkload("Other"); err == nil {
		t.Fatal("unknown workload")
	}
}

func TestReceipt(t *testing.T) {
	b, err := json.Marshal(report{session: session{ID: 5, Protocol: 134217728, Packet: 8000}})
	if err != nil || !strings.HasPrefix(string(b), `{"session":5,"protocol":134217728,"packet":8000,"cpu_ns":0,"samples":[`) || strings.Count(string(b), "duration_ns") != 25 {
		t.Fatal("invalid receipt")
	}
}
