package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"strings"
	"testing"
	"time"
)

func TestClientHighWaterSize(t *testing.T) {
	valid := "VmRSS:\t1500 kB\nVmHWM:\t 2301 kB\nVmSwap:  3100 kB\n"
	peak, err := highWaterBytes(valid)
	if err != nil || peak != 2301*1024 {
		t.Fatal("wrong process high water")
	}
	for _, bad := range []string{"", "VmRSS: 11 kB", "VmHWM:", "VmHWM: 0 kB", "VmHWM: -4 kB", "VmHWM: 20 B", "VmHWM: 9 kB kB", "VmHWM: 18014398509481984 kB"} {
		if _, err := highWaterBytes(bad); !errors.Is(err, missingPeak) {
			t.Fatal("missing or overflowing high water accepted")
		}
	}
}

func TestFinalProbeBoundary(t *testing.T) {
	var replies bytes.Buffer
	script := exchange{query: wide("data"), probe: wide("check"), rows: []byte("r"), status: []byte("p")}
	observed := 0
	script.beforeFinalReply = func() error {
		if replies.Len() != 29 {
			t.Fatal("observation within timed work")
		}
		observed++
		return nil
	}
	pipe := func() scriptedConnection {
		replies.Reset()
		return scriptedConnection{bytes.NewReader(script.conversation(28, true)), &replies}
	}
	if err := script.run(pipe()); err != nil || observed != 1 || replies.Len() != 30 {
		t.Fatal("missing final probe")
	}
	script.beforeFinalReply = func() error { return missingPeak }
	if err := script.run(pipe()); !errors.Is(err, missingPeak) || replies.Len() != 29 {
		t.Fatal("released probe despite measurement failure")
	}
}

func TestProcessMeasurementIsOptIn(t *testing.T) {
	const key = "BLOOD_TEST_ROW_PROCESS"
	t.Setenv(key, "")
	if enabled, err := processRequested("", ""); err != nil || enabled {
		t.Fatal("accounting enabled by default")
	}
	t.Setenv(key, "unknown")
	if _, err := processRequested("", ""); err == nil {
		t.Fatal("invalid flag accepted")
	}
	t.Setenv(key, "1")
	if enabled, err := processRequested("", ""); err != nil || !enabled {
		t.Fatal("measurement skipped process accounting")
	}
	for _, control := range []rowControl{wrongValue, lateError} {
		if enabled, err := processRequested(control, ""); err != nil || enabled {
			t.Fatal("control treated as a measured process")
		}
	}
	if enabled, err := processRequested("", "profile.tds"); err != nil || enabled {
		t.Fatal("profile treated as a comparison")
	}
	for _, item := range clientEnvironment(".", 0) {
		if strings.HasPrefix(item, key+"=") {
			t.Fatal("peer option exposed to client")
		}
	}
}

func TestProcessAccountingNeedsCompleteUsage(t *testing.T) {
	for _, state := range []*os.ProcessState{nil, {}} {
		if _, err := processAccounting(state, time.Second); !errors.Is(err, missingProcess) {
			t.Fatal("missing wait state accepted")
		}
	}
	for _, sample := range [][3]time.Duration{{0, 0, 7}, {-1, 2, 7}, {1, -2, 7}, {1, 2, 0}, {1, 2, -7}} {
		if _, err := processDurations(sample[0], sample[1], sample[2]); !errors.Is(err, missingProcess) {
			t.Fatalf("invalid process accounting accepted: %v", sample)
		}
	}
	for _, sample := range [][3]time.Duration{{1, 0, 4}, {0, 2, 4}, {4, 3, 5}} {
		got, err := processDurations(sample[0], sample[1], sample[2])
		want := processTimes{uint64(sample[0]), uint64(sample[1]), uint64(sample[2])}
		if err != nil || *got != want {
			t.Fatalf("wrong process accounting for %v", sample)
		}
	}
}

func TestProcessTimesPreserveLegacyReceipt(t *testing.T) {
	receipt := evidence{Peak: 1, Bytes: 2, Digest: "digest", TLS: 772, Cipher: 4865, Client: json.RawMessage(`{"cpu_ns":7}`)}
	const fields = `{"peak_rss_bytes":1,"stream_bytes":2,"stream_sha256":"digest","tls_version":772,"cipher_suite":4865,"client":{"cpu_ns":7}`
	if raw, err := json.Marshal(receipt); err != nil || string(raw) != fields+"}" {
		t.Fatal("legacy receipt changed")
	}
	receipt.Process = &processTimes{User: 9, System: 0, Elapsed: 11}
	const tail = `,"process":{"user_ns":9,"system_ns":0,"elapsed_ns":11}}`
	if raw, err := json.Marshal(receipt); err != nil || string(raw) != fields+tail {
		t.Fatal("missing or misplaced lifetime accounting")
	}
}

func TestExitedClientUsage(t *testing.T) {
	cmd := exec.CommandContext(t.Context(), os.Args[0], "-test.run=^TestClientHighWaterSize$")
	started := time.Now()
	if err := cmd.Run(); err != nil {
		t.Fatal(err)
	}
	elapsed := time.Since(started)
	state := cmd.ProcessState
	got, err := processAccounting(state, elapsed)
	if err != nil || got.User != uint64(state.UserTime()) || got.System != uint64(state.SystemTime()) || got.Elapsed != uint64(elapsed) {
		t.Fatal("client usage differs from process exit accounting")
	}
}
