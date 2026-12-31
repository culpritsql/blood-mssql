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
| [Pool.open](../../verification/llvm/mssql.Pool.open.saw), [Pool.open_with_roots](../../verification/llvm/mssql.Pool.open_with_roots.saw) | A zero maximum rejects before the clock, DNS or system roots are consulted. Checked through destruction of the caller's configuration, plus empty supplied roots in the second entry. |
| [create_pool](../../verification/llvm/mssql.create_pool.saw) | Empty trust fails at Trust with NotSent and no shutdown owner. A valid policy and nonempty trust initialize the entire capacity, unlocked mutex, open ledger and nonzero pool ID. |
| [close_connections](../../verification/llvm/mssql.close_connections.saw) | An empty descriptor with zero capacity produces an empty shutdown list. Every semaphore word remains unchanged. |
| [open_reserved](../../verification/llvm/mssql.open_reserved.saw) | A healthy semaphore with no permits returns Full with empty shutdown storage. The entire pool is read-only and the only initialized fields are the semaphore words. |
| [dispose_connection](../../verification/llvm/mssql.dispose_connection.saw) | A connection that has spent its channel transfers its exact 56-byte shutdown report and returns one physical permit. |
| [close_session](../../verification/llvm/mssql.close_session.saw) | The same release plus a Closed result carrying every initialized byte of the retirement reason, scoped rollback and shutdown in order. Swapping the two 216-byte slots fails. |
| [reserve_slot](../../verification/llvm/mssql.reserve_slot.saw) | Closed, full, create, reuse and expiration. Check the entire policy ledger, inactive-vector reset, ticket identity and birth, and the destination of every initialized word of one idle connection. |
| [Pool.stats](../../verification/llvm/mssql.Pool.stats.saw) | All nine returned counters under the emitted mutex. An idle count fits the vector length bound. The ledger, lock and physical semaphore are unchanged. |
| [discard_reservation](../../verification/llvm/mssql.discard_reservation.saw) | A ticket for its issuing pool reduces the number in use and increments invalidations. It does not release a physical permit. |
| [idle_failure](../../verification/llvm/mssql.idle_failure.saw) | All 19 locally rejected phase and transaction combinations and both ready transactions that allow a probe when a channel is missing and cancellation is masked. Check the driver cause tag, stage, outcome and absent cleanup and server fields. |
| [refuse_slot](../../verification/llvm/mssql.refuse_slot.saw) | A ticket without an owner leaves the semaphore untouched. With a spent owner it returns exactly one permit. The original failure and earlier shutdown reports survive. |
| [retire_session](../../verification/llvm/mssql.retire_session.saw) | The combined path returns the Closed report in order, releases the permit and discards the ticket. |
| [settle_session](../../verification/llvm/mssql.settle_session.saw) | For all seven legal phases and all three transaction states with an absent channel and cancellation masked, the owner is unavailable. Reset and publication are unreachable. Both reports and both capacity transitions are checked. |

The [permit checks](../../verification/llvm/pool.saw) run the emitted semaphore logic on the calling thread. Admission has no available permit. Disposal starts with any count below the unsigned 64-bit maximum, no waiting task and a healthy semaphore. The wake sequence is arbitrary. The actual atomic compare and exchange increments the count and leaves the other semaphore words unchanged. The caller's eight defer-mask bytes are arbitrary, the rest of the runtime slot starts clear, and the complete slot is restored. These checks cover one uninterrupted transition. The ownership model handles interleavings separately.

Both disposal checks start with an absent channel. They execute the consuming close, including rollback diagnostic handling. The [connection predicates](../../verification/llvm/sessions.saw) constrain dropped strings to non-owning or inline storage and retained strings to forms that require no clone allocation. The reports are initialized words. Copying these words does not establish pointer validity or prove host shutdown of a live channel.

### Construction and shutdown

The opening refusals admit SQL, access-token and integrated authentication. Dropped strings use inline or non-owning storage. The trust refusal has neither anchors nor deny entries and leaves all policy words uninitialized. This checks that the guard can run before policy validation. The empty-list shutdown check accepts any inactive address word and supplies no services. Closing an allocated list and releasing trust storage remain separate obligations.

The construction success case uses a positive maximum, a minimum at most that maximum and a nonzero anchor count below 2⁴⁸. All remaining configuration, policy and trust words are arbitrary. It requires exact transfer of the 240 configuration bytes, 120 trust bytes and five policy words. It checks all active fields of the new ledger, semaphore and mutex. The 1,024-byte runtime object must change only at the ID counter, skipping zero on unsigned wrap. This tests uninterrupted atomic increments. Uniqueness across wrap, concurrent IDs, heap ownership inside copied words and validation of anchor contents lie outside this check.

