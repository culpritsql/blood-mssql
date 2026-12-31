// Benchmark client only. The coordinator owns the loopback replay peer and
// passes its port, temporary credentials and trusted root to this process.
package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"net"
	"net/url"
	"os"
	"strconv"
	"syscall"
	"time"

	mssql "github.com/microsoft/go-mssqldb"
	"github.com/microsoft/go-mssqldb/msdsn"
)

type session struct {
	ID       int32 `json:"session"`
	Protocol int32 `json:"protocol"`
	Packet   int32 `json:"packet"`
}

type report struct {
	session
	CPUNS   int64               `json:"cpu_ns"`
	Samples [sampleCount]sample `json:"samples"`
}

func connect() (*sql.DB, error) {
	port := os.Getenv("BLOOD_TEST_PORT")
	packet := os.Getenv("BLOOD_TEST_PACKET_SIZE")
	password, root := os.Getenv("BLOOD_TEST_PASSWORD"), os.Getenv("BLOOD_TEST_ROOT")
	p, pErr := strconv.ParseUint(port, 10, 16)
	size, sizeErr := strconv.ParseUint(packet, 10, 16)
	if pErr != nil || p == 0 || sizeErr != nil || size < 512 || size > 16383 || password == "" || root == "" {
		return nil, errors.New("missing settings")
	}
	params := url.Values{
		msdsn.Database: {"blood_lab"}, msdsn.Encrypt: {"strict"}, msdsn.Certificate: {root},
		msdsn.AppName: {"blood-compare"}, msdsn.PacketSize: {packet}, msdsn.DialTimeout: {"10"},
		msdsn.DisableRetry: {"true"},
	}
	dsn := url.URL{Scheme: "sqlserver", Host: net.JoinHostPort("127.0.0.1", port),
		User: url.UserPassword("blood_app", password), RawQuery: params.Encode()}
	connector, err := mssql.NewConnector(dsn.String())
	if err != nil {
		return nil, err
	}
	db := sql.OpenDB(connector)
	db.SetMaxOpenConns(1)
	db.SetMaxIdleConns(0)
	return db, nil
}

func probe(conn *sql.Conn, statement string) (session, error) {
	ctx, cancel := context.WithTimeout(context.Background(), requestTimeout)
	defer cancel()
	rows, err := conn.QueryContext(ctx, statement)
	if err != nil {
		return session{}, err
	}
	defer rows.Close()
	var s session
	var encrypted int32
	if !rows.Next() {
		return session{}, invalidResult
	}
	if err = rows.Scan(&s.ID, &s.Protocol, &s.Packet, &encrypted); err != nil {
		return session{}, err
	}
	if rows.Next() || s.ID <= 0 || s.Packet <= 0 || encrypted != 1 {
		return session{}, invalidResult
	}
	return s, endResult(rows)
}

func processCPU() (int64, error) {
	var r syscall.Rusage
	if err := syscall.Getrusage(syscall.RUSAGE_SELF, &r); err != nil {
		return 0, err
	}
	return r.Utime.Nano() + r.Stime.Nano(), nil
}

func measure(conn *sql.Conn, job workload, sqlText, check string) (report, string) {
	before, err := probe(conn, check)
	if err != nil {
		return report{}, "initial probe"
	}
	result := report{session: before}
	for i := 0; i < warmups; i++ {
		if _, err := query(conn, sqlText, job); err != nil {
			return report{}, "warmup"
		}
	}
	start, err := processCPU()
	if err != nil {
		return report{}, "clock"
	}
	for i := 0; i < sampleCount; i++ {
		next, err := query(conn, sqlText, job)
		if err != nil {
			var server mssql.Error
			switch {
			case errors.Is(err, invalidResult):
				return report{}, "row validation"
			case errors.As(err, &server) && server.Number == 50001:
				return report{}, "replay error"
			default:
				return report{}, "measurement"
			}
		}
		if next.Duration <= 0 {
			return report{}, "clock"
		}
		result.Samples[i] = next
	}
	stop, err := processCPU()
	if err != nil || stop <= start {
		return report{}, "clock"
	}
	result.CPUNS = stop - start
	after, err := probe(conn, check)
	if err != nil || after != before {
		return report{}, "final probe"
	}
	return result, ""
}

func run() string {
	job, err := selectWorkload(os.Getenv("BLOOD_TEST_ROW_CASE"))
	sqlText, check := os.Getenv("BLOOD_TEST_ROW_SQL"), os.Getenv("BLOOD_TEST_ROW_PROBE")
	if err != nil || sqlText == "" || check == "" {
		return "configuration"
	}
	db, err := connect()
	if err != nil {
		return "configuration"
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	conn, err := db.Conn(ctx)
	cancel()
	if err != nil {
		_ = db.Close()
		return "open"
	}
	result, stage := measure(conn, job, sqlText, check)
	closed := errors.Join(conn.Close(), db.Close())
	if stage != "" {
		return stage
	}
	if closed != nil {
		return "close"
	}
	if err := json.NewEncoder(os.Stdout).Encode(result); err != nil {
		return "report"
	}
	return ""
}

func main() {
	if stage := run(); stage != "" {
		// SQL and transport errors can include connection data.
		_, _ = os.Stderr.WriteString(stage + "\n")
		os.Exit(1)
	}
}
