# Selecting and scheduling compiled proofs

The full command still checks all registered contracts. A focused command
selects one or more qualified subjects for a development iteration. Both start
with the same inventory, pinned toolchain, reviewed functions and compiled
workspace. Both reject unknown subjects, undeclared dependencies, duplicate
registrations, invalid selectors, stale wrappers and unrelated failures.
Each selected property and negative control runs from scratch.

Both modes check the [generated drops and retains](../../tools/llvm/reference_preflight.blood)
in every reviewed control flow against the current target's compiler output.
Each call needs the exact name of a unique weak definition. Declarations,
local copies, comments and quoted data cannot supply it. The selected jobs
still check the linked calls, argument layouts and control flow.

## Selection

A subject identifies a production function. An observer name resolves to
its declared production subject. Repeat `--subject` to check related changes
in one build. Resolve every name, then start with the distinct production
subjects in the request. Follow
the registered calls, required continuation contracts, prior handoffs and
prior release transfers. Include the contracts and regions for every
reached subject. Follow each subject once, even when two callers depend on
it. This closure concerns **registered proof obligations**. A function
may still have unmodeled dependencies or callers outside the selection.

[Specialized continuations](../../tools/llvm/continuation_instances.blood)
keep each complete generated symbol under its own artifact name. Selecting
the common source or any instance includes every registered sibling plus
the union of their prerequisites. The continuation report uses the original
source and the exact symbol for each role. For example, selecting
`mssql.Pool.query.body` includes the callback, the public shortcut and
all three selected instances of `mssql.Pool.with_session`.

A [caller guard](../../tools/llvm/continuation_guard.blood) can require one specific contract without granting credit for its entire source. Batch and raw adapters need their own decoder pull even on targets that omit the clock-dependent entry. On ARM64 Darwin both delivery handoffs require the buffer exchange with its modeled compiler barrier. The planner and the completed-job check validate the same contract, including its assumption and controls. Other targets omit that conditional proof.

A repeated argument with the same spelling is an error. A caller and its
observer may both be selected. They contribute the same obligations once,
in registry order, regardless of command-line order.

A focused result records its selection and the actual contracts and
regions exercised. Only full runs write the workspace proof status and
the `complete` success marker. A focused run writes `focused-complete`
after rechecking the source tree and closing the private workspace. That
marker cannot qualify the entire checkout.

## Execution

1. Validate the registries. Before LLVM emission, have SAW typecheck the
   shared declarations and [every registered proof](../../tools/llvm/script_scopes.blood)
   in its own scope. Include every group, region and altered expectation.
   This also runs for a focused command, since a shared definition can
   collide with a name in an unselected script. A diagnostic stops the
   run before solver work begins. The CLI identifies the script when SAW
   gives a location and keeps the full diagnostic in `llvm/declarations.log`.
   No action in that check executes a proof. Emit and link the workspace
   once. Each actual proof receives only the transitive dependencies of its
   script, in declaration order.
2. Build the [proof plan](../../tools/llvm/proof_plan.blood). Reject
   missing, duplicate, self-referential or forward prerequisites. Several
   groups may share one extracted LLVM module. Their positive goal counts
   must sum to the original contract count. The first group checks the
   altered expectation. A separately scoped control tests progress in
   each repeated region.
3. The [queue](../../tools/llvm/proof_queue.blood) dispatches ready loop
   inspections first. Within each tier the longest remaining chain of
   obligations has priority. Each `inspect.` job extracts a module once,
   binds emitted names and checks its reviewed control flow. This can
   catch compiler changes early. It supplies no proof evidence. The
   matching `outline.` job rechecks the wrapper against proved callees.
   A preparation must finish before any group can read its module. An
   outlined caller waits for every group and observation of every
   prerequisite, including prior loops, releases and handoffs. Unrelated
   proofs can still be running.
4. Only state transitions hold the queue lock. One worker owns a proof's
   files and all its solver calls. The worker checks each symbol, reviewed
   wrapper, declared boundary, exact goal count and counterexample. A
   successful job releases only its own dependents. Cancellation or
   failure stops new work and withholds success.
