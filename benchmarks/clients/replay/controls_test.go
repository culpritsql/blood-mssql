package main

import (
	"bytes"
	"encoding/binary"
	"testing"
)

func controlPayload(t *testing.T, data []byte, err error) []byte {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
	out := make([]byte, 0, len(data))
	for seq := byte(1); len(data) != 0; seq++ {
		if len(data) < 8 || data[0] != 4 || data[4] != 0 || data[5] != sessionID || data[6] != seq || data[7] != 0 {
			t.Fatal("reply packet header")
		}
		n := int(binary.BigEndian.Uint16(data[2:4]))
		if n <= 8 || n > len(data) || n > packetSize || data[1] > 1 || (data[1] == 1) != (n == len(data)) {
			t.Fatal("reply packet length or EOM")
		}
		out = append(out, data[8:n]...)
		data = data[n:]
	}
	return out
}

func TestRowControls(t *testing.T) {
	// Independent wire values for the last field, the final SELECT DONE
	// and the complete ERROR body. These do not use the fixture writers.
	errorTail := []byte{
		0xaa, 46, 0, 0x51, 0xc3, 0, 0, 1, 16, 10, 0,
		'l', 0, 'a', 0, 't', 0, 'e', 0, ' ', 0, 'e', 0, 'r', 0, 'r', 0, 'o', 0, 'r', 0,
		6, 'R', 0, 'e', 0, 'p', 0, 'l', 0, 'a', 0, 'y', 0, 0, 1, 0, 0, 0,
		0xfd, 2, 0, 0xc1, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	}
	cases := []struct {
		shape               string
		last, changed, done []byte
	}{
		{"Numeric", []byte{0, 0, 0, 0, 1, 0, 0, 0}, []byte{1, 0, 0, 0, 1, 0, 0, 0},
			[]byte{0xfd, 16, 0, 0xc1, 0, 0, 0, 1, 0, 0, 0, 0, 0}},
		{"Unicode", []byte{0xbb, 3, 'z', 0}, []byte{0xbb, 3, 'x', 0},
			[]byte{0xfd, 16, 0, 0xc1, 0, 0, 32, 0, 0, 0, 0, 0, 0}},
	}
	for _, tc := range cases {
		t.Run(tc.shape, func(t *testing.T) {
			data, err := dataReply(tc.shape)
			normal := controlPayload(t, data, err)
			rows, ok := bytes.CutSuffix(normal, tc.done)
			if !ok || !bytes.HasSuffix(rows, tc.last) {
				t.Fatal("unexpected end of normal reply")
			}
			data, err = controlReply(tc.shape, wrongValue)
			changed := controlPayload(t, data, err)
			if len(changed) != len(normal) || !bytes.HasSuffix(changed, tc.done) {
				t.Fatal("value control changed the size or DONE")
			}
			before := len(rows) - len(tc.last)
			if !bytes.Equal(changed[:before], rows[:before]) || !bytes.Equal(changed[before:len(rows)], tc.changed) {
				t.Fatal("expected exactly the wrong last value")
			}
			data, err = controlReply(tc.shape, lateError)
			failed := controlPayload(t, data, err)
			rest, ok := bytes.CutPrefix(failed, rows)
			if !ok || !bytes.Equal(rest, errorTail) {
				t.Fatal("expected every valid row, ERROR and final DONE_ERROR")
			}
		})
	}
}

func TestInvalidRowControl(t *testing.T) {
	for _, control := range []rowControl{"", "unknown"} {
		if _, err := controlReply("Numeric", control); err == nil {
			t.Fatal("invalid control generated a reply")
		}
	}
	if _, err := controlReply("unknown", lateError); err == nil {
		t.Fatal("invalid shape generated a reply")
	}
}
