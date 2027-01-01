package main

import (
	"bytes"
	"context"
	"errors"
	"os"
	"testing"
)

func TestProfileInputLivesOnlyDuringMeasurement(t *testing.T) {
	t.Chdir(t.TempDir())
	want := []byte{0x81, 0x00, 0x00, 0xfd}
	for _, outcome := range []error{nil, context.Canceled, context.DeadlineExceeded} {
		var path string
		receipt, err := withProfileFixture(want, func(name string) (any, error) {
			path = name
			info, err := os.Stat(path)
			if err != nil || !info.Mode().IsRegular() || info.Mode().Perm()&0077 != 0 {
				t.Fatalf("profile input is not private: %v %v", info, err)
			}
			got, err := os.ReadFile(path)
			if err != nil || !bytes.Equal(got, want) {
				t.Fatalf("profile input changed: %x %v", got, err)
			}
			if outcome != nil {
				return nil, outcome
			}
			return "measured", nil
		})
		if path == "" || !errors.Is(err, outcome) || (outcome == nil && receipt != "measured") {
			t.Fatalf("measurement outcome: %v %v", receipt, err)
		}
		if _, err := os.Stat(path); !errors.Is(err, os.ErrNotExist) {
			t.Fatalf("profile input still present: %v", err)
		}
	}
}

func TestProfileRetirementErrorsInvalidateReceiptsAndPreserveCauses(t *testing.T) {
	t.Chdir(t.TempDir())
	for _, outcome := range []error{nil, context.Canceled} {
		receipt, err := withProfileFixture([]byte{1}, func(path string) (any, error) {
			if err := os.Remove(path); err != nil {
				t.Fatal(err)
			}
			return "unpublishable", outcome
		})
		if receipt != nil || !errors.Is(err, os.ErrNotExist) || (outcome != nil && !errors.Is(err, outcome)) {
			t.Fatalf("cleanup outcome: %v %v", receipt, err)
		}
	}
}
