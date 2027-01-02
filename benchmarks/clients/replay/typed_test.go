package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"fmt"
	"strings"
	"testing"
)

// Non-NULL widths include length and PLP markers. The pinned identity covers
// the entire ordinary response including TDS headers and packet boundaries.
type typedCase struct {
	name            string
	rows, odd, even int
	length          int
	digest          string
}

func TestTypedReplies(t *testing.T) {
	cases := []typedCase{
		{"Bit", 16384, 1, 1, 98444, "806897d927e4c07e2cf7c928d3f0cdc18f2e98332fe97a81df20c7f22b72db79"},
		{"TinyInt", 16384, 1, 1, 98444, "614459475838f571cc3fcd533965a7e9a15bd2cc0aa1317675b322c547d63e06"},
		{"SmallInt", 16384, 2, 2, 114844, "9160ace0f93dc9bbdee7a7e06bbecfeb12794aa8f4aeab1316192d68e37cf849"},
		{"Int", 16384, 4, 4, 147644, "77d580413e1b6da840bf772f491449fde1ab014315ac4918b778272c6cd713a9"},
		{"BigInt", 16384, 8, 8, 213244, "a21847b41dc36958d28c7e51ca27354e9aea8f805efb0025a32f6f896200097e"},
		{"Real", 16384, 4, 4, 147644, "ce9f74e7da1dcae9da15b1c1d3f4bca3d1ec05fd56e7da20fa256cc848947ead"},
		{"Float", 16384, 8, 8, 213244, "2616d5a8aa01ef45d932d93533c012a1a196d181cc732c48e901873d81148434"},
		{"Decimal", 16384, 10, 10, 246047, "73ea65d3d4ea980a2f1693ab3382588ec88370e14b51b929364130fbe7b82064"},
		{"Decimal38", 16384, 18, 18, 377255, "170b6f45bc1fef1505118d10b12e38a44064e5f1557f19b04aeedb29a8925b72"},
		{"SmallMoney", 16384, 4, 4, 147644, "73acb798ca31baa2efd8a23f5c9c1057ac150652d4760efe7de0b543278c5190"},
		{"Money", 16384, 8, 8, 213244, "16428b7e1612d109e95c93930d6c10899c93d145435b03bd7561e8b0e85618b2"},
		{"Date", 16384, 4, 4, 147644, "6d6efe533633a38b5d3d0a32bf069cf624bb2f40fd8526c2907148846778caa2"},
		{"Time", 16384, 6, 6, 180445, "705ae2e83c6c7e34ccc0a69a2caab6bd90aceda4ffd0218d2e3b1dc00cad3235"},
		{"DateTime2", 16384, 9, 9, 229645, "326cb298b57436df266b24604f8fda6a2a9d60ef83436ab3b7dda2a07bd89cbe"},
		{"DateTimeOffset", 16384, 11, 11, 262445, "d9fcf35d7a83e2b952827dad7ed30db79268a0145a463072556151be927b70bc"},
		{"SmallDateTime", 16384, 4, 4, 147644, "1155d871acf15df37ebfa99ea2518eade5cb506cd3e781f28d1e7f2e62ae75a4"},
		{"DateTime", 16384, 8, 8, 213244, "f92761f9467f1dd05dba4fa3f56b3c6a8a2d7a3bd5b92f1c5e29e77983f94b25"},
		{"Guid", 16384, 17, 17, 360853, "7e8ea70efaebcf66a1f4fa5a0e0c0527acde5786c901b3a104221f1dd481d589"},
		{"Binary", 16384, 34, 34, 639654, "90b152d6e059a8e8c8a7a58d432ee50e54a273f1616716220f1235a6e19ee128"},
		{"VarBinary", 16384, 130, 194, 2738910, "51c7d0d7b59f9658a9a2cc0c3a35b2ce72ad7d8f16cbd19f523443b599bb14a4"},
		{"VarChar", 16384, 98, 170, 2279699, "4f37749f045c424e967f0fec9c85ede465d132af58f1ac8e18e91c76ad657009"},
		{"Utf8", 16384, 130, 242, 3132523, "acec16748b3f3249257d49b22cd9bd832c140f3219f6219ab23a3e9e5c0d15e1"},
		{"Variant", 16384, 10, 10, 246048, "4694060d7724fb72f4c922975542603092b26f178b189334d3a7caaf28248332"},
		{"Udt", 16384, 48, 48, 869313, "3e427acd5e07337eeb2e37004da961ac70046cd8e92db89a7c22738ac12a1a16"},
		{"Json", 16384, 36, 37, 680660, "1ac2ab82aece244931345e2251af2f5763dbb57fbb3cc1a10afb5b53a39a9fcb"},
		{"Vector", 16384, 26, 26, 508455, "3d12e9bd5b2444652a533942b87e90f87597a203a05b96566f6895cd277d71eb"},
		{"LegacyText", 1024, 221, 365, 305510, "557e4833a54baadd376971cdc8388200a44cce27b0aa0277950d714afbc9aab5"},
		{"NText", 1024, 413, 541, 494110, "1b024dd0ecade19673149e84739f0df33baff9490879a2439dd197ffaf50a1fb"},
		{"Image", 1024, 285, 541, 428505, "250c2bfb6e81df1090827b48ec676c8b604473308c4989e07406fa2972e4cf1b"},
		{"Xml", 1024, 52, 48, 56421, "4e540d6b1a14584d692d4416cb50a029e04454153a0d3ac047203753a88fde74"},
		{"BinaryMax", 256, 10016, 14016, 3080502, "344d11c2ad56eea6bf3b058f94d5988796e1b40b7dad3e9e761d13104b1eceee"},
		{"UnicodeMax", 256, 10016, 14016, 3080507, "4b94433374b9b66b301055a544d880150d07fd14b25e67221865ccb823ed4571"},
		{"MixedRow", 16384, 189, 249, 3673862, "a0a628bfbf8554941cc5c49a98d987e634f904220fb763e7976d66eb6fec0cbb"},
		{"NullableBit", 16384, 2, 2, 110741, "0a4c6076e4dc9eef267485b2680d34a18e81f34122ba8cce186d459c973343f1"},
		{"NullableTinyInt", 16384, 2, 2, 110741, "0d40d3c12992a5e60cf1ce26cebb2b9f0d60d82bdfa45a795c53c7481570fe4e"},
		{"NullableSmallInt", 16384, 3, 3, 123045, "8f2be75d1920801870bcf850cfddf79f83c76b0fceaa7342f9c3ecb0907f9b81"},
		{"NullableInt", 16384, 5, 5, 147645, "7178de94984bc5e37f7bf1243a6cca5f09c73052c3d4aadecf5fb01dec24857a"},
		{"NullableBigInt", 16384, 9, 9, 196845, "7301877eee0463a534a673cf441e7bac5e136ba0c786c582b08e7d8bd5713454"},
		{"NullableReal", 16384, 5, 5, 147645, "93cf002e9a13ba90066727ab369e28993d778dbe2c1e89484c6a091f4b1807e5"},
		{"NullableFloat", 16384, 9, 9, 196845, "fb59b3e358e3e7211c0635645d130fef45013f14f36b09d5b63fefb8378a84f0"},
		{"NullableSmallMoney", 16384, 5, 5, 147645, "796fa2fe48f7e4bee1c651c97ecd5e90aea064ebbb1c58cd66bb54e8faf8eea8"},
		{"NullableMoney", 16384, 9, 9, 196845, "e58ddf577f2dce7205bf4610f2e46b7a3ef533db3f8c381eec563fe13705dc9c"},
		{"NullableSmallDateTime", 16384, 5, 5, 147645, "941d207f54552e41fa7022c9178d6321d8c775041687956e3355f0ce8f293f84"},
		{"NullableDateTime", 16384, 9, 9, 196845, "c931e6ea748dc5ce071085b21c1d8944583320556e479430bf4bef3064b4c2e1"},
		{"Char", 16384, 34, 34, 639659, "134e387a16d3bb7fc733914c17e2a7b2793c0c278036b7396eb9d1b3f6e679c6"},
		{"NChar", 16384, 66, 66, 1164475, "6f35d198d86002df47360b2aff3b0ddd798afa87c93720337f2dceea0f75ba5b"},
		{"RowVersion", 16384, 10, 10, 246046, "141ecb568eb1d1f7f421b4c4a57ae351eff5a767eaf5e603827ff0ad1cfd0e1d"},
		{"BinaryPlp", 256, 10024, 14028, 3083062, "d43096ae7ece2aecc3558d4e48fa72e47fe1883a984426201e30a5d0a37dee90"},
		{"UnicodePlp", 256, 10024, 14028, 3083067, "008e316650d9572d382b73d0485aede66ce6bedeb1c65b4432a8dc30e2d385de"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			raw, err := dataReply(tc.name)
			normal := controlPayload(t, raw, err)
			digest := sha256.Sum256(raw)
			if len(raw) != tc.length || hex.EncodeToString(digest[:]) != tc.digest {
				t.Fatal("wrong replay length or SHA-256")
			}
			done := binary.LittleEndian.AppendUint64([]byte{0xfd, 16, 0, 0xc1, 0}, uint64(tc.rows))
			rows, ok := bytes.CutSuffix(normal, done)
			if !ok {
				t.Fatal("missing final SELECT row count")
			}
			odd, even := checkFields(t, tc, rows)
			checkTypedControls(t, tc.name, rows, done, odd, even)
		})
	}
}

