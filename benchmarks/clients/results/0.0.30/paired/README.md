# Streaming APIs on the same host

[Commit 7e09089](https://github.com/culpritsql/blood-mssql/tree/7e09089193458c14a2efd6d6be4d658893583714) · [GitHub replay job](https://github.com/culpritsql/blood-mssql/actions/runs/53224714627/job/164823454861) · [Raw samples](7e09089/client-samples.json) · [Delivery order](7e09089/client-paired-passes.tsv)

Both Blood 0.0.30 APIs led 36 of 37 workloads against the other clients on
this Linux x86-64 runner. `VARBINARY(MAX)` was the exception. Callback
streaming reached 2× every measured competitor in both orders on 19
workloads. Pull streaming did so on one. Callback throughput was 1.45×
pull at the median across workloads.

## Speed relative to each client

The median gives each shared workload equal weight. The last two columns
count workloads where Blood delivered at least twice the competitor's
throughput in **each** order. Unsupported pairs have no score.

| Client | Shared | Pull median | Callback median | Pull ≥2× twice | Callback ≥2× twice |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust mssql-rs | 37 | 1.43× | 2.04× | 1 | 19 |
| Rust Tiberius | 34 | 2.44× | 3.81× | 31 | 33 |
| .NET SqlClient | 37 | 4.52× | 6.19× | 36 | 36 |
| Go go-mssqldb | 34 | 4.05× | 6.26× | 33 | 33 |
| Node Tedious | 34 | 3.08× | 4.61× | 32 | 33 |

## Workload results

The first three numbers are millions of rows per second, computed from
the total rows and elapsed time of 50 queries. Rust is the fastest
supported Rust client for the given workload. The last two columns
compare callback streaming with the fastest Rust client in each
25-query pass. The [exact pass results](7e09089/client-rust-passes.tsv)
use unrounded times to decide the threshold.

| Workload | Pull | Callback | Rust | Pull / Rust | Callback / Rust | Forward | Reverse |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Numeric | 8.881 | 15.356 | 5.924 | 1.499× | 2.592× | 2.636× | 2.549× |
| Unicode | 1.550 | 1.714 | 0.849 | 1.825× | 2.019× | 1.995× | 2.043× |
| Nullable | 8.267 | 13.918 | 5.588 | 1.479× | 2.491× | 2.351× | 2.633× |
| MixedText | 2.351 | 2.854 | 1.869 | 1.258× | 1.527× | 1.645× | 1.433× |
| Bit | 8.704 | 15.434 | 5.925 | 1.469× | 2.605× | 2.630× | 2.581× |
| TinyInt | 8.884 | 14.642 | 5.945 | 1.494× | 2.463× | 2.529× | 2.399× |
| SmallInt | 8.723 | 14.621 | 5.525 | 1.579× | 2.646× | 2.645× | 2.648× |
| Int | 8.718 | 14.921 | 5.741 | 1.519× | 2.599× | 2.590× | 2.608× |
| BigInt | 8.335 | 13.742 | 5.704 | 1.461× | 2.409× | 2.412× | 2.407× |
| Real | 8.065 | 12.463 | 5.875 | 1.373× | 2.121× | 2.162× | 2.083× |
| Float | 7.789 | 13.135 | 5.835 | 1.335× | 2.251× | 2.210× | 2.292× |
| Decimal | 6.702 | 9.893 | 5.234 | 1.280× | 1.890× | 1.886× | 1.894× |
| Decimal38 | 6.339 | 9.120 | 5.223 | 1.214× | 1.746× | 1.760× | 1.732× |
| SmallMoney | 8.417 | 14.663 | 5.887 | 1.430× | 2.491× | 2.550× | 2.435× |
| Money | 8.664 | 14.633 | 5.701 | 1.520× | 2.567× | 2.524× | 2.611× |
| Date | 7.223 | 11.078 | 5.807 | 1.244× | 1.908× | 1.822× | 1.995× |
| Time | 7.545 | 11.568 | 5.725 | 1.318× | 2.021× | 2.028× | 2.013× |
| DateTime2 | 7.140 | 10.616 | 5.310 | 1.345× | 1.999× | 1.878× | 2.128× |
| DateTimeOffset | 6.969 | 10.126 | 5.116 | 1.362× | 1.979× | 1.923× | 2.038× |
| SmallDateTime | 7.868 | 13.322 | 5.822 | 1.351× | 2.288× | 2.225× | 2.353× |
| DateTime | 7.710 | 12.334 | 5.713 | 1.350× | 2.159× | 2.132× | 2.187× |
| Guid | 7.160 | 10.412 | 5.408 | 1.324× | 1.925× | 1.967× | 1.887× |
| Binary | 6.567 | 8.989 | 4.729 | 1.389× | 1.901× | 1.804× | 2.000× |
| VarBinary | 3.903 | 4.230 | 2.766 | 1.411× | 1.529× | 1.334× | 1.778× |
| VarChar | 2.018 | 2.575 | 1.429 | 1.412× | 1.802× | 1.800× | 1.803× |
| Utf8 | 2.686 | 3.334 | 1.809 | 1.485× | 1.843× | 1.899× | 1.790× |
| Variant | 4.496 | 5.407 | 4.290 | 1.048× | 1.260× | 1.172× | 1.356× |
| Udt | 3.889 | 4.835 | 2.196 | 1.771× | 2.202× | 2.116× | 2.292× |
| Json | 3.768 | 4.797 | 2.115 | 1.781× | 2.268× | 2.146× | 2.400× |
| Vector | 5.052 | 6.914 | 1.932 | 2.615× | 3.579× | 3.578× | 3.580× |
| LegacyText | 1.235 | 1.303 | 0.640 | 1.930× | 2.037× | 2.097× | 1.977× |
| NText | 1.173 | 1.342 | 0.582 | 2.017× | 2.307× | 2.335× | 2.279× |
| Image | 1.835 | 1.879 | 1.099 | 1.671× | 1.710× | 1.676× | 1.745× |
| Xml | 2.789 | 3.014 | 1.425 | 1.956× | 2.114× | 2.206× | 2.025× |
| BinaryMax | 0.075 | 0.078 | 0.086 | 0.881× | 0.910× | 0.787× | 1.068× |
| UnicodeMax | 0.076 | 0.072 | 0.037 | 2.049× | 1.946× | 2.177× | 1.736× |
| MixedRow | 1.980 | 2.007 | 1.557 | 1.271× | 1.288× | 1.438× | 1.160× |

## Scope and reproduction

One round covered 12,500 timed queries and 200,678,400 rows. All 500
wrong-value and late-error controls were rejected. Both Blood methods
used the same competitor measurements. Each process sent requests over
TLS 1.3 to a loopback replay peer. Timings include client processing,
validation and waiting for the peer. SQL Server, login and warm-up
were outside the measured interval. The results describe one host and
one round. See the [tool versions](7e09089/client-tools.tsv) and
[capability exclusions](7e09089/client-capabilities.tsv).

Use the [benchmark prerequisites](../../../README.md#native-runs). To run
the original 37 workloads, check out 7e09089 and run the first command
from `tools`. The current catalog also exercises additional wire formats.
Use the second command from `tools` in a checkout containing this archive
to check the saved data without running the clients.

```sh
blood run --frozen -- compare --types --paired --reports ../.blood/evidence
blood run --frozen -- audit-replay --from ../benchmarks/clients/results/0.0.30/paired/7e09089
```

The replay job completed successfully. A separate compiled proof job
failed on this revision. The benchmark measures performance and checks
the returned values. It cannot certify protocol correctness.
