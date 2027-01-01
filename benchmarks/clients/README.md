# Comparing SQL Server clients

Measure what the client spends to send a request and read every field.
A small [loopback peer](replay) serves prebuilt TDS replies. No SQL Server,
network service, database credentials or query plan is involved.
The driver packages still use only Blood.

See the [six-client results and raw samples](../../docs/client-performance.md) for a measured run.

## Reproduce the comparison

Run from the root of a clean checkout. The build downloads toolchains and
locked dependencies. The run has only the loopback interface and reads the
checkout through a read-only mount.

```sh
docker build -f benchmarks/clients/Dockerfile -t blood-mssql-client-lab .
mkdir -p .blood/evidence
docker run --rm --init --network none --cpus 4 --memory 8g --pids-limit 1024 \
  --cap-drop ALL --security-opt no-new-privileges \
  --mount "type=bind,src=$PWD,dst=/repo,readonly" \
  --mount "type=bind,src=$PWD/.blood/evidence,dst=/reports" \
  blood-mssql-client-lab
```

Append `--client sqlclient --client mssql-rs --reports /reports` to compare
a subset. Rebuild the image when the dependency inputs change. Use the
machine’s native architecture for timings. The image supports Linux ARM64
and x86-64. [Dockerfile](Dockerfile) pins the compiler images and checks
the Blood release against the repository’s checksum file.

### Native runs

On Linux or macOS, install the workspace Blood toolchain, Go 1.25 or newer
for the peer, and OpenSSL 3. Add the build tools for the clients you select.
The first build may fetch dependencies. Run these commands from the root.

```sh
blood pkg fetch
cd tools
blood run --frozen -- compare --reports ../.blood/evidence
```

For a quick check, add `--client blood`. Repeat `--client` for several
names. Blood always runs as the reference. The runner builds and tests
each selected application in a temporary directory.

| Name | Public client | Build used in the image |
| --- | --- | --- |
| [blood](blood) | This checkout, streaming through `mssql` | [Workspace compiler](../../workspace.blood) |
| [sqlclient](dotnet) | Microsoft.Data.SqlClient 8.0.0 | .NET 10 SDK |
| [go](go) | go-mssqldb 1.12.0 | Go 1.27.5 |
| [tiberius](rust) | Tiberius 0.13.0 | Rust 1.100.1 |
| [mssql-rs](rust) | mssql-rs 0.5.0 | Rust 1.100.1 |
| [tedious](node) | Tedious 20.6.0 | Node 26.13.1 and npm |

The two Rust drivers share a harness. Building it also requires Cargo, a C
toolchain, CMake, pkg-config and OpenSSL development headers. The Node
harness requires Node 22 or newer.

### Repeating the comparison

Choose the number of rounds before starting. For example, run two rounds
from `tools` with the same build and the same set of controls.

```sh
blood run --frozen -- compare --rounds 2 --reports ../.blood/evidence
```

Use `--rounds` once with a whole number from 1 to 16, written without a
sign or leading zeros. Omitting it and passing `--rounds 1` give the same
single round and report layout. Each round measures the selected clients
in both directions. The first round starts in table order. Each subsequent
round moves the first selected client to the end and then measures that
order and its reverse. With all six clients, six rounds give each client
every starting position once in each direction.

## What each client reads

Each process establishes one TLS-first TDS 8.0 connection. The peer checks
the request before sending the same bytes to every driver. Packet size is
8,000 bytes. Counts below include TDS headers and exclude TLS framing.

| Workload | Typed fields in order | Rows per query | Bytes per reply |
| --- | --- | ---: | ---: |
| Numeric | INT ordinal starting at 1, BIGINT square | 65,536 | 852,860 |
| Unicode | INT ordinal starting at 1, NVARCHAR(256) containing 128 copies of `λz` | 8,192 | 4,255,947 |
| Nullable | INT ordinal, nullable BIGINT square with NULL every fifth row | 65,536 | 839,740 |
| MixedText | INT ordinal, NVARCHAR(256) cycling through eight texts | 8,192 | 1,529,387 |

The [workload catalog](../../tools/comparison/catalog.blood) pins SHA-256
for all four replies independently of the fixture builder. The applications
check each ordinal and value, the total row count, a digest and successful
completion. Nullable alternates ROW and NBCROW, exercising both length
prefixes and null bitmaps. MixedText includes empty text, an embedded
NUL, ASCII, accented and decomposed characters, Japanese text and emoji.
Both text checks compare every character. The changed final field keeps
the same byte length and digest.

1. Before the first round, verify that each client rejects a changed last
   value and an error after the last row. Each control injects its fault
   on the final measured request. A startup error, timeout, partial injection
   or crash fails the check. The full comparison requires all 48 rejections.
2. Run one client at a time in the round’s order, then repeat in reverse.
   Start a fresh process for each client, workload and direction every
   round. Exclude connection setup, a session probe and three warm-up
   queries.
3. Time 25 complete queries on that connection, then check a final probe.
   Both probes use synthetic session values. Each full round measures 1,200
   queries and validates 44,236,800 rows, excluding controls and warm-up.

## Reading the evidence

Open the new `.blood-results.*` directory under the reports path. Check
`complete` for a full run or `focused-complete` for a subset. Keep the
recorded source tree, host, compiler and `client-tools.tsv` with the data.

| File | What to check |
| --- | --- |
| `client-summary.tsv` | One line per direction, workload and client. Compare both directions. |
| `client-samples.json` | All timings, row counts, digests, process totals and peer observations. |
| `client-controls.tsv` | Both rejected responses per client and workload. |

For two or more rounds, open `round-1/`, `round-2/` and so on for each
round’s `client-summary.tsv` and `client-samples.json`. The controls and
tool versions stay at the top level. The top-level `client-aggregate.tsv`
has one row per workload and client. It pools all 50 timed queries per
round from both directions. For each row, divide total rows by total
elapsed seconds for rows/s and total process CPU nanoseconds by total
rows for CPU ns/row. The p50, p95, p99 and maximum are query times in
nanoseconds. Each percentile uses nearest rank over all queries, including
outliers. In two rounds p99 is the 99th of 100 sorted times. A failed
round stops the run. Earlier files may remain without a completion marker.

**CPU ns per row** is the process CPU delta across the timed loop divided by
the number of validated rows. It includes client threads, runtime work,
TLS, system calls, parsing and application checks. It excludes CPU consumed
by the peer. Waiting for the peer still affects **elapsed time**. The report
uses total rows divided by total elapsed time for throughput and nearest
rank for median and p95 query times. The 24th of 25 sorted times is p95.

**Peak RSS** includes startup and warm-up. On Linux the peer reads the
client’s approximate `VmHWM` before answering the final probe. On macOS
it reads the child’s high-water mark at exit. This includes runtime memory
and cannot be used to infer allocations per row.

Compare TLS versions and cipher suites in the report before ranking results.
Platform defaults vary. Repeat on an idle host and record the hardware,
CPU limits and architecture. CI checks integrity and completion without
a speed threshold. These four sequential read workloads say little about
writes, parallel calls, connection setup or real database latency. Use
[decoder benchmarks](../../docs/performance.md) to isolate parsing and
[live tests](../../docs/row-performance.md) to include a real server.