5. Join workers, check every job identity and completion, then publish
   reports in registry order. The `proof-jobs.tsv` report measures
   elapsed nanoseconds from the start of the worker pool. It includes
   extraction and solver startup. Overlapping durations cannot be added
   to obtain wall time. Time the entire `symbolic` command separately
   through source revalidation, cleanup and completion reporting.

Some individual proof groups use a symbolic selector for several wire layouts. Each such group must also prove a separate law over the selectors it actually used. This law checks the stated coverage, exclusivity and mapping of the layouts. The runner requires the exact profile identifier and a valid verdict in the transcript. `proof-jobs.tsv` names the law for each job or records `-` when none was requested. `symbolic.tsv` counts them separately from LLVM goals and negative controls. A lower number of direct goals is acceptable only if the new quantified domain still covers the previous cases.

## Hosted reports

After matching the complete report to the checked-out tree and target, the
[CI job](../../.github/workflows/ci.yml) includes two tables in the final
step of **Compiled contracts**. Expand **Compiled contract coverage by
function** for each source, checked partition count, negative controls and
host assumption. A dash in the contract column identifies an open function.
Expand **Compiled proof timings** to identify expensive individual checks
and delays between dependent jobs. Compare elapsed times only on similar
runners with the same worker count, source inventory and proof domains.

Each `proof-shard-*` artifact includes `phases.tsv`. It separates setup,
checks, the final source snapshot and cleanup inside the command. Compare
the checks phase with the last job's finish in `proof-jobs.tsv` to see
how much time the command spent outside the scheduled jobs. Job durations
overlap. GitHub queue time, tool installation and artifact upload are
outside these measurements. The [collector](../../tools/llvm/shard_timings.blood)
requires the four phases in order and checks that their durations sum
to `duration_ns`. Each proof job must have a positive duration and finish
within the checks phase, including jobs that run in parallel.

## Timing target

Aim for ten minutes on the 14-core Apple silicon development host for
the entire uncached compiled suite. Include every negative control and
hold the source, compiler, solver versions and proof inventory fixed for
comparisons. Record the command, worker count and machine load. The
offline `verify` command has its own [measurements](../offline-performance.md).

### Development measurements

These complete uncached `blood run --frozen -- symbolic` runs on the same
14-core Mac include every registered positive and negative check. They
are historical measurements on different source trees. Host load varied.
The earlier timing uses the internal clock, which ends before publication.
The external clock includes startup and publication.

| Source tree | Workers | Direct contracts | Goals excluding partition laws | Counterexamples | Internal | External |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `89220f1` | 4 | 440 | 2,472 | 726 | 95m56.64s | Unmeasured |
| `20f23b6` (revision `5263917`) | 10 | 507 | 2,767 | 818 | 20m53.56s | 20m54.80s |
| `6dfa727` (revision `e22b409`) | 10 | 583 | 3,023 | 925 | 26m25.06s | 26m37.25s |
| `bcf95e2` (revision `8eb3c2f`) | 10 | 595 | 3,147 | 949 | 36m49.49s | 36m54.21s |
| `4323180` (revision `34e929a`) | 10 | 616 | 3,206 | 978 | 23m27.18s | 23m30.82s |
| `8a46537` (revision `59b5ac3`) | 10 | 635 | 3,312 | 1,027 | 23m05.63s | 23m09.49s |
| `42d1620` (revision `73f86c6`) | 10 | 677 | 3,562 | 1,161 | 45m09.89s | 45m21.77s |
| `bcfc6b0` (revision `1c00e4c`) | 10 | 698 | 3,807 | 1,254 | 32m00.80s | 32m05.30s |
| `fb2e7b7` (revision `d817f7b`) | 10 | 703 | 3,895 | 1,284 | 34m44.70s | 34m48.93s |
| `3a1f029` (revision `0def9d1`) | 10 | 725 | 4,236 | 1,472 | 25m14.93s | 25m22.60s |

The first run started 1,403 SAW processes. The second started 834.
Running a changed expectation in an isolated scope inside the same
process as its positive proof reduced setup work. Partitioning some
large obligations, changing solver choices and scheduling independent
work also affected the total. The timings cannot isolate the speedup
from any one change.

