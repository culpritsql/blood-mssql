# Live SQL Server results on 2872da30

On both hosts, one pooled query including reset took less than a millisecond
at the median. Opening a connection per query took about 55–56 ms. For row
delivery the two APIs that can reuse an event slot allocated 1,392 bytes per
numeric query and 1,784 per Unicode query. Throughput varied with the order
of the runs.

These [driver sources](https://github.com/culpritsql/blood-mssql/tree/2872da3067adc1f940d1b98d7288b3eef4bcfdb5)
ran against SQL Server Developer 17.0.5075.4 with Blood 0.0.30. Both labs
passed 97 live tests with the optional SQL dialect enabled. The measurements
used the native driver. Each lab confirmed encrypted TDS 8.0, the expected
database effects, no remaining application sessions and a clean teardown.

| Client | Environment | Measurements |
| --- | --- | --- |
| [Linux x86-64](https://github.com/culpritsql/blood-mssql/actions/runs/53310369170/job/165095934551) | GitHub-hosted Ubuntu runner with SQL Server in a local x86-64 container | [Reuse](linux-x86-64/pool-timings.tsv) · [Load](linux-x86-64/pool-load-timings.tsv) · [Rows](linux-x86-64/row-timings.tsv) |
| macOS ARM64 | Apple M4 Pro with the same x86-64 image under emulation, sharing the host with other verification jobs | [Reuse](macos-arm64/pool-timings.tsv) · [Load](macos-arm64/pool-load-timings.tsv) · [Rows](macos-arm64/row-timings.tsv) |

## Connection reuse

The [six workloads](../../../pool-performance.md#connection-reuse-workloads)
each have 25 measured samples. Each cell gives the median and p95 of a whole
sample in milliseconds. Scoped runs four RPCs with one checkout. Parallel
runs four tasks with one checkout each.

| Workload | Commands per sample | Linux median / p95 | macOS median / p95 |
| --- | ---: | ---: | ---: |
| Fresh | 1 | 54.940 / 56.485 | 56.370 / 60.407 |
| Direct | 1 | 0.153 / 0.206 | 0.265 / 0.376 |
| Pooled | 1 | 0.380 / 0.398 | 0.510 / 0.796 |
| Scoped | 4 | 0.841 / 0.922 | 1.333 / 1.864 |
| Parallel | 4 | 0.595 / 0.690 | 0.944 / 1.174 |
| Retire | 1 | 55.377 / 61.099 | 56.928 / 58.133 |

## Pool load

Each lab ran all [12 combinations](../../../pool-performance.md#pool-load-and-forced-saturation)
of capacity and callers. The client completed 1,125 measured commands and
observed 1,125 forced refusals while all slots were held. The concurrent
workload separately incurred 1,325 admission refusals on each host. Only
refused callers resubmitted. Each lab closed all 28 observed sockets.

At eight callers, increasing capacity reduced the number of resubmissions.
Each row covers 25 groups of eight commands. The throughput calculation
includes the retries.

| Slots | Admission refusals per host | Linux commands/s | macOS commands/s |
| ---: | ---: | ---: | ---: |
| 1 | 700 | 2,105 | 1,214 |
| 2 | 300 | 3,340 | 2,548 |
| 4 | 100 | 4,537 | 2,917 |

## Row delivery

Each lab checked 14,745,600 measured rows across 400 queries. Rates below
are rows per second, with the forward pass first and the reverse pass
second. Both passes include SQL Server execution, network delivery, full
value checks and completion. The cross-client replay uses a loopback
peer with fixed replies and excludes SQL Server execution.

The [row lab](../../../row-performance.md) calls the owning `Conn.stream`
interface **Callback** and the borrowed `QueryStream.for_each` interface
**Visit**. The [paired comparison](../../../client-performance.md)
calls the borrowed interface a callback. Pull uses `QueryStream.next_into`
in both reports.

| Workload | Interface | Linux forward / reverse | macOS forward / reverse |
| --- | --- | ---: | ---: |
| Numeric | Buffered | 3,444,379 / 3,594,378 | 3,739,440 / 3,787,756 |
| Numeric | Callback | 4,517,584 / 6,014,773 | 4,553,570 / 4,851,818 |
| Numeric | Pull | 5,994,143 / 5,891,708 | 4,597,342 / 4,904,353 |
| Numeric | Visit | 5,215,644 / 5,816,633 | 4,590,668 / 4,798,734 |
| Unicode | Buffered | 501,408 / 503,550 | 534,332 / 487,615 |
| Unicode | Callback | 539,890 / 506,561 | 579,590 / 545,389 |
| Unicode | Pull | 558,633 / 558,849 | 595,734 / 550,786 |
| Unicode | Visit | 551,895 / 544,677 | 591,901 / 555,244 |

Pull and Visit both made eight allocations per 65,536-row numeric query
and nine per 8,192-row Unicode query in each pass on each host. These
are allocation counters for the measuring thread. They exclude memory
already retained by the connection and the rest of the process.

## Recheck the samples

From `tools` with the locked dependencies available, run

```sh
blood run --frozen --offline -- audit-live --from ../docs/measurements/live/2872da30/linux-x86-64
blood run --frozen --offline -- audit-live --from ../docs/measurements/live/2872da30/macos-arm64
```

The [audit](../../../testing.md#live-sql-server) rebuilds the three tables
from each set of samples and checks the observer record. It checks internal
consistency. The CI job and local run supply the provenance. One short run
per host cannot isolate the effects of processor, operating system, server
emulation or background load.