### Consuming the pool

The [close wrapper](../../verification/continuation/mssql.Pool.close.cfg) and [edge checks](../../tools/llvm/continuation_pool_close_edges.blood) follow the issued permit counter, idle list and retired list into shutdown. The [first region](../../verification/continuation/mssql.Pool.close.consume.saw) takes all 568 initialized bytes. It checks every field passed on, clears the 176-byte mutex in the final owner and leaves the settings, trust store and semaphore intact. Only an unlocked mutex can advance. The wrapper tracks the lock identity through the optional retirement call. The [lease check](../../verification/continuation/mssql.Pool.close.leases.saw) accepts exactly zero outstanding tickets.

The wrapper requests room for the idle count in the existing retirement list. The [compiled loop body](../../verification/continuation/mssql.Pool.close.collect.saw) takes an arbitrary index and a combined length at least that index. Both have 48 value bits. Each list must own a disjoint allocation within signed byte limits, with the next source entry present, a spare destination slot and a representable successor length.

* Every byte of the next 1,016-byte connection comes from the same offset of the indexed 1,032-byte idle entry. The final-byte control reads the first timestamp byte instead.
* An arbitrary byte in the prior prefix or spare suffix remains unchanged. These observations use fully initialized storage. A separate execution leaves the destination and scratch uninitialized and checks index, length, base and capacity.
* The [exit](../../verification/continuation/mssql.Pool.close.drained.saw) reaches the idle destructor with zero length and the original allocation and capacity, or with an empty descriptor. No transferred entry runs its own destructor there. The wrapper passes the combined list and original semaphore to close_connections, drops the remaining pool and returns the shutdown result unchanged.

The [bounds and rank laws](../../verification/smt/pool.smt2) use integer arithmetic. Assume completed reserve, representable total length, no live loans and a retirement count equal to the policy's own list. From index zero and the prior retired count, each step preserves the permit balance and decreases the remaining idle count by one. At exit the combined length equals the initial retired and idle counts added together. The mutants use the connection stride to index the idle list and omit an increment of the combined length.

These are continuation checks with separate arithmetic obligations. They assume the active pointer and its loaded address word refer to the same storage. A byte observation cannot establish provenance of a nested pointer or the contents of uninitialized padding. Allocation, tracker effects, trap handling, destructors and disposal of a nonempty combined list remain outside the checked regions. Every retained inline copy of a checked runtime operation must be an unreferenced definition with exactly one such call.

### Capacity transitions

The reservation check accepts any closed policy, or an open policy with no idle owner, as initialized words. The retired descriptor moves to the result and the source becomes empty on both success and refusal. With one idle owner the check uses an occupied idle slot and no retired entries, room for the resulting ticket and the driver's minimum idle count of zero. On a hit, the retired vector can be unallocated or have one spare slot. Expiration assumes a distinct spare slot. It quantifies over all 64-bit current, birth and return times and both age limits. The `pool.age` lemma equates the elapsed-time test to unbounded deadline addition. Lifetime takes precedence if both clocks expire. The old connection moves to the caller on reuse and to the retired slot on expiry. Any counter that increments must have room for the increment.

Mutex checks use [calling-thread storage](thread-storage.md). They begin with a free, healthy mutex, no contention or active unwind records, and lock tracking disabled by the runtime word at offset 240 set to one. The two lock words and both thread objects return to their initial states. These checks cover no wakeups, tracking callbacks or racing operations. The ticket contains the actual issuer address, a matching policy ID and an arbitrary birth timestamp. Disposal requires positive usage and a nonmaximal invalidation counter. At completion the whole ledger is checked, including the idle and retired descriptors. When no owner exists, the physical semaphore can start with arbitrary initialized words and must retain them.

The refusal proof with an owner supplies writable space for two 48-byte shutdown reports, zero or one in use. It checks every word of both slots including bytes outside the appended report. Without an owner it checks transfer of an arbitrary descriptor. These checks exclude vector growth and destruction of backing allocations. The combined checks establish final effects. They do not prove the timing of the capacity return relative to concurrent borrowers.

The masked cases satisfy the emitted defer-depth comparison against the interruptible floor. The direct checks leave an unmasked task lookup open. That path converts a runtime pointer to an integer and uses `llvm.uadd.with.overflow.i64`. SAW 1.6 requires a bit vector at this intrinsic and rejects the pointer operand. These checks make no assumption about a concrete runtime address.

