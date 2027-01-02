<p align="center">
  <img src="docs/assets/mssql.svg" width="100%" alt="mssql — SQL Server driver written in Blood">
</p>

<p align="center">
  <a href="docs/getting-started.md"><strong>Get started</strong></a> &nbsp;·&nbsp;
  <a href="docs/features.md">Features</a> &nbsp;·&nbsp;
  <a href="docs/proofs/index.md">Proofs</a> &nbsp;·&nbsp;
  <a href="docs/backlog.md">Roadmap</a>
</p>

**Native TDS 8.0 in pure Blood.** Stream rows, call stored procedures and bulk-load data. The connection has one owner, even when a query is cancelled.

**Install `mssql`** in a new Blood app. [Setup and compatibility](docs/getting-started.md#install)

```sh
blood pkg add tls --caps Fs
blood pkg add tls.io --caps Fs,Net
blood pkg add \
  github:culpritsql/blood-mssql \
  --path mssql --branch main \
  --caps Clock,Fs,Net,Random
```

**Run a query** with your [connection settings](docs/getting-started.md#connect). [Full example](examples/query.blood)

```blood
let c = mssql.connect(config)?
defer c.close()

let result = c.query(
    "SELECT @P1 AS number",
    [.Int(42)],
)?
```

## Choose a package

| Package | Use it for |
| :--- | :--- |
| [`tds`](tds) | Encode and decode TDS 8.0 packets without file or network access. |
| [`mssql`](mssql) | **Start here.** Connect to SQL Server, run queries and manage transactions. |
| [`mssql.sql`](mssql.sql) | Use Blood’s `sql.Val`, typed rows and `?` placeholders on an existing connection. |

All three packages work with stock Blood. The optional [`sql.Db` provider](upstream/README.md) needs a [SQL Server dialect patch](https://github.com/culpritsql/blood-mssql/issues/1).

## Features

- **Queries** — Bind parameters, reuse prepared statements and read multiple result sets.
- **Streaming** — Pull one row at a time or let a callback continue, drain or cancel a query.
- **[Connection pooling](docs/pool.md)** — Borrow a session exclusively and reset it before reuse.
- **Transactions** — Set isolation, create savepoints and roll back a failed operation.
- **Bulk copy** — Send rows directly from a producer without collecting them all in memory.
- **Procedures** — Pass table-valued parameters and read output values and return status.
- **Notifications** — Register a query and receive an invalidation through Service Broker.

[Explore all features and SQL types](docs/features.md) · [Use the SQL adapter](docs/adapter.md)

## What we prove

Every TDS packet has an eight-byte header. Our [formal contract](verification/llvm/tds.response_header.saw) checks the compiled response parser across **all 2⁶⁴ possible headers**, including invalid lengths and forbidden flags.

As a cross-check, we swap the two length bytes in the expected result. The solver must find a header that exposes the mistake.

[Live tests](docs/verification.md#4-real-sql-server-end-to-end) use a second SQL client to check what actually committed and that the driver closed its sessions.

All [914 tracked functions and trait implementations](docs/proofs/contract-backlog.md) across `tds`, `mssql` and `mssql.sql` had a passing compiled contract at [`a4ba9b93`](https://github.com/culpritsql/blood-mssql/tree/a4ba9b9311bd8d63ca8a8840c7137ef2876e4c3d). Each contract covers [specific properties and inputs](docs/proofs/index.md). [Full end-to-end verification](docs/proofs/roadmap.md) is in progress.

## Compatibility

**Preview** · TDS 8.0 · TLS 1.3 · [Tested environment](docs/testing.md)

Use the driver for development and evaluation. Blood’s [TLS implementation](https://github.com/anomalyco/blood/blob/c28f09053cb2fdabfd3bd6ee6aa8222ad3614309/pkg/tls/README.md) is pre-alpha and unaudited. The driver verifies the server certificate and hostname.

[Architecture](docs/architecture.md) · [Run the checks](docs/testing.md) · [Benchmarks](docs/performance.md) · [Protocol coverage](docs/conformance.md) · [MIT license](LICENSE)
