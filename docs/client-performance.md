# Streaming reads across six SQL Server clients

On this Linux ARM64 host, Blood read **16.78 million numeric rows/s** and
**3.01 million Unicode rows/s**. It used the least client CPU per row on all
four workloads in both orders of two runs. Each client read identical TLS
1.3 replies over loopback. No SQL Server ran in the benchmark.

[Reproduce with Docker](../benchmarks/clients/README.md#reproduce-the-comparison) · [Workload definitions](../benchmarks/clients/README.md#what-each-client-reads) · [Raw reports](../benchmarks/clients/results/9e6bd9b)

## Validated rows per second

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

## CPU and memory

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

## Query latency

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

## Cross-check on Linux x86-64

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

## Reproduce and inspect

1. Check out [`9e6bd9b`](https://github.com/culpritsql/blood-mssql/commit/9e6bd9b4b0e785a8d9b0fab20bf2834cb246794f).
   `git rev-parse 'HEAD^{tree}'` should print
   `04396597dab3104335a2897db7abd1116da8df1d`.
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
