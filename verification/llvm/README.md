# Symbolic execution of emitted functions

This suite checks contracts against LLVM IR emitted from the same package sources used by the driver. The independent [SMT lemmas](../smt/README.md) check the corresponding mathematics, including induction arguments that extend beyond one call.

## Running the suite

With Blood 0.0.30, LLVM 21 (`llvm-link`, `llvm-extract`, `opt`), [SAW 1.6](https://galoisinc.github.io/saw-script/1.6/saw-user-manual/verifying-code.html), Yices and Z3 on the executable search path, run this from the checkout.

```console
cd tools
blood run --frozen -- symbolic --reports ../.blood/evidence
```

The runner records tool versions. The current development host uses LLVM 21.1.8 on little-endian Apple silicon. The paths in this directory assume the pinned compiler's ABI and 64-bit layout. A release or platform change requires fresh evidence and layout review. Running `verify` does not run `symbolic` or `coverage`.

By default the build uses the host target. To reproduce CI on a host with the required tools, run this from `tools`.

```console
blood run --frozen -- symbolic --target aarch64-apple-darwin --jobs 4 --reports ../.blood/evidence
```

The [target checks](../../tools/llvm/platform.blood) require one matching compiler manifest entry, one matching triple and one Apple ARM64 data layout in every emitted module. [SQL Browser error checks](../../docs/proofs/endpoint-choice.md) use the target OS constants. The Linux runner executes the verifier. These contracts cover the emitted Apple ARM64 IR only.

For a development edit, `blood run --frozen -- symbolic --subject tds.decode_double_byte --jobs 2` selects the named function, its registered observers, required callees and their earlier proofs. Each subject is checked once per invocation. Both focused and full checks accept one to ten workers, capped by the task pool width. A focused result has only the `focused-complete` marker and omits the whole-workspace proof status. See [selection and scheduling](../../docs/proofs/proof-scheduling.md).

## From source to a proof

Before emitting any LLVM, the [prerequisite check](../../tools/llvm/prerequisites.blood) verifies that each outlined caller has a registered source, repeated callees occur earlier in the proof order and nested releases have the required predecessor. Scheduling grants no evidence. Execution checks each dependency again against completed results.

1. The [runner](../../tools/llvm/modules.blood) stages the packages, lock file and a single [entry point](reachable.blood). The entry point makes declarations reachable in an ordinary development build. Only IR is requested. The application is never executed.
2. The [inventory](../../tools/llvm/contracts.blood) combines the [component registries](../../tools/llvm/targets). Each entry owns its subject, extraction mode, retained dependencies, number of cases and one or two altered expectations. A name must resolve to one primary LLVM definition. [Generic sources](../../tools/llvm/specializations.blood) register each concrete body with its complete symbol and independent contract. Selecting one alias includes every registered specialization. Imported copies do not count. Missing or ambiguous definitions and unknown specification files fail the check. The reports retain each complete symbol with its emitted suffix.
3. [Extraction and normalization](../../tools/llvm/extract.blood) use LLVM tools. An opt-in [aggregate-return check](../../docs/proofs/compiled-returns.md) also validates a single, isolated seed substitution when every member is overwritten. Other profiles leave individual instructions to LLVM. Direct contracts recursively extract dependencies from the unmodified linked bitcode. Linking first keeps helper definitions available when the compiler places a callee in a different shard. The report still identifies the original defining shard. Constant tables additionally retain the compiler's constant globals. Fallible functions are extracted after linking shards, retaining string constants, reference-count routines and the helpers each path needs.
4. LLVM's normal inlining, scalar replacement, instruction combining and dead-code elimination simplify intermediate aggregates in the linked modes. Reader mode first moves SSA registers into local storage. Packet mode keeps their original form and uses a higher iteration limit for instruction combining. Buffer mode also outlines cold blocks. For a complete normalized definition, LLVM keeps the checked symbol public and discards unreachable definitions and literals with `internalize,globaldce`. The additional final pass preserves `__blood_buf_empty` and `__blood_rt_root` because SAW setup can allocate these globals by name even if the optimized entry has no remaining ordinary reference. SAW still receives the reachable helpers and constants. Fragments awaiting a later link keep their existing extraction profiles. A reachable allocation or an unsupported operation must still be accounted for. These passes are part of the trusted boundary.
5. The runner binds the extracted module and symbol before the [ABI](common.saw), [session](sessions.saw) and [symbolic array](readers.saw) helpers. Every extraction mode selects from the same library. The top-level experimental API directive must precede the scoped positive and negative checks. SAW executes the target with path checks. Only the separately reported [Darwin deadline callers](../../docs/proofs/deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption) assume one external clock primitive. Terminal recovery checks count each sample and require nondecreasing readings. Separate [Darwin close](../../docs/proofs/supplied-transport.md#direct-socket-close-with-a-modeled-host), [socket failure](../../docs/proofs/browser.md#socket-acquisition-failure) and [poller creation failure](../../docs/proofs/browser.md#poller-creation-failure) checks supply reviewed models for the native declarations. They retain the compiled driver and standard library code. Z3 discharges goals through SBV or What4. Selected array proofs use What4 with Yices. Symbolic array prefixes use SAW's experimental support. No undefined-behavior checks are disabled.
6. Each positive partition must yield exactly one success for this symbol. The same process checks independently scoped, altered postconditions after the successful partitions. For grouped contracts, only the first group runs these checks. Each change must select a unique location in the original script and give a distinct first-group script. The [transcript validator](../../tools/llvm/transcript.blood) requires ordered control boundaries, a counterexample to the first changed postcondition, a matching solver stack, the expected source or method-spec location and a complete final marker. A caught error alone never counts. Warnings, timeouts, missing solvers and incomplete or duplicate results fail the run.

### Library comparisons

A calibration with SAW 1.6 on this host compared a one-byte search key to a distinct symbolic byte, followed by two exact matches. The dynamic library comparison admitted the first index. Using the fixed bytes 65 and 97 returned the correct second index. Treat this behavior as a limit of the verification environment. No claim about the native library follows.

Before checking each direct target or outlined region, [the runner](../../tools/llvm/comparisons.blood) recursively extracts the symbol and its direct callees from the final bitcode into a separate inspection file. LLVM must report the requested root. A remaining reference to `memcmp`, `bcmp` or `__memcmpeq` in that graph rejects the run. This permits unrelated helpers and comparisons lowered by ordinary LLVM optimization. The inspection never changes the module passed to SAW. Indirect runtime calls and comparisons outside a checked region remain separate obligations.

## Running independent checks

The [proof runner](../../tools/llvm/batch.blood) snapshots the environment once. The [queue](../../tools/llvm/proof_queue.blood) dispatches direct contracts, loop, composition and continuation proofs under one worker limit. Every grouped contract shares a single prepared bitcode module. The first group owns the altered expectation. Each [outlined caller](../../tools/llvm/region_schedule.blood) waits for every required observation, group and prior region. A failure stops new work once visible to the workers. The owner joins the running workers before releasing the workspace. It checks all results and the ordered region symbols before writing the summary tables. The successful run includes individual timings in `proof-jobs.tsv`.

Buffered reader mode lets LLVM replace a short constant copy with a fill before a byte comparison. Specialized reader mode keeps only the selected entry public and propagates its actual constant search byte through the retained helpers. This exposes the 16-byte search path to SAW. See the [login validation limits](../../docs/proofs/opening-extensions.md) for what happens on longer inputs.

Optimized reader mode internalizes every definition except the selected entry point, removes unreachable definitions and uses LLVM's stock `default<O1>` passes. It preserves the symbol, inputs, emitted guards, expectations and independent altered-result check. The recursive comparison check still runs on the optimized closure.

## Iteration evidence

The [compiled loop procedure](../../docs/proofs/compiled-loops.md) checks outlined regions and the enclosing control flow. A change to the checked instructions requires a new review. The [numbered layout check](../../tools/llvm/numbered_layouts.blood) permits only unambiguous permutations of otherwise unused type numbers with the complete graph preserved. A linked call to a separately verified subject must use the emitted definition already checked in the same run. Progress on the repeated edge has its own negative control.

## Allocation and completion

[Composition checks](../../tools/llvm/composition.blood) connect verified regions across runtime boundaries. The checker verifies the exact surrounding operations, call order, allocator symbol and ABI. The [typed row conversion](../../docs/proofs/symbolic-adapter.md#typed-row-conversion) retains one checked backedge with a strictly decreasing number of rows remaining. The outlined contracts assume successful allocation of valid private storage. For the typed row column list, a [separate module](../../tools/llvm/record_creator.blood) also checks the actual grant and creator on one initialized thread with the cache disabled. Their entries in `composition.tsv` name the complete callee symbols. The full owner is retained for comparison. The region-only module used for SAW omits that owner and inlining sources. A composition cannot be substituted for an iteration or a direct contract.

[Continuation checks](../../docs/proofs/symbolic-exchanges.md) split callers at host operations, such as a deadline check or a request for another stream event. The [runner](../../tools/llvm/continuation_run.blood) checks the wrapper, caller branches, opaque call identities and signatures. The proof starts with a specified returned status. It covers the driver's decision for that status. The host still has to return an admissible result and make progress under the stated scheduling assumptions.

## Interpreting a result

Keep the complete report directory. It contains the tree identity, compiler manifest and versions, extracted bitcode, instantiated scripts, raw transcripts and the following indexes.

* `symbolic.tsv` associates each verified target with its primary definition, extraction mode and verdicts. The `host_assumption` column here and in `proof-status.tsv` identifies the external clock, single-call close, combined clock and close, socket acquisition failure or poller creation failure assumption for each caller. The separate `partition_laws` column counts the separate proofs of domain coverage and related arithmetic identities for that target. The `partition_law` column in `proof-jobs.tsv` names each required law and profile.
* `host-models.tsv` records the Darwin close, socket failure and poller creation failure checks separately. Each row identifies the assumption, linked primitive, check, counterexample and raw transcript. None contributes to direct driver counts.
* `loops.tsv` records each owner and outlined symbol with its proof count and the number of counterexamples. A missing file means this stage has no complete evidence.
* `composition.tsv` records separately proved regions and their required runtime boundary.
* `continuation.tsv` records regions that consume a returned effect, the checked boundary and the operations assumed by the proof.
* `proof-counts.tsv` counts source subjects per package, with and without a direct compiled contract, and gives their percentage to one decimal place. The columns `without_host_assumption`, `with_external_clock`, `with_modeled_close`, `with_clock_and_modeled_close`, `with_modeled_socket_failure` and `with_modeled_poll_failure` partition covered sources. The joint column requires one body verified under both assumptions in the same execution. Separate clock and close receipts cannot be combined. Use the header when comparing older reports. The joint, socket failure and poller failure columns were added separately. Reports before the close model used `without_clock_assumption`. A generic source contributes one row after all registered bodies pass. A focused check cannot publish counts. A percentage measures which sources have a contract. It cannot certify completeness of any input domain or user operation.
* `proof-status.tsv` lists [every reviewed function](../obligations.json), including those with no direct compiled contract. An inlined caller does not confer full coverage on its callees. A single partition may specify one property or one input class.

Read the [component notes](../../docs/proofs/index.md) and each script's preconditions before drawing a conclusion. A negative control detects a specific wrong expectation. It does not show that the specification captures all required behavior. The symbolic checks assume the stated valid representations, initialized regions, disjointness and storage bounds. Some successful paths require preallocated capacity. Individual proofs can check missing or truncated data without modeling growth or external allocation failure.

Compiler lowering, optimizer correctness, instruction selection, runtime services, the operating system, TLS and SQL Server are external dependencies. Proving caller preconditions, loop refinement, failure composition and arbitrary execution histories remains part of the [verification plan](../../docs/proofs/roadmap.md). A run counts only when the evidence has a completion marker for the matching tree.
