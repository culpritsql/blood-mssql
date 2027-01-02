package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strings"
)

type evidence struct {
	Peak    uint64          `json:"peak_rss_bytes"`
	Bytes   int             `json:"stream_bytes"`
	Digest  string          `json:"stream_sha256"`
	TLS     uint16          `json:"tls_version"`
	Cipher  uint16          `json:"cipher_suite"`
	Client  json.RawMessage `json:"client"`
	Process *processTimes   `json:"process,omitempty"`
}

func clientFailure(stderr string) error {
	// Do not expose connection details or untrusted process output.
	switch stage := strings.ToLower(strings.TrimSpace(stderr)); stage {
	case "configuration", "open", "initial probe", "warmup", "measurement", "row validation", "final probe", "close", "report", "clock", "probe",
		"stage.configuration", "stage.open", "stage.probe", "stage.measurement", "stage.clock", "stage.close":
		return errors.New("client " + stage)
	}
	return errors.New("child rejected the exchange")
}

type outcome struct {
	peer     peerResult
	childErr error
	stdout   []byte
	stderr   string
}

type refusal struct {
	Rejected rowControl `json:"rejected"`
}

func rejectionStage(id, shape string, control rowControl) string {
	switch id {
	case "go":
		if control == lateError {
			return "replay error"
		}
		return "row validation"
	case "blood":
		return "Stage.Measurement"
	case "sqlclient", "tedious":
		return "measurement"
	case "tiberius", "mssql-rs":
		if control == wrongValue {
			return "row-rust: " + strings.ToLower(shape) + " value"
		}
		return "row-rust: query stream"
	}
	return ""
}

// The peer must have delivered the complete fault and observed the child
// close first. A crash, timeout, transport failure or partial report fails.
func (o outcome) rejection(id, shape string, control rowControl) (refusal, error) {
	if o.peer.err != nil {
		return refusal{}, o.peer.err
	}
	var exit *exec.ExitError
	if !errors.As(o.childErr, &exit) || exit.ExitCode() != 1 || len(o.stdout) != 0 {
		return refusal{}, errors.New("client did not reject control cleanly")
	}
	stage := rejectionStage(id, shape, control)
	if stage == "" || strings.TrimSpace(o.stderr) != stage {
		return refusal{}, errors.New("client failed outside expected stage")
	}
	return refusal{control}, nil
}

func (o outcome) measurement(memory clientMemory, state *os.ProcessState, length int, digest string) (evidence, error) {
	if o.childErr != nil {
		stage := clientFailure(o.stderr)
		if o.peer.err != nil {
			return evidence{}, fmt.Errorf("%w (%v)", stage, o.peer.err)
		}
		return evidence{}, stage
	}
	if o.peer.err != nil {
		return evidence{}, o.peer.err
	}
	peak, err := memory.afterExit(state)
	if err != nil {
		return evidence{}, err
	}
	if !json.Valid(o.stdout) {
		return evidence{}, errors.New("malformed receipt")
	}
	return evidence{
		Peak: peak, Bytes: length, Digest: digest,
		TLS: o.peer.version, Cipher: o.peer.cipher, Client: o.stdout,
	}, nil
}
