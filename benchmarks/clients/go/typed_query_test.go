package main

import (
	"context"
	"database/sql"
	"database/sql/driver"
	"errors"
	"io"
	"reflect"
	"testing"
)

// A two-row result lets the tests distinguish errors at the final value,
// after all the data, at the result boundary and during cleanup.
type typedCursor struct {
	columns                   []typedField
	records                   [][]driver.Value
	reads, closed             int
	nullable, unknown, extra  bool
	readErr, endErr, closeErr error
	lengthRead                []int
}

func TestDeclaredNullability(t *testing.T) {
	job, err := selectWorkload("NullableBit")
	if err != nil {
		t.Fatal(err)
	}
	rows := bitCursor()
	if job.matchesColumns(rows) {
		t.Fatal("accepted a nonnullable column")
	}
	rows.columns[1].nullable = true
	if !job.matchesColumns(rows) {
		t.Fatal("rejected the declared nullable column")
	}
	rows.columns[0].nullable = true
	if job.matchesColumns(rows) {
		t.Fatal("accepted a nullable ordinal")
	}
}

func bitCursor() *typedCursor {
	return &typedCursor{
		columns: []typedField{
			{label: "n", kind: "INT", scan: reflect.TypeFor[int64]()},
			{label: "v", kind: "BIT", scan: reflect.TypeFor[bool]()},
		},
		records: [][]driver.Value{{int64(1), true}, {int64(2), false}},
		endErr:  io.EOF,
	}
}

func (r *typedCursor) Columns() []string {
	names := make([]string, len(r.columns))
	for i, field := range r.columns {
		names[i] = field.label
	}
	return names
}

func (r *typedCursor) ColumnTypeScanType(i int) reflect.Type   { return r.columns[i].scan }
func (r *typedCursor) ColumnTypeDatabaseTypeName(i int) string { return r.columns[i].kind }
func (r *typedCursor) ColumnTypeNullable(i int) (bool, bool) {
	return r.nullable || r.columns[i].nullable, !r.unknown
}
func (r *typedCursor) ColumnTypeLength(i int) (int64, bool) {
	r.lengthRead = append(r.lengthRead, i)
	length := r.columns[i].length
	return length, length > 0
}
func (r *typedCursor) ColumnTypePrecisionScale(i int) (int64, int64, bool) {
	c := r.columns[i]
	return c.precision, c.scale, c.precision > 0 || c.scale > 0
}
func (r *typedCursor) Next(cells []driver.Value) error {
	r.reads++
	if r.reads > len(r.records) {
		if r.readErr != nil {
			return r.readErr
		}
		return io.EOF
	}
	copy(cells, r.records[r.reads-1])
	return nil
}
func (r *typedCursor) HasNextResultSet() bool { return r.extra }
func (r *typedCursor) NextResultSet() error   { return r.endErr }
func (r *typedCursor) Close() error           { r.closed++; return r.closeErr }

type queryFixture struct{ cursor driver.Rows }

func (q queryFixture) Close() error                               { return nil }
func (q queryFixture) NumInput() int                              { return 0 }
func (q queryFixture) Exec([]driver.Value) (driver.Result, error) { return nil, driver.ErrSkip }
func (q queryFixture) Query([]driver.Value) (driver.Rows, error)  { return nil, driver.ErrSkip }
func (q queryFixture) QueryContext(ctx context.Context, args []driver.NamedValue) (driver.Rows, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	return q.cursor, nil
}

func TestTypedResultLifecycle(t *testing.T) {
	job, err := selectWorkload("Bit")
	if err != nil {
		t.Fatal(err)
	}
	job.rows = 2
	late := errors.New("late result")
	closing := errors.New("close failed")
	for _, test := range []struct {
		name  string
		alter func(*typedCursor)
		want  error
	}{
		{"complete", func(*typedCursor) {}, nil},
		{"bad ordinal", func(r *typedCursor) { r.records[0][0] = int64(2) }, invalidResult},
		{"missing ordinal", func(r *typedCursor) { r.records[0][0] = nil }, invalidResult},
		{"last value", func(r *typedCursor) { r.records[1][1] = true }, invalidResult},
		{"numeric bit", func(r *typedCursor) { r.records[0][1] = int64(1) }, invalidResult},
		{"short result", func(r *typedCursor) { r.records = r.records[:1] }, invalidResult},
		{"extra result", func(r *typedCursor) { r.extra = true }, invalidResult},
		{"missing end", func(r *typedCursor) { r.endErr = nil }, invalidResult},
		{"late response", func(r *typedCursor) { r.readErr = late }, late},
		{"late boundary", func(r *typedCursor) { r.endErr = late }, late},
		{"late close", func(r *typedCursor) { r.closeErr = closing }, closing},
	} {
		t.Run(test.name, func(t *testing.T) {
			rows := bitCursor()
			test.alter(rows)
			result, err := job.readStatement(t.Context(), queryFixture{rows})
			if !errors.Is(err, test.want) || rows.closed != 1 || rows.reads != len(rows.records)+1 {
				t.Fatalf("error %v, reads %d, closes %d", err, rows.reads, rows.closed)
			}
			if err == nil && (result.Rows != 2 || result.Digest != 6) {
				t.Fatalf("wrong aggregate: %+v", result)
			}
		})
	}
	rows := bitCursor()
	rows.records[0][1] = false
	rows.readErr, rows.closeErr = late, closing
	_, err = job.readStatement(t.Context(), queryFixture{rows})
	if !errors.Is(err, invalidResult) || !errors.Is(err, late) || !errors.Is(err, closing) || rows.closed != 1 {
		t.Fatal("lost an error during cleanup")
	}
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	rows = bitCursor()
	if _, err = job.readStatement(ctx, queryFixture{rows}); !errors.Is(err, context.Canceled) || rows.closed != 0 {
		t.Fatal("cancelled statement acquired a cursor")
	}
}

