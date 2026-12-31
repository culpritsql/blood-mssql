# SQL Server features

[Get started](getting-started.md) · [Roadmap](backlog.md) · [Live tests](verification.md#4-real-sql-server-end-to-end) · [Proofs](proofs/index.md)

Use `mssql` for application code. The underlying `tds` package has no host capabilities. The optional `mssql.sql` adapter borrows a connection for SQL value and row conversion. [Ownership by feature](feature-plan.md) describes where each operation starts and ends.

## Connections

| Area | Available today | Limits |
| --- | --- | --- |
| [Transport](proofs/opening.md) | TDS 8.0 over TLS 1.3, server name and chain validation, system roots or an explicit trust store. | TLS starts before PRELOGIN. No plaintext fallback, certificate bypass or client certificates. |
| [Configuration](proofs/connection-strings.md) | Typed settings, redacted ADO.NET and JDBC connection strings, named instances, packet size, read-only intent and separate connect, request and cleanup timeouts. | The two connection-string grammars each support a documented subset. |
| [Authentication](proofs/authentication.md) | SQL login, an application-supplied Entra access token or an integrated login context. | SQL login has live server coverage. The other negotiations use encrypted test peers. The application acquires credentials and handles renewal. |
| [Network selection](proofs/parallel-dial.md) | Parallel dialing, [instance discovery](proofs/browser.md) and an [already connected TCP socket](proofs/supplied-transport.md). | The driver reports a validated routing target. The caller authorizes the destination before reconnecting. |
| [Connection health](proofs/liveness.md) | Check local state, inspect idle input or issue a round-trip ping. [Reset](proofs/reset.md) an idle session before reusing it. | A health check describes one instant. Close the connection if reset fails. |
| [Scoped connection pool](pool.md) | Lazy opening, bounded capacity, idle and lifetime limits, exclusive checkout, mandatory reset and explicit shutdown results. | SQL login or supplied access token. A full pool refuses immediately. The caller handles credential rotation. |

## Commands and results

| Task | API and behavior |
| --- | --- |
| [Run SQL](proofs/client-wire.md) | Send a trusted batch with `simple_query` or bind values to `@P1`, `@P2` and so on with `query` or `exec`. For modules, send each function or procedure definition as its own batch. |
| [Reuse a statement](proofs/prepared.md) | Prepare once, execute repeatedly within the callback and release the handle on exit. [Dynamic updates](proofs/updates.md) quote identifier components and bind values separately. |
| [Read results](proofs/result-access.md) | Read multiple result sets, metadata, owned cells, exact or ASCII-insensitive column names and [typed row equality](proofs/row-equality.md). Statement counts preserve explicit zeros and omit absent counts. |
| [Stream](proofs/stream-client.md) | Continue, drain or cancel from a callback, or pull events from an [owned stream](proofs/owned-stream.md). [Ordered batches](proofs/ordered-batches.md) preserve messages, errors and counts. [Raw streaming](proofs/raw-streaming.md) preserves column bytes across row boundaries. |
| [Call a procedure](proofs/procedures.md) | Bind scalar, output and table-valued parameters. Read return status and multiple sets with buffered or [streamed calls](proofs/stream-procedures.md). Outputs become final after successful completion. |
| [Load data](proofs/bulk-client.md) | Produce rows incrementally or transfer a vector. Choose identity, default, order, trigger, constraint and lock behavior. The result distinguishes submitted rows from server-reported counts. |
| [Use transactions](proofs/guarded-transactions.md) | Use a callback or explicit control, keep current isolation or select one of five levels, and save or roll back to named savepoints. Only the owner can commit or roll back the transaction. |
| [Subscribe to changes](proofs/notifications.md) | Register a one-shot query notification on a batch or bound query. Receive a message through a dedicated Service Broker queue, reconcile its identity and renew after invalidation. |
| [Handle interruption](proofs/exchanges.md) | Request deadlines and cancellation trigger bounded recovery. The driver retires an unsafe connection and never replays application SQL. [Diagnostics](proofs/diagnostics.md) hide parameter values by default. |
| [Use Blood SQL types](adapter.md) | Bind `sql.Val` to `?` or indexed placeholders, convert rows and run ordered operations on an existing connection. The optional [`sql.Db` layer](../upstream/README.md) requires a dialect extension. |

## Types

- **Numbers** include signed integers, BIT, finite REAL and FLOAT, exact [DECIMAL and NUMERIC](proofs/values.md) through precision 38, and scaled MONEY and SMALLMONEY.
- **Text and bytes** include Unicode, VARCHAR, binary, MAX values and [legacy large objects](proofs/lob.md). [Decoding](proofs/text-decoding.md) is strict by default. Replacement is opt-in for selected incoming text. Metadata, XML and outgoing strings stay strict.
- **Time and identity** include DATE, TIME, DATETIME, SMALLDATETIME, DATETIME2, DATETIMEOFFSET and UNIQUEIDENTIFIER. The codec preserves fractional precision and the original offset.
- **[Extended types](proofs/extended-types.md)** include XML, SQL_VARIANT and opaque CLR bytes. A spatial value retains its serialized representation. SQL Server interprets the geometry.
- **[Native JSON and float32 VECTOR](proofs/native-types.md)** require an explicit request in the configuration and acknowledgment from the server. Both default to off.

Support varies by direction and command. Check [wire types](../tds/types.blood), [parameter declarations](proofs/symbolic-parameters.md), [bulk formats](proofs/bulk-format.md) and [adapter mappings](adapter.md) before choosing a representation.

## Operating limits

Buffered operations allow up to 2,098 bound parameters, 16 MiB per wire message and 100,000 rows per response. Actual memory can exceed the wire size. Streams have separate limits of 1 GiB, ten million rows and one hundred million cells, plus a per-token bound. See the [limits](../tds/limits.blood) and [measurements](proofs/values.md).

The disposable lab exercises SQL Server 2025 Developer with encrypted protocol version `0x08000000`. [TLS 1.3 on SQL Server for Linux](https://learn.microsoft.com/en-us/sql/relational-databases/security/networking/tls-1-3?view=sql-server-ver17) requires SQL Server 2025 or later. This driver cannot negotiate its required profile with SQL Server 2022 on Linux. Blood’s TLS implementation remains pre-alpha and unaudited.

The [conformance inventory](conformance.md) records exact requirements and exclusions. A supported feature can still have open tests and proof obligations.
