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

type workload struct {
	rows int64
	text string
}

func selectWorkload(name string) (workload, error) {
	switch name {
	case "Numeric":
		return workload{rows: 65536}, nil
	case "Unicode":
		return workload{rows: 8192, text: strings.Repeat("λz", 128)}, nil
	default:
		return workload{}, errors.New("unknown workload")
	}
}

type sample struct {
	Duration int64 `json:"duration_ns"`
	Rows     int64 `json:"rows"`
	Digest   int64 `json:"digest"`
}

func (s *sample) accept(job workload, n, square int64, text string) error {
	if n != s.Rows+1 || n > job.rows {
		return invalidResult
	}
	if job.text == "" {
		if square != n*n {
			return invalidResult
		}
		s.Digest += n + square
	} else {
		if text != job.text {
			return invalidResult
		}
		s.Digest += n + int64(len(text))
	}
	s.Rows = n
	return nil
}

func (job workload) checkColumns(columns []*sql.ColumnType) error {
	expected := "BIGINT"
	if job.text != "" {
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
	var ordinal, square int64
	var text string
	// Keep typed scan destinations stable over the whole result.
	var value any = &square
	if job.text != "" {
		value = &text
	}
	for rows.Next() {
		if err := rows.Scan(&ordinal, value); err != nil {
			return sample{}, err
		}
		if err := result.accept(job, ordinal, square, text); err != nil {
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
	rows, err := conn.QueryContext(ctx, statement)
	if err != nil {
		return sample{}, err
	}
	result, readErr := consumeRows(rows, job)
	err = errors.Join(readErr, rows.Close())
	result.Duration = time.Since(start).Nanoseconds()
	return result, err
}
