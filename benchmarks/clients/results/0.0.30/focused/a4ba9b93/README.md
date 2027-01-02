# Two runs against mssql-rs on Linux ARM64

Callback streaming led mssql-rs 0.5.0 on **all 53 workloads** by pooled throughput,
client CPU per row, query p95 and peak process memory in each run. Requiring
a win on every measure in all eight passes leaves **52 of 53**. Single-chunk
`VARBINARY(MAX)` was close enough for the lead to change with the pass.

The two runs used [the same published tree](https://github.com/culpritsql/blood-mssql/commit/a4ba9b9311bd8d63ca8a8840c7137ef2876e4c3d)
and Blood 0.0.30. Each ran twice in forward and twice in reverse order.
The first three result columns count workloads. The last counts individual comparisons.

| Method | Samples | Led on all four pooled measures | Led in every pass | At least 2× in every pass | Individual wins |
| --- | --- | ---: | ---: | ---: | ---: |
| `for_each` | [Run 1](run-1) | 53/53 | 52/53 | 32/53 | 847/848 |
| `for_each` | [Run 2](run-2) | 53/53 | 52/53 | 36/53 | 845/848 |
| `next_into` | [Run 1](run-1) | 53/53 | 51/53 | 3/53 | 845/848 |
| `next_into` | [Run 2](run-2) | 51/53 | 50/53 | 3/53 | 837/848 |

A workload must reach the threshold on **all four measures** to count.
Across both runs, 29 callback workloads and two pull workloads cleared 2×
in all eight passes. Each individual comparison counts one measure for
one workload in one pass. There were no ties. Pooling combines the 100
timed queries per workload and client within each run. The two runs stay
separate. See the [metric definitions](../../../../README.md#reading-the-evidence).

## How large was the lead?

These ratios divide mssql-rs cost by Blood cost. A value above one favors
Blood. The median gives equal weight to all 53 workloads.

| Method | Run | Throughput | CPU per row | Query p95 | Peak RSS |
| --- | ---: | ---: | ---: | ---: | ---: |
| `for_each` | 1 | 2.661× | 2.779× | 2.650× | 3.698× |
| `for_each` | 2 | 2.563× | 2.697× | 2.572× | 3.696× |
| `next_into` | 1 | 1.647× | 1.719× | 1.675× | 3.671× |
| `next_into` | 2 | 1.621× | 1.686× | 1.625× | 3.672× |

### The closest callback result

All four individual callback losses occurred on `BinaryMax`. The table
shows the exact pass and measure for each loss. Ratios below are rounded.

| Run | Round | Order | Measure | Ratio |
| ---: | ---: | --- | --- | ---: |
| 1 | 1 | Reverse | Throughput | 0.9952× |
| 2 | 1 | Forward | Query p95 | 0.9956× |
| 2 | 2 | Reverse | Throughput | 0.9937× |
| 2 | 2 | Reverse | Query p95 | 0.9990× |

Callback streaming used less CPU on this workload in all eight passes.
The smallest CPU ratio was 1.017×. Throughput and p95 differences below one
percent on a shared machine are too small to establish a reliable lead.
Pull streaming also lost some comparisons on fragmented binary and nullable
integers. The per-round tables include all samples, including those losses.

## Reproduce the comparison

The two runs measured 31,800 queries covering 494,592,000 rows and checked
636 rejection controls. The peer sends the same prepared TDS packets over
TLS 1.3 on loopback. SQL Server is absent. Socket transfer, TLS, scheduling
and validation contribute to elapsed time. RSS covers the whole process.
The user and system CPU fields cover process lifetime. The CPU ratios above
use only the timed batch.

The host was an Apple M4 Pro running an ARM64 Linux VM. Each container
could use the same four virtual CPUs and up to 8 GiB. The CPUs were shared.
The container reported no CPU throttling in either run. In a busier preliminary
experiment, callback streaming led on all four measures in every pass for
44 of 53 workloads. Query p95 varied most. These results describe the
two runs linked here. The [six-client comparison](../../../../../../docs/client-performance.md)
uses a separate host and workload schedule.

Start from the repository root at `a4ba9b93`. Run the following twice,
using a different empty output directory each time.

```sh
docker build -f benchmarks/clients/Dockerfile -t blood-mssql-client-lab .
out=$(mktemp -d)
docker run --rm --init --network none --cpuset-cpus 0-3 --memory 8g --pids-limit 1024 \
  --cap-drop ALL --security-opt no-new-privileges \
  --mount "type=bind,src=$PWD,dst=/repo,readonly" \
  --mount "type=bind,src=$out,dst=/reports" \
  blood-mssql-client-lab --types --paired --client mssql-rs --rounds 2 --reports /reports
```

To audit the archived reports, use the revision containing this page.
From the repository root, run the following commands.

```sh
cd tools
runs=../benchmarks/clients/results/0.0.30/focused/a4ba9b93
blood run --frozen -- audit-replay --from "$runs/run-1" --client mssql-rs
blood run --frozen -- audit-replay --from "$runs/run-2" --client mssql-rs
```

The audit reconstructs summaries from raw samples and checks the expected
workloads, controls and schedule. It cannot authenticate the recorded host.
