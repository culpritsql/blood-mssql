# Streaming across 53 workloads

[Commit 859b496](https://github.com/culpritsql/blood-mssql/tree/859b496ca466fdbf1e6ed7d939326d29a907db1f) · [GitHub replay job](https://github.com/culpritsql/blood-mssql/actions/runs/53229327783/job/164838394123) · [Raw samples](859b496/client-samples.json) · [Delivery order](859b496/client-paired-passes.tsv)

On this Linux x86-64 runner, Blood 0.0.30 callback streaming led **52 of 53**
workloads against the other clients. It delivered at least double the
throughput of every measured competitor in both test orders on **35 of 53**.
The median lead over the faster Rust client was 2.30×. Pull streaming
led 51 workloads with a median of 1.27× and cleared 2× twice on one.

The main exception was fragmented `VARBINARY(MAX)` (`BinaryPlp`). Here
callback streaming delivered 0.91× the pooled throughput of the faster
Rust client. Unfragmented `BinaryMax` was close at 1.04×. Pull streaming
also trailed on `SQL_VARIANT`. The two Blood APIs use the same competitor
measurements. The callback was 1.85× as fast as pull at the median,
but pull was faster on three workloads, including `Unicode`.

## Speed relative to each client

The median gives each shared workload equal weight. The last two columns
count workloads where Blood delivered at least twice the competitor's
throughput in **each** order. Unsupported pairs have no score.

| Client | Shared | Pull median | Callback median | Pull ≥2× twice | Callback ≥2× twice |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust mssql-rs | 53 | 1.27× | 2.31× | 1 | 35 |
| Rust Tiberius | 50 | 2.18× | 4.09× | 37 | 49 |
| .NET SqlClient | 53 | 3.86× | 7.28× | 47 | 50 |
| Go go-mssqldb | 50 | 2.86× | 5.23× | 46 | 48 |
| Node Tedious | 50 | 2.32× | 4.04× | 30 | 46 |

## Workload results

The first three numbers are millions of validated rows per second from
the total rows and elapsed time of 50 queries. Rust is the fastest
supported Rust client for the given workload. The last two columns
compare callback streaming with the fastest Rust client in each
25-query pass. The [exact pass results](859b496/client-rust-passes.tsv)
use unrounded times to decide the threshold.

| Workload | Pull | Callback | Rust | Pull / Rust | Callback / Rust | Forward | Reverse |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Numeric | 9.426 | 22.382 | 7.099 | 1.328× | 3.153× | 2.997× | 3.329× |
| Unicode | 1.945 | 1.773 | 1.194 | 1.629× | 1.484× | 1.365× | 1.607× |
| Nullable | 8.700 | 19.314 | 6.959 | 1.250× | 2.776× | 2.760× | 2.791× |
| MixedText | 3.486 | 3.926 | 2.470 | 1.411× | 1.590× | 1.614× | 1.564× |
| Bit | 9.575 | 21.372 | 7.221 | 1.326× | 2.960× | 2.689× | 3.294× |
| TinyInt | 9.425 | 22.646 | 7.155 | 1.317× | 3.165× | 3.206× | 3.125× |
| SmallInt | 9.367 | 22.950 | 7.210 | 1.299× | 3.183× | 3.227× | 3.140× |
| Int | 9.271 | 20.763 | 6.614 | 1.402× | 3.139× | 3.310× | 2.972× |
| BigInt | 9.148 | 20.581 | 6.754 | 1.354× | 3.047× | 3.259× | 2.852× |
| Real | 8.612 | 19.490 | 6.934 | 1.242× | 2.811× | 2.778× | 2.846× |
| Float | 8.295 | 19.124 | 6.969 | 1.190× | 2.744× | 2.700× | 2.788× |
| Decimal | 8.060 | 13.586 | 6.323 | 1.275× | 2.149× | 2.247× | 2.055× |
| Decimal38 | 7.663 | 13.371 | 6.383 | 1.201× | 2.095× | 2.117× | 2.073× |
| SmallMoney | 9.250 | 21.318 | 7.119 | 1.299× | 2.994× | 2.933× | 3.058× |
| Money | 9.053 | 21.314 | 6.560 | 1.380× | 3.249× | 3.014× | 3.488× |
| Date | 8.724 | 16.888 | 7.068 | 1.234× | 2.390× | 2.446× | 2.334× |
| Time | 8.684 | 16.087 | 6.966 | 1.247× | 2.310× | 2.232× | 2.395× |
| DateTime2 | 8.328 | 15.401 | 6.696 | 1.244× | 2.300× | 2.401× | 2.207× |
| DateTimeOffset | 7.934 | 14.567 | 6.539 | 1.213× | 2.228× | 2.145× | 2.315× |
| SmallDateTime | 8.423 | 17.464 | 6.998 | 1.204× | 2.495× | 2.426× | 2.572× |
| DateTime | 8.324 | 18.470 | 6.928 | 1.202× | 2.666× | 2.527× | 2.822× |
| Guid | 8.585 | 16.468 | 6.639 | 1.293× | 2.480× | 2.571× | 2.393× |
| Binary | 7.930 | 12.044 | 5.866 | 1.352× | 2.053× | 2.197× | 1.928× |
| VarBinary | 4.583 | 6.296 | 4.091 | 1.120× | 1.539× | 1.548× | 1.530× |
| VarChar | 2.697 | 3.104 | 2.091 | 1.290× | 1.484× | 1.493× | 1.475× |
| Utf8 | 3.429 | 4.224 | 2.659 | 1.290× | 1.588× | 1.702× | 1.476× |
| Variant | 5.373 | 7.081 | 5.454 | 0.985× | 1.298× | 1.296× | 1.301× |
| Udt | 4.799 | 6.279 | 2.816 | 1.704× | 2.230× | 2.181× | 2.281× |
| Json | 4.802 | 5.913 | 2.581 | 1.861× | 2.291× | 2.277× | 2.306× |
| Vector | 5.965 | 8.588 | 2.157 | 2.765× | 3.981× | 3.690× | 4.269× |
| LegacyText | 1.692 | 1.741 | 0.969 | 1.746× | 1.797× | 1.683× | 1.929× |
| NText | 1.565 | 1.692 | 0.947 | 1.654× | 1.787× | 1.759× | 1.816× |
| Image | 2.167 | 2.446 | 1.440 | 1.505× | 1.699× | 1.565× | 1.875× |
| Xml | 3.632 | 4.333 | 1.846 | 1.967× | 2.347× | 2.397× | 2.301× |
| BinaryMax | 0.107 | 0.100 | 0.097 | 1.103× | 1.035× | 1.017× | 1.053× |
| UnicodeMax | 0.095 | 0.101 | 0.049 | 1.936× | 2.059× | 1.918× | 2.207× |
| MixedRow | 2.693 | 2.838 | 2.114 | 1.274× | 1.343× | 1.424× | 1.270× |
| NullableBit | 8.357 | 17.384 | 7.200 | 1.161× | 2.414× | 2.444× | 2.386× |
| NullableTinyInt | 8.298 | 16.270 | 6.971 | 1.190× | 2.334× | 2.608× | 2.106× |
| NullableSmallInt | 8.301 | 16.738 | 6.930 | 1.198× | 2.415× | 2.443× | 2.387× |
| NullableInt | 8.163 | 17.022 | 7.075 | 1.154× | 2.406× | 2.384× | 2.429× |
| NullableBigInt | 8.113 | 16.227 | 6.522 | 1.244× | 2.488× | 2.705× | 2.283× |
| NullableReal | 7.926 | 15.514 | 6.843 | 1.158× | 2.267× | 2.296× | 2.238× |
| NullableFloat | 8.111 | 14.834 | 7.053 | 1.150× | 2.103× | 2.049× | 2.160× |
| NullableSmallMoney | 8.036 | 15.203 | 6.500 | 1.236× | 2.339× | 2.768× | 1.987× |
| NullableMoney | 8.089 | 16.468 | 6.913 | 1.170× | 2.382× | 2.259× | 2.518× |
| NullableSmallDateTime | 8.355 | 15.958 | 7.140 | 1.170× | 2.235× | 2.250× | 2.220× |
| NullableDateTime | 8.225 | 15.625 | 6.988 | 1.177× | 2.236× | 2.224× | 2.249× |
| Char | 4.726 | 5.918 | 3.530 | 1.339× | 1.677× | 1.672× | 1.681× |
| NChar | 3.452 | 4.206 | 3.188 | 1.083× | 1.319× | 1.282× | 1.355× |
| RowVersion | 9.093 | 15.214 | 6.287 | 1.446× | 2.420× | 2.318× | 2.531× |
| BinaryPlp | 0.089 | 0.090 | 0.100 | 0.897× | 0.908× | 0.830× | 1.018× |
| UnicodePlp | 0.099 | 0.088 | 0.051 | 1.962× | 1.731× | 1.862× | 1.617× |

## Scope and reproduction

One round covered 18,100 timed queries and 281,139,200 rows. All 724
wrong-value and late-error controls were rejected. Each process sent
requests over TLS 1.3 to a loopback replay peer. Timings include client
processing, validation and waiting for the peer. SQL Server, login and
warm-up were outside the measured interval. See the [tool versions](859b496/client-tools.tsv)
and [capability exclusions](859b496/client-capabilities.tsv).

This is a single round on one machine. The [earlier replay](37-workloads.md)
included 37 workloads on a different runner. The workload mix, driver
revision and hardware all affect the median. These runs cannot isolate
the effect of a specific change.

Use the [benchmark prerequisites](../../../README.md#native-runs). To run
the original comparison, check out 859b496 and run the first command
from `tools`. Use the second command from `tools` in a checkout containing
this archive to validate the saved data and reproduce the standings.

```sh
blood run --frozen -- compare --types --paired --reports ../.blood/evidence
blood run --frozen -- audit-replay --from ../benchmarks/clients/results/0.0.30/paired/859b496
```
