# Comparing the two streaming APIs

The table covers Linux x86-64 throughput. The [043b157c](043b157c.md)
and [9e838c4f](9e838c4f.md) reports also include two-round Linux ARM64
comparisons.

Each paired run measures `QueryStream.next_into` and `QueryStream.for_each`
against the same competitor samples. The clients connect to a loopback
TDS replay peer over TLS 1.3. SQL Server does no work in these tests.

| Blood 0.0.30 revision | Workloads | Median pull / Rust | Median callback / Rust | Callback led, pooled | Callback ≥2× every peer, both orders |
| --- | ---: | ---: | ---: | ---: | ---: |
| [043b157c](043b157c.md) | 53 | 1.54× | 2.74× | 53 | 37 |
| [9e838c4f](9e838c4f.md) | 53 | 1.46× | 2.67× | 53 | 38 |
| [a4ba9b93](a4ba9b93.md) | 53 | 1.32× | 2.70× | 51 | 36 |
| [4ee5564](4ee5564.md) | 53 | 1.29× | 2.34× | 53 | 36 |
| [5480393](5480393.md) | 53 | 1.32× | 2.63× | 51 | 37 |
| [dcebdca](dcebdca.md) | 53 | 1.41× | 2.79× | 53 | 38 |
| [426f0a8](repeated-53.md) | 53 | 1.32× | 2.68× | 51 | 37 |
| [6b5d487](repeated-53.md) | 53 | 1.28× | 2.32× | 53 | 35 |
| [addd2e0](addd2e0.md) | 53 | 1.32× | 2.71× | 52 | 37 |
| [859b496](859b496.md) | 53 | 1.27× | 2.30× | 52 | 35 |
| [7e09089](37-workloads.md) | 37 | 1.43× | 2.04× | 36 | 19 |

Select a revision for the per-client scores, per-workload rates, raw
timings and reproduction commands. The 53-workload replays use the same
[workloads](../../../type-coverage.md). The [6b5d487 and 426f0a8 runs](repeated-53.md) used identical
driver and benchmark sources in separate Linux x86-64 jobs. The callback
reached 2× every peer on **35 of 53** workloads across all four passes.

“Rust” is the faster supported Rust client per workload. The last column
uses the fastest measured competitor, selected separately in each
direction. A high median can coexist with a much smaller lead or a loss
on a specific workload. Unsupported workload and client combinations do
not enter those comparisons.