Each contract must reject its own modified postcondition. Separate [production edits](../../tools/proofs/pool_mutants.blood) exercise the ordinary executable through a named test and assertion.

### Admission and retired owners

The [admission wrapper](../../verification/continuation/mssql.reserve_connection.cfg) rejects a cancelled attempt before the clock or mutex. After the policy call, the [handoff](../../verification/continuation/mssql.reserve_connection.handoff.saw) extracts both result tags, all initialized owner and ticket words, and the retired vector address, length and capacity. This contract accepts legal result tags and an unallocated vector or a descriptor within the signed byte bound. The [restore region](../../verification/continuation/mssql.reserve_connection.restore.saw) replaces exactly 160 policy bytes in the original pool. The surrounding fields remain unchanged.

[Edge checks](../../tools/llvm/continuation_pool_reserve.blood) require release of the original mutex before the retired vector passes to close_connections with that pool's permit counter. A policy error returns with the shutdown reports. On a grant the [selector](../../verification/continuation/mssql.reserve_connection.select.saw) chooses the correct pair of ticket words for Create or Reused. It transfers the optional owner, clears the staging bytes and tests the shutdown count. A nonzero count takes the refusal arm immediately. Only an empty list reaches the second cancellation check. [Failure selection](../../verification/continuation/mssql.reserve_connection.reason.saw) therefore prefers RetiredOwner over Cancelled. Both count checks span the entire emitted unsigned 48-bit length range. The [issue region](../../verification/continuation/mssql.reserve_connection.issued.saw) binds the ticket to the original pool address.

The wrapper and regions assume that the opaque runtime, policy, shutdown and cancellation effects have returned and that initialized representations are available where the contract reads complete words. This does not establish correct treatment of live pointers inside the connection, uninitialized inactive union fields, list destruction, or behavior under concurrent shutdown.

### Checkout after a returned effect

The [checkout wrapper](../../verification/continuation/mssql.checkout.cfg) has seven separately verified continuations. A rejected reservation moves its 240-byte error into the failure result. On success the [owner selector](../../verification/continuation/mssql.checkout.choose.saw) preserves both ticket words and the actual issuer pointer, clears its staging slot and selects the idle probe exactly when the option contains an owner. The probe and open regions check the active 216-byte refusal, 240-byte open error or 1,016-byte connection. The [issue region](../../verification/continuation/mssql.checkout.issued.saw) publishes the ticket with the same issuer pointer and the resulting owner.

[Independent edge checks](../../tools/llvm/continuation_pool_control.blood) trace the three reservation lanes and the selected connection through the caller. A failed open discards the ticket alone. A rejected idle probe refuses the same ticket with the probed owner. Both successful paths check cancellation before issue. Cancellation refuses the ticket with the current owner. The checks pin the result tags, operand order, branch targets, effect counts and transfer widths, including the distinction between the probe error and cancellation.

These are continuation checks. Admission, the idle probe, open, cancellation and cleanup calls remain opaque at this boundary. Their separate direct checks apply only on the domains above. The byte transfers quantify over initialized words in disjoint storage. They do not prove pointer provenance inside opaque connections or error payloads, uniqueness of a runtime loan, or completion of any host call.

### Borrowing and command results

The [session registry](../../tools/llvm/continuation_sessions.blood) covers seven emitted bodies. Three instances of [with_session](../../verification/continuation/mssql.Pool.with_session.cfg) return a receipt for a query, an execution count vector or a unit-valued callback. The other four bodies are the public query and exec [shortcuts](../../verification/continuation/mssql.Pool.command.cfg) and their generated [query](../../verification/continuation/mssql.Pool.query.cfg) and [exec](../../verification/continuation/mssql.Pool.exec.cfg) callbacks. Only these instantiations and their observed ABI layouts are covered.

