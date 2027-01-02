package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"io"
	"os"
	"os/exec"
	"strings"
	"testing"
)

type scriptedConnection struct {
	io.Reader
	io.Writer
}

func TestFixtureIdentity(t *testing.T) {
	tests := []struct {
		name   string
		length int
		digest string
	}{
		{"Numeric", 852860, "d95b04cbad9dbbd4c476d98bda03c0f0c2a24686c8b3680391d351f29065f87c"},
		{"Nullable", 839740, "e43085aeb235c831f008cd20e1d3aa5e8cb2b64002787cfeb062bb7c8f13e0c7"},
		{"MixedText", 1529387, "62c28ee466cbe8fb912b74e6b578960fe6f3b93908237d6c0902a49157eafaf0"},
		{"Unicode", 4255947, "6b1960f9926ce0a79c0808c99924f5ad06f8486cde614dab21b6b43eeac02707"},
	}
	for _, test := range tests {
		b, err := dataReply(test.name)
		sum := sha256.Sum256(b)
		if err != nil || len(b) != test.length || hex.EncodeToString(sum[:]) != test.digest {
			t.Errorf("wrong replay for %s", test.name)
		}
	}
}

func request(text []byte, seq byte) []byte {
	data := []byte{sqlBatch, 1, 0, 0, 0, 0, seq, 0, 4, 0, 0, 0}
	binary.BigEndian.PutUint16(data[2:], uint16(len(text)+len(data)))
	return append(data, text...)
}

func TestRequestReassembly(t *testing.T) {
	start := request(wide("one"), 255)
	start[1] = 8
	tail := request(wide("two"), 0)
	message := append(start, tail...)
	result, err := readMessage(bytes.NewReader(message), sqlBatch, 255)
	expected := append(bytes.Clone(start[8:]), tail[8:]...)
	if err != nil || !bytes.Equal(result, expected) {
		t.Fatal("valid fragment or packet id wrap rejected")
	}
	for _, packet := range [][]byte{
		nil, start[:7], start[:len(start)-1], message[:len(message)-1],
		{1, 1, 0, 8, 0, 0, 255, 0}, {1, 1, 0x1f, 0x41, 0, 0, 255, 0},
	} {
		if _, err := readMessage(bytes.NewReader(packet), sqlBatch, 255); err == nil {
			t.Fatal("accepted incomplete request")
		}
	}
	for _, offset := range []int{0, 6, 7, len(start) + 6, len(start) + 7} {
		bad := bytes.Clone(message)
		bad[offset]++
		if _, err := readMessage(bytes.NewReader(bad), sqlBatch, 255); err == nil {
			t.Error("accepted a changed message header")
		}
	}
	var large []byte
	for i := 0; i < 10; i++ {
		part := request(make([]byte, 7992-4), byte(i))
		if i != 9 {
			part[1] = 0
		}
		large = append(large, part...)
	}
	if _, err := readMessage(bytes.NewReader(large), sqlBatch, 0); err == nil {
		t.Fatal("accepted oversized batch")
	}
	for _, header := range [][]byte{nil, {3, 0, 0, 0}, {5, 0, 0, 0}, make([]byte, 1025)} {
		if len(header) > 4 {
			binary.LittleEndian.PutUint32(header, 1025)
		}
		if _, err := batchText(header); err == nil {
			t.Fatal("invalid batch offset")
		}
	}
}

func (e exchange) conversation(count int, final bool) []byte {
	data := request(e.probe, e.firstPacket(2))
	for i := 0; i < count; i++ {
		data = append(data, request(e.query, e.firstPacket(3+i))...)
	}
	if final {
		data = append(data, request(e.probe, e.firstPacket(3+count))...)
	}
	return data
}

