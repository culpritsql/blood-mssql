package main

import (
	"encoding/binary"
	"errors"
)

// MS-TDS 2.2.6.4 and 2.2.7.11. Only these three replies require feature
// negotiation. Earlier workloads retain the original login exchange.
const (
	loginHeader   = 94
	extFlag       = 0x10
	utf8Support   = 0x0a
	jsonSupport   = 0x0d
	vectorSupport = 0x0e
	featureEnd    = 0xff
)

var invalidFeatures = errors.New("login features")

type loginProfile struct {
	required  byte
	emptyUTF8 bool
}

func profileFor(client, shape string) loginProfile {
	var profile loginProfile
	switch shape {
	case "Utf8":
		profile.required = utf8Support
	case "Json":
		profile.required = jsonSupport
	case "Vector":
		profile.required = vectorSupport
	default:
		return profile
	}
	// These pinned clients offer UTF8_SUPPORT by presence only.
	profile.emptyUTF8 = client == "mssql-rs" || client == "sqlclient"
	return profile
}

// Return only fresh acknowledgment bytes. Never retain or report LOGIN7
// fields or echo any client-provided extension data.
func (p loginProfile) negotiate(login []byte) ([]byte, error) {
	defer clear(login)
	if len(login) < loginHeader || binary.LittleEndian.Uint32(login) != uint32(len(login)) {
		return nil, errors.New("login size")
	}
	if binary.LittleEndian.Uint32(login[8:]) != packetSize {
		return nil, errors.New("packet size")
	}
	if p.required == 0 {
		return nil, nil
	}
	block, err := featureBlock(login)
	if err != nil {
		return nil, err
	}
	return p.acknowledgment(block)
}

// The extension slot holds a USHORT offset and size. Its DWORD target
// points to the feature list relative to the beginning of LOGIN7.
func featureBlock(login []byte) ([]byte, error) {
	if login[27]&extFlag == 0 || binary.LittleEndian.Uint16(login[58:]) != 4 {
		return nil, invalidFeatures
	}
	pointer := int(binary.LittleEndian.Uint16(login[56:]))
	if pointer < loginHeader || pointer > len(login)-4 {
		return nil, invalidFeatures
	}
	start := binary.LittleEndian.Uint32(login[pointer:])
	if start < uint32(pointer+4) || start >= uint32(len(login)) {
		return nil, invalidFeatures
	}
	return login[start:], nil
}

func (p loginProfile) validOffer(id byte, value []byte) bool {
	switch id {
	case utf8Support:
		return len(value) == 1 && value[0] == 1 || p.emptyUTF8 && len(value) == 0
	case jsonSupport:
		return len(value) == 1 && value[0] == 1
	case vectorSupport:
		// Version two includes all version-one float32 layouts.
		return len(value) == 1 && (value[0] == 1 || value[0] == 2)
	default:
		return true // Skip unrelated extensions by their declared length.
	}
}

func (p loginProfile) acknowledgment(block []byte) ([]byte, error) {
	var offered [256]bool
	for len(block) > 0 && block[0] != featureEnd {
		const header = 5
		id := block[0]
		if len(block) < header || offered[id] {
			return nil, invalidFeatures
		}
		size := binary.LittleEndian.Uint32(block[1:])
		block = block[header:]
		if size > uint32(len(block)) || !p.validOffer(id, block[:size]) {
			return nil, invalidFeatures
		}
		offered[id] = true
		block = block[size:]
	}
	if len(block) != 1 || !offered[p.required] {
		return nil, invalidFeatures
	}
	// JSON replies contain UTF-8 bytes. Every FEATUREEXTACK must include
	// UTF8_SUPPORT when the client offered it, even for a VECTOR query.
	if p.required == jsonSupport && !offered[utf8Support] {
		return nil, invalidFeatures
	}
	ack := []byte{0xae}
	if offered[utf8Support] {
		ack = append(ack, utf8Support, 1, 0, 0, 0, 1)
	}
	if p.required != utf8Support {
		ack = append(ack, p.required, 1, 0, 0, 0, 1)
	}
	return append(ack, featureEnd), nil
}
