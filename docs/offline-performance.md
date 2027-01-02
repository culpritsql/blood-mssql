# Offline verification performance

For a development edit, run the affected tests first. For example, from
the workspace root run `blood test tds/response --frozen --engine native --dev`.
A stable group of changes gets the complete offline check. Live SQL Server,
instrumented function coverage and LLVM symbolic execution have separate
commands and separate evidence.

## Choosing a check

Run these commands from `tools` with the [pinned tools](verification-tool.md).

| Command after `blood run --frozen --` | Work |
| --- | --- |
| `quick` | Native workspace, stock adapter, verifier tests, package checks, lint, ownership refusals, architecture, caller audit and SMT suites |
| `proofs` | SMT properties, satisfiable guards and deliberate counterexamples |
| `consumers` | Four independent application manifests and the two-stage [installation guide](getting-started.md#install) on one temporary Git revision |
| `mutations` | Fresh passing witnesses, changed production code and restoration checks |
| `mutations --source tds/codec/character.blood` | All registered changes to that one source, including controls and restoration |
| `symbolic --subject tds.decode_double_byte --jobs 2` | Selected compiled contracts and [registered prerequisites](proofs/proof-scheduling.md) |
| `verify --reports ../.blood/evidence` | All offline checks, including the VM, native release, guards, sanitizers, seed and fuzz campaigns, proposed dialect and missing-fixture preflight |

The offline default is seven simultaneous jobs, limited by the task pool width.
Use `--jobs 1` for one job at a time. The range is 1 through 12 on
`quick`, `audit`, `mutations`, `consumers` and `verify`. A single job
can use multiple threads in its compiler. For a memory-constrained host,
start with fewer concurrent jobs. `symbolic` uses up to ten workers
and accepts `--jobs 1` through `--jobs 10`. A full `verify` always covers
the entire inventory. The two-worker option produces focused reports.

## Two-host verification

Use ordinary `verify` for one complete run on a single host. To spread the
same work across two runners, run `verify --offline-part 1/2` and
`verify --offline-part 2/2` on clean copies of the same tree. Each runner
checks architecture, source and lint before executing its selection.
`--jobs` bounds local concurrency. The plan always uses three VM groups
and three mutation groups for these selections, even with fewer slots.

| Part | Work owned by the runner |
| --- | --- |
| `1/2` | Default native tests, release, guards and sanitizers. Stock adapter and function audit, proposed dialect, consumers, preflight, verifier tests, ownership refusals and SMT. |
| `2/2` | VM groups, full native LLVM baseline, seed and fuzz campaigns, mutations with passing controls and restored listings. |

Each part writes only `focused-complete` after source revalidation and
cleanup. Transfer the eight files below from each successful report.
`offline.json` contains the typed listings and verdicts needed to check
the two parts together. Mutation failures retain the registered assertion
site and line number. Keep raw diagnostics, process output, scratch
workspaces and credentials on their original host. Put incoming evidence
outside the source tree or under the ignored `.blood` directory.

To exercise the transfer locally, run this Bash example from `tools` on a
clean checkout. It runs the workers sequentially and keeps reports in a
new private directory.

```bash
set -euo pipefail
shopt -s nullglob
work=$(mktemp -d)
mkdir "$work/parts"
for i in 1 2; do
  blood run --frozen --offline -- verify --jobs 3 \
    --offline-part "$i/2" --reports "$work/worker-$i"
  results=("$work/worker-$i"/.blood-results.*)
  test "${#results[@]}" -eq 1
  result="${results[0]}"
  git rev-parse 'HEAD^{tree}' | cmp - "$result/focused-complete"
  test ! -e "$result/complete"
  mkdir "$work/parts/offline-part-$i"
  cp "$result"/{tree,compiler,package.lock,focused-complete,focus.tsv,duration_ns,jobs.tsv,offline.json} \
    "$work/parts/offline-part-$i/"
done
blood run --frozen --offline -- verify-merge \
  --from "$work/parts" --reports "$work/merged"
results=("$work"/merged/.blood-results.*)
test "${#results[@]}" -eq 1
git rev-parse 'HEAD^{tree}' | cmp - "${results[0]}/complete"
```

The [collector](../tools/offline/merge.blood) checks the source in a fresh
compiler store and rebuilds the plan, workspace and exclusion listings.
It requires both directories and checks the file inventories, source tree,
compiler, lockfile, selection, completion and ordered job timings. It
validates the test projections and mutation witnesses, then runs the full
[inventory comparisons](#independent-inventory-checks). Only the collector
can mark the combined run complete. Its `offline-jobs.tsv` keeps each
worker's clock separate. Include toolchain setup, transfers and collection
when measuring elapsed CI time. Report queue delays separately.

## Scheduling and ownership

One bounded queue starts the long suites early. A worker can take a short
check while other workers finish compiling or running tests. On failure,
workers stop taking new work. The owner joins the running workers before
releasing scratch space. A failed operation and a failed cleanup are both
reported. No cached test verdict is accepted.

* After the architecture check, `quick` and `verify` run `blood check`
  once in a new compiler store and lint the accepted revision. A failed
  check or lint stops the run before the first test. The complete listing,
  native, VM, seed, fuzz, guard, sanitizer and release jobs read the same
  immutable store. Each gets a fresh test listing and execution. A stale
  revision must fail. A different source tree or package graph has a
  separate writable store.
* Blood 0.0.30 uses `BLOOD_JOBS` as a fallback for the cross-process pool.
  The runner sets `BLOOD_JOBSERVER_SLOTS` separately. For a 14-thread pool
  and seven jobs the base allowance is two per process and 14 shared
  slots. The long native and thread sanitizer builds may use four slots
  each and overlapping builds can use three. The jobserver can always run the first worker of a new process.
  See the [compiler's jobserver](https://github.com/anomalyco/blood/blob/v0.0.30/compiler/drive_core/jobserver.blood).
* The five consumers share a tagged, read-only source repository. Each
  installation gets a private package cache, project, lockfile, compiler
  store and evidence file. Git is restricted to local file transport.
  Each consumer must resolve the intended package graph and capabilities,
  compile and run. One uses `blood pkg add` and checks the same
  application before and after adding the adapter and codec.
* Each mutation worker owns one writable workspace and one compiler
  store. It runs its distinct witnesses together on the unchanged code.
  An edit is applied to exactly one original file. The worker lists and
  runs the exact witness, restores the file even on failure, then checks
  the original bytes. A final read-only listing must match the initial
  inventory on the original revision. The full run also compares each
  passing control with a separate run of the entire native LLVM suite.
  Running `mutations --jobs 1` uses a single writable copy throughout.

Both runs select the exact test name in workspace scope. With Blood
0.0.30, a positional file target imports the edit into the store and
gives the test a new declaration ID. The verifier requires the original
file, name, declaration ID, compiler, target and source head to match the
passing control. The changed witness’s fresh listing and
execution must agree on a different evaluated revision. The input
fingerprint must change. Only the expected assertion in the specified
test counts. A compilation failure, timeout, crash, wrong failure, or
missing observation fails verification. Multiple witnesses for the same
source edit remain separate checks.

## Independent inventory checks

Every full native mode must match the workspace inventory and default
case counts. The interpreter gets up to three groups of whole test
declarations. The union must equal the full native set minus a separate
listing of the `host`, `large`, `peer` and `fault` tags. A duplicate,
missing test, changed identifier or different tape shape fails verification.

The [VM scheduler](../tools/evidence/vm_costs.blood) gives the highest
estimated step count to the least loaded group first. Ties follow the
compiler listing. The [calibration](../verification/performance/vm-costs.json)
keys estimates by source path and qualified name. Its 120 entries of
at least ten million steps accounted for 91% of the measured work on
the 632-test run. Unlisted tests get one million steps, close to the
mean for the others. Renamed or removed entries cannot add tests.
A malformed cost list, a duplicate identity or overflow fails the run.

`verify` writes a proposed `vm-costs.json` alongside `vm-steps.tsv`.
Compare step counts on the same compiler and review the predicted
group totals before refreshing the calibration. The runner never
changes its source inputs. An empty list assigns all declarations in
listing order with equal weights.

The full run executes the entire suite once with the default native
compiler and once with `BLOOD_DEV_BACKEND=llvm`. The latter lets the
[compiler reuse checks of standard library definitions](https://github.com/anomalyco/blood/blob/v0.0.30/compiler/drive/test_run/exec/core.blood#L543-L568)
during repeated edits. Both reports have to agree on the source tree,
compiler, target, declarations, case counts and tape shapes. Input
fingerprints depend on the backend, so compare those within each backend.

The seed campaign uses the native LLVM backend and bounded batches.
The default native run independently identifies every parameterized test.
The `seed` and `fuzz` tags must select that exact set. A fresh control on
the campaign backend and the campaign must have identical per-test input
fingerprints. Each case must execute, including the first and last seed.
The separate fuzz campaign must match every test with a tape in the full
baseline. Missing tags cannot silently shrink a campaign.

## Reading timings

Each retained run has its own hidden directory beneath `--reports`.
For a full run, require `complete` to equal the Git tree ID in `tree`.
The owner writes it after source revalidation and successful cleanup.
An interrupted run or partial report cannot satisfy this check.

Use repeated `--source`, `--subject` or `--case` flags to check several
names on the same invocation of the corresponding command. The runner
checks every name and writes each requested selection to `focus.tsv`. Such runs
write only `focused-complete` as a success marker and never count as a
complete campaign. Standalone `mutations` still checks all requested
edits with local controls. Full `verify` and `verify-merge` cross-check
them against both native executions.

* `workspace-check.json`, `adapter-check.json`, `dialect-check.json`,
  `consumer-<name>-check.json` and `live-check.json` hold each compiler
  result when that check runs. Inspect `diagnostics` for ownership or type errors.
  Keep reports private because diagnostics can include source text.
* `duration_ns` measures elapsed time inside the runner through cleanup.
  A wall-clock measurement around `blood run` also includes compilation
  and startup of the runner and final result publication.
* `phases.tsv` separates setup, checks, final source snapshot and cleanup.
  The checks include planning, concurrent work and comparison of evidence.
* `jobs.tsv` gives each job's start offset and duration in nanoseconds
  relative to the start of the worker pool. Durations overlap. The last
  completion determines the length of the concurrent phase.
* Execution reports include up to 24 slow tests per suite. The single-test
  mutation reports also record `slowest[0].elapsed_ms`. Compare that
  duration with the entire worker job to identify compilation overhead.
  `vm-steps.tsv` lists the group, source, full test name, executed cases
  and interpreter steps for each declaration. Compare work by source
  and test name across matching inputs and compiler versions. Adding a
  test can change group assignments without changing the others' work.
  Elapsed time also includes waiting for a core. Time a full offline run
  separately from `symbolic` and other CPU-intensive jobs.

## Measurements on the development host

The host was a 14-core Apple Silicon Mac with 48 GiB of RAM and Blood
0.0.27. Other CPU and memory workloads varied throughout. These are local
observations. They do not set a deadline for other machines.

| Run | Native declarations | Time | Measurement |
| --- | ---: | ---: | --- |
| Original serial runner | 690 | 50m49s | Original internal timer |
| Concurrent checks, separate mutation trees | 696 | 14m46s | Original internal timer |
| Reusable mutation workspaces and parallel setup | 698 | 9m09s | External wall clock |
| Shared read-only store, seed batching and one queue | 701 | 8m53s | External wall clock |
| Separate per-compiler and shared job limits | 701 | 6m15s | External wall clock |
| Six workers and four VM groups with the native LLVM cross-check | 714 | 7m04s | External wall clock |
| Seven workers and three VM groups with the same cross-check | 714 | 6m20s | External wall clock |
| Extended feature and verification inventory | 722 | 6m32s | External wall clock |
| Leaner input construction and comparison at the same worker limits | 802 | 3m59s | External wall clock |
| Same test inventory after additional fixture reuse | 802 | 5m49s | External wall clock |
| Shared reply-prefix checks and cheaper scalar decoding | 814 | 4m45s | External wall clock |
| Added session reset, result policies and verification cases | 833 | 6m12s | External wall clock |
| Reused TLS configurations and simpler time and bulk oracles | 849 | 4m58s | External wall clock |
| Added owned streaming and reused bitmap fixtures | 864 | 5m56s | External wall clock |
| Added stream ownership checks and cheaper input oracles | 868 | 6m04s | External wall clock |
| Reused count prefixes, checked exact cursor positions and balanced VM work | 868 | 7m27s | External wall clock |
| Extended feature inventory and 245 mutation witnesses | 872 | 10m34s | External wall clock |
| Added query notifications, leaner scalar sweeps and 263 mutation witnesses | 892 | 4m15s | External wall clock |

The 892-test run finished in 254.52 seconds. It ran 999 cases in each
native mode and 750 cases across 645 VM tests. Its three VM groups
took 185.7, 189.3 and 189.0 seconds. The 872-test and 892-test runs used
the same seven workers and three VM groups. Reported process CPU time
fell from 2,134.12 to 2,008.58 seconds, while the ratio of CPU time to
elapsed time rose from 3.36 to 7.89. CPU availability on this machine
accounts for much of the elapsed difference.

Matching the original 598 VM declarations by path and name retained
every case count. Those tests executed 5,408,670,786 instructions, down
20.15% from 6,773,559,398. The 47 additional tests used 175,054,537
instructions. This comparison includes production and fixture changes.
Use the paired experiments below to isolate the work inside individual
tests.

The two 701-test runs used identical driver, adapter and test sources.
For native, release, two heap guards, three sanitizers, VM, seed, fuzz,
stock adapter and dialect, the declared identities, case counts, input
fingerprints, engine and outcomes matched. VM step counts matched as well.
All 178 mutation reports agreed on the baseline and changed revisions,
input fingerprint, test identity and full failure detail. The shorter
run spent 372.35 seconds in the runner including cleanup. The remaining
2.63 seconds included compiler startup and final report publication.

On the original 690-test packages, the mutation stage took about 1,673
seconds. An isolated four-worker control experiment took 321 seconds.
Reusing six worker-owned stores took 113 seconds with identical witnesses.
The 178 pairs covered 177 different edits and 124 distinct witnesses.
Two independent tests caught the same change to the procedure row count.

The 714-test comparison used the same driver and tests. Both runs
executed 819 native cases per backend, 635 VM cases and 178 source
mutations. The checks agreed on the VM step counts and the mutation
witnesses. The shorter run used 1,225.91 user and 641.27 system CPU
seconds across the process tree. The 722-test run included 184 mutations.

For a separate mutation-only measurement the 178 checks took 57.04
seconds with the LLVM development backend. Each negative control still
requires a changed revision, fresh execution and the expected failure.
Compare full runs separately from this single stage.

## Blood 0.0.28

These runs kept seven workers, three VM groups, all eight native modes
and a separate baseline for each mutation worker. The CPU column sums
reported user and system time for the process tree. Dividing by elapsed
time gives the average number of busy cores attributed to this run.

| Scope | Native tests | VM tests | Source mutations | CPU seconds | Busy cores | Elapsed |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Compiler upgrade | 893 | 646 | 263 | 2,313.01 | 4.72 | 8m10s |
| Connection pool | 912 | 650 | 275 | 2,303.07 | 4.46 | 8m36s |
| Checkout error paths and benchmark validation at `8eb3c2f` | 913 | 650 | 275 | 2,431.59 | 3.25 | 12m29s |
| Browser and transport at `34e929a` | 916 | 653 | 286 | 2,439.45 | 8.08 | 5m02s |
| Pool and channel contracts at `59b5ac3` | 916 | 653 | 286 | 2,158.47 | 6.50 | 5m32s |
| Cleanup failures (tree `ae2ea83`) | 918 | 654 | 294 | 2,443.63 | 3.48 | 11m43s |
| Additional protocol checks (tree `c01eefb`) | 918 | 654 | 294 | 2,485.74 | 3.35 | 12m23s |
| Command and transaction contracts at `1c00e4c` | 918 | 654 | 294 | 2,116.08 | 5.22 | 6m45s |

The two pool runs executed exactly 5,588,932,304 VM instructions each.
All 650 test names and 755 case counts matched. The run at `8eb3c2f`
overlapped the compiled proofs and used 5.6% more reported CPU time
and 45.2% more elapsed time than the previous pool run.

At `34e929a` the offline suite ran separately from the compiled proofs.
All 650 existing VM tests retained their cases, five used 251,232 fewer
instructions in total and three new tests added 31,173,153. The 758 cases
used 5,619,854,225 instructions. The longest VM group took 175.2 seconds.
Higher CPU availability accounts for most of the elapsed improvement.
The machine was shared with other builds during these measurements.

At `59b5ac3` the offline suite again finished before the compiled proofs
started. Each of the 653 VM tests used exactly the same number of
instructions and cases as at `34e929a`. The longest VM group took 250.8
seconds. Reported CPU time fell by 280.98 seconds across the entire
suite, while elapsed time rose by 30.36 seconds.

The last three completed runs used exactly 5,620,317,060 VM instructions
across the same 759 cases. Their slowest VM groups took 487.9, 537.3 and
295.8 seconds. Between the last two runs, the thread sanitizer exceeded
the 600-second process limit at `73f86c6`. That incomplete run is excluded
from the table. The isolated sanitizer replay passed in 208.38 seconds.
The full suite at `1c00e4c` passed with the original limit, all 918 tests
in each native mode, 450 tool tests and 317 solver obligations. The
variation in elapsed time includes concurrent activity on the same host.

## Measuring work inside a test

The 802-test run took 239.07 seconds. It ran 907 cases in each of
eight native modes, 705 cases in the VM, 30,720 seed cases and 11,264
fuzz cases. It caught all 204 source mutations. The unchanged limits were
seven workers and three VM groups. The longest VM group took 191 seconds,
and the thread sanitizer took 191 seconds. Both started together.

To isolate changes in the tests, compare their interpreter steps on the
same production code. Immediately before these edits, the 598 VM tests
executed 6,773,559,398 steps. Their reports were complete, though the
overall command failed its final audit of a callback reached through a
function value. Adding two direct callback tests repaired that gap. The
600 tests then executed 6,116,300,118 steps, down 9.7%. All 598 earlier
tests retained their inputs and outcomes. Of those, 46 required fewer
steps and 552 were unchanged. The two new tests added 12,729 steps.

* Construct each chunked value once per size and exercise every prefix
  and growth mode against it. Preserve cursor, contents, error and
  post-failure ownership checks.
* Compare long byte strings with `std.bytes.eq`. Check lengths and
  contents, including embedded zeroes. A hash or prefix cannot catch all
  differences.
* Reuse immutable client trust and server identity within a test sweep.
  Erase the source key immediately after configuring the identity. Close
  the test TLS configuration at the end of the sweep, including early
  exits. Each exchange creates new sockets, a fresh handshake, a poll
  registration and its own session. Check teardown before the next case.

A one-worker thread sanitizer comparison ran the old, new, new and old
tests in that order. The median for the binary width sweep fell from
3.10 to 0.36 seconds. The streamed output cancellation sweep fell from
4.49 to 3.15 seconds. These timings apply to those tests only. Available
CPU capacity also varied between complete runs. Do not attribute the
whole wall-clock difference to the changes in the tests.

A second complete run with the same test and mutation inventory took
348.53 seconds. Reusing the chunk and large-value inputs and comparing
surrogate output as bytes lowered VM work to 6,104,062,521 instructions,
9.9% below the initial count. Total CPU time across the process tree rose
from 1,813.85 to 2,045.37 seconds. Dividing by elapsed time gives average
CPU concurrency of 7.59 and 5.87 respectively. Both runs used the same
worker limits. Use repeated runs and compare per-test work before drawing
conclusions from wall time on a shared machine.

The [aggregation model](../tds/response/aggregation_tests.blood) has
two independent passes. Conformance replays each shortest prefix for
every offered action and checks the state of the token decoder. Output
refinement supplies every concrete prefix to the complete-message
decoder and compares its result or failure to the model. Running that
second decoder inside the state check produced an unused reply.

Removing the duplicate decoding reduced conformance from 154,240,132
to 93,107,720 VM instructions. Output refinement went from 62,247,615
to 62,284,455. To check for lost inputs, two isolated copies recorded
complete-message calls by byte string. Both contained the 1,231 legal
nonempty prefixes of up to four tokens. Every call originally made by
the state test was also present in output refinement. The graph checks
still require 613 abstract states, 1,368 abstract edges, 1,232 concrete
states, 2,294 concrete edges and detection of both faulty outputs.

At revision `a875eb0`, all 814 tests and 919 cases passed in each native
mode. The 607 VM tests ran 712 cases in 5,903,789,613 instructions, 12.8%
below the 598-test baseline. This includes changes in both tests and
production paths. No previous VM test was dropped. All 210 mutation
witnesses passed. The full command took 284.52 seconds and used
1,287.36 user and 654.44 system CPU seconds. The three overlapping VM
groups took 193.2, 229.3 and 232.8 seconds. These timings exclude the
separate live, coverage and compiled proof commands.

At revision `5263917` the full run took 371.59 seconds and used
1,340.57 user and 735.55 system CPU seconds. Each native mode passed
833 tests and 938 cases. The three overlapping VM groups took 278.4,
229.8 and 251.7 seconds. The 620 tests ran 725 cases in 6,015,233,397
instructions. All 221 source mutations were caught.

The same 598 tests as the original baseline consumed 916,191,816 fewer
instructions, down 13.5%. The 22 new tests added 157,865,815 instructions.
Against the previous 607-test run the shared tests saved 40,135,759
instructions and the 13 new tests added 151,579,543. This includes
reading the diagnostic trailer before decoding a potentially large
display message. Wall time also reflects the work after the VM groups
finished. In this run 185 of the 221 mutation executions finished after
the last VM group.

The 849-test revision ran 954 native cases per mode and caught all 227
mutations. The same seven workers ran the same three VM groups in
227.6, 189.9 and 227.6 seconds. They overlapped. The runner finished
in 298.23 seconds including startup and publication. Process CPU time
divided by elapsed time rose from 5.59 to 6.94 cores since the 833-test
revision. Timing alone overstates the reduction in test work.

The 632 VM tests ran 737 cases in 5,940,628,197 instructions. The 620
tests shared with the preceding revision used 90,286,906 fewer steps,
and the twelve new tests added 15,681,706. Comparing only the original
598 tests saves 1,005,299,107 instructions (14.84%).

The 864-test run with the pull reader took 355.63 seconds. It ran 969
cases in each native mode, 737 cases in the VM and 238 mutation checks.
The VM inventory matched the preceding run exactly. Worker counts and
selection were unchanged. The three overlapping groups took 224.7,
182.8 and 224.5 seconds.

The elapsed time rose by 57.4 seconds while the recorded CPU time grew
by 41.08 seconds, from 2,069.40 to 2,110.48. Average recorded utilization
fell from 6.94 to 5.93 cores. The last mutation worker finished about
121 seconds after the final VM group. That interval includes concurrent
work such as the independent package installations.

The next revision ran 868 tests (973 cases) in each of the eight native
modes. Its 633 VM tests (738 cases) executed 5,688,287,670 instructions.
All 598 tests in the common comparison set retained their case counts
and used 1,257,851,857 fewer steps (18.57%). The three groups took
264.4, 269.2 and 208.1 seconds. Elapsed time was 363.76 seconds.

The next run preserved all 633 VM tests and 738 cases. Reusing the
count prefixes and row buffers reduced total work by 15,120,965
instructions to 5,673,166,705. The 598 original tests now use
5,500,586,576 steps, down 18.79% from the original 6,773,559,398.

| VM group | Before, million steps | After, million steps | Before, seconds | After, seconds |
| --- | ---: | ---: | ---: | ---: |
| 1 | 1,978.3 | 1,866.8 | 264.4 | 289.4 |
| 2 | 2,223.0 | 1,926.1 | 269.2 | 306.7 |
| 3 | 1,487.0 | 1,880.2 | 208.1 | 273.5 |

The gap in work between the largest and smallest group fell from
33.1% to 3.1% of the largest group. The worker limits stayed at seven
overall and three for the VM. The suite caught two new cursor mutants
and used 1,968.00 recorded CPU seconds, down from 2,171.77. Wall time
rose to 447.17 seconds as average recorded utilization fell from 5.97
to 4.40 cores. The groups overlap. Do not sum those elapsed times or
treat the CPU difference as a controlled speed measurement.

The next run on `e714044` kept all 633 VM tests and 738 cases. They
executed 5,597,138,833 instructions, down 76,027,872. The original 598
tests saved 1,349,000,694 instructions (19.92%). The 35 additions
accounted for 172,580,129. The VM groups took 466.7, 484.3 and 457.5
seconds. All eight native modes passed 872 tests (977 cases) and
the suite detected all 245 production mutations. Total time rose to
634.24 seconds. Recorded CPU time increased to 2,134.12 seconds and
average recorded utilization dropped to 3.36 cores.

### Blood 0.0.28 baseline

Three consecutive full runs used seven workers and three VM groups.
All passed, including their 263 independent mutations.

| Toolchain | Native tests per mode | VM tests | Recorded CPU seconds | CPU seconds per second | Elapsed |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0.0.27 | 892 | 645 | 2,008.58 | 7.89 | 4m14.52s |
| 0.0.27 | 892 | 645 | 2,143.44 | 4.18 | 8m32.82s |
| 0.0.28 | 893 | 646 | 2,313.01 | 4.72 | 8m10.22s |

The 0.0.28 run executed 5,581,981,014 VM instructions. Relative to the
preceding run, the new case accounted for 3,302 extra instructions and
two existing cases added 330 between them. The elapsed time changed by
much more than the work inside the VM. Recorded CPU time includes the
compiler, native modes, mutation work, setup and teardown. It rose 7.9%
in the last comparison. The aggregate numbers cannot assign that
difference to the compiler or to any single job.

### What the mutation baseline costs

A separate experiment used the preceding revision with 868 native tests, seven workers,
173 unmodified tests and 238 mutations. Each option preserved test
identity, source restoration and the expected failure details.

| How each worker starts | Recorded CPU seconds |
| --- | ---: |
| Build its own controls in a private store | 247 |
| Copy a shared baseline and store to each worker | 272 |
| Start with a fresh store after a shared baseline | 412 |

A second comparison assigned TLS cases to dedicated workers. Elapsed
time varied with machine load and reported CPU time grew from 248 to
258 seconds. Keep private stores and the existing assignment. Measure
the control phase, source changes and the full run separately before
changing either.

### Exhaustive metadata and row inputs

Across the same 632 VM tests the interpreter ran 5,741,308,459
instructions. That saves 199,319,738 instructions (3.36%) relative to
the 849-test revision and 1,204,609,143 (17.78%) for just the 598 tests
of the original baseline. The latter comparison excludes all 34 added
tests.

* The [bitmap fixtures](../tds/response/fields/bitmap_tests.blood)
  check the ordinary nine-column ROW once per nine-bit null pattern.
  A following NBCROW alone sees the seven padding bits. Vary all 128
  settings for that row. Both two-byte widths still cover every
  16-bit value. The [partition proof](../verification/smt/lengths.smt2)
  checks coverage, uniqueness and the ignored bits. The entire file
  saves 102,090,586 steps, including the small increase for width 16.
* The [column inputs](../tds/response/fields/columns_tests.blood)
  retain 524,288 UserType cases. Test preparation and the production
  type resolver both changed. The full file saves 48,758,956 steps.
* The [DONE tests](../tds/response/fields/done_tests.blood) still
  classify every status word against each token and reply kind.
  Reuse fixed count bytes, and check the reserved high-bit range
  directly. The file saves 19,329,983 steps.

### Reusing exact inputs

The [count-list test](../mssql.sql/count_tests.blood) extends a prefix
by one item at a time. Each prefix carries its independently computed
sum, so both readers still see all 11,111 lists. The VM executed
9,926,451 instructions instead of 21,431,391.

The [row tests](../tds/response/fields/bitmap_tests.blood) use the
canonical ROW and NBCROW for a given null pattern and replace one
present field when a contradictory value is needed. All 12,544 cuts
and 13,824 contradictory forms check the exact reader position. Reading
the first byte of a truncated bitmap or consuming input past a forbidden
NULL must fail the tests. The malformed cases went from 29,731,028 to
26,747,977 instructions. The complete file saved 3,616,025 steps.

### Work per input

The following measurements compare the same callers on one VM. Each
pilot used the original production sources and an uncached test build.
They measure executed VM instructions, excluding compilation.

| Exhaustive test | Earlier steps | Revised steps | Reduction |
| --- | ---: | ---: | ---: |
| [Canonical TCP ports](../mssql/browser/port_tests.blood) | 39,521,960 | 31,349,978 | 20.7% |
| [Ordered RPC argument pairs](../tds/requests/request_model_tests.blood) | 18,994,781 | 16,548,253 | 12.9% |
| [IEEE signs and exponents](../tds/codec/scalar_frame_tests.blood) | 33,290,029 | 29,677,334 | 10.9% |
| [Short type declarations](../tds/codec/type_info_tests.blood) | 104,010,862 | 88,367,775 | 15.0% |
| [Short value lengths](../tds/codec/short_tests.blood) | 85,873,364 | 75,715,836 | 11.8% |
| [Decimal packet sizes](../tds/response/fields/environment_tests.blood) | 33,824,234 | 26,243,545 | 22.4% |
| [Packet size in all phases](../mssql/session/decisions_tests.blood) | 81,842,619 | 71,059,461 | 13.2% |

Three other tests sharing helpers used a combined 6,067 extra steps.
Across the matched callers the net saving was 58,389,600 instructions.
The port and packet fixtures retain canonical spellings. All 1,875 RPC
combinations still check the complete wire bytes or the expected failure.
For type and value lengths we checked all 720,896 input frames against
independently generated ordinals and the original size rules. Splitting
accepted and rejected intervals reduces oracle work while preserving
every individual production call, error class and cursor assertion.

The native [column name test](../tds/codec/column_header_tests.blood)
uses two strings and two independent UTF-16 byte buffers. Each of the
16,900 ordered length pairs selects exactly the same text and expected
bytes as the original generator. In two comparisons with reversed order
under ThreadSanitizer the test used 6.05 billion hardware instructions,
down from 8.34 and 8.36 billion. Allocations fell from 131,221 to 48,244
and cumulative bytes from 20,626,744 to 7,965,600. Counter-only builds
reported readings through a deliberate terminal assertion. Separate
unmodified builds passed the guarded and ThreadSanitizer checks.

### Matched fixture measurements

For the packet-size sweep the VM executed 81,842,619 instructions, down
from 107,919,726. Both versions applied all 65,536 values in all seven
session phases, accepted 32,256 opening values and checked the session
after each operation. Compute the phase eligibility once, compare the
returned variant and payload directly, and keep the independent limits.

For native tests we ran one worker on this host. We bracketed the same
test bodies with `std.perf.HwCounters` and `std.perf.heap_allocs` in
temporary copies. Each comparison kept production code fixed, ran both
variants twice in reversed order and used the thread sanitizer. The
counters were read before reporting, outside of the inner loops. These
are rounded per-test instruction counts, independent of compiler startup.

| Test | Before | After | Inputs and observations retained |
| --- | ---: | ---: | --- |
| Public operation replay | 57.21 billion | 52.23 billion | All 210 edges, actual TLS messages, release counts and next-call permission |
| DATE | 82.88 billion | 78.16 billion | All 16,777,216 three-byte frames, calendar validity and legal encodings |
| DATETIME day | 52.16 billion | 50.13 billion | All legal days, signed decoding, ticks and exact encoded bytes |
| Fractional seconds | 46.11 billion | 41.75 billion | All 11,111,111 representable fractions at scales 0 to 7 |

TLS configuration reuse reduced allocations from 27,821 to 24,059 in
the replay. No socket, key schedule or parser cursor is shared. A failed
exercise is followed by a fresh handshake after checking that no handles
remain. The DATE loop changes its upper bytes only once per 256 inputs,
and the DATETIME oracle checks both fields directly. For TIME each
block covers one cycle of the low byte. The high byte changes once per
65,536 inputs. Expected ticks still come from the decimal scale. The
complete byte comparison includes the last partial block at each scale.

Five more sweeps used the same measurement procedure. These ranges
show the two paired reductions with the order reversed. Each comparison
retained every production call and used a separate audit to match the
input or reference bytes and check the ordinal coverage.

| Sweep | Inputs | Fewer hardware instructions | Allocations before and after |
| --- | ---: | ---: | ---: |
| [NUL in a column name](../tds/codec/column_header_tests.blood) | 73,920 | 29.97–30.10% | 73,923 → 4 |
| [DECIMAL coefficients](../tds/codec/decimal_width_tests.blood) | 311,296 | 16.21–16.23% | 163,535 → 16,299 |
| [DATETIMEOFFSET minutes](../tds/codec/offset_tests.blood) | 524,288 | 17.29–17.33% | 2 → 2 |
| [DATETIME2 seconds](../tds/codec/clock_tests.blood) | 691,208 | 11.55–11.64% | 9 → 9 |
| [Supplementary Unicode](../tds/bytes_unicode_tests.blood) | 1,048,576 | 22.04–22.06% | 13,312 → 13,312 |

The invalid-name sweep reuses the same destination and requires the
complete prefix to survive every failure. Each DECIMAL coefficient
starts with a fresh writer reused across precisions and signs. The two
clock sweeps keep the date and scale bytes fixed while changing only
the enumerated field. The Unicode test constructs its expected octets
independently of both production converters.

Do not add timings or mix counts between separately built native test
executables. Their instruction counts depend on the selected functions.
The counters are diagnostic. Only unmodified test executions qualify as
passing evidence.