func TestOrderedExchange(t *testing.T) {
	for _, connectionIDs := range []bool{false, true} {
		e := exchange{query: wide("data"), probe: wide("check"), rows: []byte("r"), status: []byte("p"), connectionIDs: connectionIDs}
		var replies bytes.Buffer
		pipe := func(requests []byte) scriptedConnection {
			replies.Reset()
			return scriptedConnection{bytes.NewReader(requests), &replies}
		}
		normal := e.conversation(28, true)
		if err := e.run(pipe(normal)); err != nil || replies.String() != "p"+strings.Repeat("r", 28)+"p" {
			t.Fatal("wrong number of replies")
		}
		for _, bad := range [][]byte{e.conversation(27, true), e.conversation(29, true), e.conversation(28, false),
			normal[1:], append(bytes.Clone(normal), request(e.query, 32)...), append(bytes.Clone(normal), 1)} {
			if err := e.run(pipe(bad)); err == nil {
				t.Fatal("incorrect batch accepted")
			}
		}
		e.fault = []byte("f")
		if err := e.run(pipe(normal)); err == nil {
			t.Fatal("probe after control")
		}
		if err := e.run(pipe(e.conversation(27, false))); err == nil {
			t.Fatal("missing fault request")
		}
		if err := e.run(pipe(e.conversation(28, false))); err != nil || replies.String() != "p"+strings.Repeat("r", 27)+"f" {
			t.Fatal("fault was not delivered on the last timed result")
		}
	}
}

func TestControlClosure(t *testing.T) {
	attention := []byte{6, 1, 0, 8, 0, 0, 1, 0}
	for _, request := range [][]byte{nil, attention} {
		var ack bytes.Buffer
		if err := finishRejection(scriptedConnection{bytes.NewReader(request), &ack}); err != nil {
			t.Fatal(err)
		}
		if len(request) == 0 && ack.Len() != 0 {
			t.Fatal("unexpected response")
		}
		if len(request) != 0 && (ack.Len() != 21 || ack.Bytes()[8] != 0xfd || ack.Bytes()[9] != 0x20) {
			t.Fatal("expected DONE_ATTN")
		}
	}
	for _, bad := range [][]byte{attention[:7], append(bytes.Clone(attention), attention...), {6, 1, 0, 8, 1, 0, 1, 0}, {1}} {
		if err := finishRejection(scriptedConnection{bytes.NewReader(bad), io.Discard}); err == nil {
			t.Fatal("unexpected batch or cancellation")
		}
	}
}

// Exercise a real process exit so a killed, missing or successful child
// cannot satisfy the control check by simply producing no JSON.
func TestControlRequiresValidation(t *testing.T) {
	if os.Getenv("BLOOD_TEST_EXIT_CHILD") == "yes" {
		os.Exit(1)
	}
	cmd := exec.Command(os.Args[0], "-test.run=^TestControlRequiresValidation$")
	cmd.Env = []string{"BLOOD_TEST_EXIT_CHILD=yes"}
	valid := outcome{childErr: cmd.Run(), stderr: "Stage.Measurement\n"}
	if _, err := processAccounting(cmd.ProcessState, 1); !errors.Is(err, missingProcess) {
		t.Fatal("failed control counted as a measured child")
	}
	if _, err := valid.rejection("blood", "Numeric", wrongValue); err != nil {
		t.Fatal(err)
	}
	for _, bad := range []outcome{
		{stderr: valid.stderr},
		{childErr: errors.New("spawn"), stderr: valid.stderr},
		{childErr: valid.childErr, stdout: []byte("{}"), stderr: valid.stderr},
		{childErr: valid.childErr, stderr: "Stage.Probe"},
		{peer: peerResult{err: invalidFrame}, childErr: valid.childErr, stderr: valid.stderr},
	} {
		if _, err := bad.rejection("blood", "Numeric", wrongValue); err == nil {
			t.Fatal("spurious success")
		}
	}
}

func TestCommandsAndEnvironment(t *testing.T) {
	for _, id := range []string{"", "remote", "../row-go"} {
		if _, err := driverCommand(context.Background(), id); err == nil {
			t.Fatal("unknown driver")
		}
	}
	for _, args := range [][]string{nil, {"go", ""}, {"go", "unregistered"}, {"go", "wrong-value", "extra"}} {
		if err := execute(args); err == nil {
			t.Fatal("bad arguments")
		}
	}
	t.Setenv("BLOOD_TEST_PASSWORD", "caller")
	t.Setenv("BLOOD_TEST_NETWORK", "remote")
	t.Setenv("SQLSERVER_HOST", "remote")
	for _, item := range clientEnvironment("/fixture", 1234) {
		if item == "BLOOD_TEST_PASSWORD=caller" || strings.HasPrefix(item, "BLOOD_TEST_NETWORK=") || strings.HasPrefix(item, "SQLSERVER_HOST=") {
			t.Fatal("caller supplied a connection override")
		}
	}
	if strings.Contains(clientFailure("private payload").Error(), "private") {
		t.Fatal("unreviewed stderr escaped")
	}
}
