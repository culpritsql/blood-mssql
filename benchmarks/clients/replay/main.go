// Package main launches one measured client in a separate process.
// No database, environment-supplied executable or remote endpoint is used.
package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strconv"
	"syscall"
	"time"
)

const runLimit = 150 * time.Second

func driverCommand(ctx context.Context, id string) (*exec.Cmd, error) {
	switch id {
	case "blood":
		return exec.CommandContext(ctx, "./row-blood"), nil
	case "sqlclient":
		return exec.CommandContext(ctx, "dotnet", "dotnet/bin/Release/net10.0/row-dotnet.dll"), nil
	case "tiberius", "mssql-rs":
		return exec.CommandContext(ctx, "./row-rust", id), nil
	case "go":
		return exec.CommandContext(ctx, "./row-go"), nil
	case "tedious":
		return exec.CommandContext(ctx, "node", "node/row-node.js"), nil
	default:
		return nil, errors.New("unregistered client")
	}
}

func clientEnvironment(dir string, port int) []string {
	env := []string{
		"BLOOD_TEST_ROOT=" + filepath.Join(dir, "root.pem"),
		"BLOOD_TEST_CERT=" + filepath.Join(dir, "server.crt"),
		"BLOOD_TEST_PORT=" + strconv.Itoa(port),
		"BLOOD_TEST_PACKET_SIZE=" + strconv.Itoa(packetSize),
		"BLOOD_TEST_PASSWORD=" + rand.Text(),
		"DOTNET_CLI_TELEMETRY_OPTOUT=1",
	}
	for _, key := range []string{"PATH", "HOME", "TMPDIR", "DOTNET_ROOT", "BLOOD_TEST_ROW_CASE", "BLOOD_TEST_ROW_SQL", "BLOOD_TEST_ROW_PROBE"} {
		if value, ok := os.LookupEnv(key); ok {
			env = append(env, key+"="+value)
		}
	}
	return env
}

func prepare(id string, control rowControl) (exchange, error) {
	shape := os.Getenv("BLOOD_TEST_ROW_CASE")
	reply, err := dataReply(shape)
	if err != nil {
		return exchange{}, err
	}
	query, probe := os.Getenv("BLOOD_TEST_ROW_SQL"), os.Getenv("BLOOD_TEST_ROW_PROBE")
	if query == "" || probe == "" || query == probe {
		return exchange{}, errors.New("missing comparison batch")
	}
	script := exchange{
		profile: profileFor(id, shape),
		query:   wide(query), probe: wide(probe), rows: reply, status: probeReply(),
		connectionIDs:   id == "tiberius",
		initialSettings: id == "tedious",
	}
	if control != "" {
		script.fault, err = controlReply(shape, control)
	}
	return script, err
}

func tlsFixture() (string, *tls.Config, error) {
	certDir, err := filepath.Abs("certificates")
	if err != nil {
		return "", nil, errors.New("fixture directory")
	}
	cert, err := tls.LoadX509KeyPair(filepath.Join(certDir, "server.crt"), filepath.Join(certDir, "server.key"))
	if err != nil {
		return "", nil, errors.New("fixture certificate")
	}
	return certDir, &tls.Config{
		Certificates:                []tls.Certificate{cert},
		MinVersion:                  tls.VersionTLS12,
		NextProtos:                  []string{"tds/8.0"},
		DynamicRecordSizingDisabled: true,
	}, nil
}

func run(parent context.Context, id string, control rowControl) (any, error) {
	ctx, cancel := context.WithTimeout(parent, runLimit)
	defer cancel()
	profiling := id == "profile"
	if profiling {
		id = "blood"
	}
	cmd, err := driverCommand(ctx, id)
	if err != nil {
		return nil, err
	}
	script, err := prepare(id, control)
	if err != nil {
		return nil, err
	}
	measure := func(fixture string) (any, error) {
		return script.measure(ctx, cmd, id, control, fixture)
	}
	if profiling && control == "" {
		return withProfileFixture(script.rows, measure)
	}
	return measure("")
}

// Only normal measurements may request a process-wide diagnostic. The
// switch is local to the peer and never enters a measured client's env.
func processRequested(control rowControl, fixture string) (bool, error) {
	if control != "" || fixture != "" {
		return false, nil
	}
	switch os.Getenv("BLOOD_TEST_ROW_PROCESS") {
	case "":
		return false, nil
	case "1":
		return true, nil
	default:
		return false, errors.New("invalid process accounting flag")
	}
}

func (script exchange) measure(ctx context.Context, cmd *exec.Cmd, id string, control rowControl, fixture string) (any, error) {
	account, err := processRequested(control, fixture)
	if err != nil {
		return nil, err
	}
	certDir, config, err := tlsFixture()
	if err != nil {
		return nil, err
	}
	// Payload generation, hashing and certificate setup precede client startup.
	digest := sha256.Sum256(script.rows)
	listener, err := net.ListenTCP("tcp4", &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		return nil, errors.New("listen")
	}
	deadline, _ := ctx.Deadline()
	if err = listener.SetDeadline(deadline); err != nil {
		listener.Close()
		return nil, errors.New("listener deadline")
	}
	cmd.Env = clientEnvironment(certDir, listener.Addr().(*net.TCPAddr).Port)
	if fixture != "" {
		cmd.Env = append(cmd.Env, "BLOOD_TEST_FIXTURE="+fixture)
	}
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	cmd.WaitDelay = time.Second
	var started time.Time
	if account {
		started = time.Now()
	}
	if err := cmd.Start(); err != nil {
		listener.Close()
		return nil, errors.New("client start")
	}
	memory := clientMemory{pid: cmd.Process.Pid}
	script.beforeFinalReply = memory.beforeFinalReply
	exit := make(chan peerResult, 1)
	go func() { exit <- serve(listener, config, script, deadline) }()
	clientErr := cmd.Wait()
	var elapsed time.Duration
	if account {
		elapsed = time.Since(started)
	}
	listener.Close()
	result := <-exit

	if errors.Is(ctx.Err(), context.Canceled) {
		return nil, errors.New("comparison cancelled")
	}
	if ctx.Err() != nil {
		return nil, errors.New("measurement deadline")
	}
	finished := outcome{result, clientErr, stdout.Bytes(), stderr.String()}
	if control != "" {
		return finished.rejection(id, os.Getenv("BLOOD_TEST_ROW_CASE"), control)
	}
	report, err := finished.measurement(memory, cmd.ProcessState, len(script.rows), hex.EncodeToString(digest[:]))
	if err != nil {
		return nil, err
	}
	if account {
		report.Process, err = processAccounting(cmd.ProcessState, elapsed)
		if err != nil {
			return nil, err
		}
	}
	return report, nil
}

func execute(args []string) error {
	if len(args) < 1 || len(args) > 2 {
		return errors.New("expected client and optional control")
	}
	var control rowControl
	if len(args) == 2 {
		control = rowControl(args[1])
		if control != wrongValue && control != lateError {
			return errors.New("invalid control")
		}
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	record, err := run(ctx, args[0], control)
	if err != nil {
		return err
	}
	if json.NewEncoder(os.Stdout).Encode(record) != nil {
		return errors.New("write receipt")
	}
	return nil
}

func main() {
	if err := execute(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
