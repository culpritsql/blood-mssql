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

### Compare both streaming APIs

To compare both APIs on the same host, run this from `tools`.

```sh
blood run --frozen -- compare --types --paired --rounds 2 --reports ../.blood/evidence
```

The runner builds each Blood API separately. Each gets its own controls,
processes and session checks. Both share the same peer, certificates and
competitor measurements. Use `--paired --client blood` to compare only
the two APIs. Add `--shape NAME` for a single workload.

For separate runs, choose the default pull API or `--visit`.

```sh
blood run --frozen -- compare --types --reports ../.blood/evidence
blood run --frozen -- compare --types --visit --reports ../.blood/evidence
```

The first command measures `QueryStream.next_into`. The second selects
[`QueryStream.for_each`](../../docs/proofs/owned-stream.md#visiting-buffered-events)
and labels its results `blood-visit`. Both runs validate every field and use
the same Rust, Go, Node.js and .NET clients. A full visitor run writes a
`complete` marker and records its delivery method in `delivery.tsv`.
A shape or client filter produces `focused-complete` instead.

Choose either `--paired` or `--visit`. A paired report lists both methods
in `delivery.tsv`. Compare results within one report because CPU models
and background load can differ between runners.

### Audit a saved replay

From `tools`, point the command at a single unpacked CI artifact or a local
`compare --types` report. Single-method and paired comparisons support
one to sixteen rounds. Keep the numbered round directories intact.

By default the audit requires all six clients and the `tree` and `complete`
files at the top level.

```sh
blood run --frozen -- audit-replay --from /path/to/replay
```

For a report made with one or more `--client` options, repeat those exact
options in their original order. This example checks a run made with
`compare --types --paired --client mssql-rs --rounds 2`.

```sh
blood run --frozen -- audit-replay --from /path/to/replay --client mssql-rs
```

A focused audit requires `tree`, the matching `focused-complete` marker and
an exact `focus.tsv`. The delivery record and round directories determine
the Blood APIs and orders. Each selected client must account for the full
workload catalog, including documented exclusions. Conflicting completion
markers, single-shape runs and the default four workloads are rejected.

The audit reads files only. It checks matching source tree markers, compiler
and tool records, delivery labels, client support and both rejection
records for every included pair. It checks the samples and scheduled order
for the complete 53-workload catalog or its 37-workload predecessor. It
then rebuilds each applicable summary, Rust, paired and aggregate table
byte for byte. The audit rejects partial catalogs and mixed rounds. An
older report without process clocks remains valid when all rounds omit
those fields.

After every check passes, the audit compares each Blood API with each
selected peer. When several peers are selected, the best overall row
uses only those peers. The best Rust row requires both Rust clients.
A different peer can lead each measure, workload and order.
`shared` counts only workloads supported by both sides. Every ratio is the
peer's cost divided by Blood's cost, so a value over one favors Blood.

| Table | Cost for one workload across all rounds and orders |
| --- | --- |
| Throughput | Sum of query durations for the same number of rows |
| CPU per row | Total client CPU time for the same number of rows |
| Query p95 | Nearest-rank 95th percentile of the individual query durations |
| Peak RSS | Highest process reading, including startup and warm-up |

The median gives each shared workload equal weight and averages the
middle two ratios for even counts. A pooled win requires strictly lower
cost. Ties count separately and the last column names pooled losses.
`wins all runs` requires a strict win in each order of every round.

`pooled≥2×` counts workloads where Blood has at most half the pooled cost.
`every pass≥2×` requires that margin in every order. The final summary counts workloads that meet the threshold **on all
four measures at once**. For each API, the audit reports both the number
of workloads that lead on all four pooled measures and the individual
comparisons won. Each workload in each pass contributes four comparisons,
one against the best supported peer per measure. A tie counts separately.
A 53-workload replay with two rounds has 848 such comparisons per API.
Only the displayed median is rounded.

When a pass ties or loses, the audit prints its round, direction, workload,
measure and best supported peer below the API summary. The two cost columns
are exact integers. Elapsed and CPU time are totals in nanoseconds for the
same row count, p95 is in nanoseconds per query and peak RSS is in bytes.
If peers share the best cost, the table names the first one in the replay
comparison order. Winning passes have no detail rows.

The Rust TSV files keep the CPU time of the **fastest** Rust process beside
its elapsed time. The CPU table in the audit independently chooses the
lowest CPU time. [Memory and timing details](#reading-the-evidence) explain why
a peak process reading cannot give per-row allocations.

A pass establishes internal consistency. It cannot authenticate the recorded
source, prove that the controls ran or reproduce the timings. The three
[earlier all-type runs](results/0.0.30/) predate the required per-direction
Rust table and cannot be audited with this command.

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
in both directions. With a single Blood API the first round starts in
table order. Each subsequent round moves the first selected client to the
end and measures that order and its reverse. With all six clients, six
rounds give each client every starting position once in each direction.

In paired mode the Blood processes run consecutively in one slot. The
first API alternates across workloads and rounds. The workload index
sets the starting rotation among the supported clients. The order then
rotates by one slot every two rounds. Reverse mirrors the entire forward
order, including the two Blood processes. Each competitor still runs once
per direction on each supported workload.

### Profiling Blood

From `tools`, run the same loopback workloads through Blood alone.

```sh
blood run --frozen -- profile --types --reports ../.blood/evidence
blood run --frozen -- profile --types --visit --reports ../.blood/evidence
```

The first command measures `next_into`. The second measures `for_each`
and marks the client layer as `client-visit`. Both use the same decoder
and consumer checks. Keep the two sets of client timings separate.

On pushes to `main` and manual CI runs, the replay job runs the callback
profile after saving the ranked comparison on the same host. It checks
the profile against the commit tree and audits all 53 workloads before
uploading `client-profile-<attempt>`. The profile starts separate processes
with counters enabled. Compare its four layers within that run. Use the
ranked replay for cross-client scores.

Use `--shape VarChar` to profile one workload. Omitting both selectors runs
the original four. The detailed trace uses a private, temporary copy of the
TLS peer’s exact reply. The peer removes that copy before reporting success.

`profile-summary.tsv` gives 25 timed queries per layer. Every query
checks the same metadata, row values, order and completion.

| Layer | Timed work |
| --- | --- |
| `client` or `client-visit` | The selected `mssql.QueryStream` method on the authenticated TLS connection. |
| `decoder` | Feed one TDS packet at a time to a fresh `MessageReader`. Decode each payload and validate every event. |
| `chunked` | Feed the same bytes in 16,384-byte chunks with a possibly shorter final chunk. Use the channel's packet refill sequence, then the same decoder and event checks. |
| `consumer` | Validate the events retained in a separate untimed pass. |

Before the offline measurements, Blood hashes the entire response file,
including all TDS headers. The report reader checks its length and SHA-256
against the peer and the workload's pinned response. Both offline decoders
start each query with an empty packet queue and use the same 8,000-byte
packet size. The chunked run drains complete packets before calling
`MessageReader.refill`. Its callback appends the next chunk directly
after any remaining partial packet.

Chunk sizes are fixed for repeatability. Real socket reads can split
differently, and the live channel retains buffers between queries. The
offline layers omit network waiting, TLS and request scheduling. The
connected client has no public receive-only operation. Subtracting these
overlapping measurements cannot isolate TLS cost.

`profile-allocations.tsv` follows the third warm-up of the client and both
decoders. Each operation reports its call count, Blood heap allocations,
allocated bytes and buffer copy counter. The buffer copy counter does
not measure all byte movement. The independent `total`
covers that warm-up. The benchmark and reader reconcile every charge to
it. Each timed offline decoder sample must match its own trace totals.
The client can vary between queries.

The first row has its own entry. Further rows use the row number modulo
the value cycle. For example, `row-mod-8-1` starts with row nine.
`validation` covers the consumer of each event. Both offline decoders
separate framing, input and polls that need more input. In `chunked`,
`refill` includes the unsuccessful packet poll and the next chunk.
The client charges that work to the stream call that performed it.

For pull delivery and both decoders, `completion` is the final empty poll.
A visitor observes only callbacks and a returned result, so it records
zero empty polls. Its `finish` includes the work from the last callback
through the return of the connection and validation of the summary.

The `profile-*.json` files retain individual readings, three traces and
the offline input identity. `profile-controls.tsv` records the responses
rejected by the client.

### Checking a saved profile

From `tools`, point the auditor at one profile directory. The
[allocation and CPU report](results/0.0.30/profile/README.md) includes
eight saved profiles and commands for both streaming methods.

```sh
blood run --frozen -- audit-profile --from /path/to/profile
```

The directory can contain the 53-workload `--types` catalog, the four
default workloads or one `--shape` with its `focus.tsv` and
`focused-complete` marker. A full profile needs `complete`. Both markers
must identify the tree in `tree`. Visitor delivery requires its
`delivery.tsv`. Pull delivery has no such file.

The auditor checks the Blood 0.0.30 identity, tool versions, capabilities,
both rejection records per workload and the canonical raw JSON. It
rechecks every timed query, replay digest and allocation trace, then
rebuilds `profile-summary.tsv` and `profile-allocations.tsv`. Both tables
must match byte for byte before it prints the recorded identity and
summary. Lines beginning with `#` describe the run. The remaining lines
are TSV. An instruction or cycle counter is `-` if any reading is absent.

The command runs no workloads. It checks consistency within one archive.
It cannot authenticate the recorded source or machine, establish that a
control ran, or isolate a cost by subtracting overlapping measurements.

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
   or crash fails the check. The default comparison requires all 48 rejections.
2. Run one client at a time in the round’s order, then repeat in reverse.
   Start a fresh process for each client, workload and direction every
   round. Exclude connection setup, a session probe and three warm-up
   queries.
3. Time 25 complete queries on that connection, then check a final probe.
   Both probes use synthetic session values. Each default round measures 1,200
   queries and validates 44,236,800 rows, excluding controls and warm-up.

## Comparing all value families

The default run preserves the original four workloads. Add `--types --reports /reports`
to the Docker command for all 53. To inspect one shape with the two Rust
drivers, run the following from `tools` with the native prerequisites.

```sh
blood run --frozen -- compare --shape Decimal38 --client mssql-rs --client tiberius --rounds 3 --reports ../.blood/evidence
```

The [extended catalog](../../tools/comparison/types.blood) pins 49 more
replies. Each has an INT ordinal starting at 1. Most alternate two typed
values, A and B. The eleven nullable scalar workloads repeat A, NULL, A,
B to exercise both non-null values and a typed NULL. Clients check names,
available metadata and every value. They add the ordinal plus 1 for an odd
row or 2 for an even row to the checksum, including rows with a NULL.
The wrong-value control changes the last field to a different valid value.
The late-error control sends an error after all the data.

| Family | Shape names | Rows per query |
| --- | --- | ---: |
| Fixed numbers | Bit, TinyInt, SmallInt, Int, BigInt, Real, Float | 16,384 |
| Exact numbers | Decimal, Decimal38, SmallMoney, Money | 16,384 |
| Calendar and clock | Date, Time, DateTime2, DateTimeOffset, SmallDateTime, DateTime | 16,384 |
| Identifiers and bytes | Guid, Binary, VarBinary | 16,384 |
| Encoded text | VarChar (Windows-1252), Utf8 | 16,384 |
| Other types | Variant, Udt, Json, Vector | 16,384 |
| Legacy and XML | LegacyText, NText, Image, Xml | 1,024 |
| Fixed-width strings and row versions | Char, NChar, RowVersion | 16,384 |
| Nullable integers and bits | NullableBit, NullableTinyInt, NullableSmallInt, NullableInt, NullableBigInt | 16,384 |
| Nullable real numbers and money | NullableReal, NullableFloat, NullableSmallMoney, NullableMoney | 16,384 |
| Nullable dates | NullableSmallDateTime, NullableDateTime | 16,384 |
| Multi-packet values | BinaryMax, UnicodeMax | 256 |
| Fragmented values with unknown total length | BinaryPlp, UnicodePlp | 256 |
| Multiple fields | MixedRow | 16,384 |

MixedRow contains an ordinal, BIGINT, BIT, DECIMAL(18,4), DATETIME2(7),
UNIQUEIDENTIFIER, VARBINARY and NVARCHAR. Decimal38 uses NUMERIC(38,8).
Variant wraps INT. Udt carries opaque bytes. Vector has four float32
elements. The [type coverage table](type-coverage.md) maps each workload to
its wire tag, payload size, framing and decoded value. The catalog exercises
all 37 supported column tags and all 27 logical SQL types. Other widths,
precision and scale combinations, collations, NULL patterns, nested
values and packet splits still need independent testing.

The [capability table](../../tools/comparison/capabilities.blood) describes
the exact clients in this repository. Go and Tiberius decoded the UTF-8
fixture using a legacy code page and did not negotiate native JSON or
VECTOR. Tedious lost precision on Decimal38, dropped the offset from
DateTimeOffset and lacked native JSON decoding. These nine pairs have
no score. A new failure on any included pair stops the run.

SqlClient uses sequential reads for the four MAX cases and checks the UDT
by qualified SQL type name and bytes without loading a CLR assembly. Go
uses the public driver interfaces for the typed cases. See the [peer](replay)
and each client implementation for the exact validation and access path.

With all six clients, both leading controls run once per supported
combination of API and workload, even across repeated rounds.

| All 53 workloads | Controls | Processes per round | Timed queries per round | Rows per round |
| --- | ---: | ---: | ---: | ---: |
| Pull or visit | 618 | 618 | 15,450 | 239,923,200 |
| Paired | 724 | 724 | 18,100 | 281,139,200 |

### Reading the Rust comparison

For each workload, `client-rust.tsv` divides the fastest measured Rust
client’s total elapsed time by Blood’s time for the same number of rows.
The CPU ratio uses those same two clients. The throughput target is 2×.
The required reduction is the percentage of Blood time per row that would
have to be removed at the observed Rust rate. A run missing a supported
Rust driver is marked `partial`. With no Rust samples the file contains
only its header. A point estimate can change with scheduling and TLS costs.
Use repeated rounds and inspect `client-rust-passes.tsv` before drawing
conclusions. It selects the fastest Rust client anew in each direction
of each round. For example, two Rust clients can alternate first place.
In that case a pooled 2× result may coexist with a smaller margin in
both individual orders. Check `target` in every matched row for a
consistent 2× result. Each row still requires every supported Rust client.

In paired mode the Rust tables identify each Blood API in the `driver`
column. Both rows use the same Rust observations and the same winner.
The paired tables compare Blood directly. `visit_throughput_over_pull`
divides pull elapsed time by visit elapsed time for equal row counts.
`pull_cpu_over_visit` divides pull CPU time by visit CPU time. A ratio above
one favors the visitor in either column.

## Reading the evidence

Open the new `.blood-results.*` directory under the reports path. Check
`complete` for a full run or `focused-complete` for a subset. Keep the
recorded source tree, host, compiler and `client-tools.tsv` with the data.

| File | What to check |
| --- | --- |
| `client-summary.tsv` | One line per direction, workload and client. Compare both directions. |
| `client-samples.json` | All timings, row counts, digests, process totals and peer observations. |
| `client-controls.tsv` | Both rejected responses per included pair. |
| `client-capabilities.tsv` | All selected pairs and reasons for exclusions. |
| `client-rust.tsv` | Pooled throughput, CPU ratios and per-workload target status. |
| `client-rust-passes.tsv` | Same comparison for each round and direction, with the fastest Rust client in that order. |
| `client-paired.tsv` | Paired mode only. Compare both Blood APIs across all rounds. |
| `client-paired-passes.tsv` | Paired mode only. Check which API ran first and compare each direction separately. |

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

**Process lifetime** appears in new `client-summary.tsv` and
`client-samples.json` files. The parent records `process_user_ns` and
`process_system_ns` from the operating system after the child exits. Its
monotonic `process_elapsed_ns` spans launch through the final output drain.
These numbers include setup, warm-up, validation and shutdown. Several
threads can spend more CPU time in total than elapsed time. The two
counters may round to zero individually on short runs.

Use these columns to investigate process costs. Query rankings continue
to use the inner timer. Neither timer attributes a delay to an individual
TLS or socket call. The audit accepts older rounds without process
accounting and rejects a mixture of formats within a round.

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
a speed threshold. These sequential read workloads say little about
writes, parallel calls, connection setup or real database latency. Use
[decoder benchmarks](../../docs/performance.md) to isolate parsing and
[live tests](../../docs/row-performance.md) to include a real server.