* For each borrower the [issue region](../../verification/continuation/mssql.Pool.with_session.issued.saw) preserves both 64-bit ticket fields and the issuer pointer. It transfers all 1,016 initialized connection bytes and clears the staging copy. The [refusal region](../../verification/continuation/mssql.Pool.with_session.refused.saw) transfers an arbitrary 216-byte reason and a shutdown descriptor with a real pointer and two independent 64-bit words. Its tag is failure. Header padding and the unused 472-byte tail retain their prior contents. Each shortcut checks its [own refusal region](../../verification/continuation/mssql.Pool.command.refused.saw).
* The callback success regions preserve [three independent descriptors and the return-status word](../../verification/continuation/mssql.Pool.query.ready.saw) or the [count descriptor](../../verification/continuation/mssql.Pool.exec.ready.saw). Both retain header padding and the unused suffix. The failure regions transfer the complete 208-byte error through the intermediate slot. Each region has an altered postcondition that must fail on an actual counterexample.
* The [caller checks](../../tools/llvm/continuation_session_edges.blood) trace checkout, invocation and settlement. Checkout failure bypasses both effects. Success passes the returned owner and original ticket to settlement exactly once. No test of the application result separates these steps. The caller publishes the 496-byte release at offset 8 and the 216-byte result at offset 504, then the success tag. The [shortcut checks](../../tools/llvm/continuation_command_edges.blood) also trace the original query text, parameter slice and services through the capture slots. A [separate check](../../tools/llvm/continuation_command_thunk.blood) requires the emitted forwarding function in the same shard to load those captures and tail-call the registered callback.

These are continuation contracts. The symbolic checks start with initialized, disjoint storage and returned results. The enclosing calls, field offsets, copy sizes, argument identities and control flow are checked against the emitted instructions. Calls to the borrower, pooled commands, checkout and settlement remain opaque here. None of the regions establishes callback termination, unwind behavior, the validity of arbitrary nested data, pointer provenance within raw payload words, or ownership of storage referenced by the returned vectors.

### Release after reset

The [publication wrapper](../../verification/continuation/mssql.publish_session.cfg) takes a clock sample, locates the mutex in the ticket issuer, and acquires it. The [lock checks](../../tools/llvm/continuation_pool_lock.blood) trace the original lock words and handle through unlock. They check separate defer shields around policy reinstallation and unlock. The [publication checks](../../tools/llvm/continuation_pool_publish.blood) pin the policy offsets, the order of the ticket and clock inputs, the changed counters and the two return arms.

The [release decision](../../verification/continuation/mssql.publish_session.decide.saw) includes the emitted policy release and vector append. It uses a matching pool ID, a positive loan count and all 64-bit birth times, return times and lifetime limits. Each path removes one loan. A closed policy returns the connection. In an open policy, reaching a nonzero lifetime returns it and increments the expiration counter, which must have room. Both refusal paths leave the idle storage read-only. They allow an unallocated vector or any nonzero capacity whose byte extent fits a positive signed 64-bit length, with occupancy at most capacity. For a live loan the proof supplies two entries with zero or one in use. It checks every initialized word of the adjacent entry and every word appended, including the original birth time and current return time. A successful append that requires allocation or a larger vector remains open.

The [ledger continuation](../../verification/continuation/mssql.publish_session.ledger.saw) reinstalls the full policy including the idle pointer, size and capacity. The surrounding configuration, mutex state, roots and semaphore remain unchanged. The [outcome](../../verification/continuation/mssql.publish_session.outcome.saw) either publishes Idle or selects the returned owner for shutdown with Expired after unlock. The clock read, lock runtime, shutdown and thread-local state remain external to these three regions. The checks do not model contention or the effects of acquiring a lock. Opaque connection fields use the same initialized-byte interpretation as checkout.

## Host and server evidence

* The [compiler checks](../../tests/refusals/ownership.blood) reject abandoned, cloned, escaped, reopened or swapped owners, and access to private slots and channels.
* Scripted peers exercise [trust and a real TLS handshake](../../mssql/fault/pool_open_tests.blood), [capacity and reentry](../../mssql/fault/pool_tests.blood), [transaction, stream and statement scopes](../../mssql/fault/pool_session_tests.blood), [competing tasks](../../mssql/fault/pool_concurrency_tests.blood), [cancellation, rollback errors and multiple shutdown failures](../../mssql/fault/pool_failure_tests.blood). The tests count handles and inspect sent requests.
* [Live cases L91–L93](../../tests/live/pool_tests.blood) check reuse by SQL Server session ID, overlapping borrowers, transaction recovery, removal of a temporary table and read-only session context, restoration of database, language, date settings and isolation. L92 samples the transaction state in a separate statement before projecting it. The live observer checks that no application sessions remain after the suite.

## Open obligations

The finite model and capacity arithmetic cover different domains. A general refinement proof still needs to connect each mutex transfer, policy ticket, permit and host call to the modeled actions, including cancellation during I/O and cleanup. The direct contracts cover individual decisions. They assume the Blood layout and the caller's cancellation sample. Proving the standard library, transport, allocator, task runtime and all system failures lies outside these contracts.