The second run proved 2,310 direct goals, 351 loop goals, 29 continuation
goals and 77 composition goals. A direct contract can target an observer
of an existing subject. Of 716 reviewed subjects, 480 had direct
contracts, leaving 236 without one. A passing inventory and full
protocol coverage are separate claims.

The third run used Blood 0.0.28. It checked 555 of 760 inventoried
subjects directly. It also checked 54 partition laws separately. The
937 proof transcripts and one declaration preflight include the
negative controls. The ten-minute goal is still open. On the external
clock that run exceeded it by 16m37s.

The connection pool added 36 subjects. The fourth run checked 567 of
796 directly, with 58 additional partition laws. Of the 229 subjects
without a direct contract, 225 belong to the native client, three to
the protocol and one to the adapter. Eight existing gaps closed and 32 newly added subjects
still need a direct contract.

The fourth run checked 2,620 direct, 377 loop, 103 composition, 42
continuation and five allocation goals. The 961 proof transcripts
exclude the declaration preflight. The offline checks ran concurrently
for part of this measurement, alongside other builds on the same host.
The external clock exceeded the ten-minute goal by 26m54s. Compare
isolated runs on a quiet host before attributing elapsed changes to
solver cost.

The fifth run checked 2,665 direct, 377 loop, 117 composition, 42
continuation and five allocation goals. It also checked 58 partition
laws. The 990 proof transcripts exclude the declaration preflight.
Eighteen existing subjects gained their first direct contract. All
three new subjects have one. That left 211 native client and adapter subjects without a direct contract.

The offline suite finished before this measurement began. Other builds
still shared the host. Reported CPU time fell from 6,019.89 to 5,773.40
seconds while elapsed time fell by 13m23s. The ten-minute goal remains
13m31s away.

The sixth run checked 2,723 direct, 376 loop, 117 composition, 91
continuation and five allocation goals, plus 59 partition laws. The
1,039 proof transcripts exclude the declaration preflight. Nineteen
client subjects gained their first direct contracts. All 588 previously
covered subjects retained theirs. That left 192 direct gaps.

This run followed the offline suite on the shared machine. Reported CPU
time grew to 5,941.74 seconds while elapsed time fell by 21.33 seconds.
The external clock exceeded the ten-minute goal by 13m09s.

The seventh run checked 2,803 direct, 376 loop, 117 composition, 261
continuation and five allocation goals. It also checked 65 partition
laws. The 1,170 proof transcripts exclude the declaration preflight.
All 607 previously covered subjects retained their direct contracts.
Thirty-three existing subjects and three of the eight new subjects gained
one. That left 164 gaps in the client.

The external clock exceeded the target by 35m22s. Reported CPU time rose
2.5% to 6,088.13 seconds. The ratio of reported CPU time to elapsed time
fell from 4.28 to 2.24 on the shared machine. These figures do not include
all solver descendants. The longest single job, `tds.scan_output`, took
21m22s, compared with 1m32s in the preceding run. A change in the cost
of the proof cannot be inferred from these elapsed times alone.

The eighth run checked 2,896 direct, 376 loop, 117 composition, 409
continuation, five allocation and four [vector instruction](vector-instructions.md)
goals. It also checked 67 partition laws. Twenty more existing client
subjects gained a first direct contract. All 144 remaining gaps
were in the client. The external clock exceeded the target by 22m05s.
Reported CPU time fell by 40.02 seconds to 6,048.11 seconds, while the
ratio of reported CPU time to elapsed time rose to 3.14.

Three command contracts in that run provided only 40 bytes for an input
whose compiler interface requires 48. A passing transcript cannot validate
that assumption. Revision `7f073a1` corrected the allocation and the three
contracts passed focused replay. The eighth timing predates that correction.

The ninth run included the corrected command inputs. It checked 2,917
direct, 376 loop, 119 composition, 474 continuation, five allocation and
four vector instruction goals, plus 68 partition laws. It retained every
previously checked subject and added five client subjects. All 139 subjects
without a direct contract at that revision were in the client.