// Read each ordinal and its expected field bytes without using the
// encoder's row cycle. NULL must be exactly one zero length octet.
func verifyRows(data []byte, count int, fields ...[]byte) error {
	for index := range count {
		if len(data) < 5 || data[0] != 0xd1 || binary.LittleEndian.Uint32(data[1:]) != uint32(index+1) {
			return fmt.Errorf("wrong token or ordinal at row %d", index+1)
		}
		rest, ok := bytes.CutPrefix(data[5:], fields[index%len(fields)])
		if !ok {
			return fmt.Errorf("wrong field at row %d", index+1)
		}
		data = rest
	}
	if len(data) != 0 {
		return fmt.Errorf("extra row bytes: %d", len(data))
	}
	return nil
}

// A nullable field uses the same fixed-width samples as its non-nullable
// counterpart. Check its complete metadata, including flag and width.
func verifyNullable(data []byte, tc typedCase, base string) ([]byte, []byte, error) {
	family := map[string]byte{
		"Bit": 0x68, "TinyInt": 0x26, "SmallInt": 0x26, "Int": 0x26, "BigInt": 0x26,
		"Real": 0x6d, "Float": 0x6d, "SmallMoney": 0x6e, "Money": 0x6e,
		"SmallDateTime": 0x6f, "DateTime": 0x6f,
	}
	fixed, err := typedShape(base)
	if err != nil {
		return nil, nil, err
	}
	values := fixed.columns[0]
	width := byte(tc.odd - 1)
	if len(values.odd) != tc.odd-1 || len(values.even) != tc.even-1 || tc.odd != tc.even {
		return nil, nil, fmt.Errorf("non-NULL width mismatch for %s", base)
	}
	header := []byte{
		0x81, 2, 0, 0, 0, 0, 0, 0, 0, 0x38, 1, 'n', 0,
		0, 0, 0, 0, 1, 0, family[base], width, 1, 'v', 0,
	}
	rows, ok := bytes.CutPrefix(data, header)
	if !ok {
		return nil, nil, fmt.Errorf("unexpected %s metadata", base)
	}
	odd := append([]byte{width}, values.odd...)
	even := append([]byte{width}, values.even...)
	return odd, even, verifyRows(rows, tc.rows, odd, []byte{0}, odd, even)
}

