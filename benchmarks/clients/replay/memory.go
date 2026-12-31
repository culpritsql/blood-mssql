package main

import (
	"errors"
	"os"
	"runtime"
	"strconv"
	"strings"
	"syscall"
)

var missingPeak = errors.New("unavailable client memory")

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
		info, ok := state.SysUsage().(*syscall.Rusage)
		if ok && info.Maxrss > 0 {
			return uint64(info.Maxrss), nil
		}
	}
	return 0, missingPeak
}