The external clock exceeded the target by 24m49s. Reported CPU time fell
to 6,018.79 seconds. The `tds.scan_output` job took 15m54s. A separate
timed replay of the preceding revision spent 15m27s on just one of its
six positive cases, resuming a large object. Timings depend on the machine
load and the solver, including work in subprocesses.

The tenth run checked 2,992 direct, 388 loop, 119 composition, 725
continuation, five allocation and seven vector instruction goals. There
were 74 additional partition laws. Of the direct goals, 21 across 11
functions rely on the [external clock assumption](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption).
All 668 previously covered subjects kept a direct contract. Eight new
TDS subjects and twelve existing client subjects gained one. That run left
127 client subjects without a direct contract. The [contract backlog](contract-backlog.md)
tracks the inventory at a later revision.

Reported CPU time fell to 5,878.26 seconds. The external clock exceeded
the target by 15m23s. Several additional processes shared the host.
The lower elapsed time alone cannot establish a change in solver cost.

## Acceptance

Check the closure on real loop, release, observation and continuation
registrations. Reject missing or reordered dependencies, duplicate names,
empty filters and invented subjects. Compare the union and order of all
reported regions with the registry. Run independent and dependent groups
against real LLVM and SAW. Inspect the positive goal counts and the
counterexamples. Exercise interruption, incomplete results and cleanup
failures. Measure the complete run separately from focused checks.

## Parallel CI

Run `blood run --frozen -- symbolic` for a full local check. The CI workflow
also targets `aarch64-apple-darwin` explicitly. It splits the same catalog
across thirteen independent runners. Each invocation of `symbolic --shard I/N`
selects a deterministic set of root subjects and proves the full dependency
closure for those roots. Every prerequisite that appears on two workers runs
twice. The worker records its roots and jobs in `proof-shard.tsv` and writes
only a `focused-complete` marker.

### Balancing shards with recorded timings

The [planner](../../tools/llvm/proof_shards.blood) assigns a source function
together with its observations, regions and partitioned checks. A small
[table of prior timings](../../verification/performance/proof-costs.json)
helps the planner distinguish expensive families with few assertions.
It also starts long jobs early within a worker. Wrapper inspection still
runs first. Unlisted subjects use the structural estimate.

The planner uses the larger of two budgets. One allows 15% above the
mean load. The other fits the largest complete dependency closure plus
25% for related callers. Both use whole cost units, rounding down.
A smaller budget can send closely related callers to different workers,
forcing each to repeat most of the same proofs. When the number of
remaining roots equals the number of empty workers, the planner assigns
one root to each.
These placement rules leave the obligations and their prerequisites intact.

