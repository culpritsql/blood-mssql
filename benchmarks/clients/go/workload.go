// Each execution owns its cursor until both the rows and all results end.
package main

import (
	"context"
	"database/sql"
	"errors"
	"strings"
	"time"
)

const (
	warmups        = 3
	sampleCount    = 25
	requestTimeout = 120 * time.Second
)

var invalidResult = errors.New("unexpected result")

type expectedText struct {
	value string
	bytes int64
}

type workload struct {
	rows     int64
	nullable bool
	texts    []expectedText
	fields   []typedField
}

func textWorkload(values ...string) workload {
	texts := make([]expectedText, len(values))
	for i, value := range values {
		texts[i] = expectedText{value, int64(len(value))}
	}
	return workload{rows: 8192, texts: texts}
}

func selectWorkload(name string) (workload, error) {
	switch name {
	case "Numeric":
		return workload{rows: 65536}, nil
	case "Nullable":
		return workload{rows: 65536, nullable: true}, nil
	case "Unicode":
		return textWorkload(strings.Repeat("λz", 128)), nil
	case "MixedText":
		return textWorkload(
			strings.Repeat("North ", 24), "", "café", "A\x00B",
			strings.Repeat("東京港", 24), strings.Repeat("orbit 🌍/", 16),
			strings.Repeat("e\u0301|ß", 24), strings.Repeat("q", 255),
		), nil
	default:
		return selectTypedWorkload(name)
	}
}

type sample struct {
	Duration int64 `json:"duration_ns"`
	Rows     int64 `json:"rows"`
	Digest   int64 `json:"digest"`
}

func (s *sample) accept(job workload, n int64, number sql.NullInt64, text string) error {
	if n != s.Rows+1 || n > job.rows {
		return invalidResult
	}
	var value int64
	switch {
	case len(job.texts) > 0:
		expected := job.texts[n%int64(len(job.texts))]
		if text != expected.value {
			return invalidResult
		}
		value = expected.bytes
	case job.nullable && n%5 == 0:
		if number.Valid {
			return invalidResult
		}
	default:
		if !number.Valid || number.Int64 != n*n {
			return invalidResult
		}
		value = number.Int64
	}
	s.Digest += n + value
	s.Rows = n
	return nil
}

func (job workload) checkColumns(columns []*sql.ColumnType) error {
	expected := "BIGINT"
	if len(job.texts) > 0 {
		expected = "NVARCHAR"
	}
	if len(columns) != 2 || columns[0].Name() != "n" || columns[1].Name() != "v" ||
		columns[0].DatabaseTypeName() != "INT" || columns[1].DatabaseTypeName() != expected {
		return invalidResult
	}
	return nil
}

func endResult(rows *sql.Rows) error {
	if err := rows.Err(); err != nil {
		return err
	}
	if rows.NextResultSet() {
		return invalidResult
	}
	return rows.Err()
}

func consumeRows(rows *sql.Rows, job workload) (sample, error) {
	columns, err := rows.ColumnTypes()
	if err != nil {
		return sample{}, err
	}
	if err = job.checkColumns(columns); err != nil {
		return sample{}, err
	}

	var result sample
	var ordinal int64
	number := sql.NullInt64{Valid: true}
	var text string
	// Keep typed scan destinations stable over the whole result.
	var value any = &number.Int64
	if job.nullable {
		value = &number
	} else if len(job.texts) > 0 {
		value = &text
	}
	for rows.Next() {
		if err := rows.Scan(&ordinal, value); err != nil {
			return sample{}, err
		}
		if err := result.accept(job, ordinal, number, text); err != nil {
			// A mismatched final value can still precede a DONE or ERROR
			// token. Drain it before Close so the driver need not cancel.
			for rows.Next() {
			}
			return sample{}, errors.Join(err, endResult(rows))
		}
	}
	if err := endResult(rows); err != nil {
		return sample{}, err
	}
	if result.Rows != job.rows {
		return sample{}, invalidResult
	}
	return result, nil
}

func query(conn *sql.Conn, statement string, job workload) (sample, error) {
	ctx, cancel := context.WithTimeout(context.Background(), requestTimeout)
	defer cancel()
	start := time.Now()
	if len(job.fields) > 0 {
		result, err := job.queryTyped(ctx, conn, statement)
		result.Duration = time.Since(start).Nanoseconds()
		return result, err
	}
	rows, err := conn.QueryContext(ctx, statement)
	if err != nil {
		return sample{}, err
	}
	result, readErr := consumeRows(rows, job)
	err = errors.Join(readErr, rows.Close())
	result.Duration = time.Since(start).Nanoseconds()
	return result, err
}
