// The typed workloads read go-mssqldb's native values while the standard
// sql.Conn owns the session. No driver resource or borrowed value escapes
// the Raw callback. All metadata and all rows are inside the timed query.
package main

import (
	"context"
	"database/sql"
	"database/sql/driver"
	"errors"
	"io"
)

type typedRows interface {
	driver.RowsNextResultSet
	driver.RowsColumnTypeDatabaseTypeName
	driver.RowsColumnTypeScanType
	driver.RowsColumnTypeNullable
	driver.RowsColumnTypeLength
	driver.RowsColumnTypePrecisionScale
}

func (job workload) queryTyped(ctx context.Context, conn *sql.Conn, statement string) (sample, error) {
	var result sample
	err := conn.Raw(func(raw any) error {
		preparer, ok := raw.(driver.ConnPrepareContext)
		if !ok {
			return invalidResult
		}
		stmt, err := preparer.PrepareContext(ctx, statement)
		if err != nil {
			return err
		}
		result, err = job.readStatement(ctx, stmt)
		return errors.Join(err, stmt.Close())
	})
	return result, errors.Join(err, ctx.Err())
}

func (job workload) readStatement(ctx context.Context, stmt driver.Stmt) (sample, error) {
	query, ok := stmt.(driver.StmtQueryContext)
	if !ok {
		return sample{}, invalidResult
	}
	cursor, err := query.QueryContext(ctx, nil)
	if err != nil {
		return sample{}, err
	}
	rows, ok := cursor.(typedRows)
	if !ok {
		return sample{}, errors.Join(invalidResult, cursor.Close())
	}
	result, err := job.consumeTyped(rows)
	return result, errors.Join(err, cursor.Close())
}

func (job workload) consumeTyped(rows typedRows) (sample, error) {
	if !job.matchesColumns(rows) {
		return sample{}, invalidResult
	}
	cells := make([]driver.Value, 1+len(job.fields))
	var result sample
	var mismatch error
	for {
		err := rows.Next(cells)
		if err == io.EOF {
			break
		}
		if err != nil {
			return sample{}, errors.Join(mismatch, err)
		}
		// Drain through the terminal response even after a mismatched row.
		if mismatch == nil && !result.acceptTyped(job, cells) {
			mismatch = invalidResult
		}
	}
	if rows.HasNextResultSet() || mismatch != nil || result.Rows != job.rows {
		return sample{}, invalidResult
	}
	if err := rows.NextResultSet(); err != io.EOF {
		if err == nil {
			return sample{}, invalidResult
		}
		return sample{}, err
	}
	return result, nil
}

func (s *sample) acceptTyped(job workload, cells []driver.Value) bool {
	n, ok := cells[0].(int64)
	if !ok || n != s.Rows+1 || n > job.rows {
		return false
	}
	choice := (n - 1) & 1
	for i := range job.fields {
		if !job.fields[i].matchesRow(cells[i+1], n, choice) {
			return false
		}
	}
	s.Digest += n + choice + 1
	s.Rows = n
	return true
}
