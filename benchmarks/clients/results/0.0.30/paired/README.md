# Comparing the two streaming APIs

Each paired run measures `QueryStream.next_into` and `QueryStream.for_each`
against the same competitor samples. The clients connect to a loopback
TDS replay peer over TLS 1.3. SQL Server does no work in these tests.

| Blood 0.0.30 revision | Workloads | Median pull / Rust | Median callback / Rust | Callback led, pooled | Callback ≥2× every peer, both orders |
| --- | ---: | ---: | ---: | ---: | ---: |
| [addd2e0](addd2e0.md) | 53 | 1.32× | 2.71× | 52 | 37 |
| [859b496](859b496.md) | 53 | 1.27× | 2.30× | 52 | 35 |
| [7e09089](37-workloads.md) | 37 | 1.43× | 2.04× | 36 | 19 |

Select a revision for the per-client scores, per-workload rates, raw
timings and reproduction commands. Each row describes a different
GitHub-hosted Linux x86-64 machine. The two newer runs use the same
[workloads](../../../type-coverage.md). In both, fragmented
`VARBINARY(MAX)` was the one workload where another client led the
callback API on pooled throughput.

“Rust” is the faster supported Rust client per workload. The last column
uses the fastest measured competitor, selected separately in each
direction. A high median can coexist with a much smaller lead or a loss
on a specific workload. Unsupported workload and client combinations do
not enter those comparisons.
