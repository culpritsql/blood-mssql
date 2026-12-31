# Verification strategy

[Architecture](architecture.md) · [Conformance inventory](conformance.md) · [Adapter contract](adapter.md) · [Measured scope](proofs/index.md) · [Blood verifier](verification-tool.md)

**Release question.** For a named Blood build, server build and feature set, can the client preserve every supported SQL value, associate every reply with the right operation, and return a reusable connection only when synchronization is certain?

The claim is scoped to the [supported profile](conformance.md). No test run proves every server version, network schedule or TLS implementation. An exhaustive proof about an abstract state machine also needs a check that the shipping code follows it. Keep those claims separate in the release report.

## 1. Evidence per requirement

Assign every supported rule, rejected feature, public operation and resource boundary an ID. For each ID record its spec section, implementation owner, model or reason a model does not apply, positive and negative tests, relevant live scenario and last evidence. Split an ID when one subcase can remain untested. Any unknown classification stays open. Changes to the compiler, protocol, dependencies, supported types or public contract reopen affected rows.

| Evidence | Required result | What it establishes |
| --- | --- | --- |
| Static checks | `blood check --frozen` and `blood lint --frozen` pass. Inspect the lock graph and consumer capabilities. | Names, types, declared effects and compiler-checked ownership for this toolchain. Blood contracts such as `requires` are runtime checks. |
| SMT | Each labeled property has a satisfiable domain, an unsatisfiable violation and the expected counterexample for each supplied mutant. | Universal facts about the [stated arithmetic models](../verification/smt/README.md). Equivalence with Blood expressions is separately reviewed. |
| Symbolic execution | [SAW](../verification/llvm/README.md) discharges every partition over the pinned compiler output. A wrong postcondition fails with a concrete counterexample for each function. | The exact postconditions on the declared input domains, conditional on the toolchain and caller assumptions. |
| Runtime coverage | Recorded positive LLVM counters or documented inlined calls with an exclusive measured callee. | Evidence of execution only. Branch, schedule and functional properties need separate checks. |
| Model | Full exact space exhausted, safety and liveness verdicts `Proved`. | Every reachable state in the declared finite abstraction respects the stated invariant under its fairness assumptions. |
| Refinement | The real, deterministic transition functions conform to the independent model with matching next states and observable actions. | Model and implementation agree over the enumerated domain. |
| Examples and properties | Byte fixtures, malformed fixtures, differential tests, generated inputs and all retained counterexamples pass. | Correctness for those observations. Random trials remain sampled evidence. |
| Scripted peer | Independent expected bytes and fault schedules pass with bounded time and resource accounting. | Specific adverse conditions, including responses a real server should never send. |
| Live | Each required scenario executes against a fresh SQL Server and records client and independent server observations. | Interoperability with that server and environment. |
| Consumer | A clean project fetches and checks the public packages and runs the same representative operations. | Packaging, public visibility, capability grants and layer composition work outside the workspace. |

A test name or a coverage percentage alone is insufficient. Report runnable scope, executed counts, unsupported cases, invalid test setup and inconclusive proofs explicitly.

## 2. Formal models in pure Blood

