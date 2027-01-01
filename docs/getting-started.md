# Get started

[Features](features.md) · [Typed query example](../examples/query.blood) · [Run the tests](testing.md)

## Install

Use [Blood 0.0.30](https://github.com/anomalyco/blood/releases/tag/v0.0.30) and Git. From a new standalone Blood application, add the TLS dependencies first, then the driver.

```sh
blood pkg add tls --caps Fs
blood pkg add tls.io --caps Fs,Net
blood pkg add \
  github:culpritsql/blood-mssql \
  --path mssql --branch main \
  --caps Clock,Fs,Net,Random
```

If your application already declares `tls` and `tls.io` with these capabilities, skip the first two commands. If it declares only `tls`, add `tls.io` before the driver. On shells without backslash continuation, put the driver command and its options on one line.

The [Blood package manager](https://github.com/anomalyco/blood/blob/v0.0.30/docs/guide/packages.md) resolves short names against its first-party collection. The Git path selects the driver from this workspace and infers the import name `mssql`. Blood fetches the sibling `tds` package automatically. The application grants file access for TLS trust material, network access for transport, and clock and randomness access for deadlines and session setup.

Commit `package.lock` with your application. For an explicit revision, replace `--branch main` with `--rev` followed by the full commit hash. Use the same revision for every package from this repository. Run `blood check --frozen` to validate the lock and grants.

### Other packages

To use only the codec, add it directly. It needs no capabilities.

```sh
blood pkg add github:culpritsql/blood-mssql --path tds --branch main
```

To add the [adapter](adapter.md) to an application that already declares the driver and TLS dependencies, add the SQL package and adapter.

```sh
blood pkg add sql --caps Clock
blood pkg add \
  github:culpritsql/blood-mssql \
  --path mssql.sql --branch main \
  --caps Clock,Fs,Net,Random
```

For a workspace or a narrower public dependency list, use the [tested manifests and transitive grants](../tools/contracts/manifests.blood) and the [consumer examples](../tests/consumers).

## Connect

Supply the host services and TLS layer in `main`. Use a host name covered by the certificate. For SQL authentication, pass the password from your secret source to `std.Redacted.new`. Defaults are port 1433, database `master`, a 15-second connect timeout, a 30-second request timeout and a 5-second cleanup timeout.

```blood
let config = mssql.Config {
    host: "db.example.com",
    database: "orders",
    auth: .Sql { user: "reporting", password: std.Redacted.new<str>(password) },
}
```

[ADO.NET and JDBC connection strings](proofs/connection-strings.md) also accept redacted input. [Access tokens and integrated login](proofs/authentication.md) require caller-supplied identity material. Their current qualification uses encrypted test peers. A live Entra tenant or domain controller is outside the disposable lab.

The [checked example](../examples/query.blood) accepts the configuration from its caller. The application entry point supplies `provide { std.sys.Host, tls.Unaudited }`. The function that opens the connection also closes it.

```blood
let c = mssql.connect(config)?
defer c.close()
let result = c.query("SELECT @P1 AS number", [.Int(42)])?
```

## Use a connection safely

* `connect` uses system roots. With a private CA, pass a populated `tls.TrustStore` to `mssql.connect_with_roots(config, move roots)`. An empty store fails locally.
* `query` and `exec` bind `@P1`, `@P2`, … through `sp_executesql`. Use `simple_query` for trusted SQL batches. The [adapter](adapter.md) accepts `?` or indexed `?1` placeholders. Never interpolate application values into SQL.
* [Default displays](proofs/diagnostics.md) show parameter types and selected error fields. Server messages and other fields accessed directly can contain application data.
* [Scoped prepared statements](proofs/prepared.md) let a callback reuse a server handle. [Dynamic updates](proofs/updates.md) bind values and quote each identifier separately. Both work on a connection or a transaction.
* `result.sets` retains ordered columns and rows. Results own their data. [Name lookup](proofs/result-access.md) returns the first exact match by default. Pass `.AsciiInsensitive` to fold ASCII letters for that lookup. `exec` returns the statement counts reported by the server, and rejects row sets after the command has executed.
* `c.tx<T>(body)` lends a pinned `mssql.Tx`, commits on success and attempts bounded rollback on failure. Use `c.begin(.Serializable)` to select an isolation level, or `c.begin()` to keep the current one. Both `Conn` and `Tx` have `save(name)` and `rollback_to(name)`. The owner alone can `commit` or `rollback`. Keep transaction control out of application SQL.
* [Reset a connection](proofs/reset.md) with `c.reset()` before handing an idle owner to another borrower. Only a successful reset authorizes reuse. It restores the login environment and READ COMMITTED isolation. Close the handle if reset fails.
* [Check a connection](proofs/liveness.md) with `c.check_idle()` for a nonblocking observation or `c.ping()` for a complete SQL round trip. Both also work on `Tx`. A successful check cannot guarantee the next query will succeed.
* On an opening failure, `error.cleanup` holds the release error if one occurred. For `.CleanupFailures(group)`, read every cause in order with [`group.causes()`](proofs/release-failures.md). During a statement, it identifies a failed cancellation recovery. If automatic rollback fails, `c.scoped_rollback_error()` retains the rollback error. The original application or driver error still propagates.
* Consume the linear connection once, even after an error. Use `close_checked` to observe shutdown failures, including those from an earlier retirement. Inspect `error.outcome` before deciding how to recover. `Unknown` can include a committed write. `Completed` can include a late result or a server error. The driver never replays requests automatically.

## Read a stream

Use [`c.query_stream(query)`](proofs/owned-stream.md) to move the connection into an owned reader. Each `next()` yields an event. Call `finish()` to recover the connection and final outcome. Even after `None`, the result may contain a late error. Use `cancel()` to interrupt work or `close_checked()` to abandon the connection.

For a large result, pass one slot back to the reader. This lets the driver reuse the previous row's storage. In the `.Opened(stream)` branch, for example,

```blood
let slot: Option<tds.ReplyEvent> = .None
let rows = 0u64
while stream.next_into(mut slot) {
    if slot is .Some(.Row(_)) { rows += 1 }
}
let (conn, result) = stream.finish()
```

Check `result` before using the count and consume the returned connection. Use `slot.take()` inside the loop to keep an event beyond the next call. See the [complete pull reader](../tests/live/row_delivery_tests.blood) for per-field checks.

If each event takes a small, predictable amount of work, let the stream call a synchronous visitor. In the same `.Opened(stream)` branch you can count rows in one call.

```blood
let rows = 0u64
let (conn, result) = stream.for_each(|event: tds.ReplyEvent| {
    if event is .Row(_) { rows += 1 }
})
```

The visitor borrows each event and the driver finishes the stream for you. Check `result` before using `rows`. Consume `conn` on both success and failure. The driver checks for cancellation and expiry between groups of at most 32 events and on each refill. Use `next_into` for per-event control.

A [streaming callback](proofs/stream-client.md) returns `.Continue`, `.Drain` or `.Cancel`. Rows remain provisional until the server confirms completion. [Raw streaming](proofs/raw-streaming.md) lets a consumer assemble column bytes across row boundaries before text conversion.

## Choose a data representation

The [supported values](../tds/types.blood) include exact decimal coefficients through precision 38, Unicode text, binary, GUID, money, modern and legacy time types, XML, legacy LOBs, UDT bytes and SQL variants. The [character decoder](proofs/text-decoding.md) rejects malformed text by default. Set `decoding: .{ utf16: .Replace }` or `decoding: .{ code_page: .Replace }` to replace invalid sequences in selected incoming values with U+FFFD. Metadata, protocol fields, XML and outbound data always require valid text.

To request [native JSON and float32 VECTOR](proofs/native-types.md), set `native: .{ json: true, vector: true }` in `Config`. Both default to false. The server must acknowledge each feature before the client can use the native type.

## Subscribe to a query

Use [`c.query_with_notification`](proofs/notifications.md) to register a one-shot invalidation. On an idle connection, `c.receive_notification(queue, wait_ms)` consumes one broker message. The application provisions the service, matches correlations and registers again after invalidation.
