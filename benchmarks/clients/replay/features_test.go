package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"testing"
)

const (
	offerUTF8    = "\x0a\x01\x00\x00\x00\x01"
	offerJSON    = "\x0d\x01\x00\x00\x00\x01"
	offerVector  = "\x0e\x01\x00\x00\x00\x01"
	offerVector2 = "\x0e\x01\x00\x00\x00\x02"
	emptyUTF8    = "\x0a\x00\x00\x00\x00"
)

// Nonadjacent offsets exercise both levels of indirection. The bytes
// between the header, pointer and extension block must stay opaque.
func featureLogin(records string) []byte {
	login := make([]byte, 120+len(records))
	binary.LittleEndian.PutUint32(login, uint32(len(login)))
	binary.LittleEndian.PutUint32(login[8:], 8000)
	login[27] = 0x10
	binary.LittleEndian.PutUint16(login[56:], 103)
	binary.LittleEndian.PutUint16(login[58:], 4)
	copy(login[94:], "padding")
	binary.LittleEndian.PutUint32(login[103:], 120)
	copy(login[107:], offerJSON)
	copy(login[120:], records)
	return login
}

func TestFeatureNegotiation(t *testing.T) {
	const unrelated = "\x07\x03\x00\x00\x00\xff\x0a\x0e"
	for _, tc := range []struct {
		client, shape, records, ack string
	}{
		{"blood", "Utf8", offerUTF8, "\xae" + offerUTF8 + "\xff"},
		{"blood", "Json", offerUTF8 + offerJSON, "\xae" + offerUTF8 + offerJSON + "\xff"},
		{"blood", "Vector", offerVector + offerUTF8, "\xae" + offerUTF8 + offerVector + "\xff"},
		{"sqlclient", "Utf8", emptyUTF8 + offerJSON + offerVector2, "\xae" + offerUTF8 + "\xff"},
		{"sqlclient", "Json", emptyUTF8 + offerJSON + offerVector2, "\xae" + offerUTF8 + offerJSON + "\xff"},
		{"sqlclient", "Vector", unrelated + offerVector2 + offerJSON + emptyUTF8, "\xae" + offerUTF8 + offerVector + "\xff"},
		{"tedious", "Vector", offerUTF8 + offerVector, "\xae" + offerUTF8 + offerVector + "\xff"},
		{"tedious", "Utf8", offerVector + offerUTF8, "\xae" + offerUTF8 + "\xff"},
		{"mssql-rs", "Json", emptyUTF8 + offerJSON + offerVector2, "\xae" + offerUTF8 + offerJSON + "\xff"},
		{"mssql-rs", "Vector", emptyUTF8 + offerJSON + offerVector2, "\xae" + offerUTF8 + offerVector + "\xff"},
		{"blood", "Vector", offerVector, "\xae" + offerVector + "\xff"},
		{"blood", "Numeric", offerUTF8 + offerJSON + offerVector, ""},
	} {
		t.Run(tc.client+"/"+tc.shape, func(t *testing.T) {
			login := featureLogin(tc.records + "\xff")
			ack, err := profileFor(tc.client, tc.shape).negotiate(login)
			if err != nil || string(ack) != tc.ack {
				t.Fatal("incorrect feature acknowledgment")
			}
			if !bytes.Equal(login, make([]byte, len(login))) {
				t.Fatal("login retained after success")
			}
		})
	}
}

func rejectLogin(t *testing.T, shape string, login []byte) {
	t.Helper()
	ack, err := profileFor("blood", shape).negotiate(login)
	if err == nil || len(ack) != 0 {
		t.Fatal("invalid offer received a reply")
	}
	if !bytes.Equal(login, make([]byte, len(login))) {
		t.Fatal("login retained after refusal")
	}
}

