package main

import (
	"encoding/binary"
	"time"
)

func instants() (time.Time, time.Time) {
	return time.Date(2000, 2, 29, 1, 2, 3, 125_000_000, time.UTC),
		time.Date(2024, 12, 31, 21, 22, 23, 875_000_000, time.UTC)
}

// Count civil days without overflowing the 290-year time.Duration range.
func daysAfter(v time.Time, year int) uint32 {
	epoch := time.Date(year, 1, 1, 0, 0, 0, 0, time.UTC)
	return uint32((v.Unix() - epoch.Unix()) / 86400)
}

func dateValue(v time.Time) []byte {
	return binary.LittleEndian.AppendUint32(nil, daysAfter(v, 1))[:3]
}

func clockValue(v time.Time) []byte {
	seconds := (v.Hour()*60+v.Minute())*60 + v.Second()
	ticks := int64(seconds)*10_000_000 + int64(v.Nanosecond()/100)
	return bigInt(ticks)[:5]
}

func dateTime2Value(v time.Time) []byte {
	return append(clockValue(v), dateValue(v)...)
}

func dateTime2Values() valuePair {
	a, b := instants()
	return byteLength([]byte{0x2a, 7}, dateTime2Value(a), dateTime2Value(b))
}

func offsetValue(local time.Time, minutes int16) []byte {
	// DATETIMEOFFSET carries UTC days and clock followed by the signed
	// local offset. Both selected instants cross midnight on conversion.
	utc := local.Add(-time.Duration(minutes) * time.Minute)
	return binary.LittleEndian.AppendUint16(dateTime2Value(utc), uint16(minutes))
}

func smallDateTimeValue(v time.Time) []byte {
	days := binary.LittleEndian.AppendUint16(nil, uint16(daysAfter(v, 1900)))
	return binary.LittleEndian.AppendUint16(days, uint16(v.Hour()*60+v.Minute()))
}

func dateTimeValue(v time.Time, millis int) []byte {
	seconds := (v.Hour()*60+v.Minute())*60 + v.Second()
	days := binary.LittleEndian.AppendUint32(nil, daysAfter(v, 1900))
	return binary.LittleEndian.AppendUint32(days, uint32(seconds*300+millis*300/1000))
}

func dateValues() valuePair {
	a, b := instants()
	return byteLength([]byte{0x28}, dateValue(a), dateValue(b))
}

func timeValues() valuePair {
	a, b := instants()
	return byteLength([]byte{0x29, 7}, clockValue(a), clockValue(b))
}

func offsetValues() valuePair {
	a, b := instants()
	return byteLength([]byte{0x2b, 7}, offsetValue(a, 330), offsetValue(b, -210))
}

func smallDateTimeValues() valuePair {
	a, b := instants()
	return fixed(0x3a, smallDateTimeValue(a), smallDateTimeValue(b))
}

func dateTimeValues() valuePair {
	a, b := instants()
	return fixed(0x3d, dateTimeValue(a, 120), dateTimeValue(b, 480))
}
