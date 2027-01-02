# Build and test

[Local verifier](verification-tool.md) · [Verification plan](verification.md) · [Formal evidence](proofs/index.md) · [Offline performance](offline-performance.md)

## Continuous integration

[CI](https://github.com/culpritsql/blood-mssql/actions/workflows/ci.yml) runs on pull requests, merge queue checks and every push to `main`. Each merge gets its own run. Changes to documentation run the same checks. A failure in one job leaves the other jobs running.

| Check | Runner | Command from `tools` after setup |
| --- | --- | --- |
| Native tests and SMT | Ubuntu ARM64 | `blood run --frozen -- quick --jobs 3` |
| Package installation | Ubuntu ARM64 | `blood run --frozen -- published` on `main`, `blood run --frozen -- consumers` before merge |
| Offline parts | Ubuntu ARM64 | `blood run --frozen --offline -- verify --jobs 3 --offline-part I/2` for each I from 1 to 2 |
| Offline verification | Ubuntu ARM64 | `blood run --frozen --offline -- verify-merge --from DIRECTORY` |
| Function coverage | Ubuntu ARM64 | `blood run --frozen -- coverage` |
| SQL Server | Ubuntu x86-64 | `ACCEPT_EULA=Y blood run --frozen -- live --with-dialect`, adding `--measure-pool --measure-rows --visit` on pushes and manual runs |
| [Client replay](../benchmarks/clients/README.md) | Ubuntu x86-64 | `blood run --frozen -- compare --types --paired` |
| Compiled proof shards | Ubuntu x86-64 | `blood run --frozen -- symbolic --target aarch64-apple-darwin --jobs 4 --shard I/13` for each I from 1 to 13 |
| Compiled contracts | Ubuntu x86-64 | `blood run --frozen -- symbolic-merge --target aarch64-apple-darwin --from DIRECTORY` |

The replay job builds both Blood clients on the same runner. Each competitor runs once per workload and order, giving both Blood APIs the same comparison. The job checks the exact files queued for upload with `audit-replay` before publishing them.

The [workflow](../.github/workflows/ci.yml) uses a read-only checkout and a fresh package cache. Each job checks that its report matches the event's Git tree. The [offline workers](offline-performance.md#two-host-verification) and [compiled proof workers](proofs/proof-scheduling.md#parallel-ci) produce focused reports. Only the corresponding collector can mark each combined run complete. GitHub keeps the worker evidence for three days and the client replay samples for fourteen days. Other raw reports stay on the disposable runners.

The [toolchain installer](../.github/actions/toolchain/action.yml) reads the compiler version from [the workspace](../workspace.blood). Update the [archive checksums](../.github/actions/toolchain/SHA256SUMS) when changing a pinned release. Linux coverage uses the corresponding Clang profile runtime and `llvm-profdata`. The compiled proofs run on Linux and verify [Apple ARM64 IR](../verification/llvm/README.md#running-the-suite). They check the target in the compiler manifest, each module’s layout and target, and the OS error constants. This evidence covers only the selected compiler target. The [live job](#live-sql-server) accepts the Developer terms for the disposable test container only.

The hosted compiled checks use [Yices 2.8.0](https://github.com/SRI-CSL/yices2/releases/tag/yices-2.8.0) alongside SAW 1.6 and Z3 5.4.1. The installer extracts only SAW from its bundle. To reproduce a solver discrepancy, check the `yices`, `solver` and `saw` version files in the report before replaying the same script and bitcode.

### Measured CI time

All 22 jobs passed in the [043b157c run](https://github.com/culpritsql/blood-mssql/actions/runs/53305820294).
The total below starts with the first worker and includes runner setup,
checks, upload, the wait for the collector, download and collection.
The last column starts at workflow creation. The two groups run concurrently.

| Group | Workers | First start to last worker finish | Handoff | Collector | Total | From workflow creation |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [Offline verification](https://github.com/culpritsql/blood-mssql/actions/runs/53305820294/job/165084536052) | 2 | 8m15s | 5s | 41s | 9m01s | 9m06s |
| [Compiled contracts](https://github.com/culpritsql/blood-mssql/actions/runs/53305820294/job/165085490569) | 13 | 11m05s | 2s | 46s | 11m53s | 11m56s |

The ten-minute target was met for the 26 offline tasks. The proof workers
dispatched 1,395 distinct jobs 1,604 times, including repeated dependencies.
On the [last worker](https://github.com/culpritsql/blood-mssql/actions/runs/53305820294/job/165081691332),
`tds.read_plp` took 320 seconds and its loop check took another 107 seconds.
The run predates subsequent [scheduling changes](proofs/proof-scheduling.md).
One run does not establish typical latency.

## Offline checks

The workspace, verifier and collation generator use [Blood 0.0.30](https://github.com/anomalyco/blood/releases/tag/v0.0.30). Keep that compiler, Git and Z3 on `PATH`. The symbolic proofs depend on the exact compiler output.

The [native dual-stack test](proofs/parallel-dial.md#two-reachable-loopback-listeners) needs TCP loopback on both `127.0.0.1` and `::1`. Its resolver and certificates are private to the test. A missing loopback family fails fixture setup. The [verifier](../tools/evidence/report.blood) rejects skipped native tests.

Start in the repository root.

```sh
blood pkg fetch
blood check --frozen
blood lint --frozen
cd tools
blood run --frozen -- quick
blood run --frozen -- verify --reports ../.blood/evidence
```

To check dependency cycles, layer direction and public ownership by themselves, run `blood run --frozen -- architecture` from `tools`. This [compiler-map check](verification-tool.md#dependency-and-ownership-checks) runs before the offline suites. Plain `blood lint` and `blood test` do not invoke it.

The [local verifier](verification-tool.md) is a separate Blood project. `quick` runs the core offline checks. The [offline guide](offline-performance.md) covers focused commands, worker limits and timing reports. `verify` adds VM and optimized builds, heap guards, sanitizers, generated inputs, independent consumers, the proposed dialect, source mutations and the missing-fixture check. `audit` reruns native tests and emits the function inventory when `--reports` is set. No application package imports the verifier or invokes a solver.

## Verify a public revision

Check out a published commit without local edits and run `blood run --frozen -- published --reports ../.blood/evidence` from `tools`. Four applications install the packages separately and together from that commit on GitHub. A fifth follows the [installation guide](getting-started.md#install) with `blood pkg add` and `--rev`, then adds the adapter and codec to the same application. Each starts with an empty package cache. The [installation check](verification-tool.md#public-installation-checks) verifies the locks, dependencies and capabilities, then compiles and runs each application offline. Use `consumers` for the same applications from a local Git fixture.

## Coverage and symbolic execution

Two additional commands measure different properties on a fresh build. Run them from `tools` with the [required toolchains](verification-tool.md).

```sh
blood run --frozen -- coverage --reports ../.blood/evidence
blood run --frozen -- symbolic --reports ../.blood/evidence
```

`coverage` measures execution of individual functions. [`symbolic`](../verification/llvm/README.md) verifies selected LLVM function contracts over their specified input domains and requires counterexamples to wrong expectations. Neither command establishes complete protocol correctness.

To measure driver performance, run `blood run --frozen -- bench --reports ../.blood/evidence` from `tools`. The [benchmark guide](performance.md) covers individual workloads, allocation counters and repeatable comparisons.

## Live SQL Server

Use Docker, OpenSSL and an environment able to run the pinned SQL Server 2025 Linux x86-64 image. [Microsoft documents the supported container hosts](https://learn.microsoft.com/en-us/sql/linux/install-upgrade/quickstart-install-docker?view=sql-server-ver17). Allow time for the initial image download. Review the [Developer license and environment settings](https://learn.microsoft.com/en-us/sql/linux/configure/environment-variables?view=sql-server-ver17) before accepting. From `tools`, run

```sh
ACCEPT_EULA=Y blood run --frozen -- live --reports ../.blood/evidence
ACCEPT_EULA=Y blood run --frozen -- live --with-dialect --reports ../.blood/evidence
```

Add `--measure-pool` to either live command for a [release benchmark of session reuse, concurrent checkouts and forced saturation](pool-performance.md). Add `--measure-rows` for [buffered, callback and pull delivery](row-performance.md). Both options can run in the same lab. Add `--visit` with `--measure-rows` to include `QueryStream.for_each` in both orders.

On pushes to `main` and manual CI runs, the SQL Server job runs both measurements with `--visit`. It verifies the saved tables before uploading `live-measurements-<attempt>` for 14 days. Pull requests and merge groups run the same live correctness checks without the measurements.

The [samples from 2872da30](measurements/live/2872da30/README.md#recheck-the-samples) include a Linux CI run and a local macOS run. To recheck saved measurements without starting a server, run the following command from `tools`. Point it at one completed `.blood-results.*` directory or the corresponding measurement archive.

```sh
blood run --frozen --offline -- audit-live --from /path/to/measurements
```

The [reader](../tools/performance/audit_live.blood) checks the source tree against its completion marker, the compiler, the pinned server image and build, the observer confirmation and the requested measurements. It recomputes each summary from the samples and requires an exact match. This checks internal consistency. Keep the CI job or local run record to establish where the data came from.

Each run creates an isolated database, random credentials and a private certificate on a temporary loopback endpoint. A separate SQL client observes the running requests, checks protocol, encryption and committed data, and verifies that the application sessions ended. The verifier removes its container and volumes. It never uses an existing database. The [live case inventory](verification.md#4-real-sql-server-end-to-end) includes the response limits, rejection paths, and recovery checks. See [the image pin and host limitations](verification-tool.md#sql-server-runtime) when interpreting a run.
