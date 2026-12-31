# Build and test

[Local verifier](verification-tool.md) · [Verification plan](verification.md) · [Formal evidence](proofs/index.md) · [Offline performance](offline-performance.md)

## Offline checks

The workspace, verifier and collation generator use [Blood 0.0.28](https://github.com/anomalyco/blood/releases/tag/v0.0.28). Keep that compiler, Git and Z3 on `PATH`. The symbolic proofs depend on the exact compiler output. Start in the repository root.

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

Add `--measure-pool` to either live command for a [release benchmark of session reuse](pool-performance.md).

Each run creates an isolated database, random credentials and a private certificate on a temporary loopback endpoint. A separate SQL client observes the running requests, checks protocol, encryption and committed data, and verifies that the application sessions ended. The verifier removes its container and volumes. It never uses an existing database. The [live case inventory](verification.md#4-real-sql-server-end-to-end) includes the response limits, rejection paths, and recovery checks. See [the image pin and host limitations](verification-tool.md#sql-server-runtime) when interpreting a run.
