# Streaming reads across six SQL Server clients

Both Blood streaming APIs led on pooled throughput across all 53 workloads
in the [043b157c Linux x86-64 replay](../benchmarks/clients/results/0.0.30/paired/043b157c.md).
The callback median was **2.74×** and the pull median **1.54×** relative
to the faster Rust client per workload.

Pull led on throughput in both orders on 53 workloads. Callbacks did so
on 51 and reached twice every peer's throughput on 37. Requiring a
twofold lead on throughput, CPU per row, query p95 and peak process
memory in both orders left **34 of 53** for callbacks and **1 of 53**
for pull. The [two large binary workloads](../benchmarks/clients/results/0.0.30/paired/043b157c.md#large-binary-reads)
accounted for every loss. Rust mssql-rs used less CPU on both.

In the [two-round Linux ARM64 replay](../benchmarks/clients/results/0.0.30/paired/043b157c-arm64),
both APIs led on pooled throughput across all 53 workloads. Pull led on
all four measures in every pass on 51 workloads, callbacks on 52. Requiring
a twofold lead throughout left five pull and 34 callback workloads.

The [separate callback profile](../benchmarks/clients/results/0.0.30/profile/README.md)
recorded two or three fewer heap allocations and 23,992 to 55,968 fewer
bytes per query on every workload compared with [9e838c4f](../benchmarks/clients/results/0.0.30/paired/9e838c4f.md).

The [previous pair of replays](../benchmarks/clients/results/0.0.30/paired/repeated-53.md)
show how much the host can matter. With identical driver sources, callback
streaming reached 2× on 35 workloads across all four passes. These tests
include TLS, client validation and a loopback peer. SQL Server does no work
in the timed interval.

The [paired results](../benchmarks/clients/results/0.0.30/paired/README.md) include
each workload, the raw timings and instructions for both APIs.

The [allocation and CPU profiles](../benchmarks/clients/results/0.0.30/profile/README.md)
compare `859b496` and `addd2e0` on one Apple M4 Pro. Per query, `NCHAR` fell from
32,778 heap allocations to 11 and fragmented `NVARCHAR(MAX)` from 781 to 13.
[Buffer reuse on mixed text](../benchmarks/clients/results/0.0.30/profile/dcebdca.md) then
cut allocations per query from 1,034 to 11 and bytes from 366,760 to
27,124. The profiling build also retired up to 6.2% more instructions
on some scalar workloads. These are Blood runtime counters.
The Linux client replay measures
throughput against other drivers separately.

In a [previous 37-workload replay](../benchmarks/clients/results/0.0.30/paired/37-workloads.md),
both streaming APIs were fastest against other clients on **36 of 37
workloads**. Callback streaming reached a median **2.04×** the faster
Rust client and pull reached **1.43×**. In both test orders, callback
streaming reached 2× every measured competitor on **19 of 37** workloads.
Rust led on `VARBINARY(MAX)`.

An [earlier callback run](../benchmarks/clients/results/0.0.30/streaming/README.md)
led all 37 workloads with a median 2.90× over the faster Rust client.
Those jobs ran on different GitHub-hosted Linux x86-64 runners. The
variation matters when interpreting a single result.

In the initial runs, Blood 0.0.30 led on **32 of 37 workloads in all three Linux x86-64 runs**
of the [all-type baseline](../benchmarks/clients/results/0.0.30/README.md).
Blood beat the fastest supported Rust client in 197 of 222 individual
passes. Vector maintained a 2× lead in every order. The largest shortfalls
were Windows-1252 `VARCHAR` and legacy `TEXT`.

[Run the comparison](../benchmarks/clients/README.md#reproduce-the-comparison) · [Workloads](../benchmarks/clients/README.md#what-each-client-reads) · [Recorded results](../benchmarks/clients/results)

The same loopback peer replays TLS 1.3 responses. Every client sends a
request, decodes every field and checks the final result. SQL Server
execution, connection setup and warm-up are outside the timed interval.
Elapsed time includes TLS, scheduling, the application checks and any
waiting for the peer.

## Earlier four-workload results on Linux x86-64

### Six clients on [`15a8f1e`](https://github.com/culpritsql/blood-mssql/commit/15a8f1eca482fc90f4f33b43763f70354644650b)

These are millions of validated rows per second, averaged over the two
client orders in [this replay](https://github.com/culpritsql/blood-mssql/actions/runs/53167687360/job/164642363889).
Each pass times 25 queries. Blood also used the least client CPU per row
and had the lowest p95 query time in all eight passes.

| Client | Numeric | Nullable | Unicode | Mixed text |
| --- | ---: | ---: | ---: | ---: |
| Blood mssql | **7.89** | **6.64** | **1.54** | **2.33** |
| Rust mssql-rs | 6.23 | 5.94 | 0.92 | 2.08 |
| Rust Tiberius | 3.75 | 3.17 | 0.30 | 0.70 |
| .NET SqlClient | 5.44 | 5.67 | 0.31 | 0.70 |
| Go go-mssqldb | 1.74 | 1.63 | 0.26 | 0.76 |
| Node.js Tedious | 2.43 | 2.26 | 0.70 | 1.02 |

### Results across builds

Each pair shows Blood’s throughput relative to the fastest other client,
first in forward order and then in reverse. Rust mssql-rs was the closest
in all 72 passes. A negative percentage means it finished ahead of Blood.

| Revision | Numeric | Nullable | Unicode | Mixed text |
| --- | ---: | ---: | ---: | ---: |
| [`d2a7bf2`](https://github.com/culpritsql/blood-mssql/commit/d2a7bf2b45de1977d1a238fbfd6ad9a6699b98c0) | +20.6% / +21.0% | +23.4% / +23.3% | +73.0% / +70.1% | +16.9% / -2.8% |
| [`e7d056d`](https://github.com/culpritsql/blood-mssql/commit/e7d056dad54d98f788ecb23a92023bf7e6744468) | -6.4% / -4.7% | +1.9% / +7.1% | +67.2% / +40.8% | +23.0% / +28.1% |
| [`fcdb6f0`](https://github.com/culpritsql/blood-mssql/commit/fcdb6f05999ab227f11d06107df46d01fbac7608) | +24.3% / +30.0% | +24.6% / +24.8% | +38.2% / +29.3% | +23.2% / +3.6% |
| [`5893245`](https://github.com/culpritsql/blood-mssql/commit/5893245a9032b54e6082086c37be58302f17ca77) | +9.9% / +10.7% | +14.1% / +8.5% | +21.4% / +42.3% | +43.9% / +33.2% |
| [`5216d78`](https://github.com/culpritsql/blood-mssql/commit/5216d78455a320933e065d8b6227557fd02a572a) | +37.9% / +43.7% | +31.5% / +33.7% | +38.5% / +41.3% | +18.9% / +16.4% |
| [`87a3688`](https://github.com/culpritsql/blood-mssql/commit/87a368889f1deb30b5c1c677ef06df140852a893) | +55.8% / +47.6% | +47.4% / +46.1% | +46.4% / +56.4% | +17.5% / +24.1% |
| [`7c9783b`](https://github.com/culpritsql/blood-mssql/commit/7c9783b42450eaea8a276c2b472e7c524ee0caa6) | +42.0% / +44.8% | +34.4% / +43.4% | +66.7% / +66.1% | +28.9% / +27.0% |
| [`46cf5e7`](https://github.com/culpritsql/blood-mssql/commit/46cf5e7d20dde42bb61982e0c96dbf8e8e813e3d) | +37.6% / +41.0% | +38.6% / +40.7% | +41.4% / +40.7% | +22.3% / +21.6% |
| [`15a8f1e`](https://github.com/culpritsql/blood-mssql/commit/15a8f1eca482fc90f4f33b43763f70354644650b) | +28.0% / +25.3% | +12.3% / +11.2% | +63.6% / +72.0% | +13.2% / +10.7% |

The three counts below are the number of passes out of eight in which
Blood led that metric. A hosted runner can be faster or slower than
the previous one. Compare clients within a pass. These measurements
alone cannot tell us how much a code change improved throughput.

| Revision | Throughput | CPU per row | p95 time | Evidence |
| --- | ---: | ---: | ---: | --- |
| [`d2a7bf2`](https://github.com/culpritsql/blood-mssql/commit/d2a7bf2b45de1977d1a238fbfd6ad9a6699b98c0) | 7 | 7 | 7 | [Job 164556143447](https://github.com/culpritsql/blood-mssql/actions/runs/53140246310/job/164556143447) · [Both orders](../benchmarks/clients/results/x86-64/job-164556143447.txt) |
| [`e7d056d`](https://github.com/culpritsql/blood-mssql/commit/e7d056dad54d98f788ecb23a92023bf7e6744468) | 6 | 6 | 6 | [Job 164566507758](https://github.com/culpritsql/blood-mssql/actions/runs/53143547851/job/164566507758) · [Both orders](../benchmarks/clients/results/x86-64/job-164566507758.txt) |
| [`fcdb6f0`](https://github.com/culpritsql/blood-mssql/commit/fcdb6f05999ab227f11d06107df46d01fbac7608) | 8 | 8 | 8 | [Job 164570840655](https://github.com/culpritsql/blood-mssql/actions/runs/53144924559/job/164570840655) · [Both orders](../benchmarks/clients/results/x86-64/job-164570840655.txt) |
| [`5893245`](https://github.com/culpritsql/blood-mssql/commit/5893245a9032b54e6082086c37be58302f17ca77) | 8 | 8 | 8 | [Job 164580087466](https://github.com/culpritsql/blood-mssql/actions/runs/53147858116/job/164580087466) · [Both orders](../benchmarks/clients/results/x86-64/job-164580087466.txt) |
| [`5216d78`](https://github.com/culpritsql/blood-mssql/commit/5216d78455a320933e065d8b6227557fd02a572a) | 8 | 8 | 8 | [Job 164589746856](https://github.com/culpritsql/blood-mssql/actions/runs/53150944350/job/164589746856) · [Both orders](../benchmarks/clients/results/x86-64/job-164589746856.txt) |
| [`87a3688`](https://github.com/culpritsql/blood-mssql/commit/87a368889f1deb30b5c1c677ef06df140852a893) | 8 | 8 | 8 | [Job 164596987605](https://github.com/culpritsql/blood-mssql/actions/runs/53153246073/job/164596987605) · [Both orders](../benchmarks/clients/results/x86-64/job-164596987605.txt) |
| [`7c9783b`](https://github.com/culpritsql/blood-mssql/commit/7c9783b42450eaea8a276c2b472e7c524ee0caa6) | 8 | 8 | 8 | [Job 164608751707](https://github.com/culpritsql/blood-mssql/actions/runs/53156996377/job/164608751707) · [Both orders](../benchmarks/clients/results/x86-64/job-164608751707.txt) |
| [`46cf5e7`](https://github.com/culpritsql/blood-mssql/commit/46cf5e7d20dde42bb61982e0c96dbf8e8e813e3d) | 8 | 8 | 8 | [Job 164621759432](https://github.com/culpritsql/blood-mssql/actions/runs/53161145226/job/164621759432) · [Both orders](../benchmarks/clients/results/x86-64/job-164621759432.txt) |
| [`15a8f1e`](https://github.com/culpritsql/blood-mssql/commit/15a8f1eca482fc90f4f33b43763f70354644650b) | 8 | 8 | 8 | [Job 164642363889](https://github.com/culpritsql/blood-mssql/actions/runs/53167687360/job/164642363889) · [Both orders](../benchmarks/clients/results/x86-64/job-164642363889.txt) |

The four runs from `5216d78` through `46cf5e7` used identical driver
sources. Numeric throughput varied from 8.57M to 12.43M rows/s.
The next revision, `15a8f1e`, switched to a single pass for bounded
rows that fit in a packet. Its narrowest lead came on mixed text
at 10.7%. All nine replays passed the value and error checks.

The separate
[compiled proof job for `e7d056d`](https://github.com/culpritsql/blood-mssql/actions/runs/53143547851/job/164566508028)
rejected a renumbered LLVM layout for the bulk packet constructor.
The next build added an exact layout comparison. The
[proof job for `5216d78`](https://github.com/culpritsql/blood-mssql/actions/runs/53150944350/job/164589746841)
found a duplicate SAW binding. `87a3688` disambiguated the name and
extended the same scope check to focused proof runs. Its
[compiled proof job](https://github.com/culpritsql/blood-mssql/actions/runs/53153246073/job/164596987496)
then exposed a second issue in the transaction-stream checker.
`7c9783b` binds return types to the original stack allocations so that
the module can number those types differently in different builds.

### Earlier runs with the same driver sources

Each number is the median of six rates in millions of rows per second.
Each rate covers 25 queries in one run order. All three builds used
identical driver, workload and peer sources.

| Client | Numeric | Nullable | Unicode | Mixed text |
| --- | ---: | ---: | ---: | ---: |
| Blood mssql | **9.55** | **9.35** | **2.42** | **4.13** |
| Rust mssql-rs | 8.49 | 7.51 | 1.70 | 3.24 |
| Rust Tiberius | 5.15 | 4.39 | 0.68 | 1.28 |
| .NET SqlClient | 6.42 | 5.93 | 0.90 | 1.55 |
| Go go-mssqldb | 3.56 | 3.19 | 0.52 | 1.48 |
| Node.js Tedious | 4.91 | 4.44 | 1.45 | 2.29 |

Compare within a pass, since runner speed varies. The lead over mssql-rs
ranged from 3.8% to 13.1% for numeric rows, 8.3% to 28.6% for nullable
rows, 21.5% to 47.9% for Unicode and 5.5% to 31.3% for mixed text.
These are observed ranges across orders, without a statistical confidence
interval. The p95 is the 24th of 25 sorted durations in each pass.

| Build | Client replay | Measurements |
| --- | --- | --- |
| [`d3b1ccc`](https://github.com/culpritsql/blood-mssql/commit/d3b1ccc2c83ed07995bb7f147a1c88a7ebabbb23) | [Job 164524753508](https://github.com/culpritsql/blood-mssql/actions/runs/53130205201/job/164524753508) | [Both orders](../benchmarks/clients/results/x86-64/job-164524753508.txt) |
| [`8087b10`](https://github.com/culpritsql/blood-mssql/commit/8087b106491d2ac355c07528629a4fe644611570) | [Job 164535656932](https://github.com/culpritsql/blood-mssql/actions/runs/53133685770/job/164535656932) | [Both orders](../benchmarks/clients/results/x86-64/job-164535656932.txt) |
| [`e1c218e`](https://github.com/culpritsql/blood-mssql/commit/e1c218e9a063352832387ff4acc8b5bc46d9bdbf) | [Job 164539800936](https://github.com/culpritsql/blood-mssql/actions/runs/53135012350/job/164539800936) | [Both orders](../benchmarks/clients/results/x86-64/job-164539800936.txt) |

All three replay jobs passed. The first two builds separately failed a
compiled check of the raw fragment reader. The third updated its verifier
profile. The job extracts retain integer measurements and source tree IDs.
The hosted logs report the TLS version and omit the selected cipher suite.

## Linux ARM64 under load

### Fixed-width decoding on [`5216d78`](https://github.com/culpritsql/blood-mssql/commit/5216d78455a320933e065d8b6227557fd02a572a)

The [ARM64 replay](../benchmarks/clients/results/5216d78/run-1) used
the same driver as the two latest hosted builds. Docker limited the
Linux container to four CPUs and 8 GiB on an Apple M4 Pro. Both client
orders ran while other processes used the host. A single run under load
gives limited evidence about the size of the lead.

Each cell averages the two rates in millions of validated rows per second.

| Client | Numeric | Nullable | Unicode | Mixed text |
| --- | ---: | ---: | ---: | ---: |
| Blood mssql | **17.69** | **14.46** | **2.28** | **4.81** |
| Rust mssql-rs | 10.90 | 10.32 | 1.50 | 3.39 |
| Rust Tiberius | 5.36 | 4.44 | 0.41 | 0.94 |
| .NET SqlClient | 4.01 | 4.80 | 0.78 | 1.20 |
| Go go-mssqldb | 1.60 | 1.60 | 0.20 | 0.63 |
| Node.js Tedious | 4.72 | 3.66 | 1.11 | 2.13 |

Blood led all eight passes in throughput, CPU per row and p95.
It also had the lowest peak resident memory at 3.22–3.27 MiB. The
[1,200 timings](../benchmarks/clients/results/5216d78/run-1/client-samples.json)
cover 44,236,800 validated rows. All [48 negative controls](../benchmarks/clients/results/5216d78/run-1/client-controls.tsv)
rejected the altered value or late error.

### Previous driver build

The same [driver build](https://github.com/culpritsql/blood-mssql/commit/d3b1ccc2c83ed07995bb7f147a1c88a7ebabbb23)
ran twice in the ARM64 container on a busy machine.
[Run one](../benchmarks/clients/results/d3b1ccc/run-1) and
[run two](../benchmarks/clients/results/d3b1ccc/run-2) contain 2,400 timed
queries and 96 fault trials. Blood used the least client CPU per row in
15 of 16 passes and had the lowest peak resident memory in all 16.
It had the lowest p95 in 11. In the two throughput losses mssql-rs
was faster on Unicode and mixed text, once each. Other work was using
the host during both runs, so these timings cannot establish a speedup
over the earlier ARM64 measurements.

## Earlier measurements on Linux ARM64

On this Linux ARM64 host, Blood read **16.78 million numeric rows/s** and
**3.01 million Unicode rows/s**. It used the least client CPU per row on all
four workloads in both orders of two runs. Each client read identical TLS
1.3 replies over loopback. No SQL Server ran in the benchmark.

[Reproduce with Docker](../benchmarks/clients/README.md#reproduce-the-comparison) · [Workload definitions](../benchmarks/clients/README.md#what-each-client-reads) · [Raw reports](../benchmarks/clients/results/9e6bd9b)

### Validated rows per second

Millions of rows per second, higher is faster. Each result is the median
of four rates. Each rate divides all rows read by the elapsed time for
25 complete queries on an open connection.

| Client | Numeric | Nullable | Unicode | Mixed text |
| --- | ---: | ---: | ---: | ---: |
| Blood mssql | **16.78** | **16.04** | **3.01** | **4.82** |
| Rust mssql-rs | 13.29 | 13.27 | 1.93 | 4.07 |
| Rust Tiberius | 6.75 | 5.66 | 0.48 | 1.15 |
| .NET SqlClient | 7.52 | 4.01 | 1.03 | 1.57 |
| Go go-mssqldb | 1.91 | 1.89 | 0.24 | 0.79 |
| Node.js Tedious | 6.44 | 6.00 | 1.58 | 2.78 |

The closest client was mssql-rs. The smallest lead was on mixed text,
where the difference ranged from 14% to 19% across the four paired rates.
The numeric difference ranged from 20% to 48%. The range is a reminder
to check individual runs before drawing conclusions about small changes.

### CPU and memory

Process CPU in nanoseconds per row, lower is better. These medians include
driver work, TLS, system calls, runtime threads and application checks.
The peer runs separately. Its CPU is excluded, though waiting for it can
affect elapsed times. Peak resident memory ranges over all timed processes
for each client and includes runtime startup and warm-up.

| Client | Numeric | Nullable | Unicode | Mixed text | Peak RSS (MiB) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Blood mssql | **56.81** | **59.81** | **250.84** | **173.19** | 3.29–3.33 |
| Rust mssql-rs | 72.86 | 72.72 | 429.17 | 212.04 | 11.39–11.48 |
| Rust Tiberius | 145.41 | 173.85 | 1,983.50 | 839.74 | 7.75–7.80 |
| .NET SqlClient | 150.91 | 265.99 | 1,035.36 | 677.55 | 67.72–104.57 |
| Go go-mssqldb | 332.24 | 342.94 | 2,296.51 | 741.56 | 18.06–48.04 |
| Node.js Tedious | 165.31 | 181.93 | 810.78 | 406.99 | 102.36–138.36 |

### Query latency

Milliseconds per query, lower is better. Each cell is the median of
four p95 measurements. Each p95 is the 24th of 25 sorted durations.
Numeric and nullable queries return 65,536 rows. The text queries return
8,192 larger rows.

| Client | Numeric | Nullable | Unicode | Mixed text |
| --- | ---: | ---: | ---: | ---: |
| Blood mssql | **4.04** | **4.20** | **2.90** | **1.80** |
| Rust mssql-rs | 5.07 | 5.08 | 4.43 | 2.13 |
| Rust Tiberius | 9.88 | 11.83 | 17.34 | 7.38 |
| .NET SqlClient | 19.07 | 24.26 | 8.68 | 5.68 |
| Go go-mssqldb | 42.58 | 41.44 | 46.80 | 14.96 |
| Node.js Tedious | 11.48 | 11.97 | 6.09 | 3.59 |

## Earlier measurements on Linux x86-64

On GitHub-hosted Ubuntu runners the lead changed hands. The
[first replay](https://github.com/culpritsql/blood-mssql/actions/runs/53126608282/job/164513519239)
and [second replay](https://github.com/culpritsql/blood-mssql/actions/runs/53127871568/job/164517495800)
ran the same driver before and after the ARM64 documentation change.
They used the native runner toolchains and the same locked driver
dependencies. Keep these results separate from the container measurements.

| Client | Numeric | Nullable | Unicode | Mixed text |
| --- | ---: | ---: | ---: | ---: |
| Blood mssql | 6.43 | 6.30 | **1.92** | 3.00 |
| Rust mssql-rs | **7.22** | **6.89** | 1.38 | 2.87 |
| Rust Tiberius | 4.50 | 3.77 | 0.49 | 1.05 |
| .NET SqlClient | 4.79 | 4.74 | 0.63 | 1.10 |
| Go go-mssqldb | 2.66 | 2.51 | 0.39 | 1.12 |
| Node.js Tedious | 3.72 | 3.45 | 1.09 | 1.73 |

The table shows median millions of rows per second from the
[first job](../benchmarks/clients/results/x86-64/job-164513519239.txt) and
[second job](../benchmarks/clients/results/x86-64/job-164517495800.txt).
Each file contains the workload lines, integer measurements and source
tree from the job log. The native run logs TLS 1.3 without the negotiated
cipher suite. The hosted machines can differ in CPU model and background
load. Compare clients within each pass. In all four passes mssql-rs was
fastest on both numeric workloads and Blood was fastest on Unicode.
The drivers split mixed text two passes apiece.

## Reproduce and inspect the ARM64 runs

1. For the quieter run, check out [`9e6bd9b`](https://github.com/culpritsql/blood-mssql/commit/9e6bd9b4b0e785a8d9b0fab20bf2834cb246794f).
   `git rev-parse 'HEAD^{tree}'` should print
   `04396597dab3104335a2897db7abd1116da8df1d`. For the newer build, use
   [`d3b1ccc`](https://github.com/culpritsql/blood-mssql/commit/d3b1ccc2c83ed07995bb7f147a1c88a7ebabbb23)
   with tree `46c5aecec39f0bf67e899304d6a2f7a450b579b6`.
2. Run the [container instructions](../benchmarks/clients/README.md#reproduce-the-comparison)
   twice on an idle host. Each run starts a fresh process per workload,
   client and direction. It excludes login, probes and three warm-ups.
   Blood uses [`QueryStream.next_into`](../tests/live/row_delivery_tests.blood)
   and checks every field before reusing its event slot.
3. Compare the [first report](../benchmarks/clients/results/9e6bd9b/run-1)
   and [second report](../benchmarks/clients/results/9e6bd9b/run-2).
   Group `client-summary.tsv` by shape and driver across both runs.
   For each median, average the middle two of the four sorted values
   before rounding. Check `client-samples.json` for individual durations,
   message hashes, digests and TLS parameters.

Measured on 1 January 2027 on an Apple M4 Pro running Linux ARM64 via
OrbStack. Docker limited the lab to four CPUs and 8 GiB. Every client
used 8,000-byte TDS packets and TLS 1.3 with cipher suite `0x1301`.
Each report records the compiler and tool versions. Across 2,400 timed
queries, the clients validated 88,473,600 rows. All 96 fault trials
rejected a changed final value or a late server error.

These results describe sequential streaming reads on this host. They
cannot predict write performance, concurrent use, connection setup or
production latency. For measurements that include a real SQL Server,
see [live result delivery](row-performance.md).

## Measuring borrowed events

Run `blood run -- compare --visit --client blood --shape Numeric` from
`tools` to measure the synchronous `QueryStream.for_each` API. The flag
selects a single Blood delivery method for the entire run. It works with
`--types`, `--shape`, `--rounds` and the usual client selection. `compare`
and `profile` both default to `QueryStream.next_into`.

For allocation and CPU measurements, run
`blood run --frozen -- profile --types --visit` from `tools`. The
[profiling guide](../benchmarks/clients/README.md) explains how the
visitor accounts for completion and how to compare packet-aligned and chunked input.

The visitor borrows an event until its callback returns. It uses the same
field checks as the pull loop and accepts the observations only after
the stream completes successfully. The driver checks the deadline and
task cancellation on each refill and between groups of at most 32 events.

The `delivery.tsv` receipt records the API and whether it replaces or
supplements the default. Selecting a delivery method alone leaves the
`complete` marker unchanged. A client or shape selection still produces
`focused-complete`.

Look for `blood-visit` in the capability table, control receipts, samples
and summaries. The ratio tables use `blood_visit_elapsed_ns` and
`blood_visit_cpu_ns` for this mode. A separate pull run is required
to compare the two APIs. The two [recorded runs](../benchmarks/clients/results/0.0.30/streaming/README.md) include separate per-order tables.

For the live lab, add `--visit` to `live --measure-rows`. This retains
the original six cases and adds `Numeric.Visit` and `Unicode.Visit` in
both measurement orders.
