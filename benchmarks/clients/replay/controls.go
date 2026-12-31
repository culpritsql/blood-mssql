package main

import (
	"encoding/binary"
	"errors"
)

type rowControl string

const (
	wrongValue rowControl = "wrong-value"
	lateError  rowControl = "late-error"
)

// Build a fresh reply from the same complete rows as a timed response.
// Neither control changes any ordinal, count, column width or earlier value.
func controlReply(shape string, control rowControl) ([]byte, error) {
	data, count, err := dataRows(shape)
	if err != nil {
		return nil, err
	}
	switch control {
	case wrongValue:
		// The last field ends exactly at the end of dataRows. Each text
		// change preserves both UTF-16 and UTF-8 length, including the digest.
		switch shape {
		case "Numeric", "Nullable":
			binary.LittleEndian.PutUint64(data[len(data)-8:], count*count+1)
		case "Unicode", "MixedText":
			binary.LittleEndian.PutUint16(data[len(data)-2:], 'x')
		default:
			return nil, errors.New("no control value for shape")
		}
		return packets(done(data, doneCount, count)), nil
	case lateError:
		return packets(done(appendError(data), doneError, 0)), nil
	default:
		return nil, errors.New("unknown row control")
	}
}

// MS-TDS 2.2.7.10 ERROR, with the four-byte line number used since 7.2.
func appendError(data []byte) []byte {
	body := binary.LittleEndian.AppendUint32(nil, 50001)
	body = append(body, 1, 16) // state, severity
	message := wide("late error")
	body = binary.LittleEndian.AppendUint16(body, uint16(len(message)/2))
	body = append(body, message...)
	body = shortName(body, "Replay")
	body = shortName(body, "") // no procedure
	body = binary.LittleEndian.AppendUint32(body, 1)
	data = binary.LittleEndian.AppendUint16(append(data, 0xaa), uint16(len(body)))
	return append(data, body...)
}
