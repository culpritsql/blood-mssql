# Local verification tool

The [driver design](architecture.md) isolates the three shipping packages. `tools` is a private Blood command-line project with its own manifest. No package imports it. It has no role in application connections. The tool runs through Blood 0.0.30 with only the standard library. The repository root is the parent of the tool directory.

| Component | Responsibility and owned data |
| --- | --- |
| Command and workspace | Parse a fixed subcommand, create a private temporary directory and own cleanup for every exit. Stage independent copies of the packages for checks that deliberately mutate source files. |
| Process adapter | Run external executables by program and argument vector, with working directory, output, timeout and exit status. Avoid passing credentials as arguments and never include a command line or its environment in diagnostics. |
| Evidence | Derive the planned inventory from a separate listing. Validate the entire JSON result including source revision, engine, case counts and every verdict. An empty set, skipped case, cache hit, refusal, missing observation, exhausted budget or inconsistent total is a failure. Live missing-fixture tests have a separate exact expected-failure contract. |
| [Offline scheduler](offline-performance.md) | Share a read-only compiler store for unchanged sources. Give each mutation worker a private workspace and check the restored contents. Check the VM partition and all native modes against the complete default native execution. Compare seed and mutation fingerprints with a second full native run using LLVM. [Two-host verification](offline-performance.md#two-host-verification) reuses these checks in a fresh collector. |
| Function audit | Compare the production outline to the [reviewed inventory](../verification/obligations.json). Check every static test caller against actual fresh native and adapter peer reports. Track manually bound Show implementations separately. Write `functions.tsv` with the nearest witness, reachable test count, requirements and scope. |
| Function execution | Compile a fresh instrumented LLVM test executable in a private compiler cache. Use Clang's atomic profile counters and `llvm-profdata` to require runtime evidence for each reviewed symbol. See the [interpretation](proofs/index.md). |
| Compiled contracts | Match primary definitions in LLVM emitted by Blood, extract and execute them symbolically, and require a counterexample to each altered expectation. Keep the [specifications](../verification/llvm/README.md) and solver tooling outside the application. |
| Architecture and negative examples | Check compiler module edges and public ownership signatures. Compile prohibited aliases, missing services and lifetime escapes only in isolated packages. Require an exact diagnostic for each case. |
| Packaging | Create one temporary tagged Git source and a private writable cache for each consumer. Check four application manifests and the standalone installation commands. |
| Dialect | Copy the locked upstream SQL source and apply the reviewed patch in isolation. Use this same staging step for the optional provider and real-server tests. |
| Solver | Run Z3 separately against the SMT-LIB suites. Require ordered, complete solver replies, nonempty guards and counterexamples for deliberate mutations. |
| [Client replay](../benchmarks/clients/README.md) | Start a loopback peer and one client at a time. Require rejection of both faults, identical reply hashes and complete measurements in both directions. Paired mode measures both Blood APIs against each common client sample. |
| Recorded comparison | Check artifact contents offline with `audit-replay --from DIRECTORY`. Rebuild summaries from samples and verify each workload, execution order, control and client capability. |
| Server lab | Own only the container created for this invocation, its ephemeral certificates, private credentials and observer. Verify a pinned SQL Server image over strict TLS, run the client and independent readback, then confirm removal. License acceptance is required for a live run. |

## Dependency and ownership checks

Run `blood run --frozen -- architecture` from `tools` for the fastest feedback. The [dispatcher](../tools/checks.blood) also runs the check before `quick`, `verify`, `verify-merge`, `audit`, `coverage`, `symbolic` and `live`. A failure stops the command before test workers, proof jobs or the SQL Server container start. Standalone compiler tests and lint run independently.

The [dependency policy](../tools/contracts/architecture.blood) reads the frozen compiler map for shipping code. It rejects a truncated map, any reported cycle containing a local module, forbidden imports and any upstream edge back to the driver. Each dependency must have an approved direction even when the map reports no cycle. Cycles entirely inside locked upstream packages are outside this policy. The [signature check](../tools/contracts/authority.blood) requires unique linear `Conn`, `Tx`, `Prepared`, `Pool` and `PooledSession` owners. It checks which operations a scoped handle exposes, that the receiver is borrowed, and that callers receive only the reviewed results. It also checks the pool’s consuming constructor and close operations, the callback lifetime and cleanup receipt, and rejects host capabilities on public TDS functions.

The [regression tests](../tools/contracts/architecture_tests.blood) exercise both directions between `tds` and `tds/codec`, and between `tds/response` and `tds/response/stream`. Put shared value definitions in the module both consumers may depend on. A reverse edge is rejected even when it only mentions a type. With `--reports`, inspect `architecture-map.json` for compiler output and `architecture-edges.json` for accepted logical dependencies.

## Running and reviewing a check

Run `blood pkg fetch` once from the workspace root. In `tools`, run `blood run --frozen -- help` for selections. For commands that produce reports, append `--reports ../.blood/evidence` to retain results in a new directory. Its name begins with a dot. `invocation.tsv` records the task, provider selection and start time. A successful unfiltered command writes the elapsed nanoseconds and identical `tree` and `complete` Git tree IDs for the working copy. A changed tree fails even when every individual test passed. Ignored build output is outside this identity. `phases.tsv` measures setup through cleanup. Offline worker pools also record `jobs.tsv` in submission order. See [measurements and interpretation](offline-performance.md#reading-timings).

When a test command fails, the runner distinguishes a process deadline from timeouts inside individual tests. A complete failure report with matching counters shows how many tests failed and how many of those timed out. Look in the saved JSON for the individual cases. Console output omits test names and raw failure details from this summary. A timeout cannot satisfy a mutation check.

For a smaller development check, select registered sources with `mutations --source tds/codec/character.blood`, compiled functions with `symbolic --subject tds.decode_double_byte`, or benchmarks with `bench --case Rows.Fixed.Complete.Buffered`. Repeat the appropriate flag for several exact names. For example, `symbolic --subject tds.decode_reset --subject tds.reset_token` builds one workspace and checks the union of their [proof prerequisites](proofs/proof-scheduling.md). A missing or duplicate name fails the command. The runner records each requested name in `focus.tsv`. A focused result has only the `focused-complete` success marker. It cannot satisfy a check for `complete`.

| Selection | Additional dependencies and interpretation |
| --- | --- |
| `quick`, `verify` | Git, the pinned Blood toolchain and Z3. `verify` also needs the native runtimes for all five guard and sanitizer modes. Every default native mode must select the same declarations, IDs and case counts. The VM inventory must equal the complement of the `host`, `large`, `peer` and `fault` tags. |
| `verify-merge` | Git, the pinned Blood toolchain, locked packages and the [two offline receipts](offline-performance.md#two-host-verification). Use the same compiler and target as the workers. |
| `coverage` | Clang, its profile runtime and matching `llvm-profdata`. On macOS use the Xcode command line tools. On Linux expose the matching `llvm-profdata` on PATH. The tool builds `checks.instrument.main` as a private compiler launcher. The first run always uses a fresh compiler cache. |
| `check-declarations` | SAW 1.6 and Z3 on PATH. [Check all registered script scopes](../verification/llvm/README.md#checking-declarations) for Apple ARM64. This command accepts no options and creates no proof report. |
| `symbolic` | [SAW and LLVM requirements](../verification/llvm/README.md). Invokes the tools directly. A malformed transcript, missed partition, compiler error, unknown result, timeout or unrelated failure cannot satisfy the check. |
| `live` | Docker, OpenSSL and prior acceptance of the SQL Server Developer terms. Use the [live commands](testing.md#live-sql-server). Add [`--measure-pool`](pool-performance.md) or [`--measure-rows`](row-performance.md) to record raw timings and validated summaries. No credentials or existing database are required. |

## Public installation checks

A package can work in the source workspace and fail after a user installs it. The offline consumers install from a temporary tagged repository. A separate `published` command installs the exact public commit. Both paths use the same external programs, package graph, capability checks and compilation rules.

1. `published` reads the checked out commit and tree together. It accepts a full commit ID only when the tree equals the verifier's initial workspace snapshot. The only package source accepted for the driver is [the public repository](https://github.com/culpritsql/blood-mssql). There is no branch lookup, tag guessing or configurable download source.
2. Each of five applications owns a fresh directory, package cache and compiler database. Four start from manifests for the codec, driver, SQL adapter and combined packages. The fifth starts without dependencies and follows the [installation guide](getting-started.md#install). Only `published` can fetch packages over HTTPS, and only while resolving a manifest or running `blood pkg add`.
3. Check each standalone application's direct dependencies with `blood pkg graph`. The adapter-only and combined manifests resolve the same seven packages. The combined manifest imports the driver and codec directly. The adapter-only project must resolve the driver through its declared grant. With `--reports`, compare `consumer-adapter-direct.json` and `consumer-combined-direct.json` to see these imports.
4. Keep the resolved lock and inspect package metadata in each cache. All three shipping packages must report the [version used for the fixture tag](../tools/contracts/fixture.blood). First-party versions must match the workspace lock. Reject a different commit, path, source, content hash, dependency edge, capability, native binding, callback grant or test package.
5. Reopen each lock without network access. Require the same package versions and identities, then check and run each program offline. All five applications and the final unchanged source snapshot must pass. Run `published` after a push to `main` when the public commit exists. A PR can use `consumers` before its commit is published.

The [installation commands](../tools/contracts/installation.blood) add `tls`, `tls.io` and `mssql`, then check and run the driver example. They add `sql`, `mssql.sql` and `tds` to that application and run the combined example. Each stage reads the lock written by `blood pkg add` with `--frozen --offline`. Every existing package must keep its identity when the codec becomes a direct dependency. Compare `consumer-install-driver.json` and `consumer-install-combined.json` in the reports.

* `published` uses `github:culpritsql/blood-mssql` with `--rev` and the full commit ID for every driver package. It checks the generated manifest after each stage. A branch or tag fails even if it points to the right commit. This command never writes to the remote, creates a tag or publishes a package.
* `consumers` uses the temporary repository's file URL with `--branch main` and `--offline`. That local branch and the fixture tag point to the same commit. Git is restricted to file transport.

Blood rejects a package cache inside the checkout. When the configured temporary directory is inside the checkout, the verifier creates a private directory under `/tmp` for consumer checks. Local Git fixtures use the same fallback for paths that cannot appear in a file URL. The `--reports` directory can stay in the checkout.

## Missing fixture checks

The offline `preflight` command runs the staged live cases without supplying the database settings. Each named case must fail with its own namespace's `MissingFixtureSetting` type. Only the setting reader raises that type. Invalid ports, malformed trust stores and unexpected result shapes have distinct errors. Both the stock and dialect inventories must pass.

The [diagnostic checker](../tools/evidence/live.blood) verifies the complete message, case name, type, namespace and a canonical positive decimal tag. Blood uses the tag for the position of an error in a propagated failure set. A helper can change that position, and two variants of one type can share it. The [negative tests](../tools/evidence/live_tests.blood) cover wrong types, malformed tags, unrelated names and extra output. The live command still requires every case to finish successfully and the independent SQL observer to confirm its effects.

## SQL Server runtime

The lab [pins the Linux x86-64 image by digest](../tools/lab/container.blood). The current pin is SQL Server 2025 CU11 GDR1 for Ubuntu 22.04. A successful readiness query records the actual engine build and edition in the `server` artifact. Qualification on each supported platform requires an independent run.

The development host used translation on Apple silicon. Microsoft [does not support this container configuration](https://learn.microsoft.com/en-us/sql/linux/install-upgrade/quickstart-install-docker?view=sql-server-ver17). The previous 17.0.5035.5 build sometimes failed before accepting connections during LSASS startup. Runs on 17.0.5075.4 completed both the regular and dialect suites. This observation cannot establish that the underlying engine startup defect is fixed. A failed launch fails the check. It earns no test credit.

## Review and acceptance

* Process, filesystem and environment capabilities belong to this tool. No new capability enters the codec, driver or adapter. Use a single ownership transfer for every scratch directory, child and server. Cleanup failures must be visible even when the primary check fails.
* Subprocess timeouts are independent of SQL operation timeouts. Avoid unbounded waits on observers. The runner must fail when an external tool cannot start or its results are incomplete.
* Keep all compiler and driver tests in Blood. SQL files supply independent server operations. SMT-LIB files supply independent arithmetic obligations. External executables remain separate tools. There is no runtime dependency on them.
* Test the decision functions with malformed reports, stale proofs and altered dependency edges. Exercise success, failure and cancellation of actual host operations. Run consumer, proof and live checks with the native command. The only shell entry point selected by this verifier belongs to the pinned Microsoft server image. The host tool starts processes with argument vectors.
