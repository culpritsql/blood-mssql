# How often did the lead hold?

Blood 0.0.30 callback streaming beat every measured competitor on **51 of 53**
workloads in all four passes. It was at least twice as fast on **35 of 53**.
Pull streaming won all four passes on **50 of 53** and reached 2× on **1 of 53**.
Each API is scored against the five external clients on the workloads they support.

Two GitHub-hosted Linux x86-64 jobs ran identical driver and benchmark
sources. The [only source difference](https://github.com/culpritsql/blood-mssql/compare/6b5d487...426f0a8)
was a name change in a proof. Each job measured the clients in two
opposite orders. Counts below use exact elapsed times before rounding.

| Job | Callback pooled wins | Both orders | Both ≥2× | Pull pooled wins | Both orders | Both ≥2× |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| A | 53 | 53 | 35 | 52 | 52 | 1 |
| B | 51 | 51 | 37 | 51 | 51 | 1 |

## Callback streaming

`QueryStream.for_each` runs the caller’s function for each event.
Median speedups over the faster Rust driver were 2.32× and 2.68×.

| Driver | Shared | Median A | Median B | Wins in all 4 | ≥2× in all 4 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust mssql-rs | 53 | 2.33× | 2.68× | 51 | 35 |
| Rust Tiberius | 50 | 4.15× | 4.77× | 50 | 50 |
| .NET SqlClient | 53 | 7.49× | 7.35× | 53 | 49 |
| Go go-mssqldb | 50 | 5.02× | 5.85× | 50 | 47 |
| Node Tedious | 50 | 3.88× | 3.94× | 50 | 45 |
| Faster Rust driver | 53 | 2.32× | 2.68× | 51 | 35 |
| Fastest competitor | 53 | 2.32× | 2.68× | 51 | 35 |

## Pull streaming

`QueryStream.next_into` lets the caller request one event at a time.
Median speedups over the faster Rust driver were 1.28× and 1.32×.

| Driver | Shared | Median A | Median B | Wins in all 4 | ≥2× in all 4 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust mssql-rs | 53 | 1.28× | 1.32× | 50 | 1 |
| Rust Tiberius | 50 | 2.22× | 2.34× | 50 | 35 |
| .NET SqlClient | 53 | 3.97× | 3.62× | 53 | 47 |
| Go go-mssqldb | 50 | 2.78× | 2.90× | 50 | 46 |
| Node Tedious | 50 | 2.21× | 2.07× | 50 | 25 |
| Faster Rust driver | 53 | 1.28× | 1.32× | 50 | 1 |
| Fastest competitor | 53 | 1.28× | 1.32× | 50 | 1 |

## Where the callback fell short

Large binary values changed the result. The callback’s throughput relative to
Rust mssql-rs was 1.104× and 0.906× for `BinaryMax`, then 1.060× and 0.912×
for `BinaryPlp` in jobs A and B respectively. `MixedText` led by about 45% on
both runners. That leaves a substantial gap to the 2× target.

**18 workloads fell below 2× in at least one pass.**

`Unicode`, `MixedText`, `Decimal38`, `Binary`, `VarBinary`, `VarChar`, `Utf8`, `Variant`, `LegacyText`, `NText`, `Image`, `BinaryMax`, `UnicodeMax`, `MixedRow`, `Char`, `NChar`, `BinaryPlp`, `UnicodePlp`.

## Throughput by workload

Rates are millions of validated rows per second, pooling the two orders
within each job. Peer means the fastest supported external driver for
that workload. The last two columns use the lowest callback speedup
across the four individual passes, choosing the fastest peer each time.

| Workload | Pull A | Callback A | Peer A | Pull B | Callback B | Peer B | Lowest | ≥2× |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| Numeric | 9.135 | 23.634 | 7.096 | 10.638 | 26.332 | 7.288 | 3.211× | yes |
| Unicode | 1.820 | 2.216 | 1.293 | 2.109 | 2.522 | 1.517 | 1.493× | no |
| Nullable | 8.706 | 17.930 | 6.992 | 9.885 | 22.675 | 6.839 | 2.558× | yes |
| MixedText | 3.179 | 3.752 | 2.590 | 3.663 | 4.572 | 3.154 | 1.422× | no |
| Bit | 9.732 | 23.579 | 7.138 | 10.562 | 25.676 | 7.229 | 3.276× | yes |
| TinyInt | 9.532 | 23.223 | 7.249 | 10.359 | 25.887 | 7.094 | 3.149× | yes |
| SmallInt | 9.381 | 22.378 | 7.176 | 10.276 | 24.587 | 7.014 | 3.040× | yes |
| Int | 9.279 | 21.330 | 6.885 | 10.451 | 24.933 | 6.872 | 3.072× | yes |
| BigInt | 9.010 | 20.829 | 7.026 | 9.717 | 23.838 | 6.911 | 2.869× | yes |
| Real | 8.517 | 19.405 | 7.208 | 9.592 | 21.989 | 6.946 | 2.521× | yes |
| Float | 8.393 | 17.481 | 7.050 | 9.135 | 20.165 | 7.052 | 2.478× | yes |
| Decimal | 7.963 | 13.993 | 6.437 | 8.636 | 18.002 | 6.611 | 2.117× | yes |
| Decimal38 | 7.869 | 12.721 | 6.500 | 8.142 | 16.498 | 6.488 | 1.926× | no |
| SmallMoney | 9.189 | 22.418 | 7.142 | 10.029 | 23.553 | 7.003 | 3.083× | yes |
| Money | 9.100 | 19.805 | 7.068 | 9.930 | 23.571 | 7.033 | 2.642× | yes |
| Date | 8.609 | 16.774 | 6.925 | 8.878 | 19.760 | 7.036 | 2.286× | yes |
| Time | 8.786 | 16.838 | 6.752 | 8.962 | 19.420 | 7.027 | 2.395× | yes |
| DateTime2 | 8.532 | 14.898 | 6.674 | 8.975 | 18.325 | 6.722 | 2.232× | yes |
| DateTimeOffset | 8.233 | 15.150 | 6.502 | 8.469 | 15.717 | 6.633 | 2.101× | yes |
| SmallDateTime | 8.432 | 20.091 | 7.060 | 9.165 | 21.268 | 7.198 | 2.791× | yes |
| DateTime | 8.386 | 18.092 | 7.082 | 9.397 | 19.947 | 7.142 | 2.503× | yes |
| Guid | 8.770 | 16.054 | 6.694 | 8.991 | 18.629 | 6.680 | 2.319× | yes |
| Binary | 7.716 | 12.195 | 5.751 | 7.921 | 14.883 | 6.261 | 1.980× | no |
| VarBinary | 5.103 | 6.473 | 3.966 | 5.397 | 7.871 | 4.742 | 1.511× | no |
| VarChar | 2.942 | 3.252 | 2.061 | 3.077 | 3.925 | 2.563 | 1.494× | no |
| Utf8 | 3.354 | 4.327 | 2.858 | 3.831 | 4.961 | 3.252 | 1.423× | no |
| Variant | 5.337 | 6.824 | 5.611 | 5.810 | 8.889 | 5.634 | 1.201× | no |
| Udt | 4.864 | 6.433 | 2.785 | 5.392 | 7.845 | 3.138 | 2.287× | yes |
| Json | 4.940 | 6.328 | 2.501 | 5.212 | 7.858 | 2.959 | 2.397× | yes |
| Vector | 6.268 | 9.392 | 2.346 | 6.371 | 10.611 | 2.981 | 3.506× | yes |
| LegacyText | 1.489 | 1.736 | 0.963 | 2.041 | 2.132 | 1.158 | 1.756× | no |
| NText | 1.524 | 1.636 | 0.895 | 1.702 | 1.930 | 1.142 | 1.618× | no |
| Image | 2.565 | 2.872 | 1.599 | 2.668 | 3.424 | 1.863 | 1.762× | no |
| Xml | 3.578 | 4.298 | 1.905 | 3.808 | 5.398 | 2.274 | 2.212× | yes |
| BinaryMax | 0.109 | 0.110 | 0.100 | 0.159 | 0.148 | 0.164 | 0.887× | no |
| UnicodeMax | 0.102 | 0.089 | 0.052 | 0.112 | 0.100 | 0.080 | 1.186× | no |
| MixedRow | 2.691 | 2.925 | 2.163 | 2.878 | 3.571 | 2.680 | 1.265× | no |
| NullableBit | 8.305 | 17.122 | 7.074 | 9.451 | 21.428 | 7.174 | 2.391× | yes |
| NullableTinyInt | 8.302 | 17.697 | 7.108 | 9.569 | 21.320 | 7.470 | 2.426× | yes |
| NullableSmallInt | 8.253 | 16.741 | 7.130 | 9.382 | 20.229 | 7.247 | 2.281× | yes |
| NullableInt | 8.208 | 16.822 | 7.064 | 9.362 | 19.392 | 7.078 | 2.353× | yes |
| NullableBigInt | 8.135 | 16.203 | 6.977 | 9.076 | 19.224 | 6.994 | 2.247× | yes |
| NullableReal | 8.312 | 15.791 | 7.069 | 8.600 | 18.211 | 6.966 | 2.155× | yes |
| NullableFloat | 8.122 | 15.386 | 6.873 | 8.762 | 18.068 | 7.204 | 2.178× | yes |
| NullableSmallMoney | 8.211 | 16.992 | 6.401 | 9.442 | 20.401 | 7.172 | 2.407× | yes |
| NullableMoney | 8.255 | 16.906 | 7.100 | 9.154 | 19.257 | 7.181 | 2.365× | yes |
| NullableSmallDateTime | 8.186 | 15.582 | 7.155 | 8.784 | 18.784 | 7.019 | 2.095× | yes |
| NullableDateTime | 8.238 | 15.435 | 6.976 | 8.885 | 16.890 | 6.979 | 2.150× | yes |
| Char | 4.677 | 5.852 | 3.383 | 4.858 | 7.080 | 4.010 | 1.664× | no |
| NChar | 4.104 | 5.035 | 3.261 | 4.140 | 5.730 | 4.032 | 1.413× | no |
| RowVersion | 8.930 | 15.615 | 6.360 | 9.276 | 18.855 | 6.850 | 2.345× | yes |
| BinaryPlp | 0.108 | 0.105 | 0.099 | 0.155 | 0.157 | 0.172 | 0.899× | no |
| UnicodePlp | 0.097 | 0.078 | 0.051 | 0.105 | 0.104 | 0.078 | 1.223× | no |

## Interpreting the numbers

Each process ran 25 timed queries. The two jobs cover 36,200 timed
queries, 562,278,400 rows and 1,448 rejected replies across the two Blood
APIs and five other drivers. Each supported pair had a wrong-value and
a late-error control in each job. [Unsupported pairs](6b5d487/client-capabilities.tsv)
contribute neither wins nor losses.

A speedup divides competitor elapsed time by Blood elapsed time for
the same validated rows. Each median weights the shared workloads equally.
Winning requires strictly less time. Reaching 2× requires taking at most
half the competitor’s time. A pooled lead can hide a slower pass.

The clients used the same loopback TDS peer and TLS 1.3. Timings include
client processing, validation and waiting for the peer. SQL Server, login
and warm-up were outside the timed interval. Two jobs cannot predict
performance on another host, under concurrency or on a live server.

## Inspect or repeat

| Job | Source | GitHub | Raw timings | Rejections | Schedule | Versions |
| --- | --- | --- | --- | --- | --- | --- |
| A | [6b5d487](https://github.com/culpritsql/blood-mssql/tree/6b5d4872a90d3f43edde4cce0bb5fbd02f45606b) | [Job](https://github.com/culpritsql/blood-mssql/actions/runs/53240835626/job/164875468048) | [Samples](6b5d487/client-samples.json) | [Controls](6b5d487/client-controls.tsv) | [Order](6b5d487/client-paired-passes.tsv) | [Tools](6b5d487/client-tools.tsv) |
| B | [426f0a8](https://github.com/culpritsql/blood-mssql/tree/426f0a8d815787dd1835964d3f6c755f0f9bc64f) | [Job](https://github.com/culpritsql/blood-mssql/actions/runs/53241994815/job/164879217309) | [Samples](426f0a8/client-samples.json) | [Controls](426f0a8/client-controls.tsv) | [Order](426f0a8/client-paired-passes.tsv) | [Tools](426f0a8/client-tools.tsv) |

Use the [benchmark prerequisites](../../../README.md#native-runs). From
`tools` in a checkout with this archive, verify each recording with

```sh
blood run --frozen -- audit-replay --from ../benchmarks/clients/results/0.0.30/paired/6b5d487
blood run --frozen -- audit-replay --from ../benchmarks/clients/results/0.0.30/paired/426f0a8
```

To collect a fresh measurement, check out either source revision and run
the comparison from `tools`.

```sh
blood run --frozen -- compare --types --paired --reports ../.blood/evidence
```
