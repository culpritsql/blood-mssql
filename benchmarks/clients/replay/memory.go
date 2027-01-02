package main

import (
	"errors"
	"os"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"time"
)

var missingPeak = errors.New("unavailable client memory")
var missingProcess = errors.New("unavailable client process accounting")

// Wait accounts for the exited process and any children it waited for.
// Elapsed covers Start through Wait, including launch and output drain.
// Neither interval is the client's timed query batch.
type processTimes struct {
	User    uint64 `json:"user_ns"`
	System  uint64 `json:"system_ns"`
	Elapsed uint64 `json:"elapsed_ns"`
}

func exitedUsage(state *os.ProcessState) *syscall.Rusage {
	if state == nil || !state.Success() {
		return nil
	}
	usage, _ := state.SysUsage().(*syscall.Rusage)
	return usage
}

func processAccounting(state *os.ProcessState, elapsed time.Duration) (*processTimes, error) {
	// The Unix time methods dereference the wait record.
	if exitedUsage(state) == nil {
		return nil, missingProcess
	}
	return processDurations(state.UserTime(), state.SystemTime(), elapsed)
}

func processDurations(user, system, elapsed time.Duration) (*processTimes, error) {
	// Either component can round down to zero. A multithreaded process
	// can use more CPU time than elapsed wall time.
	if user < 0 || system < 0 || user == 0 && system == 0 || elapsed <= 0 {
		return nil, missingProcess
	}
	return &processTimes{User: uint64(user), System: uint64(system), Elapsed: uint64(elapsed)}, nil
}

// On Linux the child status belongs to the executable's address space.
// wait4 can retain an earlier high-water mark from the launcher's image.
// Sample while the client is blocked on its untimed final probe.
type clientMemory struct {
	pid  int
	peak uint64
}

func (m *clientMemory) beforeFinalReply() error {
	if runtime.GOOS != "linux" {
		return nil
	}
	status, err := os.ReadFile("/proc/" + strconv.Itoa(m.pid) + "/status")
	if err != nil {
		return missingPeak
	}
	m.peak, err = highWaterBytes(string(status))
	return err
}

func highWaterBytes(status string) (uint64, error) {
	for line := range strings.SplitSeq(status, "\n") {
		text, found := strings.CutPrefix(line, "VmHWM:")
		if !found {
			continue
		}
		fields := strings.Fields(text)
		if len(fields) != 2 || fields[1] != "kB" {
			return 0, missingPeak
		}
		kib, err := strconv.ParseUint(fields[0], 10, 54)
		if err != nil || kib == 0 {
			return 0, missingPeak
		}
		return kib * 1024, nil
	}
	return 0, missingPeak
}

func (m clientMemory) afterExit(state *os.ProcessState) (uint64, error) {
	switch runtime.GOOS {
	case "linux":
		if m.peak != 0 {
			return m.peak, nil
		}
	case "darwin":
		info := exitedUsage(state)
		if info != nil && info.Maxrss > 0 {
			return uint64(info.Maxrss), nil
		}
	}
	return 0, missingPeak
}
