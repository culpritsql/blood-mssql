# Measuring the driver

The [offline gate](offline-performance.md) measures time to test a checkout.
This separate command measures time to execute driver operations. Keep
the two reports separate. A fast compiler run tells us little about the
cost of decoding a large result.

For a SQL Server-free comparison with five other public drivers, run the
[client replay](../benchmarks/clients/README.md). The [six-client results](client-performance.md)
include client CPU per validated row, query latency, throughput, peak memory
and the raw samples for each run.

For same-query latency, throughput and memory, see [live result delivery](row-performance.md).
For the cost of login, reset and reuse on SQL Server, see the [live pool measurements](pool-performance.md).

## Run the benchmarks

From `tools`, run one [catalog entry](../verification/performance/inventory.json)
or the entire catalog using the [pinned compiler](verification-tool.md).

```sh
blood run --frozen -- bench --case Rows.Fixed.Complete.Buffered --reports ../.blood/evidence
blood run --frozen -- bench --reports ../.blood/evidence
```

Open the run directory printed at startup. The full catalog has 124
workloads. `bench-list.json` records the available cases. `bench.tsv`
contains a row per measured case and links each row to its original
`bench-<index>.json` sample report. The focused run publishes
`focused-complete` and only the complete run publishes `complete`.
Check that the marker matches `tree` before comparing measurements.

## Components and ownership

* The verification tool stages the same three packages and lockfile in a
  private directory. It adds a release executable and fixtures there.
  Private measurement hooks are visible only in that copy. Neither the
  published packages nor the checkout acquire a benchmark dependency.
* The executable owns the workload catalog. Each entry describes one
  operation, input size and access pattern. It can list the stable names
  without constructing any large fixtures.
* Each package owns fixtures that need its private representation. A
  fixture constructs its inputs and an independently predicted result
  before starting the timer. The entry point borrows these inputs for
  every operation. Each iteration creates and releases its own result.
* The measurement loop uses Blood's standard `std.perf.Bencher`. Warmup,
  calibration and timed iterations all check the observed checksum. A
  failed operation or wrong result terminates the child. No diagnostic
  includes connection material or payload bytes.
* The parent builds once and starts a fresh process for each workload,
  one at a time. This isolates process memory peaks and avoids competing
  benchmark workers. It validates the name, result, sample counts, batch
  totals and reported statistics before writing a summary. Failed
  processes, incomplete catalogs, cancellation and cleanup errors
  withhold the success marker. A focused entry has a separate marker.

## What counts as a measurement

Report median and 95th percentile **batch averages** in nanoseconds per
operation, operations per second, input or output bytes per operation
where the workload defines a byte count, SI MB/s, allocation count,
allocated bytes, buffer copies and peak resident memory when available.
The peak includes fixture setup and process overhead. A missing
platform counter stays unavailable. Preserve the individual samples.

Use release builds on the same host and compiler. For a change that
might affect performance, alternate control and candidate executions,
compare medians across repetitions, check tail costs and allocations,
and preserve regressions alongside improvements. Separate setup,
planning, encoding, decoding and end-to-end workloads. Keep the
reference outputs stable across both builds. A checksum detects missing
work and common wrong answers. Exhaustive wire, lifetime, mutation and
live checks still establish their own evidence.

## Workloads and acceptance

Exercise fixed and variable row shapes, nullable bitmaps, wide rows,
fragmented reads, cancellation and a truncated terminal token. Include
inline and large UTF-16 values, positional and named arguments, outputs
and table-valued parameters. Check client bulk admission and adapter
placeholder handling separately. Record the input shape in each name.
Codec throughput excludes socket and server latency. Compare real
database round trips separately on an identified server.

Test that the catalog rejects duplicate and invalid names. Check
mismatched and incomplete measurement reports, a wrong checksum,
resource cleanup and unrecognized selections. Run the entire
executable against the staged checkout, then verify the reports and
source-tree identity. Avoid a wall-clock pass threshold on a shared host.

## SQL Browser reply parsing

The [named-instance parser](proofs/browser.md) checks control bytes once per record and tracks the seven protocol tags in a local bit mask. Across the four [fixtures](../verification/performance/mssql/browser.blood), it removed all five measured allocations (200 bytes per call). Neither version copied a buffer. Both returned the same ports or the same invalid-reply error.

| Reply | Packet bytes | Instructions before | Instructions now | Reduction | Median before (ns) | Median now (ns) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| TCP only | 85 | 3,980 | 2,172–2,173 | 45% | 189–203 | 108–109 |
| All seven transports | 174 | 7,703 | 4,816–4,817 | 37% | 368–396 | 281–574 |
| Maximum payload | 1,027 | 12,438–12,448 | 4,259 | 66% | 780–845 | 206–231 |
| Repeated TCP tag | 110 | 5,257–5,260 | 2,993–2,996 | 43% | 263–2,046 | 161–285 |

