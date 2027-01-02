# Streaming across 53 workloads

[Commit dcebdca](https://github.com/culpritsql/blood-mssql/tree/dcebdcab9ca423d41c2f0285d1f2688a697436d4) · [GitHub replay job](https://github.com/culpritsql/blood-mssql/actions/runs/53247672632/job/164897423889) · [Raw samples](dcebdca/client-samples.json) · [Delivery order](dcebdca/client-paired-passes.tsv)

On this Linux x86-64 runner, callback streaming delivered at least
**twice the throughput of every measured peer on 38 of 53 workloads**
in both orders. It led in both orders on 52 workloads. Pull streaming
led in both orders on 51 workloads and reached 2× on one, `VECTOR`.
Both APIs led all 53 when pooling the two passes.

The closest results came from large binary fields. With one chunk per
`VARBINARY(MAX)` value, callback streaming reached 0.934× the throughput
of Rust mssql-rs in the forward pass and 1.223× in reverse. With
fragmented values it led by just 0.4% in the forward pass. Changing the
order can change the winner, even on one machine.

The median callback speedup over pull was 2.104×. Both APIs read and
validate the same data. The callback was faster on 52 workloads by pooled
throughput. Pull was faster on `BinaryMax`.

## Speed relative to each client

The median gives each shared workload equal weight. The last two columns
count workloads where Blood delivered at least twice the competitor's
throughput in **each** order. Unsupported pairs have no score.

| Client | Shared | Pull median | Callback median | Pull ≥2× twice | Callback ≥2× twice |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust mssql-rs | 53 | 1.408× | 2.794× | 1 | 38 |
| Rust Tiberius | 50 | 2.527× | 5.232× | 49 | 50 |
| .NET SqlClient | 53 | 3.658× | 7.639× | 48 | 49 |
| Go go-mssqldb | 50 | 2.741× | 5.779× | 47 | 48 |
| Node Tedious | 50 | 1.950× | 3.942× | 22 | 47 |

## Workload results

The first three numbers are millions of validated rows per second from
the total rows and elapsed time of 50 queries. Rust is the fastest
supported Rust client for the given workload. The last two columns
compare callback streaming with the fastest Rust client in each
25-query pass. The [exact pass results](dcebdca/client-rust-passes.tsv)
use unrounded times to decide the threshold.

| Workload | Pull | Callback | Rust | Pull / Rust | Callback / Rust | Forward | Reverse |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Numeric | 13.351 | 36.152 | 8.317 | 1.605× | 4.347× | 4.185× | 4.525× |
| Unicode | 2.602 | 2.985 | 1.712 | 1.520× | 1.744× | 1.808× | 1.676× |
| Nullable | 11.853 | 28.590 | 7.650 | 1.549× | 3.737× | 3.838× | 3.639× |
| MixedText | 4.165 | 4.942 | 3.410 | 1.221× | 1.449× | 1.486× | 1.414× |
| Bit | 13.264 | 34.108 | 8.362 | 1.586× | 4.079× | 3.932× | 4.235× |
| TinyInt | 13.253 | 32.927 | 8.543 | 1.551× | 3.854× | 3.922× | 3.789× |
| SmallInt | 12.863 | 31.829 | 8.338 | 1.543× | 3.817× | 3.824× | 3.811× |
| Int | 12.938 | 31.387 | 8.314 | 1.556× | 3.775× | 3.736× | 3.815× |
| BigInt | 12.450 | 30.501 | 8.373 | 1.487× | 3.643× | 3.700× | 3.588× |
| Real | 11.677 | 26.261 | 8.184 | 1.427× | 3.209× | 3.142× | 3.274× |
| Float | 11.519 | 25.410 | 8.247 | 1.397× | 3.081× | 3.057× | 3.104× |
| Decimal | 10.001 | 18.840 | 7.404 | 1.351× | 2.545× | 2.764× | 2.346× |
| Decimal38 | 9.432 | 18.164 | 7.644 | 1.234× | 2.376× | 2.332× | 2.419× |
| SmallMoney | 12.675 | 31.351 | 8.144 | 1.556× | 3.850× | 4.044× | 3.677× |
| Money | 12.184 | 28.726 | 8.224 | 1.482× | 3.493× | 3.722× | 3.295× |
| Date | 10.998 | 23.615 | 8.318 | 1.322× | 2.839× | 2.762× | 2.917× |
| Time | 10.735 | 22.927 | 8.451 | 1.270× | 2.713× | 2.669× | 2.757× |
| DateTime2 | 10.758 | 21.443 | 7.876 | 1.366× | 2.722× | 2.985× | 2.489× |
| DateTimeOffset | 10.267 | 21.740 | 7.883 | 1.302× | 2.758× | 2.735× | 2.779× |
| SmallDateTime | 12.279 | 27.975 | 8.238 | 1.491× | 3.396× | 3.450× | 3.345× |
| DateTime | 11.638 | 26.772 | 8.266 | 1.408× | 3.239× | 3.263× | 3.215× |
| Guid | 10.460 | 22.945 | 7.996 | 1.308× | 2.869× | 2.900× | 2.840× |
| Binary | 9.496 | 16.866 | 7.035 | 1.350× | 2.397× | 2.675× | 2.164× |
| VarBinary | 6.062 | 8.645 | 5.146 | 1.178× | 1.680× | 1.593× | 1.766× |
| VarChar | 4.182 | 4.972 | 2.891 | 1.447× | 1.720× | 1.770× | 1.671× |
| Utf8 | 4.603 | 6.072 | 3.631 | 1.268× | 1.672× | 1.597× | 1.743× |
| Variant | 7.219 | 11.115 | 6.673 | 1.082× | 1.666× | 1.680× | 1.652× |
| Udt | 6.734 | 8.954 | 3.559 | 1.892× | 2.516× | 2.580× | 2.455× |
| Json | 6.633 | 9.265 | 3.399 | 1.951× | 2.725× | 2.561× | 2.901× |
| Vector | 8.254 | 14.001 | 3.053 | 2.703× | 4.585× | 4.738× | 4.442× |
| LegacyText | 2.272 | 2.634 | 1.147 | 1.982× | 2.297× | 2.316× | 2.279× |
| NText | 1.999 | 2.526 | 1.242 | 1.609× | 2.033× | 1.905× | 2.158× |
| Image | 3.180 | 3.398 | 2.236 | 1.422× | 1.520× | 1.713× | 1.374× |
| Xml | 4.741 | 6.596 | 2.654 | 1.787× | 2.485× | 2.593× | 2.383× |
| BinaryMax | 0.132 | 0.130 | 0.121 | 1.089× | 1.070× | 0.934× | 1.223× |
| UnicodeMax | 0.131 | 0.132 | 0.068 | 1.916× | 1.930× | 1.969× | 1.891× |
| MixedRow | 3.563 | 4.136 | 2.863 | 1.245× | 1.445× | 1.485× | 1.411× |
| NullableBit | 11.545 | 25.818 | 8.196 | 1.409× | 3.150× | 3.105× | 3.195× |
| NullableTinyInt | 11.448 | 24.887 | 8.186 | 1.398× | 3.040× | 2.914× | 3.171× |
| NullableSmallInt | 11.315 | 24.654 | 8.403 | 1.346× | 2.934× | 2.803× | 3.068× |
| NullableInt | 11.376 | 25.461 | 7.966 | 1.428× | 3.196× | 3.117× | 3.274× |
| NullableBigInt | 11.144 | 24.503 | 8.302 | 1.342× | 2.951× | 2.861× | 3.043× |
| NullableReal | 10.895 | 22.827 | 8.171 | 1.333× | 2.794× | 2.889× | 2.704× |
| NullableFloat | 10.642 | 21.738 | 8.277 | 1.286× | 2.626× | 2.622× | 2.630× |
| NullableSmallMoney | 10.795 | 25.432 | 8.063 | 1.339× | 3.154× | 3.151× | 3.158× |
| NullableMoney | 10.882 | 24.440 | 8.250 | 1.319× | 2.963× | 3.079× | 2.856× |
| NullableSmallDateTime | 10.384 | 23.159 | 7.024 | 1.478× | 3.297× | 3.679× | 2.887× |
| NullableDateTime | 10.671 | 23.145 | 8.124 | 1.314× | 2.849× | 2.895× | 2.804× |
| Char | 6.182 | 8.861 | 4.519 | 1.368× | 1.961× | 1.906× | 2.020× |
| NChar | 5.247 | 7.150 | 4.353 | 1.205× | 1.643× | 1.665× | 1.621× |
| RowVersion | 10.757 | 22.631 | 7.622 | 1.411× | 2.969× | 2.953× | 2.986× |
| BinaryPlp | 0.135 | 0.137 | 0.133 | 1.014× | 1.027× | 1.004× | 1.051× |
| UnicodePlp | 0.110 | 0.118 | 0.063 | 1.742× | 1.871× | 1.763× | 1.990× |

## Scope and reproduction

One round covered 18,100 timed queries and 281,139,200 rows. All 724
wrong-value and late-error controls were rejected. Each process sent
requests over TLS 1.3 to a loopback replay peer. Timings include client
processing, validation and waiting for the peer. SQL Server, login and
warm-up were outside the measured interval. See the [tool versions](dcebdca/client-tools.tsv)
and [capability exclusions](dcebdca/client-capabilities.tsv).

This is a single round on one machine. The [previous two jobs](repeated-53.md) used the same
catalog. The driver revision and host changed, so these results cannot
isolate the effect of a specific code change.

Use the [benchmark prerequisites](../../../README.md#native-runs). To run
the original comparison, check out dcebdca and run the first command
from `tools`. Use the second command from `tools` in a checkout containing
this archive to validate the saved data and reproduce the standings.

```sh
blood run --frozen -- compare --types --paired --reports ../.blood/evidence
blood run --frozen -- audit-replay --from ../benchmarks/clients/results/0.0.30/paired/dcebdca
```