// The adapter owns the statement, while the statement reader owns the cursor.
type sessionFixture struct {
	statement  driver.Stmt
	prepareErr error
}

func (s sessionFixture) Prepare(string) (driver.Stmt, error) { return nil, driver.ErrSkip }
func (s sessionFixture) Begin() (driver.Tx, error)           { return nil, driver.ErrSkip }
func (s sessionFixture) Close() error                        { return nil }
func (s sessionFixture) PrepareContext(context.Context, string) (driver.Stmt, error) {
	if s.prepareErr != nil {
		return nil, s.prepareErr
	}
	return s.statement, nil
}

type fixtureConnector struct{ conn driver.Conn }

func (f fixtureConnector) Driver() driver.Driver                        { return f }
func (f fixtureConnector) Open(string) (driver.Conn, error)             { return f.conn, nil }
func (f fixtureConnector) Connect(context.Context) (driver.Conn, error) { return f.conn, nil }

type observedStatement struct {
	queryFixture
	closed   int
	closeErr error
}

func (s *observedStatement) Close() error { s.closed++; return s.closeErr }

func TestTypedQueryOwnership(t *testing.T) {
	job, err := selectWorkload("Bit")
	if err != nil {
		t.Fatal(err)
	}
	job.rows = 2
	refused := errors.New("preparation refused")
	closeErr := errors.New("statement close failed")
	for _, test := range []struct {
		name                string
		setup               func(sessionFixture, *observedStatement, *typedCursor) driver.Conn
		want                error
		statements, cursors int
	}{
		{"complete", func(c sessionFixture, _ *observedStatement, _ *typedCursor) driver.Conn { return c }, nil, 1, 1},
		{"prepare failure", func(c sessionFixture, _ *observedStatement, _ *typedCursor) driver.Conn {
			c.prepareErr = refused
			return c
		}, refused, 0, 0},
		{"no context", func(c sessionFixture, _ *observedStatement, _ *typedCursor) driver.Conn {
			return struct{ driver.Conn }{c}
		}, invalidResult, 0, 0},
		{"no query context", func(c sessionFixture, s *observedStatement, _ *typedCursor) driver.Conn {
			c.statement = struct{ driver.Stmt }{s}
			return c
		}, invalidResult, 1, 0},
		{"incomplete metadata", func(c sessionFixture, s *observedStatement, r *typedCursor) driver.Conn {
			s.cursor = struct{ driver.Rows }{r}
			return c
		}, invalidResult, 1, 1},
		{"invalid label", func(c sessionFixture, _ *observedStatement, r *typedCursor) driver.Conn {
			r.columns[1].label = "n"
			return c
		}, invalidResult, 1, 1},
		{"failed close", func(c sessionFixture, s *observedStatement, _ *typedCursor) driver.Conn {
			s.closeErr = closeErr
			return c
		}, closeErr, 1, 1},
	} {
		t.Run(test.name, func(t *testing.T) {
			rows := bitCursor()
			stmt := &observedStatement{queryFixture: queryFixture{rows}}
			raw := test.setup(sessionFixture{statement: stmt}, stmt, rows)
			db := sql.OpenDB(fixtureConnector{raw})
			defer db.Close()
			conn, err := db.Conn(t.Context())
			if err != nil {
				t.Fatal(err)
			}
			defer conn.Close()
			result, err := query(conn, "SELECT value", job)
			if !errors.Is(err, test.want) || stmt.closed != test.statements || rows.closed != test.cursors {
				t.Fatalf("error %v, released %d statements and %d cursors", err, stmt.closed, rows.closed)
			}
			if err == nil && (result.Rows != 2 || result.Digest != 6) {
				t.Fatal("lost typed result")
			}
		})
	}
}

func TestTypedMetadata(t *testing.T) {
	decimal, err := selectWorkload("Decimal")
	if err != nil {
		t.Fatal(err)
	}
	valid := bitCursor()
	valid.columns[1] = typedField{label: "v", kind: "DECIMAL", scan: reflect.TypeFor[[]byte](), precision: 18, scale: 4}
	if !decimal.matchesColumns(valid) {
		t.Fatal("valid decimal rejected")
	}
	for _, change := range []func(*typedCursor){
		func(r *typedCursor) { r.columns = r.columns[:1] },
		func(r *typedCursor) { r.columns[0].label = "N" },
		func(r *typedCursor) { r.columns[0].kind = "BIGINT" },
		func(r *typedCursor) { r.columns[1].label = "V" },
		func(r *typedCursor) { r.columns[1].kind = "MONEY" },
		func(r *typedCursor) { r.columns[1].scan = reflect.TypeFor[string]() },
		func(r *typedCursor) { r.columns[1].length = 16 },
		func(r *typedCursor) { r.columns[1].precision = 38 },
		func(r *typedCursor) { r.columns[1].scale = 8 },
		func(r *typedCursor) { r.unknown = true },
		func(r *typedCursor) { r.nullable = true },
	} {
		rows := bitCursor()
		rows.columns[1] = valid.columns[1]
		change(rows)
		if decimal.matchesColumns(rows) {
			t.Errorf("accepted altered metadata: %+v", rows.columns)
		}
	}
	opaque, err := selectWorkload("Udt")
	if err != nil {
		t.Fatal(err)
	}
	rows := bitCursor()
	rows.columns[1] = typedField{label: "v", kind: "PACKETBYTES", scan: reflect.TypeFor[[]byte]()}
	if !opaque.matchesColumns(rows) || len(rows.lengthRead) != 1 || rows.lengthRead[0] != 0 {
		t.Fatal("custom UDT must avoid the unavailable length query")
	}
}
