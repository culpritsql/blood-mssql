# What has been verified

[Requirements](../conformance.md) · [Verification procedures](../verification.md) · [Full verification goal](roadmap.md) · [Direct contract backlog](contract-backlog.md) · [Features](../features.md) · [Session checks](session-sequences.md)

**Full formal verification is open.** Three kinds of evidence answer different questions. Symbolic contracts apply to the emitted functions under specific input assumptions. Exhaustive model checks apply to reachable states of stated abstractions. Executions show the behavior of particular builds, inputs and hosts. A real SQL Server exchange can detect a mistake in both a model and a parser.

At [`addd2e0`](https://github.com/culpritsql/blood-mssql/tree/addd2e05bcffa2d6cbe0d38a20536c574f3bc985) the [compiled proof run](https://github.com/culpritsql/blood-mssql/actions/runs/53234879437/job/164865648473) covered all **499 tracked TDS functions and trait implementations**, 370 of 377 native client subjects and **all 27 adapter subjects**.
Of the 896 subjects with a direct contract, 805 have at least one without a modeled host call. The rest depend on a specific assumption. 73 use only the [external clock](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption), 10 use only the [Darwin close model](transport.md#recording-a-handshake-close) and 6 require both. One covers a [socket failure](transport.md#resolving-and-opening-sockets) and one covers a [poller creation failure](browser.md#poller-creation-failure). The
[typed batch contract](symbolic-adapter.md#checking-a-complete-typed-batch)
covers one concrete row type and bounded batches. The [inventory](contract-backlog.md)
counts a subject once it has one direct contract. A contract may establish
only one field of a result or one path through a function. For example,
the [response header](../../verification/llvm/tds.response_header.saw)
covers every eight-byte header. That proof leaves the following payload
and the state of the connection to separate arguments.

## Inside each boundary

| Requirements | Implementations and arguments | What remains to prove |
| --- | --- | --- |
| W01–W02, O03–O04, Q01–Q03, Q05 | [Client wire](client-wire.md), [parameter plans and emission](symbolic-parameters.md), [symbolic framing](symbolic-framing.md), [opening extensions](opening-extensions.md) | Induction over arbitrary packet sequences, queue contents through compaction and allocation, full login fields, byte-for-byte requests and all rejection paths. |
| R01–R08 | [Reply grammar](server-wire.md), [completed results](result-access.md), [diagnostic displays](diagnostics.md), [symbolic access and ownership](symbolic-access.md), [symbolic readers](symbolic-readers.md), [compiled reply and stream paths](symbolic-response.md), [response loops](response-loops.md), [incremental decoding](stream-decoder.md), [reply induction](reply-induction.md), [stream contracts](symbolic-streams.md) | Composition of primitives with every token, partial prefix, dynamic width, error and terminal boundary. |
| D01–D09 | [Values](values.md), [row equality](row-equality.md), [native JSON and VECTOR](native-types.md), [PLP](plp.md), [symbolic value contracts](symbolic-values.md), [metadata](symbolic-metadata.md), [UTF-16 conversion](symbolic-utf16.md), [incoming data](symbolic-data.md), [extended types](extended-types.md), [LOB lengths](lob.md), [decoding choices](text-decoding.md), [code pages](codepage-replacement.md) | Every supported metadata and payload combination, all typed nulls, invalid encodings, segmented PLP and bounds on expanded values. |
| O01–O08, W03 | [Opening](opening.md), [ownership](opening-ownership.md), [authentication](authentication.md), [login guards](authentication-guards.md), [transport](transport.md), [scheduling](transport-schedule.md), [release failures](release-failures.md) | Actual runtime and TLS ownership contract, arbitrary histories of progress and failure, host scheduling and cancellation at every suspension. |
| O01, O02, O07 | [Connection strings](connection-strings.md), [Browser](browser.md), [supplied transport](supplied-transport.md), [parallel dialing](parallel-dial.md) | Every resolver and endpoint schedule, ambiguous or incomplete discovery replies, service identity and responsibility for every losing socket. |
| Q06, R08 | [Procedures](procedures.md), [callback streaming](stream-client.md), [pull queries](owned-stream.md), [raw columns](raw-streaming.md), [ordered batches](ordered-batches.md), [streamed outputs](stream-procedures.md) | Producer and visitor termination, every possible row and OUTPUT interleaving, cancellation at every offset, typed declarations across all sets. |
| Q08 | [Query notifications](notifications.md) | Arbitrary Unicode fields, packet boundaries, transaction interruptions, broker permissions and asynchronous delivery. |
| Q07 | [Bulk format](bulk-format.md), [driver and packet reuse](bulk-client.md) | Composition of metadata, charge, rows and packet sequence up to the exact submitted message. Full I/O and cleanup refinement through reply and failure. |
| Q03–Q05, S01–S04 | [Client](client.md), [connection checks](liveness.md), [reset](reset.md), [pool ownership](pool.md), [prepared statements](prepared.md), [parameterized updates](updates.md), [session decisions](session-decisions.md), [guarded transactions](guarded-transactions.md), [public exchanges](exchanges.md), [cursor and completion proofs](symbolic-exchanges.md), [scope ownership](scope.md) | Link every decoded prefix to the session, preserve liveness under the host assumptions, resource release on every exit and publication only on permitted transitions. |
| A01–A03, P01 | [Adapter](adapter.md), [external consumers](../../tests/consumers), [optional dialect](../../upstream/README.md) | Arbitrary lexical and binding histories, generated SQL, representation bounds and adapter ownership through every dispatch. The patched provider is a separate build. |

Design notes describe planned work where marked. Added features must appear in both the [feature list](../features.md) and the evidence inventory before a support claim.

## Reading a run

The [loop review](compiled-loops.md) identifies precisely which invariants have checks at an arbitrary position and which caller arguments still require proof. The separate [symbolic response inventory](symbolic-response.md) describes the tested partitions for whole-function contracts.

Start at the [verifier instructions](../verification-tool.md). Use one immutable source state. The tree identity includes uncommitted source files. A matching `tree` and `complete` authenticates the scope of a successful run only within the trusted local environment. A missing completion marker, a different tree or a stale lock file cannot support a release claim.

* **Compiler inventory.** `audit` checks the compiler outline against [the reviewed source groups](../../verification/obligations.json). `functions.tsv` links qualified functions to actual passing tests by compiler call edges and records explicit test witnesses for formatting and protocol tag implementations. A transitive path alone does not demonstrate that a test took that path.
* **Execution counters.** `coverage` starts with a fresh instrumented LLVM test executable. The counter check distinguishes a missing function from a function emitted with zero executions. For inlined transaction helpers, it requires execution of an exclusive private callee and checks the caller relationship. This measures function reachability. It leaves branches, state space and correctness open.
* **Aggregate returns.** The [return check](compiled-returns.md) records the exact condition under which a fully overwritten LLVM value can start from an arbitrary initializer. The reported `return_shape` identifies each affected contract.
* **Compiled contracts.** `symbolic` rebuilds [the selected LLVM contracts](../../verification/llvm/README.md). `symbolic.tsv` and the per-function evidence record proof partitions and counterexamples to changed expectations. A proved result tag alone cannot establish the payload, memory contents, caller precondition or end-to-end response. Each claim depends on its actual postcondition.
* **Logical properties.** [SMT checks](../../verification/smt/README.md) include satisfiable preconditions, unsatisfiable violations and satisfiable counterexamples to deliberate changes. The specification is hand-authored. The proof of a formula does not establish that the implementation computes it.
* **Finite models.** Exact exploration, liveness under fairness, refusal checks and effect refinement have different domains. The notes above give their bounds and projections. An unmodeled scheduling point or host error remains open. The negative tests in [the ownership suite](../../tests/refusals) require the intended compiler diagnostic.
* **Independent execution.** Native, optimized, VM, instrumented builds, sanitizers, generated inputs, seeded replay, real encrypted peers and isolated downstream consumers check behavior. Source mutations must produce the intended failed observation. Failed compilation, timeout and missing fixtures never count as a caught behavioral fault.
* **Server.** Each [live scenario](../verification.md) uses the isolated lab. Server identity, negotiated TDS version, connection encryption, activity during cancellation, durable state and absence of leaked SQL sessions are checked separately. Neither a successful query nor a clean session count proves local heap safety. A translated x86-64 container on an ARM host is development evidence. Native supported hardware and each external identity system need their own runs.

## Rules for reporting

State exactly which build, theorem, model domain or experiment passed. Never infer a percentage of semantic correctness from the number of functions, tests or solver goals. Never classify an unsupported extension as verified because it was excluded. Its rejection behavior is a separate obligation. The [roadmap](roadmap.md) defines what is required to close an entire operation.