Each range spans two release runs on an M4 Pro with Blood 0.0.28. We ran the original, the new parser twice, then the original again. [All 16 measurements](measurements/browser.tsv) include iteration counts, checksums, p95 time and hardware counters. The checksum 65,536 denotes invalid input. An unexpected error yields zero and fails the benchmark. The shared host introduced large delays, including one slower mixed-transport median. Instruction counts give the clearest comparison here. These numbers exclude DNS, sockets, authentication and query execution.

Run the four cases together from `tools`.

```sh
blood run --frozen -- bench --case Browser.Tcp --case Browser.Mixed \
  --case Browser.Full --case Browser.Repeated --reports ../.blood/evidence
```

## Row decoding comparison

A release build on arm64 macOS with Blood 0.0.27 compared two changes
together. The decoder tests the `Variant` tag directly and returns empty
UTF-16 text before constructing a zero-length byte span. The control used
derived equality and inspected the span after constructing it. Both
executables used the same catalog and fixtures.

For each of 54 `Rows` workloads the order was control, candidate, candidate,
control. Each process took 25 samples. Compare the medians of both process
reports for each build, then take the median percentage change across
workloads. Per-iteration instructions fell by 7.72% across these cases
(range 4.84% to 15.36%). The corresponding median decrease in elapsed
time was 8.77%. The checksum, byte count, allocations, heap bytes and
buffer copies agreed for every case.

All four `Utf16` cases also matched on result and allocation metrics.
An initial 39.72% time increase on `Utf16.MixedMax` did not repeat over
three further cycles of the same four-process comparison. The repeated
medians differed by less than 1% in both time and instructions. Treat
timing as local evidence subject to contention. These workloads measure
the codec and exclude the network and SQL Server.

## Bulk encoder comparison

Each `Bulk.Int` case builds a fresh row buffer for every call. The matching
`Bulk.Reuse.Int` case keeps a single encoder for the transfer. The
[fixture](../verification/performance/mssql/bulk.blood) checks the expected
bytes of both encodings and charges the driver's row, cell and byte limits.
These measurements include encoder setup and cleanup. They exclude the
network and SQL Server.

The table shows median nanoseconds per complete transfer from six release
invocations per case with 25 samples per invocation, on a shared Apple
silicon host running Blood 0.0.27. The order rotated among the previous
implementation, the updated one-shot API and the reusable encoder.
Allocation figures count the storage used inside the measured operation.

| INT columns × rows | Previous | One-shot | Reuse | Heap bytes, one-shot → reuse |
| --- | ---: | ---: | ---: | ---: |
| 1 × 1 | 40.75 | 39.79 | 48.51 | 96 → 96 |
| 1 × 1,024 | 38,563 | 36,964 | 21,067 | 98,304 → 96 |
| 1 × 16,384 | 620,612 | 593,061 | 338,203 | 1,572,864 → 96 |
| 16 × 1 | 258.21 | 229.01 | 245.44 | 1,136 → 1,136 |
| 16 × 1,024 | 258,724 | 232,409 | 217,712 | 1,163,264 → 1,136 |
| 16 × 16,384 | 4,180,270 | 3,717,990 | 3,477,104 | 18,612,224 → 1,136 |

A single narrow row costs about eight nanoseconds more than the previous
implementation. At 16,384 rows the reusable encoder made two allocations
in place of 32,768 and measured 1.84× and 1.20× the previous throughput
at widths one and sixteen respectively. These inputs have constant row
size. Increasing a variable-width payload beyond the current capacity
can require a new allocation.

## Reading an event at a time

The [pull reader](proofs/owned-stream.md) borrows the stream for each
`next` call. In an earlier prototype, returning the owner and an event
together copied the remaining buffered reply on each extraction. For
2,048 single-integer rows in one packet that prototype allocated
63,912,508 bytes cumulatively. Keeping the owner in place reduced this
to 194,593 bytes. Neither figure measures peak resident memory.

The following release-build measurements compare one request per fresh
simulated TLS pair. Both APIs read the same packet, consume every cell
and check completion. Connection setup and the peer write are outside
the measured region. Reversing execution order gave the same allocation
counts in both observations of each delivery mode.

| Integer columns | Rows | Allocations per call for either API | Cumulative bytes per call for either API |
| ---: | ---: | ---: | ---: |
| 1 | 1 | 15 | 1,256 |
| 1 | 128 | 142 | 12,904 |
| 1 | 2,048 | 2,063 | 194,593 |
| 16 | 1 | 15 | 4,968 |
| 16 | 128 | 143 | 123,399 |

The [regression test](../mssql/fault/query_storage_tests.blood) compares
allocation count, bytes and copies against the callback API in the same
build. Absolute counts may vary with the compiler. These samples do not
measure network throughput or memory retained by a caller that keeps
every event.
