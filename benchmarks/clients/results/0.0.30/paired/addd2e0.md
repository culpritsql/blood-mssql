# Streaming across 53 workloads

[Commit addd2e0](https://github.com/culpritsql/blood-mssql/tree/addd2e05bcffa2d6cbe0d38a20536c574f3bc985) · [GitHub replay job](https://github.com/culpritsql/blood-mssql/actions/runs/53234879437/job/164856371589) · [Raw samples](addd2e0/client-samples.json) · [Delivery order](addd2e0/client-paired-passes.tsv)

On this Linux x86-64 runner, each Blood API led the other clients on
**52 of 53** workloads by pooled throughput and **51** in both orders.
Callback streaming delivered at least double the throughput of every
measured competitor in both test orders on **37 of 53**. Pull did so on one.

The exception was fragmented `VARBINARY(MAX)` (`BinaryPlp`). Here callback
streaming reached 0.848× the throughput of the faster Rust client in
the forward order, 1.045× in reverse and 0.944× pooled. The single-chunk
case (`BinaryMax`) also switched leaders with order.

The callback delivered 2.084× the pull throughput at the median.
Pull was faster on the two `NVARCHAR(MAX)` workloads. Both Blood methods
used the same competitor measurements.

## Speed relative to each client

The median gives each shared workload equal weight. The last two columns
count workloads where Blood delivered at least twice the competitor's
throughput in **each** order. Unsupported pairs have no score.

| Client | Shared | Pull median | Callback median | Pull ≥2× twice | Callback ≥2× twice |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust mssql-rs | 53 | 1.323× | 2.709× | 1 | 37 |
| Rust Tiberius | 50 | 2.353× | 4.786× | 46 | 50 |
| .NET SqlClient | 53 | 3.653× | 7.602× | 48 | 49 |
| Go go-mssqldb | 50 | 2.925× | 6.005× | 47 | 48 |
| Node Tedious | 50 | 2.072× | 3.979× | 26 | 48 |

## Workload results

The first three numbers are millions of validated rows per second from
the total rows and elapsed time of 50 queries. Rust is the fastest
supported Rust client for the given workload. The last two columns
compare callback streaming with the fastest Rust client in each
25-query pass. The [exact pass results](addd2e0/client-rust-passes.tsv)
use unrounded times to decide the threshold.

| Workload | Pull | Callback | Rust | Pull / Rust | Callback / Rust | Forward | Reverse |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Numeric | 10.845 | 25.715 | 7.223 | 1.502× | 3.560× | 3.584× | 3.538× |
| Unicode | 2.170 | 2.659 | 1.524 | 1.424× | 1.745× | 1.667× | 1.822× |
| Nullable | 9.978 | 22.502 | 6.930 | 1.440× | 3.247× | 3.293× | 3.202× |
| MixedText | 3.623 | 4.589 | 3.152 | 1.150× | 1.456× | 1.488× | 1.425× |
| Bit | 10.486 | 25.312 | 7.361 | 1.425× | 3.439× | 3.446× | 3.431× |
| TinyInt | 10.441 | 25.236 | 7.068 | 1.477× | 3.570× | 3.495× | 3.647× |
| SmallInt | 10.511 | 24.706 | 6.925 | 1.518× | 3.568× | 3.603× | 3.534× |
| Int | 10.139 | 23.726 | 7.151 | 1.418× | 3.318× | 3.299× | 3.337× |
| BigInt | 9.999 | 22.355 | 7.101 | 1.408× | 3.148× | 3.064× | 3.232× |
| Real | 9.697 | 20.570 | 6.996 | 1.386× | 2.940× | 2.977× | 2.905× |
| Float | 9.158 | 20.664 | 6.857 | 1.336× | 3.013× | 3.179× | 2.863× |
| Decimal | 8.479 | 17.307 | 6.387 | 1.327× | 2.710× | 2.752× | 2.669× |
| Decimal38 | 8.183 | 16.528 | 6.487 | 1.262× | 2.548× | 2.511× | 2.586× |
| SmallMoney | 10.066 | 24.346 | 6.945 | 1.449× | 3.506× | 3.585× | 3.430× |
| Money | 9.634 | 23.388 | 6.991 | 1.378× | 3.345× | 3.400× | 3.291× |
| Date | 8.974 | 19.585 | 7.236 | 1.240× | 2.707× | 2.573× | 2.847× |
| Time | 8.889 | 18.622 | 6.833 | 1.301× | 2.725× | 2.792× | 2.659× |
| DateTime2 | 8.690 | 18.354 | 6.822 | 1.274× | 2.690× | 2.754× | 2.628× |
| DateTimeOffset | 8.560 | 17.830 | 6.396 | 1.338× | 2.787× | 2.689× | 2.886× |
| SmallDateTime | 9.262 | 21.466 | 7.020 | 1.319× | 3.058× | 3.003× | 3.114× |
| DateTime | 9.122 | 21.273 | 6.894 | 1.323× | 3.086× | 3.069× | 3.103× |
| Guid | 8.975 | 18.704 | 6.825 | 1.315× | 2.740× | 2.664× | 2.820× |
| Binary | 7.868 | 14.557 | 6.096 | 1.291× | 2.388× | 2.301× | 2.478× |
| VarBinary | 5.243 | 7.471 | 4.818 | 1.088× | 1.551× | 1.452× | 1.658× |
| VarChar | 3.078 | 3.798 | 2.571 | 1.197× | 1.477× | 1.472× | 1.482× |
| Utf8 | 3.771 | 5.091 | 3.212 | 1.174× | 1.585× | 1.630× | 1.541× |
| Variant | 5.657 | 8.943 | 5.417 | 1.044× | 1.651× | 1.704× | 1.599× |
| Udt | 5.272 | 7.879 | 3.144 | 1.677× | 2.506× | 2.570× | 2.445× |
| Json | 5.115 | 7.749 | 2.954 | 1.731× | 2.623× | 2.604× | 2.642× |
| Vector | 6.647 | 10.810 | 2.982 | 2.229× | 3.625× | 3.612× | 3.639× |
| LegacyText | 1.875 | 1.976 | 1.140 | 1.646× | 1.734× | 1.704× | 1.764× |
| NText | 1.699 | 1.977 | 1.114 | 1.525× | 1.774× | 1.726× | 1.824× |
| Image | 2.648 | 3.341 | 1.838 | 1.441× | 1.818× | 1.849× | 1.786× |
| Xml | 4.027 | 5.456 | 2.401 | 1.677× | 2.272× | 2.454× | 2.112× |
| BinaryMax | 0.158 | 0.159 | 0.156 | 1.015× | 1.022× | 0.992× | 1.051× |
| UnicodeMax | 0.108 | 0.107 | 0.075 | 1.443× | 1.423× | 1.368× | 1.484× |
| MixedRow | 3.000 | 3.564 | 2.735 | 1.097× | 1.303× | 1.287× | 1.321× |
| NullableBit | 9.562 | 21.668 | 7.154 | 1.336× | 3.029× | 2.930× | 3.133× |
| NullableTinyInt | 9.297 | 20.782 | 7.211 | 1.289× | 2.882× | 2.842× | 2.922× |
| NullableSmallInt | 9.485 | 21.032 | 7.239 | 1.310× | 2.905× | 3.067× | 2.754× |
| NullableInt | 9.364 | 20.566 | 7.103 | 1.318× | 2.895× | 3.062× | 2.738× |
| NullableBigInt | 9.269 | 19.491 | 7.122 | 1.301× | 2.737× | 2.633× | 2.842× |
| NullableReal | 8.859 | 18.486 | 6.824 | 1.298× | 2.709× | 2.850× | 2.570× |
| NullableFloat | 8.629 | 18.326 | 7.131 | 1.210× | 2.570× | 2.560× | 2.580× |
| NullableSmallMoney | 9.592 | 20.150 | 7.156 | 1.340× | 2.816× | 2.748× | 2.883× |
| NullableMoney | 9.312 | 19.398 | 7.342 | 1.268× | 2.642× | 2.476× | 2.830× |
| NullableSmallDateTime | 8.784 | 18.673 | 6.703 | 1.310× | 2.786× | 2.724× | 2.846× |
| NullableDateTime | 8.824 | 17.811 | 6.783 | 1.301× | 2.626× | 2.763× | 2.491× |
| Char | 4.966 | 6.988 | 3.945 | 1.259× | 1.771× | 1.752× | 1.790× |
| NChar | 4.182 | 5.755 | 3.945 | 1.060× | 1.459× | 1.461× | 1.457× |
| RowVersion | 8.808 | 18.649 | 6.503 | 1.354× | 2.868× | 2.868× | 2.868× |
| BinaryPlp | 0.147 | 0.152 | 0.161 | 0.916× | 0.944× | 0.848× | 1.045× |
| UnicodePlp | 0.109 | 0.102 | 0.077 | 1.414× | 1.324× | 1.463× | 1.197× |

## Scope and reproduction

One round covered 18,100 timed queries and 281,139,200 rows. All 724
wrong-value and late-error controls were rejected. Each process sent
requests over TLS 1.3 to a loopback replay peer. Timings include client
processing, validation and waiting for the peer. SQL Server, login and
warm-up were outside the measured interval. See the [tool versions](addd2e0/client-tools.tsv)
and [capability exclusions](addd2e0/client-capabilities.tsv).

This is a single round on one machine. The [previous 53-workload replay](859b496.md)
used the same catalog on a different runner. The driver revision and
hardware both changed. Differences between these jobs cannot isolate
the effect of a specific change.

Use the [benchmark prerequisites](../../../README.md#native-runs). To run
the original comparison, check out addd2e0 and run the first command
from `tools`. Use the second command from `tools` in a checkout containing
this archive to validate the saved data and reproduce the standings.

```sh
blood run --frozen -- compare --types --paired --reports ../.blood/evidence
blood run --frozen -- audit-replay --from ../benchmarks/clients/results/0.0.30/paired/addd2e0
```