func checkFields(t *testing.T, tc typedCase, rows []byte) ([]byte, []byte) {
	t.Helper()
	if base, ok := strings.CutPrefix(tc.name, "Nullable"); ok {
		odd, even, err := verifyNullable(rows, tc, base)
		if err != nil {
			t.Fatal(err)
		}
		return odd, even
	}
	// Locate the alternating rows using independent counts and widths.
	const prefix = 5
	size := tc.rows / 2 * (2*prefix + tc.odd + tc.even)
	if len(rows) <= size {
		t.Fatal("no metadata or missing row bytes")
	}
	rest := rows[len(rows)-size:]
	odd := rest[prefix : prefix+tc.odd]
	even := rest[2*prefix+tc.odd : 2*prefix+tc.odd+tc.even]
	if bytes.Equal(odd, even) {
		t.Fatal("alternating values coincide")
	}
	if err := verifyRows(rest, tc.rows, odd, even); err != nil {
		t.Fatal(err)
	}
	if tc.name == "MixedRow" {
		// Only the last NVARCHAR label changes. It includes a two-byte length
		// and either six or four UTF-16 code units.
		return odd[len(odd)-14:], even[len(even)-10:]
	}
	return odd, even
}

func checkTypedControls(t *testing.T, shape string, rows, done, odd, even []byte) {
	t.Helper()
	data, err := controlReply(shape, wrongValue)
	changed := controlPayload(t, data, err)
	before := rows[:len(rows)-len(even)]
	suffix, ok := bytes.CutPrefix(changed, before)
	if !ok || !bytes.Equal(suffix, append(bytes.Clone(odd), done...)) {
		t.Fatal("wrong-value must change only the final field and retain SELECT DONE")
	}
	data, err = controlReply(shape, lateError)
	failure := controlPayload(t, data, err)
	tail, ok := bytes.CutPrefix(failure, rows)
	if !ok || !bytes.Equal(tail, expectedErrorTail()) {
		t.Fatal("late-error must keep every value and report the full error after the last row")
	}
}

