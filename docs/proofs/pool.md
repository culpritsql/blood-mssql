# Scoped pool evidence

[Pool API and ownership](../pool.md) · [Requirements S01–S04](../conformance.md) · [Input probe](liveness.md) · [Reset](reset.md)

**What counts as reuse**. A physical connection has a single owner and consumes a permit throughout opening, use, idle storage and retirement. A policy ticket authorizes either one checkout or an attempt to open. A ticket can exist without a physical connection. The owner must close or return every connection before consuming the pool.

## Capacity and progress

The [integer model](../../verification/smt/pool.smt2) uses the bounds of a positive 64-bit pool size. It checks eight properties with a satisfiable starting condition, an unsatisfiable violation and a satisfiable deliberate mistake for each.

* Tickets cover active connections, in-progress opens and vacant reservations. Their count plus idle owners never exceeds capacity.
* Physical capacity equals idle plus active plus opening plus retiring plus available permits. Check the initial state, every modeled acquisition and release transition, physical admission, a batch of evictions with any number of completed closes and final consumption. A close in progress continues to occupy capacity.
* Idle time and age use saturating subtraction. A zero limit disables expiration. A positive limit expires on equality, even when adding a duration to a timestamp could overflow a machine integer.
* Publication requires a clean pre-reset candidate, acknowledgement, clean post-reset candidate and an unexpired lease. The reset proof separately specifies the wire acknowledgement.

The [ownership state](../../mssql/pool/ownership_tests.blood) distinguishes actual identities. The [transition model](../../mssql/pool/settlement_tests.blood) gives two callers one attempt each, starting with every possible initial occupancy up to symmetry. The test explores all reachable interleavings and checks eventual permanent shutdown. Only closed states can stutter.

| Capacity | States | Generated edges |
| ---: | ---: | ---: |
| 1 | 53 | 126 |
| 2 | 470 | 1,653 |

Deliberately duplicating a loan, returning a permit too early, returning a dirty connection or losing a ticket must produce a counterexample for the corresponding invariant. The model assumes each action completes. It does not imply progress for a stalled network, an uncooperative callback or an unfair scheduler.

## Emitted code

| Contract | Input and observation |
| --- | --- |
| [retirement_reason](../../verification/llvm/mssql.retirement_reason.saw) | All eight Boolean combinations. Unavailable takes precedence over an active transaction, then cancellation. Only a ready, idle and uncancelled owner advances. |
| [check_reuse](../../verification/llvm/mssql.check_reuse.saw) | All 84 combinations of legal session phases, channel presence, transaction states and a cancellation sample. Only the three corresponding bytes are initialized in the connection. |
| [admission_error](../../verification/llvm/mssql.admission_error.saw) | All four policy error tags. Only the capacity error maps to full. No shutdown entries are fabricated. |
| [checkout_error](../../verification/llvm/mssql.checkout_error.saw) | Copy the 216 initialized bytes of a refusal unchanged and initialize the empty shutdown descriptor. This byte-level check makes no claim about pointer provenance in a nested error. |
| [checked_limits](../../verification/llvm/mssql.checked_limits.saw) | A zero maximum produces InvalidLimits with no shutdown owners. The remaining limits and configuration are uninitialized. |
| [open_reserved](../../verification/llvm/mssql.open_reserved.saw) | A healthy semaphore with no permits returns Full with empty shutdown storage. The entire pool is read-only and the only initialized fields are the semaphore words. |
| [dispose_connection](../../verification/llvm/mssql.dispose_connection.saw) | A connection that has spent its channel transfers its exact 56-byte shutdown report and returns one physical permit. |
| [close_session](../../verification/llvm/mssql.close_session.saw) | The same release plus a Closed result carrying every initialized byte of the retirement reason, scoped rollback and shutdown in order. Swapping the two 216-byte slots fails. |

The [permit checks](../../verification/llvm/pool.saw) run the emitted semaphore logic on the calling thread. Admission has no available permit. Disposal starts with any count below the unsigned 64-bit maximum, no waiting task and a healthy semaphore. The wake sequence is arbitrary. The actual atomic compare and exchange increments the count and leaves the other semaphore words unchanged. The caller's eight defer-mask bytes are arbitrary, the rest of the runtime slot starts clear, and the complete slot is restored. These checks cover one uninterrupted transition. The ownership model handles interleavings separately.

Both disposal checks start with an absent channel. They execute the consuming close, including rollback diagnostic handling. The [connection predicates](../../verification/llvm/sessions.saw) constrain dropped strings to non-owning or inline storage and retained strings to forms that require no clone allocation. The reports are initialized words. Copying these words does not establish pointer validity or prove host shutdown of a live channel.

Each contract must reject its own modified postcondition. Separate [production edits](../../tools/proofs/pool_mutants.blood) exercise the ordinary executable through a named test and assertion.

## Host and server evidence

* The [compiler checks](../../tests/refusals/ownership.blood) reject abandoned, cloned, escaped, reopened or swapped owners, and access to private slots and channels.
* Scripted peers exercise [trust and a real TLS handshake](../../mssql/fault/pool_open_tests.blood), [capacity and reentry](../../mssql/fault/pool_tests.blood), [transaction, stream and statement scopes](../../mssql/fault/pool_session_tests.blood), [competing tasks](../../mssql/fault/pool_concurrency_tests.blood), [cancellation, rollback errors and multiple shutdown failures](../../mssql/fault/pool_failure_tests.blood). The tests count handles and inspect sent requests.
* [Live cases L91–L93](../../tests/live/pool_tests.blood) check reuse by SQL Server session ID, overlapping borrowers, transaction recovery, removal of a temporary table and read-only session context, restoration of database, language, date settings and isolation. L92 samples the transaction state in a separate statement before projecting it. The live observer checks that no application sessions remain after the suite.

## Open obligations

The finite model and capacity arithmetic cover different domains. A general refinement proof still needs to connect each mutex transfer, policy ticket, permit and host call to the modeled actions, including cancellation during I/O and cleanup. The direct contracts cover individual decisions. They assume the Blood layout and the caller's cancellation sample. Proving the standard library, transport, allocator, task runtime and all system failures lies outside these contracts.
