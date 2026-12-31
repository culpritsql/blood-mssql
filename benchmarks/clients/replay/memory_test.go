package main

import (
	"bytes"
	"errors"
	"testing"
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