func TestTypedFixtureGuards(t *testing.T) {
	for _, name := range []string{"", "int", "DateTimeOffset ", "Unknown", "MixedRows", "NullableGuid", "NullableNullableInt", "BinaryPLP"} {
		if _, err := dataReply(name); err == nil {
			t.Errorf("accepted shape %q", name)
		}
		if _, err := controlReply(name, wrongValue); err == nil {
			t.Errorf("accepted control for %q", name)
		}
	}
	if _, err := replaceLastValue("Guid", []byte{0}); err == nil {
		t.Fatal("replaced a missing or truncated final GUID")
	}
}

func TestNullableGuards(t *testing.T) {
	tc := typedCase{name: "NullableBit", rows: 4, odd: 2, even: 2}
	full, _, err := typedRows(tc.name)
	if err != nil {
		t.Fatal(err)
	}
	const metadata = 24
	sample := full[:metadata+7+6+7+7]
	if _, _, err := verifyNullable(sample, tc, "Bit"); err != nil {
		t.Fatal(err)
	}
	for _, bad := range []struct {
		name        string
		offset      int
		replacement byte
	}{
		{"missing nullable flag", 17, 0}, {"wrong family", 19, 0x26}, {"wrong width", 20, 2},
		{"unexpected NULL", metadata + 5, 0}, {"missing NULL", metadata + 7 + 5, 1},
		{"wrong value", metadata + 6, 0},
	} {
		altered := bytes.Clone(sample)
		altered[bad.offset] = bad.replacement
		if _, _, err := verifyNullable(altered, tc, "Bit"); err == nil {
			t.Error("accepted", bad.name)
		}
	}
}

func TestUnknownTotalPlp(t *testing.T) {
	for _, kind := range []string{"Binary", "Unicode"} {
		t.Run(kind, func(t *testing.T) {
			known, err := typedShape(kind + "Max")
			if err != nil {
				t.Fatal(err)
			}
			streamed, err := typedShape(kind + "Plp")
			if err != nil {
				t.Fatal(err)
			}
			if !bytes.Equal(known.metadata(), streamed.metadata()) {
				t.Fatal("different MAX metadata")
			}
			a, b := known.columns[0], streamed.columns[0]
			checkPlpChunks(t, a.odd, b.odd, 4095, 4095, 1810)
			checkPlpChunks(t, a.even, b.even, 4095, 4095, 4095, 1715)
		})
	}
}

func checkPlpChunks(t *testing.T, known, streamed []byte, lengths ...int) {
	t.Helper()
	if len(streamed) < 8 || binary.LittleEndian.Uint64(streamed) != 0xfffffffffffffffe {
		t.Fatal("expected unknown PLP total")
	}
	streamed = streamed[8:]
	payload := known[12 : len(known)-4]
	for i, n := range lengths {
		if len(streamed) < 4+n || int(binary.LittleEndian.Uint32(streamed)) != n ||
			len(payload) < n || !bytes.Equal(payload[:n], streamed[4:4+n]) {
			t.Fatalf("wrong length or payload in chunk %d", i)
		}
		streamed = streamed[4+n:]
		payload = payload[n:]
	}
	if len(payload) != 0 || !bytes.Equal(streamed, []byte{0, 0, 0, 0}) {
		t.Fatal("truncated payload or invalid PLP terminator")
	}
}
