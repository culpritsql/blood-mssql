# Streaming across six clients · Blood 0.0.30

[Reproduce](../../../README.md#reproduce-the-comparison) · [Workloads](../../../README.md#what-each-client-reads) · [Initial baseline](../README.md)

On Linux x86-64 at [`413255d`](https://github.com/culpritsql/blood-mssql/commit/413255d987d1d97a67a99ccfecb5dfb4389c9603),
**`QueryStream.for_each` led all 37 workloads in both orders**. It was
at least twice as fast as the faster supported Rust client in both
orders on 24 workloads. The closest result was `VARBINARY(MAX)` at
1.09× throughput and 0.93× CPU efficiency. Pull streaming led on 36
workloads and trailed on `VARBINARY(MAX)`.

Each job ran on a separate GitHub-hosted machine. Compare drivers within
a job. Dividing results across jobs mixes the API change with differences
in hardware and load. A single job per delivery method cannot establish
a stable lead across environments.

## Against each client

The median gives each shared workload one vote. The 2× columns count
workloads for which **both** orders independently cleared 2×. Unsupported
pairs are excluded. [Capabilities](413255d-visit/client-capabilities.tsv)
and [tool versions](413255d-visit/client-tools.tsv) are recorded per job.

| Driver | Shared | Pull median | Pull ≥2× | Callback median | Callback ≥2× |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust mssql-rs | 37 | 1.63× | 1 | 2.90× | 24 |
| Rust Tiberius | 34 | 3.00× | 34 | 5.23× | 34 |
| .NET SqlClient | 37 | 4.37× | 33 | 7.30× | 35 |
| Go go-mssqldb | 34 | 4.14× | 33 | 6.27× | 32 |
| Node Tedious | 34 | 2.79× | 26 | 4.43× | 33 |

## Against the fastest supported Rust client

Each run used a TLS 1.3 loopback peer without SQL Server. A job measured
170,956,800 rows across 10,650 timed queries after checking 426 invalid
replies. Each of the 213 supported workload and driver pairs processed
25 timed requests per order. The peer, transport, driver, application
checks and scheduling all contribute to elapsed time.

| Job | API | Median | Throughput wins | ≥2× both orders | Evidence |
| --- | --- | ---: | ---: | ---: | --- |
| [`1c29e97`](https://github.com/culpritsql/blood-mssql/actions/runs/53204981379/job/164760463115) | Pull | 1.46× | 35/37 | 1/37 | [Samples](1c29e97-pull/client-samples.json) · [Per order](1c29e97-pull/client-rust-passes.tsv) |
| [`da29a31`](https://github.com/culpritsql/blood-mssql/actions/runs/53211263635/job/164780427606) | Pull | 1.44× | 37/37 | 1/37 | [Samples](da29a31-pull/client-samples.json) · [Per order](da29a31-pull/client-rust-passes.tsv) |
| [`413255d`](https://github.com/culpritsql/blood-mssql/actions/runs/53214419710/job/164790440290) | Pull | 1.63× | 36/37 | 1/37 | [Samples](413255d-pull/client-samples.json) · [Per order](413255d-pull/client-rust-passes.tsv) |
| [`413255d`](https://github.com/culpritsql/blood-mssql/actions/runs/53214419710/job/164790440324) | Callback | 2.90× | 37/37 | 24/37 | [Samples](413255d-visit/client-samples.json) · [Per order](413255d-visit/client-rust-passes.tsv) |

The next table uses only `413255d`. Pooled speedup divides total Rust
elapsed time by total Blood elapsed time over equal row counts. The
lower of the forward and reverse speedups is the **minimum**. CPU
efficiency uses total process CPU time in the same direction, so a value
above 1 means Blood used less CPU. Thresholds use the unrounded samples.

| Workload | Pull pooled | Pull minimum | Callback pooled | Callback minimum | Callback CPU |
| --- | ---: | ---: | ---: | ---: | ---: |
| Numeric | 1.84× | 1.82× | 3.96× | 3.85× | 4.00× |
| Unicode | 1.34× | 1.33× | 1.65× | 1.56× | 1.68× |
| Nullable | 1.76× | 1.73× | 3.57× | 3.46× | 3.59× |
| MixedText | 1.21× | 1.17× | 1.59× | 1.56× | 1.60× |
| Bit | 1.83× | 1.82× | 3.94× | 3.79× | 4.02× |
| TinyInt | 1.79× | 1.78× | 3.78× | 3.67× | 3.84× |
| SmallInt | 1.79× | 1.78× | 3.75× | 3.61× | 3.81× |
| Int | 1.83× | 1.77× | 3.72× | 3.67× | 3.77× |
| BigInt | 1.80× | 1.77× | 3.72× | 3.69× | 3.76× |
| Real | 1.64× | 1.62× | 3.03× | 2.84× | 3.17× |
| Float | 1.62× | 1.58× | 3.06× | 3.05× | 3.10× |
| Decimal | 1.62× | 1.59× | 2.84× | 2.82× | 2.86× |
| Decimal38 | 1.54× | 1.53× | 2.45× | 2.34× | 2.47× |
| SmallMoney | 1.78× | 1.75× | 3.70× | 3.61× | 3.75× |
| Money | 1.80× | 1.79× | 3.36× | 3.18× | 3.40× |
| Date | 1.62× | 1.62× | 2.94× | 2.85× | 2.97× |
| Time | 1.59× | 1.59× | 2.90× | 2.87× | 2.94× |
| DateTime2 | 1.64× | 1.63× | 2.90× | 2.88× | 2.92× |
| DateTimeOffset | 1.59× | 1.56× | 2.93× | 2.89× | 2.97× |
| SmallDateTime | 1.63× | 1.63× | 3.11× | 3.02× | 3.15× |
| DateTime | 1.65× | 1.62× | 2.95× | 2.85× | 2.98× |
| Guid | 1.67× | 1.66× | 2.89× | 2.72× | 2.92× |
| Binary | 1.16× | 1.14× | 1.88× | 1.86× | 1.90× |
| VarBinary | 1.11× | 1.09× | 1.52× | 1.47× | 1.52× |
| VarChar | 1.25× | 1.21× | 1.49× | 1.47× | 1.49× |
| Utf8 | 1.24× | 1.18× | 1.53× | 1.40× | 1.53× |
| Variant | 1.19× | 1.17× | 1.56× | 1.44× | 1.58× |
| Udt | 1.88× | 1.86× | 2.76× | 2.72× | 2.77× |
| Json | 1.94× | 1.94× | 2.94× | 2.92× | 2.96× |
| Vector | 2.85× | 2.76× | 4.37× | 4.20× | 4.41× |
| LegacyText | 1.75× | 1.69× | 1.90× | 1.87× | 1.90× |
| NText | 1.48× | 1.46× | 1.97× | 1.86× | 2.04× |
| Image | 1.32× | 1.20× | 1.36× | 1.30× | 1.42× |
| Xml | 1.90× | 1.85× | 2.42× | 2.30× | 2.45× |
| BinaryMax | 0.87× | 0.81× | 1.09× | 1.04× | 0.93× |
| UnicodeMax | 1.46× | 1.46× | 1.97× | 1.86× | 2.01× |
| MixedRow | 1.07× | 1.06× | 1.36× | 1.36× | 1.36× |

## Check the archived measurements

From the repository root with Blood 0.0.30 and the locked dependencies
installed, run the following for the callback job.

```sh
cd tools
blood run --frozen --offline -- audit-replay --from ../benchmarks/clients/results/0.0.30/streaming/413255d-visit
```

Use `413255d-pull`, `da29a31-pull` or `1c29e97-pull` for the other jobs.
The audit checks internal consistency and reconstructs the recorded TSV
summaries. It cannot authenticate the source of a report. Use the job links
above to inspect provenance. Earlier baseline jobs predate the separate
per-order Rust tables and use their original reporting format.