Use [`verify` at the pinned release](https://github.com/anomalyco/blood/blob/v0.0.28/pkg/verify/README.md) only in tests. Derive a small specification from MS-TDS and the public contract independently of production predicates. A model cannot call the production decision function to compute its expected answer. Keep wire examples independent of both encoders and decoders.

| Model | Finite domain and actions | Safety obligations |
| --- | --- | --- |
| Opening and ownership | Socket absent, borrowed, moved to handshake, moved to stream, released. Poller absent or live. Drive success, wait, error, cancel and timeout at every handoff. | At most one owner per resource. Login bytes only on a verified session. No handle returned before final login. Every terminal path balances acquisition and release. |
| Request and reply | One connection, two consecutive distinguishable operations, no bytes, partial send, flushed, metadata, rows, error, MORE, final DONE, EOM, EOF and deadline. Include actions illegal in each phase. | At most one in flight. No rows before metadata. No result or diagnostic crosses operation IDs. A complete error drains or retires. No hidden replay. |
| Cancellation | Cancel before send, during write, after flush, after a partial row and concurrently with ordinary completion. Acknowledgment absent, valid, duplicate or late. | One ATTENTION at most per request. Ordinary completion after ATTENTION cannot unlock the session. Reuse requires acknowledgment and a clean boundary. Retired state is absorbing. |
| Transactions | Autocommit and two distinguishable nonzero descriptors. Begin, command, error, cancellation, rollback, commit, mismatched descriptor, unexpected end and lost acknowledgment. | Only the active descriptor is sent. Rollback-only refuses writes and commit. Lost commit is never replayed. Cleanup cannot erase the primary error. |
| Adapter | Two callers, two transaction IDs, one connection, request kind, checkout, return, disposal and provider exit. | No aliasing, stale handle reuse, automatic work on another transaction, implicit second connection or close while borrowed. |
| Framing and values | Short alphabets for header, length class, payload, marker, token kind, null bit, chunk and cursor. Exercise larger widths with concrete boundary vectors. | The cursor stays in range. Parsing consumes input, waits or fails. Splitting a valid message never changes its meaning. No allocation before a size check. |

For each model publish initial states, enabled and refused actions, abstraction function, finite bounds, explored states, edges, greatest depth and a witness for each required transition. Encode repeated equivalent packets as self-loops only after checking that the abstraction preserves all decisions. Test the actual 8-, 16-, 32-, 64- and 128-bit boundaries outside the reduced domain.

* Use exact `explore` with deadlock detection. Make a terminal state explicitly quiescent. Assert reachability of success, failure and cancellation. An unreachable test condition cannot satisfy an obligation.
* Check liveness with `liveness` on the exact graph. With monotonic time advancing, finite deadlines and scheduled waits returning, every open or pending request eventually settles or retires. Include a permanently silent peer. Never assume a successful response or acknowledgment. No deadline guarantee extends across a host call that never returns.
* Exercise `conform` on all legal and offered illegal actions. Use `refine_out` for state plus effects, including send, close, drain and result publication. Compare the actual implementation’s observation after each step. Restore snapshots of pure values only. Real descriptor lifetimes need instrumented I/O tests.
* Require `assert_proved()` for proof obligations. `Bounded`, `Unknown`, `Sampled` and exhausted budgets do not satisfy them. Save, shrink and replay violations. Test deliberate mutants such as early reuse after ERROR, accepting ordinary DONE for cancellation, clearing the wrong descriptor or counting a procedure twice. The corresponding check must fail.

## 3. Wire and failure tests

**Vectors.** Keep small, reviewed, synthetic byte examples with direction, section, expected values and exact consumed length. Include Microsoft’s [MS-TDS examples, chapter 4](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/), independent handwritten cases and captures generated only with synthetic data. Compare semantic fields for nondeterministic values. Verify both directions separately. A symmetric bug can survive a round trip.

**Generation.** For short vectors try every split, every truncation, coalescing, header and payload cuts, zero and maximum lengths, malformed offsets, inconsistent metadata, missing terminators, impossible status combinations and trailing bytes. Generate longer legal streams with seeded `std.Tape`, vary packet size independently of TLS record size and compare whole versus chunked decoding. Preserve failing seeds and minimized bytes in regression tests. Include empty, null, maximum and out-of-range values for every advertised type and precision.

**Independent checks.** Compare normalized requests, result shapes, values, errors and transaction effects against independent wire fixtures and a separate SQL session. Resolve disagreements against the specification and SQL Server. Treat unexplained differences as failures.

**Scripted peer.** Drive the public client over loopback with a test certificate and scripted TDS messages. Split TLS reads, stall a write, close at every phase, race cancel with normal DONE, omit the acknowledgment and coalesce messages. Inject DNS, random, poller, timeout and shutdown failures through Blood services. Track opened and closed handles, poll registrations, pending bytes, request count and deadline. Verify that required errors are returned within budget, no application operation is resent and terminal handles refuse further I/O.

## 4. Real SQL Server end to end

Run against an isolated SQL Server 2025 Developer instance with a recorded immutable image ID, ephemeral credentials, private test CA, a server certificate with the intended SAN, strict encryption and a loopback-only random port. Use a fresh database and least-privilege application login. An independent administrative client handles fixture setup, readback and controlled disconnects. Wait for a real authenticated readiness query with a deadline. Tear down the server and secrets on all exits. Never use an existing development or production database.

A live test goes through the package’s public entry point, real TCP, verified TLS, SQL login, TDS, the SQL engine, and the same result decoder used by applications. Record the server build, test identity, negotiated encryption, packet size, database name, session ID and transaction observations. Use a TLS 1.3-only client with verified identity and a strict server. `encrypt_option` alone cannot distinguish TLS versions. Never retain credentials, raw login packets, secret parameters or private keys.

| Scenario | Operation | Independent acceptance check |
| --- | --- | --- |
| L01 Login | Connect by trusted DNS name or IP SAN. Exercise system roots where available and explicit CA roots. | Server confirms target database, login, encryption, recognizable application name and one session. A second query uses the same session. |
| L02 Refusal | Empty or wrong trust, mismatched SAN, bad password and missing database. | Identity failures precede login. SQL authentication failures return the expected server number. No connection is published. |
| L03 Binding | Bind repeated and out-of-order positions, quotes, Unicode including supplementary characters, empty strings, embedded zeros, bytes and typed nulls. | Literal data stays a single value. Read back values and SQL types independently. Check the user parameter ceiling and one above. |
| L04 Types | Round-trip the 19 type families. Compare all 779 decimal precision and scale combinations with SQL literals, every temporal scale, money limits and the Unicode MAX boundary. | Seed rows from an independent SQL client first. Reverse direction with driver writes and independent canonical SQL or binary readback. |
| L05 Framing | Requests and responses shorter than, equal to and longer than a packet, many packets, large MAX values, empty and multiple result sets. | Compare lengths, content, column order, row counts, nulls and subsequent sentinel query. |
| L06 Completion | Mixed SELECT and DML, zero updates, NOCOUNT, PRINT, nested procedure completion and a late error. | Check statement order, absence versus zero, no duplicate summaries, first diagnostic and no stale rows on the next query. |
| L07 Errors | Syntax, duplicate key, check constraint and server-raised error. | Confirm number, severity, state and line. After a nonfatal error run a distinct query on the same session. |
| L08 Transactions | Commit, caller error, server error, failed cleanup, nested attempt and rollback. | A separate session checks durable rows. The driver reports a clean descriptor and SQL shows `@@TRANCOUNT = 0` and `XACT_STATE() = 0` after completion, or the connection is retired. |
| L09 Batch cancellation | Interrupt a running batch after a partial result by request deadline, pinned deadline and task cancellation. | SQL observes the start and stop of three WAITFOR requests. Require an acknowledgment, a distinct sentinel result on the same connection and clean transaction state. Check rollback of ID 90. |
| L10 Disconnect | Terminate only the test session during a request. Drop the reply to COMMIT in a controlled transport test. | No replay or false commit success. A separate connection checks the final state exactly once using a unique operation key. |
| L11 Stock adapter | Exercise typed rows, parameter binding, updates, transactions and error conversion. | Compare rows, durable effects, stale IDs where applicable and session ownership. |
| L11b Optional provider | Exercise `sql.Db` on the proposed dialect. | Verify ID handling, scope cleanup and the provider’s separate committed write 112. |
| L12 Packaging and lifecycle | Build clean consumers, loop connect, success, failure and close, then close after cancellation. | Driver graph excludes `sql` and FFI. Adapter resolves one driver revision. Descriptor and server session counts return to baseline within a bounded grace period. |
| L13 RPC cancellation | Repeat all three L09 interventions on parameterized `sp_executesql` with two result sets. | Observe each interrupted RPC independently. Require successful recovery, same-session reuse, and absence of uncommitted write 91. |
| L14 Transaction manager | Request all five explicit isolation levels. Read the actual server session setting. Use repeated Unicode savepoint names and rollback in an explicit and a scoped transaction. | Keep one live descriptor, preserve changes before the selected marker and verify the resulting data after commit. |
| L15–L18 Extended values | Exercise XML and malformed XML, legacy LOBs, CLR UDTs, variant bases, typed NULLs, negotiated UTF-8 and legacy collations. | Check value, type and storage metadata separately. Reject a malformed document and confirm reuse after the SQL error. |
| L19–L20 Procedures | Bind scalar input, by-reference output and populated and empty TVPs. | Match parameter ordinals, status, columns, Unicode, NULL and row order. |
| L21–L23 Streaming | Read more than 18 MB, drain a later result, surface a late error and cancel inside the visitor. | Check exact row order and bytes, preserve the server error and independently observe a stopped command before reuse. |
| L24–L27 Bulk transfer | Roll packet IDs, use an escaped table name, a trigger, generated columns and a transaction, then fail a producer after an incomplete write. | Verify defaults, identities, projection order, empty and multi-packet values and rollback. Read committed rows and trigger totals from a separate session. Verify no partial write persisted. |
| L28–L29 Connections | Upgrade an owned connected socket and parse both redacted connection-string grammars. Repeat with aliases common to both grammars and an explicit certificate name. | Verify strict TLS, application and host identity, packet size, parallel dialing option and read-only login intent. |
| L30–L31 Bulk type matrix | Load every baseline scalar, typed NULLs, variant bases and fixed-width fields. | Compare server values with the SQL and RPC fixtures independently. Check padding and variant metadata. |
| L32–L33 Streaming RPC | Stream a TVP procedure through late outputs and an observed interruption. | Drain suppresses events and retains validated outputs. Cancellation suppresses outputs, stops the request and restores synchronization. |
| L34 Named instance | Use a controlled loopback UDP responder and the real SQL Server listener. | Validate the instance request and the returned endpoint, then verify the strict session. This exercise substitutes a responder for Microsoft SQL Browser. |
| L35 Collations | Enumerate one server representative of every available locale and code-page pair. | Match the reported locale, code page, raw encoded bytes and decoded text. Record the observed domain per server build. |
| L36–L39 Bulk server decisions | Reject a failed CHECK, a duplicate key and a setup that would suppress a trigger. Accept a load with the trigger enabled. | Match errors 547, 2627 and 5304. Check that the denied setup never calls its producer, rollback is mandatory on duplicate key and only the permitted rows and trigger effect persist. |
| L40–L41 Trigger completions | Follow a triggered two-row insert with a result in both SQLBatch and parameterized RPC. | Preserve trigger and statement counts in order, validate the outer RPC status and roll back all writes. |
| L42–L45 Text policy | Return malformed UTF-16, code-page 936 and UTF-8 bytes from SQL Server. Exercise strict and opt-in behavior, an ordinary RPC and a streamed procedure in a transaction. | Compare the raw server bytes and replaced strings. Keep the two policies independent, retire a failed decoder and check the following sentinel field and session after a valid conversion. |
| L46 Parallel dial | [Start two loopback candidates](../tests/live/parallel_tests.blood). One reaches a bound port with no listener. The other opens a real encrypted session. | Check both starts, all returned descriptors closed once, SQL identity and reuse. This exercises the race on one host. A multi-subnet deployment remains open. |
| L47–L48 Streamed field | [Read a 16,711,680-byte field](../tests/live/stream_field_tests.blood) and a following value. Then try a separate 16,777,216-byte field whose envelope pushes the row over budget. | Inspect every delivered byte. Require zero published rows, a limit error and a retired connection on overflow. |
| L49–L51 Bulk storage | [Transfer legacy LOBs and CLR values](../tests/live/bulk_storage_tests.blood), including Cyrillic, supplementary characters, empty and NULL values, hierarchyid and geometry. Send a bad serialized value after a valid prefix. | Compare server contents, lengths and binary serialization. Require SQL error 6522 and independently check no prefix survived the failed load. |
| L52 Route | [Issue a redirect](../tests/live_driver/route_tests.blood) from a scripted TLS peer. Authorize the exact destination and use a separate TLS identity and login for SQL Server. | Require a fresh caller-selected session on the real server. The first hop uses synthetic credentials. A production routing service remains open. |
| L53 Session sequence | [Exercise one session](proofs/session-sequences.md) through parameterized queries, a transaction, an error and a bulk load. | Check ordered sets, typed values, exact counts, binary savepoint rollback, commit, deliberate SQL error, recovery and bulk readback. |
| L54 Count budget | [Repeat alternating updates](../tests/live/response_limits_tests.blood). Isolate loop control with NOCOUNT and run a control with it off. | Preserve 4,096 counts, including 2,048 zeros, and report a total of 2,048. Reject count 4,097. |
| L55 Result sets | Emit one distinct ordinal per set. | Preserve all names, boundaries and values in 256 sets. Reject set 257. |
| L56 Diagnostics | PRINT each ordinal. | Preserve 256 messages in order. Reject message 257. |
| L57 Rows | Read an ordered series. | Check all 100,000 integers. Reject row 100,001. |
| L58 Cells | Read 10,000 rows of 100 columns and then add one single-cell result set. | Check every value. Reject cell 1,000,001 even in a different set. |
| L59 Column width | Select 4,096 named columns in one row. | Verify every ordinal, name and value through column 4,096. SQL Server also limits the SELECT list, so malformed wider replies use local fixtures. |
| L60 Active RPC and task cancellation | Pause a transactional visitor after one row. Wait for the independent observer to see the server in WAITFOR. Cancel the enclosing scope from a sibling task, then return Continue. | No further delivery. Require a Cancelled error with unknown outcome, an acknowledged interruption, rollback-only state, successful rollback and reuse of the same session. |
| L61 Active RPC and deadline | At the same observed server boundary hold the visitor through the request deadline and return Drain. | Require Timeout with unknown outcome, no further delivery, a stopped server request, no delayed write and a clean original session. |
| L62 Buffered completion | Stall after INSERT OUTPUT has delivered its row in the final packet. | Require Timeout with completed outcome, durable key 120 exactly once, no later event and a reusable session. |
| L63 Visitor error | Fail the visitor with the value from INSERT OUTPUT in a transaction. | Propagate the original application error and retire the connection. Reject another command as unsent and independently confirm rollback of key 122. |
| L64 Nested procedure | Bind two output slots out of declaration order and send 257 table rows. | Check both sets, the inner status, aggregate bytes and totals, then both final outputs and the outer status. |
| L65 Drain inside an inner procedure | Stop delivery on the first row. | Only metadata and one row reach the visitor. The complete RPC yields the outer status and both outputs. |
| L66 Late nested error | Insert key 124 in a transaction and drain a procedure that throws after its two sets. | Report server error 51064 without a successful result. Require session reuse and verify rollback from a second connection. |
| L67 SQL batch and nested calls | Declare a three-row table variable, invoke the procedure and select its status and both output variables. | Check all three sets and a subsequent query on the same connection. |
| L68 Raw document streams | Split surrogate pairs across rows in FOR JSON and transactional FOR XML. | Check the exact first row size, concatenated bytes, count and reuse. |
| L69 Truncated diagnostics | Trigger conversion error 245 and a truncated PRINT. | Preserve severity, line number and the next result after display decoding. |
| L70 Feature negotiation | Open all eight JSON, VECTOR and UTF-8 combinations. | Check grants, returned types and pre-send refusal of unnegotiated values. |
| L71 Native RPC | Send a multi-packet document, 1,998 dimensions, NULLs and malformed JSON. | Check values, rejection and continued use of the session. |
| L72 Native bulk | Load JSON and VECTOR into a temporary table. | Read their typed values, validate independently in SQL and verify rollback. |
| L73 Ordered batch | Interleave PRINT, rows, a severity 16 error and later results. | Check all twelve events and the final diagnostic. |
| L74 Transactional counts | Delete zero rows and request COUNT and COUNT_BIG. | Distinguish an absent count from zero and preserve both integer widths. |
| L75 String binding | Exercise VARCHAR and NVARCHAR including long inputs and unrepresentable characters. | Inspect the server-observed types and require safe refusal before sending. |
| L76 Prepared reuse | Execute, reject a binding, stream and attempt callback reentry. | Preserve the handle, refuse reentry and release the connection to its owner. |
| L77 Prepared transaction | Prepare inserts and a parameterless aggregate inside a transaction. | Check the counts and durable sum on the same connection. |
| L78 Native raw JSON | Send identical JSON through two negotiated encoding profiles. | Compare the raw UTF-8 and UTF-16LE bytes with fixed independent strings and check the typed reply. |
| L79 Module creation | Create a function and procedure in standalone batches inside a transaction. | Call the procedure, roll back and require both catalog entries to be absent. |
| L80 Geography | Read a point, bulk insert a known serialization and a NULL. | Check the CLR name, SRID, coordinates, NULLs and rollback. |
| L81 Name comparison | Request overlapping labels with a SQL NULL and a non-ASCII label. | Verify first-match ASCII folding, default exact selection, absent row and unchanged session. |
| L82 Dynamic UPDATE | Bind Unicode, embedded bracket names and NULL assignments and predicates. | Reject incomplete updates, check reuse, transaction execution, counts and unchanged nonmatching rows. |
| L83 Connection health | Inspect idle input and run a test batch before and inside a transaction, then ping after commit. | Check session identity, transaction depth and state in the callback and after return. |
| L84 Connection reset | Change database, language, DATEFIRST, isolation, a temporary table and read-only session context. | Refuse an active transaction. Reset twice on the same SPID, verify each setting and a clean transaction, then confirm shutdown independently. |
| L85 Pull delivery | [Return a live RPC](../tests/live/owned_stream_tests.blood) from a local builder with integer and Unicode inputs. Retain all six events through connection close. | Compare events, counts and RPC status with callback execution. Check the same SPID after both requests. |
| L86 Early finish | Stop after the first row of two sets. Repeat with a trailing THROW. | Require both counts on success and the late server error on failure. Confirm a clean session in each case. |
| L87 Suspended cancellation | Hold the first row until an independent observer sees WAITFOR. Cancel before the delayed INSERT. | Verify the request stopped, no key 94 was written, no cleanup fault occurred and the original SPID remains usable. |
| L88 [Query invalidation](../tests/live/notification_tests.blood) | Register a batch, roll back, change the target from another session and register a bound query with a shorter lifetime. | Match both correlation strings, the update and timeout causes, empty waits and the independent subscription lifetimes. Verify the committed change and closed conversations. |
| L89 Denied broker receive | Deny RECEIVE to the application on a separate queue. | Preserve the server error, retire the aborted transaction and release the connection without repeating rollback. |
| L90 Interrupted broker receive | Cancel after the observer sees a suspended WAITFOR on the idle queue. | Require cancellation without cleanup failure, stopped request, no active transaction and reuse of the original session. |

For L54–L58, first prove the session remains usable at the limit with a new command and the same session ID. Cross the limit in a separate request. Require the exact limit name, a receive-stage error, unknown outcome and a retired connection. L59 checks reuse at the supported width.

The local Apple Silicon run used x86-64 emulation for the server. Keep that evidence separate from native x86-64 Linux. Require a native Linux run before claiming that target, and a separate passing matrix for every added OS, server build family or authentication method.

## 5. Release decision

* Use focused checks during development and run the complete offline suite before release. Use a fresh cache or `BLOOD_NO_VERDICT_CACHE=1` for evidence. Run deterministic tests in debug and optimized native mode, pure model and property tests in the VM where supported, guard and sanitizer suites separately, and seeded fuzz campaigns with recorded budgets. The [Blood testing guide](https://github.com/anomalyco/blood/blob/v0.0.28/docs/guide/testing.md) defines the different runners.
* Keep live tests explicitly tagged. A missing server, absent credentials, skipped required case, zero selections, stale cached verdict, crash, hang or incomplete cleanup fails the live job. Check that the selected case IDs equal the expected inventory before accepting its summary.
* Record commit, toolchain, lock hash, server image, host architecture, command, run time, test IDs, model statistics, seeds, mutation results, live observations and redacted failure traces. Check the evidence against the inventory. Missing evidence is a release blocker for the corresponding claim.
* Codec, driver and adapter releases are separate decisions. Require every in-scope row to pass its declared checks and a rejection test for every unsupported family. Never label the entire protocol, dependency stack, compiler or external server formally verified. Blood’s TLS warning remains in effect regardless of test results.

### Standalone batches and spatial storage

Two compatibility checks isolate SQL features that depend on the execution context.

* Send each module definition through its own SQLBatch. The fixture owns a schema in the disposable database. It may [create functions](https://learn.microsoft.com/en-us/sql/t-sql/statements/create-function-transact-sql?view=sql-server-ver17) and [create procedures](https://learn.microsoft.com/en-us/sql/t-sql/statements/create-procedure-transact-sql?view=sql-server-ver17) there. Require a call to observe both definitions inside a transaction, then require both object identifiers to disappear on rollback. No driver change or grant on dbo is needed.
* The driver preserves CLR metadata and opaque serialized bytes. Use SQL Server's [geography point constructor](https://learn.microsoft.com/en-us/sql/t-sql/spatial-geography/point-geography-data-type?view=sql-server-ver17) and verify a fixed serialization with distinct latitude and longitude. Bulk transfer the known bytes and a typed NULL to a temporary geography column. Query the SRID and both coordinates independently, then roll back. The proof boundary for a UDT is its byte envelope. Interpreting a spatial object and executing a stored module belong to SQL Server.
