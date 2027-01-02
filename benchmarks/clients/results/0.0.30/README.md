# Blood 0.0.30 · All-type baseline

[Latest streaming results](streaming/README.md) · [Method and workload definitions](../../README.md) · [Recorded comparisons](../../../../docs/client-performance.md)

Three GitHub-hosted Linux x86-64 runs used the same driver sources,
27 logical value variants and 37 workloads. Each run checked 170,956,800
rows in 10,650 timed queries. Before timing, every supported pair had
to reject both a changed value and an error following valid rows. The
peer replayed TLS 1.3 responses without SQL Server.

Blood had the highest pooled throughput on **32 workloads in all three
runs**. It beat the fastest supported Rust client in **197 of 222**
individual orders. Only **Vector** maintained at least twice Rust's
throughput in all six orders. Both Windows-1252 workloads trailed Rust
in every run.

| GitHub job | Led out of 37 | ≥2× Rust pooled | ≥2× in both orders | Saved evidence |
| --- | ---: | ---: | ---: | --- |
| [`9f8ce5e`](https://github.com/culpritsql/blood-mssql/actions/runs/53190646797/job/164714980398) | 32 | 2 | 1 | [Raw samples](9f8ce5e/client-samples.json) · [Results](9f8ce5e/client-summary.tsv) · [Rust](9f8ce5e/client-rust.tsv) |
| [`aa0237e`](https://github.com/culpritsql/blood-mssql/actions/runs/53192402539/job/164720555894) | 34 | 2 | 1 | [Raw samples](aa0237e/client-samples.json) · [Results](aa0237e/client-summary.tsv) · [Rust](aa0237e/client-rust.tsv) |
| [`3d8c14e`](https://github.com/culpritsql/blood-mssql/actions/runs/53193743184/job/164724835714) | 34 | 3 | 3 | [Raw samples](3d8c14e/client-samples.json) · [Results](3d8c14e/client-summary.tsv) · [Rust](3d8c14e/client-rust.tsv) |

## Throughput by workload

The six client columns show millions of validated rows per second in
[the third run](3d8c14e/client-summary.tsv). Each rate is total rows
divided by elapsed time across both orders. Bold marks the highest
unrounded throughput. A dash means the client could not represent a value
or negotiate its native type under the [comparison rules](3d8c14e/client-capabilities.tsv).
Large values use fewer rows per query. Compare clients within a row.

The last two columns cover all three runs. For each of the six orders,
divide Blood's throughput by the higher Rust throughput in that order.
The fastest Rust driver can change between orders. The range is rounded
for display. The count uses exact elapsed times.

| Workload | Blood | mssql-rs | Tiberius | SqlClient | Go | Tedious | Range vs Rust | ≥2× |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `Numeric` | **12.439** | 8.391 | 5.100 | 6.326 | 3.475 | 4.926 | 1.26–1.53× | 0/6 |
| `Unicode` | **2.571** | 1.450 | 0.584 | 0.859 | 0.509 | 1.469 | 1.51–1.84× | 0/6 |
| `Nullable` | **10.059** | 7.800 | 4.253 | 6.223 | 3.048 | 4.674 | 1.07–1.43× | 0/6 |
| `MixedText` | **4.359** | 3.288 | 1.170 | 1.582 | 1.475 | 2.273 | 1.15–1.38× | 0/6 |
| `Bit` | **12.711** | 8.264 | 5.060 | 2.670 | 4.682 | 8.507 | 1.24–1.63× | 0/6 |
| `TinyInt` | **9.335** | 7.790 | 5.145 | 3.188 | 4.654 | 8.939 | 0.91–1.70× | 0/6 |
| `SmallInt` | **12.676** | 8.449 | 5.172 | 3.180 | 4.665 | 8.441 | 1.24–1.59× | 0/6 |
| `Int` | **12.496** | 8.087 | 5.038 | 3.318 | 4.652 | 8.121 | 1.21–1.57× | 0/6 |
| `BigInt` | **11.820** | 8.158 | 4.953 | 3.274 | 4.603 | 5.428 | 1.26–1.52× | 0/6 |
| `Real` | **11.314** | 8.355 | 4.891 | 3.521 | 4.637 | 7.392 | 1.18–1.46× | 0/6 |
| `Float` | **11.015** | 8.289 | 4.110 | 3.456 | 3.932 | 7.739 | 1.13–1.41× | 0/6 |
| `Decimal` | **9.353** | 7.321 | 4.212 | 2.740 | 2.714 | 4.150 | 1.04–1.32× | 0/6 |
| `Decimal38` | **8.607** | 7.273 | 3.771 | 1.865 | 1.985 | — | 0.96–1.24× | 0/6 |
| `SmallMoney` | **12.088** | 7.831 | 4.800 | 3.055 | 3.623 | 7.692 | 1.25–1.59× | 0/6 |
| `Money` | **11.435** | 7.923 | 4.400 | 3.176 | 3.498 | 7.074 | 1.21–1.59× | 0/6 |
| `Date` | **9.871** | 7.872 | 4.283 | 2.924 | 3.756 | 5.430 | 0.98–1.30× | 0/6 |
| `Time` | **9.803** | 7.941 | 3.987 | 2.586 | 3.661 | 2.623 | 1.07–1.26× | 0/6 |
| `DateTime2` | **9.306** | 7.834 | 3.477 | 2.790 | 3.732 | 2.538 | 1.03–1.29× | 0/6 |
| `DateTimeOffset` | **9.045** | 7.558 | 3.119 | 2.763 | 2.888 | — | 1.03–1.24× | 0/6 |
| `SmallDateTime` | **10.410** | 7.920 | 4.382 | 2.977 | 3.357 | 5.861 | 1.08–1.46× | 0/6 |
| `DateTime` | **11.008** | 7.965 | 4.292 | 3.051 | 3.731 | 5.437 | 1.18–1.48× | 0/6 |
| `Guid` | **9.456** | 6.811 | 3.743 | 2.909 | 3.797 | 2.771 | 1.06–1.58× | 0/6 |
| `Binary` | **8.294** | 7.127 | 3.441 | 2.190 | 3.714 | 4.676 | 1.01–1.22× | 0/6 |
| `VarBinary` | **5.683** | 5.384 | 2.059 | 1.458 | 2.827 | 3.308 | 1.03–1.28× | 0/6 |
| `VarChar` | 1.761 | **2.807** | 1.544 | 1.035 | 1.200 | 0.934 | 0.56–0.71× | 0/6 |
| `Utf8` | **4.764** | 3.504 | — | 1.067 | — | 0.722 | 1.24–1.50× | 0/6 |
| `Variant` | **8.074** | 6.454 | 3.705 | 2.895 | 4.567 | 6.019 | 1.15–1.31× | 0/6 |
| `Udt` | **7.327** | 3.184 | 2.937 | 1.928 | 1.495 | 2.737 | 1.93–2.48× | 3/6 |
| `Json` | **6.931** | 3.162 | — | 2.036 | — | — | 1.89–2.28× | 4/6 |
| `Vector` | **8.888** | 3.080 | — | 1.804 | — | 1.879 | 2.65–2.93× | 6/6 |
| `LegacyText` | 0.895 | **1.316** | 0.857 | 0.627 | 0.653 | 0.420 | 0.61–0.87× | 0/6 |
| `NText` | **1.499** | 1.201 | 0.643 | 0.522 | 0.480 | 0.531 | 1.08–1.49× | 0/6 |
| `Image` | **2.958** | 2.191 | 0.989 | 0.660 | 1.413 | 0.645 | 1.34–1.61× | 0/6 |
| `Xml` | **4.950** | 2.477 | 1.951 | 0.373 | 1.142 | 0.795 | 1.92–2.01× | 1/6 |
| `BinaryMax` | **0.136** | 0.128 | 0.053 | 0.083 | 0.095 | 0.062 | 0.92–1.11× | 0/6 |
| `UnicodeMax` | **0.078** | 0.057 | 0.029 | 0.077 | 0.022 | 0.057 | 0.77–1.57× | 0/6 |
| `MixedRow` | 2.754 | **2.920** | 0.972 | 0.716 | 1.190 | 0.676 | 0.92–1.07× | 0/6 |

The summary files record process CPU, peak memory, p95, packet size, TLS
version, cipher suite and the SHA-256 digest of each prebuilt response.
For every run the result directory contains compiler and source tree
identities, pinned tool versions, capabilities and rejection receipts.
Scheduling and competing load vary by host. These observations apply to
the tested workloads on a single active connection. They do not predict
an application's query times, connection costs or concurrency limits.