func TestLoginBoundaries(t *testing.T) {
	valid := featureLogin(offerUTF8 + offerJSON + "\xff")
	for n := 0; n < len(valid); n++ {
		truncated := bytes.Clone(valid[:n])
		if n >= 4 {
			binary.LittleEndian.PutUint32(truncated, uint32(n))
		}
		rejectLogin(t, "Json", truncated)
	}
	for offset, bad := range map[int]byte{0: 0, 8: 0, 27: 0, 56: 93, 57: 0xff, 58: 0, 59: 1, 103: 106, 106: 0xff} {
		changed := bytes.Clone(valid)
		changed[offset] = bad
		rejectLogin(t, "Json", changed)
	}
}

func TestMissingDuplicateAndMalformedFeatures(t *testing.T) {
	for _, records := range []string{
		"", "\xff", offerUTF8 + "\xff", offerJSON + "\xff", emptyUTF8 + offerJSON + "\xff",
		offerUTF8 + offerUTF8 + offerJSON + "\xff", offerUTF8 + offerJSON + offerJSON + "\xff",
		offerUTF8 + offerJSON + "\xff\x00", offerUTF8 + offerJSON + "\x07\xff\xff\xff\xff\xff",
		"\x0a\x01\x00\x00\x00\x00" + offerJSON + "\xff",
		offerUTF8 + "\x0d\x01\x00\x00\x00\x02\xff",
		offerUTF8 + "\x0d\x02\x00\x00\x00\x01\x01\xff",
		// A length-delimited unrelated record cannot offer JSON on behalf of the client.
		offerUTF8 + "\x07\x06\x00\x00\x00" + offerJSON + "\xff",
	} {
		rejectLogin(t, "Json", featureLogin(records))
	}
	rejectLogin(t, "Utf8", featureLogin(offerVector+"\xff"))
	rejectLogin(t, "Vector", featureLogin(offerUTF8+"\xff"))
	rejectLogin(t, "Vector", featureLogin("\x0e\x01\x00\x00\x00\x03\xff"))
}

func TestNegotiatedSession(t *testing.T) {
	// Pin the entire original login packet, including its initial header.
	classic := loginReply(nil)
	digest := sha256.Sum256(classic)
	if hex.EncodeToString(digest[:]) != "b8be1dcf68400ba9779014abf2255895252e9e06b511a6aa6add594e80e8facd" {
		t.Fatal("original login packet changed")
	}
	t.Setenv("BLOOD_TEST_ROW_PROBE", "SELECT 2 AS probe")
	t.Setenv("BLOOD_TEST_ROW_SQL", "SELECT 1 AS replay")
	t.Setenv("BLOOD_TEST_ROW_CASE", "Json")
	script, err := prepare("blood", wrongValue)
	if err != nil {
		t.Fatal(err)
	}
	open := func(offers string) ([]byte, error) {
		login := featureLogin(offers + "\xff")
		request := []byte{0x12, 1, 0, 9, 0, 0, 1, 0, 0, 0x10, 1, 0, 0, 0, 0, 1, 0}
		binary.BigEndian.PutUint16(request[11:], uint16(len(login)+8))
		var replies bytes.Buffer
		err := script.openSession(scriptedConnection{bytes.NewReader(append(request, login...)), &replies})
		response, ok := bytes.CutPrefix(replies.Bytes(), preloginReply())
		if !ok {
			t.Fatal("missing prelogin reply")
		}
		return response, err
	}
	reply, err := open(offerUTF8 + offerJSON)
	result := controlPayload(t, reply, err)
	original := controlPayload(t, classic, nil)
	beforeDone := len(original) - 13
	token := "\xae" + offerUTF8 + offerJSON + "\xff"
	if string(result) != string(original[:beforeDone])+token+string(original[beforeDone:]) {
		t.Fatal("expected FEATUREEXTACK between LOGINACK and DONE")
	}
	if reply, err := open(offerJSON); err == nil || len(reply) != 0 {
		t.Fatal("sent a login reply without the JSON encoding offer")
	}
}