The original estimates use elapsed job durations from four Linux x86-64 runs
([one](https://github.com/culpritsql/blood-mssql/actions/runs/53220435550),
[two](https://github.com/culpritsql/blood-mssql/actions/runs/53229327783),
[three](https://github.com/culpritsql/blood-mssql/actions/runs/53234879437),
[four](https://github.com/culpritsql/blood-mssql/actions/runs/53241994815)).
To refresh them, use `proof-shard-jobs.tsv` from successful collectors.
Take the median duration of each job across duplicate dispatches within
one run and sum those durations by source owner. Use owners observed in
at least two runs. Keep those with a median of at least one minute across
runs, recording seconds rounded to the nearest integer in owner order.
The [cost reader](../../tools/llvm/proof_costs.blood) rounds these estimates
to six-second units. Keep the table in the same source revision as the
worker and collector. A refreshed table can change which jobs belong to
a shard. It cannot certify, omit or change any obligation.

### Hosted timing estimate

The [earlier run](https://github.com/culpritsql/blood-mssql/actions/runs/53269544524)
and [later run](https://github.com/culpritsql/blood-mssql/actions/runs/53296009758)
used eight runners with four local jobs each. The later workflow took
14m24s from creation through collection. The first proof worker started
after 4s. The slowest worker ran for 13m22s. Collection started 3s later
and took 55s.

The table **estimates** the cost of 1,395 distinct jobs on the revised
catalog with the original timing estimates. Dispatch counts include every
execution of a shared prerequisite.
Elapsed time starts with the first worker and includes setup, evidence
transfer and collection. Runner minutes sum the time on all proof runners
and the collector, excluding queue time and unrelated checks.

| Runners | Budget | Dispatches | Median elapsed | Runner minutes |
| ---: | --- | ---: | ---: | ---: |
| 8 | Mean plus 15% | 1,480 | 14m16s | 90 |
| 13 | Mean plus 15% | 1,875 | 11m35s | 114 |
| 13 | With the closure minimum | 1,604 | 10m52s | 102 |

At 13 runners the minimum raises the budget from 237 to 277 units for
a largest closure of 222 units. The middle 80% of modeled runs took
10m15s to 11m24s. The median still exceeds the ten-minute goal by 52s.
Under a 20-job concurrency budget, 13 proof workers, five other checks
and two offline workers fit together. Each collector starts after its
workers finish. Additional queue delays can increase elapsed time.

For the estimate, subtract the last proof job's finish offset from each
worker's `duration_ns`. Divide this overhead by the mean across the 16
workers to estimate a duration factor for that runner. Divide each job
duration by that factor and take the median by job name. Four
new jobs use structural estimates at six seconds per unit. Replay the
dependency queue with four slots per worker. In each of 5,000 trials,
sample a worker overhead and its duration factor together, and sample
checkout, installation and publication time from the later run. Allow
the same 3s handoff and 55s collection in each trial. The actual collector
cost may change with the number of receipts. No proof results are reused.

### Windows-1252 queue replay

The two later hosted runs measured `tds.pack_windows1252` at
[139.14s](https://github.com/culpritsql/blood-mssql/actions/runs/53269544524)
and [201.41s](https://github.com/culpritsql/blood-mssql/actions/runs/53296009758).
This was the only family missing from the original table with a median
above two minutes over these runs. Its rounded median of 170s raises its
placement cost from one unit to 28 and its queue priority from nine to 28.
The other estimates stay fixed.

To isolate placement and queue priority, replay the 1,395 jobs at
`043b157c` with 13 workers and four slots per worker. Use the runner
normalization above within each sample, take the median normalized
duration per job and retain structural estimates for the four new jobs.
The table reports the longest simulated queue on equal-speed runners.
Both plans dispatch 1,604 jobs including repeated prerequisites.

| Timing sample | Original table | With the packer estimate |
| --- | ---: | ---: |
| Earlier run | 478.53s | 458.35s |
| Later run | 446.71s | 418.69s |
| Both runs | 461.40s | 438.65s |

With both runs, the packer starts after 107.82s instead of 240.91s.
These estimates hold the proof scripts fixed and exclude runner setup,
collection and transfer.

Including those costs gives a **modeled** median of 10m52s before and
10m32s after calibration. For each queue, pair each of the 16 runner
factors and corresponding overheads with each of the eight external setup
and transfer times. At any deadline, multiply the fractions of each
worker's 128 combinations that finish by then, assuming independent
workers. Take the first deadline where the product reaches one half and
add the same 3s handoff and 55s collection. Hosted timings are still
needed to measure the effect on CI.

### Collecting evidence

CI waits for every worker to succeed. A fresh checkout downloads the tables
from that workflow run into a directory containing only `proof-shard-1` through
`proof-shard-N`. It runs `symbolic-merge --from DIRECTORY` with the same target.
The collector rebuilds the catalog and LLVM modules. It checks the source
tree, lock file, compiler and solver versions, target manifest, selected
subjects, job identities and dependency order. It also checks direct
contracts, host model witnesses, instruction and reservation records, and loop
and continuation tables against the compiled symbols. Overlapping records must agree. Each
job of the full plan must be present before the collector writes coverage
and the `complete` marker.

A collector relies on the success of the original solver processes and
trusted worker outputs. It does not rerun the solvers or authenticate files
copied from outside the workflow. For an independent check, run the full
command from source. In `proof-shard-jobs.tsv`, each worker's times are
relative to its own start. Compare durations across workers and use the
workflow timestamps for elapsed time.
