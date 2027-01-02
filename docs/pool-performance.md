# Measuring connection reuse on SQL Server

The [offline driver benchmarks](performance.md) measure in-process work. The live pool benchmark measures complete calls against the same disposable SQL Server used for [L91–L93](verification.md#4-real-sql-server-end-to-end). It is opt-in. No endpoint, connection string or credential comes from the command line.

The [measurements on Linux and macOS](measurements/live/2872da30/README.md)
show the cost of each checkout pattern and all 12 pool loads. In both labs,
the median pooled query took less than one millisecond including reset.
Each lab recorded 1,125 successful commands, 1,125 forced refusals and
28 socket closures during the load test.

## Run the benchmark

Follow the [SQL Server lab setup and licensing instructions](testing.md#live-sql-server). From `tools`, run

```sh
ACCEPT_EULA=Y blood run --frozen -- live --measure-pool --reports ../.blood/evidence
```

Append `--with-dialect` to include the optional provider. After the ordinary live tests pass, two separate release processes use the native driver in the same lab. Keep the results only when the independent server observation, container teardown and source identity checks also pass.

| Release workload | Raw samples | Summary | Validator |
| --- | --- | --- | --- |
| [Connection reuse](../tests/live/pool_timing_tests.blood) | `pool-samples.json` | `pool-timings.tsv` | [Reuse checks](../tools/performance/pool_samples.blood) |
| [Pool load](../tests/live/pool_load_tests.blood) | `pool-load-samples.json` | `pool-load-timings.tsv` | [Load checks](../tools/performance/pool_load.blood) |

The [offline audit](testing.md#live-sql-server) rebuilds both tables from a completed measurement directory. It checks every retry and refusal as well as the final pool and socket counters.

## Pool load and forced saturation

The load test starts a new pool for each combination of 1, 2 or 4 slots and 1, 2, 4 or 8 callers. Each pool runs two experiments in order, each with three warm-ups and 25 measured samples. A sample covers one complete group of callers.

| Experiment | Work inside the timer | Expected result |
| --- | --- | --- |
| Held slots | After nested callbacks have occupied every slot on distinct SQL Server sessions, schedule one submission per caller and join the tasks. | Every submission returns `.Full` before dispatch with no shutdown errors. No SQL, reset or retry runs inside this interval. |
| Concurrent checkouts | Start with all slots idle. Schedule one bound RPC per caller, check each result, return the session through reset and resubmit eligible refusals. | Every caller receives its distinct integer once. Each completed checkout reports `.Idle`. |

The [caller loop](../tests/live/pool_load_trials_tests.blood) joins all tasks in a wave before starting the next one. Only a clean `.Full` admission refusal permits another attempt. Each wave must complete at least the smaller of the pool capacity and the pending count. Even a one-slot pool gets at most eight waves. Cancellation, missing replies, other admission failures, command errors and failed releases invalidate the run. The driver has no automatic retry.

Each admitted borrower samples transaction depth and state **before** reading the session context, since the read can itself start a statement transaction. The RPC sets the key read-only and returns its value from SQL Server together with the session ID and the three observations. The client requires one row, both transaction values zero and the key absent on arrival. A final untimed inspection holds every slot again and requires the same clean sessions. The client also checks that it closed each opened socket exactly once before exiting.

The raw load report keeps all 28 rounds per experiment. Within each wave, positive integers identify completed commands in submission order and zero marks a refusal. The verifier reconstructs each retry, checks every integer and the independent arithmetic sum, then reconciles the results with pool counters. Each pool must have one miss per slot, 28 hits per caller and one final inspection hit per slot. The rejection count combines 28 forced refusals per caller with all concurrent retries. Every slot must be idle at shutdown.

The summary excludes warm-ups from durations, rates, refusal counts, peak occupancy and checksums. Peak occupancy is the largest in-use count seen at entry to a measured callback. Scheduling can make it lower than the configured capacity. Concurrent throughput divides completed commands by total elapsed seconds including resubmissions. The held-slots rate counts only forced refusals. Across all twelve combinations, a complete run checks 1,125 measured commands with one reset each, 1,125 measured forced refusals and 28 socket closures.

## Earlier measurements of connection reuse

Opening a new connection dominated the cost of one query on this host. Reusing an idle session took a median **2.15–2.78 ms** including reset. A query on an already open connection took **0.54–2.12 ms**. When several commands share one checkout, reset runs once at the end of the scope.

The two runs used the same driver, benchmark and SQL Server image. The stock run passed 93 live tests. The second run also checked the optional dialect, for 94 live tests. Neither left an application session on the observed server. Their different timings cannot isolate the effect of the dialect.

| Workload | Commands | Stock median / p95 (ms) | Stock commands/s | Dialect median / p95 (ms) | Dialect commands/s |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fresh | 1 | 81.369 / 138.942 | 10.77 | 96.646 / 148.029 | 9.94 |
| Direct | 1 | 0.545 / 1.246 | 1414.76 | 2.120 / 5.364 | 390.29 |
| Pooled | 1 | 2.148 / 6.226 | 376.86 | 2.778 / 4.950 | 286.55 |
| Scoped | 4 | 9.966 / 35.669 | 339.06 | 8.029 / 18.480 | 464.70 |
| Parallel | 4 | 6.112 / 32.796 | 378.39 | 5.815 / 11.315 | 653.92 |
| Retire | 1 | 72.362 / 91.780 | 13.15 | 91.170 / 135.697 | 10.09 |

[Raw sample times in nanoseconds](measurements/pool.tsv) include 25 measured samples for each case after three warm-ups. Median and nearest-rank p95 are the 13th and 24th sorted durations for each complete sample. Throughput divides all measured commands by their total elapsed seconds. The rows align the sample numbers within each workload. The six workloads ran sequentially in table order.

In both runs the pooled and scoped cases each opened once and reused that connection 27 times. Four parallel tasks opened four connections and reused them 108 times. Retirement forced 28 opens and 28 expirations. These totals include the warm-ups.

The client ran in native release mode on an Apple M4 Pro with 14 cores and 48 GiB of RAM, Darwin 25.6.0 arm64 and Blood 0.0.28. SQL Server Developer 17.0.5075.4 ran in a local Linux x86-64 container under emulation. The image digest was `sha256:f37f7e7a69b4a2b009a838d72cc4327a8a54352e241e9cc245db95c85d166e3f`. Other jobs shared the host. The short runs and variable load make these numbers unsuitable for a capacity estimate or a comparison between drivers.

## Connection reuse workloads

Use the same authenticated endpoint, trust snapshot and bound `SELECT @P1` for every sample. Every query must return exactly the requested integer in one row and one column. Validate the returned value while its owner is alive and accumulate an independent checksum. Decline to report timings when a command, reset, required close or server readback fails.

| Workload | Commands in a sample | What the clock includes |
| --- | ---: | --- |
| Fresh | 1 | Open a connection from an existing trust store, authenticate, query and close. |
| Direct | 1 | Query on one already open connection. |
| Pooled | 1 | Acquire an idle session, query and return it through reset. |
| Scoped | 4 | Borrow once, run four sequential RPCs and reset once. |
| Parallel | 4 | Schedule four tasks against a four-session pool, each running one RPC and its own reset. |
| Retire | 1 | Open through a pool with a one-nanosecond lifetime, query, reset, close the expired owner and release capacity. |

## Review and acceptance

* Avoid timing cold compiler work or fixture setup. Run optimized code after the ordinary correctness tests. Exclude three warm-ups per workload from the summary. Keep 25 unaggregated sample durations for reproducibility.
* Keep different numbers of commands visible. Report median and p95 wall time for a complete sample and compute command throughput from total commands and elapsed nanoseconds. A four-command sample is a unit of work. Its percentile cannot establish per-command tail latency.
* Check actual hit, miss, expiry and rejection counters against expected checkout totals, including warm-ups. A parallel checkout can create up to four sessions. Scheduling determines how many overlap. The independent live correctness tests force overlap and check distinct session IDs.
* The release process receives only the ordinary test fixture settings and a private output path. The parent validates the expected mode, test identity, workload names, raw times, command counts, results and dispositions. Archive numeric observations only. Retain the existing independent server observation, ownership checks and mandatory container teardown.
* Report host and container conditions with any numbers. Scheduling, encryption, server configuration and loopback transport all affect wall time. Time thresholds do not decide correctness.
