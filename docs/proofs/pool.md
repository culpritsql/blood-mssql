# Scoped pool evidence

[Pool API and ownership](../pool.md) · [Requirements S01–S04](../conformance.md) · [Input probe](liveness.md) · [Reset](reset.md)

**What counts as reuse**. A physical connection has a single owner and consumes a permit throughout opening, use, idle storage and retirement. A policy ticket authorizes either one checkout or an attempt to open. A ticket can exist without a physical connection. The owner must close or return every connection before consuming the pool.

## Capacity and progress

The [integer model](../../verification/smt/pool.smt2) uses the bounds of a positive 64-bit pool size. It checks thirteen properties with a satisfiable starting condition, an unsatisfiable violation and a satisfiable deliberate mistake for each.

* Tickets cover active connections, in-progress opens and vacant reservations. Their count plus idle owners never exceeds capacity.
* Physical capacity equals idle plus active plus opening plus retiring plus available permits. Check the initial state, every modeled acquisition and release transition, physical admission, a batch of evictions with any number of completed closes and final consumption. A close in progress continues to occupy capacity.
* Idle time and age use saturating subtraction. A zero limit disables expiration. A positive limit expires on equality, even when adding a duration to a timestamp could overflow a machine integer.
* Publication requires a clean pre-reset candidate, acknowledgement, clean post-reset candidate and an unexpired lease. The reset proof separately specifies the wire acknowledgement.

Three checks relate the compiled opening steps to the integer counts. Each starts from a valid ledger with this caller's ticket in the indicated state. Other callers may have changed the remaining counts between steps.

* `pool.open.grant` uses the semaphore result at pool word 67. A zero count leaves the ticket vacant. Otherwise one permit moves to an opening and usage stays fixed.
* `pool.open.return` starts with a live opening. A returned connection becomes active with its permit held. A driver failure makes the ticket vacant again and leaves room for one physical increment, even at the maximum pool size.
* `pool.open.discard` starts with a vacant ticket and room in the invalidation counter. It relates the policy updates at words 12 and 17 to one fewer outstanding ticket, one invalidation and an unchanged physical count.

The controls drain every available permit, reset the free count to one after failure, or release again at discard. The first two require multiple available permits. The integer formulas are hand-written against the [opening regions](#opening-on-a-reserved-ticket) and [discard contract](../../verification/llvm/mssql.discard_reservation.saw). They assume each caller acts on its own ticket. They cover neither concurrent machine instructions nor simultaneous changes to a mutex and semaphore.

The [ownership state](../../mssql/pool/ownership_tests.blood) distinguishes actual identities. The [transition model](../../mssql/pool/settlement_tests.blood) gives two callers one attempt each, starting with every possible initial occupancy up to symmetry. The test explores all reachable interleavings and checks eventual permanent shutdown. Only closed states can stutter.

| Capacity | States | Generated edges |
| ---: | ---: | ---: |
| 1 | 53 | 126 |
| 2 | 470 | 1,653 |

Deliberately duplicating a loan, returning a permit too early, returning a dirty connection or losing a ticket must produce a counterexample for the corresponding invariant. The model assumes each action completes. It does not imply progress for a stalled network, an uncooperative callback or an unfair scheduler.

### Public checkout with two borrowers

The [service observers](../../mssql/fault/pool_schedule_tests.blood) take snapshots at network calls, callback entry and borrower return. Both callers use `Pool.with_session`. A bounded barrier holds one borrower still while the other runs. This keeps the policy and semaphore stable between reads.

The [replay](../../mssql/pool/permit_replay_tests.blood) starts with either an empty pool or one idle owner per slot. It checks each action against the enabled set and the ownership invariant after each transfer. It derives occupancy and permits from the resulting state and counts policy events independently. The observed trace must match all nine policy fields, available permits and the exact boundary or return value at each step. The model ends with every permit free. The fixture consumes the pool and all peer endpoints, then checks for leaked sockets and pollers.

#### Opening a session

The [login schedules](../../mssql/fault/pool_login_schedule_tests.blood)
start with an empty pool and a TLS peer on the simulated network.
The first borrower goes through DNS, TCP, TLS and LOGIN7. The test crosses
six outcomes with two capacities, five arrival points and four combinations
of poller and socket close failures. It checks all 240 schedules.

| First borrower | Expected result |
| --- | --- |
| Cancel while a successful LOGIN7 reply is readable | Cancellation at login, no callback |
| SQL Server rejects the login | Server error 2627 with the original diagnostic |
| The final reply byte never arrives | Timeout at the connection deadline |
| The deadline expires as the reply arrives | Timeout before transfer |
| The peer closes the TLS stream | End of stream at login |
| Successful login and first query, then cancellation | The row containing 42 and a cancelled release |

The second borrower arrives after poll registration, at the readable reply,
after releasing the poller, after consuming the socket or after the first
borrower returns. The first four pauses keep both the ticket and the
physical permit. A pool of size one must refuse the competing checkout
before DNS. With a spare slot or after settlement, the other caller can
reserve a ticket and a permit. Its separate DNS failure must return both.

The [expected trace](../../mssql/pool/login_replay_tests.blood) follows
the same socket from connection through poll registration and release.
The test injects errors after the simulated resources have been consumed.
When both releases report an error, the borrower must see the poller
failure first and the socket failure second. The controls change the
descriptor, cleanup reports, server diagnostic or invalidation count.
Each change must fail at the affected observation.

#### Idle expiry

The [32 expiry schedules](../../mssql/pool/expiry_tests.blood) start with one or two distinct idle connections filling a pool of that size. The test advances the simulated clock by the idle limit.

* Pause inside the close of each expired socket, after the simulated descriptor has been consumed and before the driver can return its permit. Let the second borrower finish during that pause. Also run the second call after the first has returned, using the last close as the pause.
* At each pause either cancel the first borrower's scope before continuing or let it proceed. Test every subset of failing socket IDs. The reports must retain their order and descriptor identity. A failed retirement takes precedence over cancellation. A fresh dial reaches a controlled DNS failure with outcome `NotSent`.
* Check the TLS shutdown write, socket close, DNS entry and borrower returns. A full policy refuses the ticket. An exhausted semaphore after a grant also yields `Full`, with exactly one invalidation. An overlapping dial must use only a previously returned permit.

#### Reset and publication

The [16 reset schedules](../../mssql/fault/pool_reset_schedule_tests.blood) cross four first-borrower outcomes with two arrival times and a successful or failed socket close. The [expected trace](../../mssql/pool/reset_replay_tests.blood) includes the idle probe, a second quiet read before sending, the reset write and any reply read on the same descriptor. Each successful checkout must preserve its own callback value. The peer checks the complete reset packets and the TLS ending.

| First borrower | Second caller at the pause | Second caller after return |
| --- | --- | --- |
| Acknowledged reset and publication | Policy full after the reset write | Reuse the same socket, reset again and return it idle |
| Cancellation after the write, before reading | Policy full before cancellation | Fresh dial after disposal |
| DONE without a reset acknowledgement | Policy full during disposal | Fresh dial after disposal |
| Acknowledged reset at the lifetime limit | Ticket granted during disposal, physical permit unavailable | Fresh dial after disposal |

Cancellation and a missing acknowledgement each yield a reset error at Receive with outcome `Unknown`. Both retain the ticket through socket disposal. Lifetime expiry consumes the ticket before closing and keeps the physical permit until close returns. The forced fresh dials fail at DNS with `NotSent`. A close error belongs to the first borrower's release if it retires the owner, or to the final `Pool.close` if the owner stays idle.

Four additional schedules start with two idle owners. While the first socket closes after a missing acknowledgement, the second borrower must probe, borrow, reset and republish the other socket. The trace must retain the first ticket and both physical permits throughout the second checkout. The tests inject all four combinations of socket-close faults. Final shutdown must release the remaining poller and then its socket, reporting only that descriptor's error. When no idle owner remains, shutdown must leave the poller and socket history empty.

Controls alter one observation at a time. They drop the final sample, return a permit early, change a ticket or idle count, add an invalidation, substitute a socket or callback value, let cancellation hide a close error, mark an uncertain reset complete, publish a failed owner or drop a shutdown report. The replay must detect the missing step or the changed field at the changed step.

The expiry and reset fixtures start with established sessions. The opening fixture performs a fresh login. All three use real TLS over simulated services. These schedules leave arbitrary races between instructions and server-side session reset as separate obligations.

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
| [Pool.close](../../verification/llvm/mssql.Pool.close.saw) | Closing moves the idle connection after any retired connection and returns the saved shutdown causes in retirement order. An active disposer receives both retained policy buffers with their original capacities, storage and callbacks. |
| [close_connections](../../verification/llvm/mssql.close_connections.saw) | An empty descriptor leaves every semaphore word unchanged. Each of one or two spent owners returns a physical permit. Saved shutdown failures appear in release order. |
| [open_reserved](../../verification/llvm/mssql.open_reserved.saw) | A healthy semaphore with no permits returns Full with empty shutdown storage. The entire pool is read-only and the only initialized fields are the semaphore words. |
| [dispose_connection](../../verification/llvm/mssql.dispose_connection.saw) | A connection that has spent its channel transfers its exact 56-byte shutdown report and returns one physical permit. |
| [close_session](../../verification/llvm/mssql.close_session.saw) | The same release plus a Closed result carrying every initialized byte of the retirement reason, scoped rollback and shutdown in order. Swapping the two 216-byte slots fails. |
| [reserve_slot](../../verification/llvm/mssql.reserve_slot.saw) | Closed, full, create, reuse and expiration. Check the entire policy ledger, inactive-vector reset, ticket identity and birth, and the destination of every initialized word of one idle connection. |
| [Pool.query](../../verification/llvm/mssql.Pool.query.call.saw), [Pool.exec](../../verification/llvm/mssql.Pool.exec.call.saw) | A denied checkout bypasses command execution. Each generated callback separately rejects an already busy pin. Both checks admit a null empty parameter slice and a represented slice. |
| [Pool.with_session](../../verification/llvm/mssql.Pool.with_session.query.saw) | All three borrower specializations propagate policy refusal or clean up a fresh ticket after permit exhaustion. The borrower record stays unread. |
| [reserve_connection](../../verification/llvm/mssql.reserve_connection.saw) | New tickets use the sample and reused tickets keep the original birth. Each points to its issuer. One or two expired owners each return a permit. A saved shutdown error vetoes the ticket and closes any selected replacement. |
| [checkout](../../verification/llvm/mssql.checkout.saw) | Policy refusals propagate. A failed grant restores the loan count and a rejected spent owner also returns one physical permit. |
| [Pool.stats](../../verification/llvm/mssql.Pool.stats.saw) | All nine returned counters under the emitted mutex. An idle count fits the vector length bound. The ledger, lock and physical semaphore are unchanged. |
| [discard_reservation](../../verification/llvm/mssql.discard_reservation.saw) | A ticket for its issuing pool reduces the number in use and increments invalidations. It does not release a physical permit. |
| [idle_failure](../../verification/llvm/mssql.idle_failure.saw) | All 19 locally rejected phase and transaction combinations. Both eligible combinations reach a missing channel with interrupts masked or an unmasked empty task scope. Check the driver cause tag, stage, outcome and absent cleanup and server fields. |
| [refuse_slot](../../verification/llvm/mssql.refuse_slot.saw) | A ticket without an owner leaves the semaphore untouched. With a spent owner it returns exactly one permit. The original failure and earlier shutdown reports survive. |
| [retire_session](../../verification/llvm/mssql.retire_session.saw) | The combined path returns the Closed report in order, releases the permit and discards the ticket. |
| [publish_session](../../verification/llvm/mssql.publish_session.saw) | A matching ticket returns one logical loan. A live connection moves to the next idle slot with both timestamps, including the first allocation and growth from four to eight entries. A closed policy or expired owner takes the shutdown path on a connection without a channel. |
| [settle_session](../../verification/llvm/mssql.settle_session.saw) | For all seven phases and all three transaction states, a missing channel makes the owner unavailable. Separate masked and unmasked empty-scope checks cover both reports and both capacity transitions. |

The [permit checks](../../verification/llvm/pool.saw) run the emitted semaphore logic on the calling thread. The direct refusal case has no available permit. The [opening regions](#opening-on-a-reserved-ticket) cover the full unsigned count range. Disposal starts with any count below the unsigned 64-bit maximum, no waiting task and a healthy semaphore. The wake sequence is arbitrary. The actual atomic compare and exchange increments the count and leaves the other semaphore words unchanged. The caller's eight defer-mask bytes are arbitrary, the rest of the runtime slot starts clear, and the complete slot is restored. These checks cover one uninterrupted transition. The ownership model handles interleavings separately.

Both disposal checks start with an absent channel. They execute the consuming close, including rollback diagnostic handling. The [connection predicates](../../verification/llvm/sessions.saw) constrain dropped strings to non-owning or inline storage and retained strings to forms that require no clone allocation. The original reports use arbitrary initialized words. Separate [consuming close](../../verification/llvm/mssql.Conn.close_checked.saw) and [permit return](../../verification/llvm/mssql.dispose_connection.saw) cases supply a grouped shutdown failure. Its live length is at least two and its capacity is below 2⁴². The result must preserve the option, group tag, exact backing pointer, length, capacity and remaining initialized bytes. No group element or service table field can be read. The contracts leave heap contents, pointers within raw words and live host shutdown open.

[Close](../../verification/llvm/mssql.close_session.saw), [retirement](../../verification/llvm/mssql.retire_session.saw) and [settlement](../../verification/llvm/mssql.settle_session.saw) run both shutdown representations through their own release paths. Each result keeps the rollback report before the shutdown report. Retirement and settlement also invalidate one ticket. Settlement samples cancellation under the mask and rejects a spent connection as Unavailable for every legal phase and transaction state.

### Construction and shutdown

The opening refusals admit SQL, access-token and integrated authentication. Dropped strings use inline or non-owning storage. The trust refusal has neither anchors nor deny entries and leaves all policy words uninitialized. This checks that the guard can run before policy validation. The empty-list shutdown check accepts any inactive address word and supplies no services. Closing allocated connection lists remains a separate obligation.

The construction success case uses a positive maximum, a minimum at most that maximum and a nonzero anchor count below 2⁴⁸. All remaining configuration, policy and trust words are arbitrary. It requires exact transfer of the 240 configuration bytes, 120 trust bytes and five policy words. It checks all active fields of the new ledger, semaphore and mutex. The 1,024-byte runtime object must change only at the ID counter, skipping zero on unsigned wrap. This tests uninterrupted atomic increments. Uniqueness across wrap, concurrent IDs, heap ownership inside copied words and validation of anchor contents lie outside this check.

### Consuming the pool

The [direct shutdown proof](../../verification/llvm/mssql.Pool.close.saw) starts from an unlocked pool without loans. The first four cases have no connections. It executes the mutex transfer, policy consumption, empty connection shutdown and final pool destructor. The [return check](compiled-returns.md) requires that destructor after all three result lanes have been assembled. The controls introduce a spurious shutdown entry or mark the queued idle buffer full.

Two cases leave both policy vectors unallocated. Two more retain disjoint buffers for idle and retired connections. Their positive capacities are below 2³⁷ and 2³⁸ slots respectively, with strides of 992 and 976 bytes. Both cases start with an empty [inline worklist](../../verification/llvm/reservations.saw). An inactive disposer runs the real callbacks and restores the empty worklist. An active disposer receives the idle descriptor first and the retired descriptor second. Each record must keep its exact callback, original allocation, zero length and original capacity. Both deferred buffers and their guards remain intact. Later draining, prior queued jobs and a spill to a heap worklist remain open.

The trust store owns a single 144-byte anchor and its nonempty DER buffer. The buffer has arbitrary positive capacity divisible by eight and below 2⁴⁸. Parsed anchor fields stay uninitialized. The optional deny vector has 32-byte elements and a backing block below the same byte limit. All cases use the [checked release path](response-loops.md) with an empty slab, uncached runtime and an aligned zero guard after each block. The first four check the empty result and all 512 thread bytes and 1,024 process bytes. They assume disposable configuration strings as for opening. They do not prove certificate validity, a general count of frees, or shutdown of a live connection.

Three additional executions start with one idle, spent connection. The retirement vector has room for two connections and may already contain one. Every channel is absent and no shutdown failure is saved. The private semaphore has no waiters and enough space for every permit. Its final count is checked separately in [close_connections](#shutting-down-the-retirement-list), since the public call consumes it.

With an active disposer, the idle record must precede the retirement record. Both must have length zero, the correct [disposal callback](../../tools/llvm/close_entries.blood) and their original address and capacity. The contract checks every initialized byte of the idle entry, the retirement prefix, the appended connection and both guards. With immediate disposal it executes both callbacks on the empty buffers after moving and consuming the owners. These cases use spare capacity and leave the host service table unreadable.

Three further calls collect saved shutdown causes into a fresh [four-slot vector](#shutting-down-the-retirement-list). The cases start with one retired and one idle connection. A single ordinary cause on the former, a group on the latter, and two distinct groups must all reach the result in retirement order. The group descriptors must still refer to their original allocations. No nested contents can be read. The public call consumes both owners even when it reports a failure. The allocating cases use a one-allocation budget and require exactly one 200-byte charge.

A fourth failure case gives the idle owner four independent name buffers. Its current session and saved login each own a database and language. The [connection checks](../../tools/llvm/connection_disposal.blood) follow the current session move, the clearing of its original slot and the release of each name by capacity. The same pointer descriptors must appear in the idle record and in the appended retirement slot. Both grouped shutdown causes survive in order.

The [destructor checks](../../tools/llvm/pool_trust_storage.blood) follow the pool's trust field at byte 416 into both vectors. The deny list releases its original storage in 32-byte units. The anchor list keeps its live length separate from the capacity used for the 144-byte release. Each iteration selects the current anchor's DER field, skips zero capacity or releases the original bytes with a unit stride, then increments the index exactly once.

The [close wrapper](../../verification/continuation/mssql.Pool.close.cfg) and [edge checks](../../tools/llvm/continuation_pool_close_edges.blood) follow the issued permit counter, idle list and retired list into shutdown. The [first region](../../verification/continuation/mssql.Pool.close.consume.saw) takes all 568 initialized bytes. It checks every field passed on, clears the 176-byte mutex in the final owner and leaves the settings, trust store and semaphore intact. Only an unlocked mutex can advance. The wrapper tracks the lock identity through the optional retirement call. The [lease check](../../verification/continuation/mssql.Pool.close.leases.saw) accepts exactly zero outstanding tickets.

The wrapper requests room for the idle count in the existing retirement list. The [collection step](../../verification/continuation/mssql.Pool.close.collect.saw) and [append step](../../verification/continuation/mssql.Pool.close.append.saw) use independent 64-bit indices and lengths. The checked wrapper hands the same stack slot from one step to the next. Each list must own a disjoint allocation within signed byte limits, with the next source entry present, a spare destination slot and a representable successor length.

* Every byte of the next 976-byte connection comes from the same offset of the indexed 992-byte idle entry. The proof checks that both intermediate moves clear their sources. The collection control redirects the last byte to the first timestamp. The append control shifts that byte outside the destination slot.
* An arbitrary byte in the prior prefix or spare suffix remains unchanged. These observations use fully initialized storage. Separate executions leave the destination and scratch uninitialized and check index, length, base and capacity.
* The [exit](../../verification/continuation/mssql.Pool.close.drained.saw) reaches the idle destructor with zero length and the original allocation and capacity, or with an empty descriptor. No transferred entry runs its own destructor there. The wrapper passes the combined list and original semaphore to close_connections, drops the remaining pool and returns the shutdown result unchanged.

The [bounds and rank laws](../../verification/smt/pool.smt2) use integer arithmetic. Assume completed reserve, representable total length, no live loans and a retirement count equal to the policy's own list. From index zero and the prior retired count, each step preserves the permit balance and decreases the remaining idle count by one. At exit the combined length equals the initial retired and idle counts added together. The mutants use the connection stride to index the idle list and omit an increment of the combined length.

These are continuation checks with separate arithmetic obligations. They assume the active pointer and its loaded address word refer to the same storage. A byte observation cannot establish provenance of a nested pointer or the contents of uninitialized padding. Allocation, tracker effects, trap handling, destructors and disposal of a nonempty combined list remain outside the checked regions. Every retained inline copy of a checked runtime operation must be an unreferenced definition with exactly one such call.

### Shutting down the retirement list

The [direct contract](../../verification/llvm/mssql.close_connections.saw) consumes the connection vector that the policy returns. Its zero-capacity case keeps the inactive base and all four semaphore words arbitrary. For positive capacity the caller supplies two slots and an aligned zero guard. The successful cases have one or two spent connections with no saved shutdown failure. Unused storage stays uninitialized. Rollback diagnostics and session strings can be inline or non-owning. The borrowed service table is unreadable.

Each nonempty case starts with a healthy semaphore, no waiters and enough space to return all held permits. Each closed owner must return one permit. The original wake word and all 512 thread bytes survive. A running disposer receives the original two-slot buffer and callback at length zero. All initialized bytes and the guard stay intact. With no active disposer the callback runs immediately on the empty vector and the worklist ends empty. Both paths use the uncached thread, empty slab and 1,024-byte root from the [release checks](response-loops.md).

Three further cases start with two connections. Either one or both have a stored 48-byte shutdown cause. For every non-group tag the contract checks the complete initialized cause in release order. Saving the first error runs the compiled allocator with a one-allocation budget. The fresh vector must have four slots, one or two live entries and a zero guard. The counters must report exactly one 200-byte charge. Capacity growth beyond those slots and allocator correctness are outside this contract.

Two more cases supply one or two [grouped failures](../../verification/llvm/pool.saw). Each group owns a distinct vector of 48-byte causes with length at least two and capacity below 2⁴². The report must preserve every pointer, length and capacity without reading any cause in a group. The two-group case leaves the consumed connection buffer on the worklist with length zero.

One more two-group case gives the first retired connection the four name buffers described above. Their lengths start at 24 bytes and fit their independently aligned capacities below 2⁴⁸. The proof checks the release guards, the original descriptors in the emptied retirement vector, both permit returns and the same 200-byte charge for the returned reports. It makes no claim about later reuse of the released storage.

The [callback check](../../tools/llvm/close_entries.blood) requires the connection type in the [compiled disposal loop](../../tools/llvm/vector_disposal.blood), the original data address and capacity, and one sized release at a 976-byte stride. The controls retain the original semaphore count or invent shutdown capacity. No live transport, contended release, general bound on the number of owners or later execution of deferred work is covered.

### Capacity transitions

The [reserve_slot check](../../verification/llvm/mssql.reserve_slot.saw) accepts any closed policy, or an open policy with no idle owner, as initialized words. The retired descriptor moves to the result and the source becomes empty on both success and refusal. With one idle owner the check uses an occupied idle slot and no retired entries, room for the resulting ticket and the driver's minimum idle count of zero. On a hit, the retired vector can be unallocated or have one spare slot. Expiration assumes a distinct spare slot. It quantifies over all 64-bit current, birth and return times and both age limits. The `pool.age` lemma equates the elapsed-time test to unbounded deadline addition. Lifetime takes precedence if both clocks expire. The old connection moves to the caller on reuse and to the retired slot on expiry. Any counter that increments must have room for the increment.

Mutex checks use [calling-thread storage](thread-storage.md). They begin with a free, healthy mutex, no contention or active unwind records, and lock tracking disabled by the runtime word at offset 240 set to one. The two lock words and both thread objects return to their initial states. These checks cover no wakeups, tracking callbacks or racing operations. The ticket contains the actual issuer address, a matching policy ID and an arbitrary birth timestamp. Disposal requires positive usage and a nonmaximal invalidation counter. At completion the whole ledger is checked, including the idle and retired descriptors. When no owner exists, the physical semaphore can start with arbitrary initialized words and must retain them.

The refusal proof with an owner supplies writable space for two 48-byte shutdown reports, zero or one in use. It checks every word of both slots including bytes outside the appended report. Without an owner it checks transfer of an arbitrary descriptor. These checks exclude vector growth and destruction of backing allocations. The combined checks establish final effects. They do not prove the timing of the capacity return relative to concurrent borrowers.

The [idle probe](../../verification/llvm/mssql.idle_failure.saw) rejects a local error before reading any task state. Separate missing-channel checks exercise the emitted defer-depth comparison against the interruptible floor. With interrupts masked, the task slots may hold arbitrary bytes. With interrupts unmasked, both slots are zero. The [address check](../../tools/llvm/task_scope.blood) expands the two checked additions at offsets 72 and 80 under the [address law](../../verification/llvm/channels.saw). It retains both overflow traps and atomic loads. Both checks preserve all 512 thread bytes. Controls change the retired and rollback-only causes independently. The unmasked check covers an empty task scope. A live cancellation-token chain and concurrent cancellation remain open. The combined checkout proof still assumes masked interrupts.

Each contract must reject its own modified postcondition. Separate [production edits](../../tools/proofs/pool_mutants.blood) exercise the ordinary executable through a named test and assertion.

### Admission and retired owners

The [direct reservation proof](../../verification/llvm/mssql.reserve_connection.saw) uses the [Darwin clock assumption](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption), the uncontended mutex and a caller whose defer depth exceeds the interruptible floor. The [clock check](../../tools/llvm/pool_clock_origin.blood) traces the emitted mask comparison at byte 280 of the thread block. In the allocating reservation the masked arm jumps directly to the sole sample. Inside checkout and the loan callers the masked arm stores false and the cancellation branch reaches the sample. The checker rejects a later branch back into either path.

Three cases start with an unallocated retirement list and leave the semaphore unchanged. With no idle entries an open policy either grants a fresh ticket or records a capacity refusal. A closed policy rejects without incrementing that counter. With one unexpired idle entry, the proof checks all 976 bytes of the selected owner, one hit, the remaining empty vector and the issuer pointer. It permits arbitrary clock readings consistent with that hit. Negative controls omit the loan or exchange pool ID and birth time.

Nine further cases start with an open policy, no retired entries and one or two idle owners with spent channels. The top owner expires by lifetime or idle age, with lifetime taking precedence. The proof follows the owner through the policy, the draining of the retirement list, the consuming close and the permit return. A second owner, when present, stays within both age limits.

| Selected ticket | Expired owner closes cleanly | Expired owner reports a failure |
| --- | --- | --- |
| Create | Return one permit and grant a fresh ticket at the sampled time | Return one permit and invalidate the new ticket |
| Reuse | Return one permit and transfer the other owner with its original birth and grouped cause | Close the selected owner, return two permits and invalidate the ticket |

Both failure paths return `RetiredOwner`, restore the loan count and retain the recorded miss or hit. One allocation of 200 bytes holds the four-slot report vector. If both owners have saved failures, the expired owner's group appears first. Each group retains its own pointer, length and capacity without reading its contents.

Seven of these cases use a two-slot retirement buffer. Two more execute the first allocation of that buffer for a single expired owner. The 4,104-byte charge covers a 4,096-byte size class and a guard word. The guard follows the four whole 976-byte slots at offset 3,904. Immediate disposal restores an empty worklist. Deferred disposal queues the original storage at length zero with the exact callback, owner bytes, capacity and guard.

Four further cases expire two consecutive idle owners into the two-slot buffer. Each owner has independent timestamps. Lifetime takes precedence over idle age for each counter update. The proof checks both owner images in removal order on the deferred worklist. Two clean closes return two permits and allow either a new ticket or reuse of a third owner. When both expired owners report grouped failures, the ticket is invalidated once. A selected third owner then closes too, returning a third permit and appending its own group last. All three groups fit the same 200-byte allocation.

Each case checks every policy field, both lock words, the full semaphore and both thread objects. The expiry cases use the uncached allocator, an empty slab, locally droppable names and diagnostics, and a healthy semaphore without waiters. All increments have room. Live transport, contention, later execution of deferred work and arbitrary runs of expired owners remain open.

The [admission wrapper](../../verification/continuation/mssql.reserve_connection.cfg) rejects a cancelled attempt before the clock or mutex. After the policy call, the [handoff](../../verification/continuation/mssql.reserve_connection.handoff.saw) extracts both result tags, all initialized owner and ticket words, and the retired vector address, length and capacity. This contract accepts legal result tags and an unallocated vector or a descriptor within the signed byte bound. The [restore region](../../verification/continuation/mssql.reserve_connection.restore.saw) replaces exactly 160 policy bytes in the original pool. The surrounding fields remain unchanged.

[Edge checks](../../tools/llvm/continuation_pool_reserve.blood) require release of the original mutex before the retired vector passes to close_connections with that pool's permit counter. A policy error returns with the shutdown reports. On a grant the [selector](../../verification/continuation/mssql.reserve_connection.select.saw) chooses the correct pair of ticket words for Create or Reused. It transfers the optional owner as a tag, seven padding bytes, two leading words and 960 remaining bytes. It clears the staging bytes and tests the shutdown count. A nonzero count takes the refusal arm immediately. Only an empty list reaches the second cancellation check. [Failure selection](../../verification/continuation/mssql.reserve_connection.reason.saw) therefore prefers RetiredOwner over Cancelled. Both count checks span the entire emitted unsigned 48-bit length range. The [issue region](../../verification/continuation/mssql.reserve_connection.issued.saw) binds the ticket to the original pool address and checks all 984 bytes of the assembled option. On refusal the edge checks require the same assembly and clearing of both temporary buffers.

The wrapper and regions assume that the opaque runtime, policy, shutdown and cancellation effects have returned and that initialized representations are available where the contract reads complete words. This does not establish correct treatment of live pointers inside the connection, uninitialized inactive union fields, list destruction, or behavior under concurrent shutdown.

### Opening on a reserved ticket

The [caller](../../mssql/pool/admission.blood) holds a vacant policy ticket. Its [compiled wrapper](../../verification/continuation/mssql.open_reserved.cfg) has four verified regions. Each uses disjoint slots. The [edge checks](../../tools/llvm/continuation_pool_open.blood) require one acquisition and branch on its actual result.

* [Acquire](../../verification/continuation/mssql.open_reserved.acquire.saw) runs the compiled semaphore operation on a healthy semaphore without waiters. Zero gives [Full](../../verification/continuation/mssql.open_reserved.full.saw) with an empty shutdown list. Every positive count through 2⁶⁴ − 1 grants the attempt and decreases by one. The other three semaphore words and the entire 536-byte pool prefix stay unchanged.
* Only a grant copies the 120-byte trust store at offset 416. The wrapper retains that copy once, then calls the indexed `connect_with_roots` with the original configuration and services. Retention and connection establishment are opaque here. No clock sample or successful network operation is assumed.
* [Success](../../verification/continuation/mssql.open_reserved.opened.saw) transfers all 976 initialized connection bytes through a separate temporary. Another case tracks distinct channel queue and scratch pointers and both pairs of environment names. This arm has no pool argument and keeps the permit.
* [Failure](../../verification/continuation/mssql.open_reserved.failed.saw) wraps all 208 initialized error bytes as Driver with an empty shutdown list. A second case follows the two distinct I/O detail pointers for a dial failure with a cleanup error. The emitted defer raises the cancellation mask with saturation, releases one permit on the same pool and restores the original mask. The release count can be any value below 2⁶⁴ − 1, independently of the earlier grant. The prefix, wake word and entire initialized thread slot are preserved.

Both semaphore transitions use the calling-thread conditions above. There is no contention within either transition. The four controls omit the decrement, report a different refusal, swap the success tag or omit the increment. Checkout requires both this evidence and the reservation regions before its own [failed open](../../verification/continuation/mssql.checkout.missing.saw) can count. It then discards the ticket alone.

### Checkout after a returned effect

The [direct checkout proof](../../verification/llvm/mssql.checkout.saw) executes the same reservation code with the original pool and service pointers. With both policy vectors empty and unallocated it propagates both policy refusals. When the policy grants a ticket but a healthy semaphore has zero permits, checkout executes the failed open and the second mutex transition to invalidate the ticket. The returned Full error has no shutdown entries. No roots, configuration or service bytes are initialized. Live transport and host calls beyond the clock remain outside this domain.

Two further cases reuse a single unexpired, spent connection across all 21 legal phase and transaction tag pairs. The owner has no channel or stored shutdown failure. Its strings and rollback diagnostic can be dropped locally. At Bind the [idle probe](../../verification/llvm/mssql.idle_failure.saw) reports Closed for a retired session, Transaction for a ready rollback-only session and Wire for every other nonready phase. Only a ready session with an idle or active transaction reaches Receive and reports Closed for the missing channel. Each driver error is marked NotSent with an empty shutdown list.

Reservation removes the idle entry before the probe runs. Disposal returns exactly one permit and preserves the semaphore wake word. The second mutex transition restores the loan count, increments the invalidation counter once and retains the reuse increment. Controls return two permits or omit the invalidation.

The [checkout wrapper](../../verification/continuation/mssql.checkout.cfg) has seven separately verified continuations. A rejected reservation moves its 240-byte error into the failure result. On success the [owner selector](../../verification/continuation/mssql.checkout.choose.saw) preserves both ticket words and the actual issuer pointer, clears its staging slot and selects the idle probe exactly when the option contains an owner. The probe and open regions check the active 216-byte refusal, 240-byte open error or 976-byte connection. The [issue region](../../verification/continuation/mssql.checkout.issued.saw) publishes the ticket with the same issuer pointer and the resulting owner.

Five cases also follow actual addresses. A present option carries the same queue, scratch allocation and four environment names through the selector and both temporary copies. The [idle probe](../../verification/continuation/mssql.checkout.reuse.saw) and [fresh connection](../../verification/continuation/mssql.checkout.fresh.saw) move these fields independently into the common slot. The issue region transfers them with both ticket words and the issuer address. On [open failure](../../verification/continuation/mssql.checkout.missing.saw), the staging copy retains the two distinct I/O details of the Driver error and the empty shutdown descriptor.

[Independent edge checks](../../tools/llvm/continuation_pool_control.blood) trace the three reservation lanes and the selected connection through the caller. A failed open discards the ticket alone. A rejected idle probe refuses the same ticket with the probed owner. Both successful paths check cancellation before issue. Cancellation refuses the ticket with the current owner. Both refusals copy the owner past seven padding bytes into the optional payload, then clear all 983 bytes of the byte-aligned temporary. The checks pin the result tags, operand order, branch targets, effect counts and transfer widths, including the distinction between the probe error and cancellation.

These are continuation checks. Admission, the idle probe, open, cancellation and cleanup calls remain opaque at this boundary. Their separate direct checks apply only on the domains above. The raw transfers quantify over initialized words in disjoint storage. The address checks cover the named fields and leave inactive payloads unreadable. The wrapper checks the final 240-byte error move after discard. Uniqueness of a runtime loan and completion of host calls remain outside these checks.

### Borrowing and command results

The direct checks for [query](../../verification/llvm/mssql.Pool.with_session.query.saw), [exec](../../verification/llvm/mssql.Pool.with_session.exec.saw) and [unit](../../verification/llvm/mssql.Pool.with_session.unit.saw) execute the original checkout under the same mask and Darwin clock assumptions. Each starts with an uninitialized, read-only 16-byte borrower record. A closed or full policy and a fresh ticket without a physical permit each bypass the borrower. The latter path invalidates the ticket, restores the loan count and returns Full with empty shutdown storage. Both altered expectations, a missing invalidation and a changed error tag, must fail independently.

The [instance registry](../../tools/llvm/specializations.blood) requires direct and continuation checks of one generated definition to use the same label and symbol. Each role registers only once. The clock catalog also checks the exact specialization. These direct domains end on checkout failure. They make no claim about application code on a successful loan.

The [query entry](../../verification/llvm/mssql.Pool.query.call.saw) and [exec entry](../../verification/llvm/mssql.Pool.exec.call.saw) carry an unread text descriptor and either a represented parameter slice or an empty null slice. Each runs both rejection cases above. The [capture checks](../../tools/llvm/continuation_command_edges.blood) trace the original text, parameter base and count, services and thunk through the borrower's environment. The direct clock check binds that environment to the matching loan and the original pool pointer.

The emitted [query callback](../../verification/llvm/mssql.Pool.query.body.saw) and [exec callback](../../verification/llvm/mssql.Pool.exec.body.saw) exercise the busy pin with both parameter layouts. These checks require no clock assumption. They verify the original pin and thread state and the unsent error from the actual pooled command. They do not execute SQL. The per-body report records the assumption for each generated function. Source coverage counts the whole command as conditional. On a target without the Darwin clock, the callback row remains in `symbolic.tsv`, while the source stays open in `proof-status.tsv`.

The [session registry](../../tools/llvm/continuation_sessions.blood) covers seven emitted bodies. Three instances of [with_session](../../verification/continuation/mssql.Pool.with_session.cfg) return a receipt for a query, an execution count vector or a unit-valued callback. The other four bodies are the public query and exec [shortcuts](../../verification/continuation/mssql.Pool.command.cfg) and their generated [query](../../verification/continuation/mssql.Pool.query.cfg) and [exec](../../verification/continuation/mssql.Pool.exec.cfg) callbacks. Only these instantiations and their observed ABI layouts are covered.

The [proof jobs](../../tools/llvm/continuation_sessions.blood) require both checkout and settlement evidence for all three loans and both public shortcuts. Each shortcut also requires the exact borrower. The registered connection continuation must precede the [session command](scope.md#returning-commands-on-a-borrowed-connection). The generated pool callback requires that command’s continuation and must dispatch to the same compiled definition. Its public entry then requires the callback, the matching loan and checkout.

* For each borrower the [issue region](../../verification/continuation/mssql.Pool.with_session.issued.saw) preserves both 64-bit ticket fields and the issuer pointer. It transfers all 976 initialized connection bytes and clears the staging copy. The [refusal region](../../verification/continuation/mssql.Pool.with_session.refused.saw) transfers an arbitrary 216-byte reason and a shutdown descriptor with a real pointer and two independent 64-bit words. Its tag is failure. Header padding and the unused 472-byte tail retain their prior contents. Each shortcut checks its [own refusal region](../../verification/continuation/mssql.Pool.command.refused.saw).
* The callback success regions preserve [three independent descriptors and the return-status word](../../verification/continuation/mssql.Pool.query.ready.saw) or the [count descriptor](../../verification/continuation/mssql.Pool.exec.ready.saw). Both retain header padding and the unused suffix. The failure regions transfer the complete 208-byte error through the intermediate slot. Each region has an altered postcondition that must fail on an actual counterexample. Separate checks transfer arbitrary result words and descriptors with independently sized allocations. The message probe keeps its diagnostic text unreadable. Each generated callback has three success checks and two failure checks, with one altered postcondition per region.
* The [caller checks](../../tools/llvm/continuation_session_edges.blood) trace checkout, invocation and settlement. Checkout failure bypasses both effects. Success passes the updated owner through a temporary, clears the temporary and forwards the owner with its original ticket to settlement exactly once. No test of the application result separates these steps. The caller publishes the 496-byte release at offset 8 and the 216-byte result at offset 504, then the success tag. The [shortcut checks](../../tools/llvm/continuation_command_edges.blood) also trace the original query text, parameter slice and services through the capture slots. A [separate check](../../tools/llvm/continuation_command_thunk.blood) binds the original borrower and nominal receipt before inlining. It also requires the forwarding function in the same shard to load those captures and tail-call the registered callback.

These are continuation contracts. The symbolic checks start with initialized, disjoint storage and returned results. The enclosing calls, field offsets, copy sizes, argument identities and control flow are checked against the emitted instructions. Calls to the borrower, pooled commands, checkout and settlement remain opaque here. None of the regions establishes callback termination, unwind behavior, the validity of arbitrary nested data, pointer provenance within raw payload words, or the contents and eventual disposal of backing storage.

### Calling a borrower and restoring the owner

The three direct proofs of [invoke_session](../../mssql/connection/pooled_session.blood) call the actual compiled [verification callbacks](../../verification/llvm/reachable_mssql.blood) through their function pointers. The [binding checks](../../tools/llvm/loan_callback.blood) match the issuing pool call, result type, environment, argument order and exact loaded function. A common byte count alone cannot identify the three 216-byte results. Each callback reads the negotiated UTF-8 setting through the compiled optional-connection accessor inside the loan's guarded slot.

With UTF-8 enabled the callbacks return [unit](../../verification/llvm/mssql.invoke_session.unit.saw), an [empty vector of counts](../../verification/llvm/mssql.invoke_session.exec.saw) or an [empty query result](../../verification/llvm/mssql.invoke_session.query.saw). Each empty descriptor has a null address, zero length and zero capacity. The query also has no status. With UTF-8 disabled the callback deliberately returns a wire error. The proof checks the exact unsupported-feature string including its terminator, the absent server and cleanup diagnostics, and the Bind and NotSent fields. Changing either field must fail on the first case.

The [shared checks](../../verification/llvm/statement_scopes.saw) exercise each branch on three connection images. One uses 976 initialized bytes with only the UTF-8 byte constrained. The second gives the session database and language distinct read-only allocations, each of length 32 and zero capacity. The third also preserves the rollback message and all three channel buffers. The six backing allocations have no initialized contents. Each image must return intact, including every live pointer. The single-thread mutex assumptions above apply. The mode word, thread identity marker and thread storage, including all eight mask bytes, must be restored.

These checks cover the driver's actual pin, callback and deferred return for those callbacks. They do not establish the validity of arbitrary connection images, the provenance of raw words, general user callback behavior, unwinding or service effects. Checkout and settlement remain separate obligations.

### Choosing a destination for the returned session

The [direct settlement checks](../../verification/llvm/mssql.settle_session.saw) run the first cancellation sample through retirement when the owner has no channel. Four cases cross masked or unmasked interrupts with a simple or grouped shutdown report. Both task slots start empty. The proof checks Unavailable, the rollback and shutdown diagnostics, one permit return, one ticket invalidation and restoration of the calling thread. Controls change the retirement reason or omit the permit return.

The [settlement address check](../../tools/llvm/pool_scope.blood) identifies both pairs of guarded task reads in the compiled function. It keeps all three policy counter increments and the semaphore arithmetic intact. Only the first pair of reads executes in these direct unmasked cases. Reaching the second sample would require a successful reset.

The [settlement caller](../../verification/continuation/mssql.settle_session.cfg) has nine regions, 27 symbolic checks and nine altered postconditions. The [runner](../../tools/llvm/continuation_settlement.blood) requires the existing direct checks for settlement, reuse, reset and retirement, plus the publication continuation.

* The [initial test](../../verification/continuation/mssql.settle_session.initial.saw) executes the inlined reuse guard for all 84 combinations of legal phase, channel, transaction and cancellation tags. The only route to reset requires Ready, a channel, no transaction and no cancellation. Rejection retires the owner. An unavailable channel or phase takes priority over an outstanding transaction, which takes priority over cancellation.
* A failed [reset](../../verification/continuation/mssql.settle_session.reply.saw) [stages the current owner](../../verification/continuation/mssql.settle_session.stage.saw) while building the Reset reason and the returned diagnostic. The [retirement handoff](../../verification/continuation/mssql.settle_session.failed.saw) copies that owner into the outgoing slot and clears the temporary. Separate checks preserve all 208 bytes or the active diagnostic fields and the message pointer. Success reaches a [second guard](../../verification/continuation/mssql.settle_session.recheck.saw) with independently chosen tags and a new cancellation sample. Only that guard can permit publication.
* Each of the four exits transfers the current connection. The [transfer checks](../../verification/llvm/statement_scopes.saw) compare all 122 arbitrary words and three pointer-bearing images. The most complete image includes the three channel buffers, a rollback message and both session strings. The [wrapper checks](../../tools/llvm/continuation_settlement_edges.blood) bind the original ticket, result, host services and the corresponding retirement reason to exactly one outgoing call.

Reset, retirement, publication and cancellation sampling are opaque calls at this boundary. The checks assume each call returns normally. The two guards check independent inputs, so they make no promise about the state a successful reset produces.

### Release after reset

The [direct check](../../verification/llvm/mssql.publish_session.saw) uses the [Darwin clock assumption](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption) and the uncontended mutex model above. It executes the emitted policy, lock, unlock and result construction together. The clock read follows the three ticket extracts and two copies in the entry block. The [origin check](../../tools/llvm/pool_clock_origin.blood) rejects a branch around this call or a second call to the owner. LLVM keeps subtraction inside its guard during control simplification. This lets SAW check backwards readings as well as equality and later readings.

Each direct case requires a matching issuer, a nonzero loan count and room for a lifetime counter increment when due. It checks the entire 160-byte ledger, both thread objects and all four semaphore words. A successful return keeps the physical permit. A refusal closes a spent connection and returns one permit.

| Idle storage before release | Required result |
| --- | --- |
| No allocation | Allocate four slots and install the returned owner at index zero. |
| Four slots, all occupied | Allocate eight slots, preserve the first four entries in order and append the owner at index four. |
| Two slots, zero or one occupied | Append in place and preserve all 992 bytes of the adjacent slot. |
| No allocation or one read-only entry in two slots, with closure or expiry | Preserve the rollback and shutdown diagnostics in Closed. Closure takes precedence over lifetime expiry. |

Each row runs with initialized words and a second representation carrying actual pointers. On success every moved owner keeps its own queue, payload, scratch space, rollback message, database and language pointers. The previous timestamps stay with their owners. The appended owner keeps its birth time and receives the new clock sample. On refusal the second representation carries a grouped shutdown report with unreadable elements. The controls retain the loan or exchange the birth and return times during growth.

Seven further cases leave the incoming owner and idle storage uninitialized. With a spare slot and capacity below 2⁴⁸, the same allocation must gain one entry. Six symbolic size classes cover every full count from two through 127. They check the new address, length, capacity, allocation charge and guard. These seven cases check storage bounds and ownership of the vector. They leave the individual entry bytes open.

The [allocator checks](../../tools/llvm/vector_growth.blood) run the emitted aligned growth helper with the buffer cache disabled, an empty slab range and a budget of one allocation. The [word identities](../../verification/llvm/growth.saw) cover the helper’s zero test and the empty interval. The root must remain unchanged. The first allocation charges 4,104 bytes with a zero guard at byte 3,968, immediately after four whole entries. Growth charges 7,944 bytes including the guard after eight entries. These checks assume successful allocation. Allocator correctness, later reuse of freed storage, live socket shutdown, the meaning of raw words and lock contention remain open.

The [publication wrapper](../../verification/continuation/mssql.publish_session.cfg) takes a clock sample, locates the mutex in the ticket issuer, and acquires it. The [lock checks](../../tools/llvm/continuation_pool_lock.blood) trace the original lock words and handle through unlock. They check separate defer shields around policy reinstallation and unlock. The [publication checks](../../tools/llvm/continuation_pool_publish.blood) pin the policy offsets, the order of the ticket and clock inputs, the changed counters and the two return arms.

The [release decision](../../verification/continuation/mssql.publish_session.decide.saw) includes the emitted policy release and vector append. It uses a matching pool ID, a positive loan count and all 64-bit birth times, return times and lifetime limits. Each path removes one loan, transfers the 976-byte connection and clears the incoming temporary. A closed policy returns the connection. In an open policy, reaching a nonzero lifetime returns it and increments the expiration counter, which must have room. Both refusal paths leave the idle storage read-only. They allow an unallocated vector or any nonzero capacity whose byte extent fits a positive signed 64-bit length, with occupancy at most capacity. For a live loan the continuation supplies two entries with zero or one in use. It checks the cleared append temporary, every initialized word of the adjacent entry and every word appended, including the original birth time and current return time. The direct cases above cover the allocating paths separately.

The [ledger continuation](../../verification/continuation/mssql.publish_session.ledger.saw) reinstalls the full policy including the idle pointer, size and capacity. The surrounding configuration, mutex state, roots and semaphore remain unchanged. The [outcome](../../verification/continuation/mssql.publish_session.outcome.saw) either publishes Idle or selects the returned owner for shutdown with Expired after unlock. The caller checks the outgoing transfer to shutdown and clears its temporary. The clock read, lock runtime, shutdown and thread-local state remain external to these three regions. The checks do not model contention or the effects of acquiring a lock. Opaque connection fields use the same initialized-byte interpretation as checkout.

## Host and server evidence

* The [compiler checks](../../tests/refusals/ownership.blood) reject abandoned, cloned, escaped, reopened or swapped owners, and access to private slots and channels.
* Scripted peers exercise [trust and a real TLS handshake](../../mssql/fault/pool_open_tests.blood), [capacity and reentry](../../mssql/fault/pool_tests.blood), [transaction, stream and statement scopes](../../mssql/fault/pool_session_tests.blood), [competing tasks](../../mssql/fault/pool_concurrency_tests.blood), [cancellation, rollback errors and multiple shutdown failures](../../mssql/fault/pool_failure_tests.blood). The tests count handles and inspect sent requests.
* [Live cases L91–L93](../../tests/live/pool_tests.blood) check reuse by SQL Server session ID, overlapping borrowers, transaction recovery, removal of a temporary table and read-only session context, restoration of database, language, date settings and isolation. L92 samples the transaction state in a separate statement before projecting it. The live observer checks that no application sessions remain after the suite.
* [L95](../../tests/live/pool_tests.blood) holds two tickets while four competing writes must return `.Full`. A sibling cancels one borrower after SQL Server acknowledges its update. The test checks a single invalidation, immediate replacement, reuse and continued service on the other connection. Each borrower reads its own [request’s connection ID](https://learn.microsoft.com/en-us/sql/relational-databases/system-dynamic-management-objects/sys-dm-exec-requests-transact-sql?view=sql-server-ver17) so a recycled SPID cannot hide a change. A separate connection and the [final SQL readback](../../tests/sql/readback.sql) require the effect to advance exactly once, with no competing insert.
* [L97](../../tests/live/pool_tests.blood) expires two idle owners in one admission. Each pair of overlapping borrowers obtains two distinct SQL Server connection IDs. The second pair shares no ID with the first. A [socket observer](../../tests/live/pool_sockets_tests.blood) records both original closes before the next open and checks each pair independently, allowing the operating system to reuse descriptor numbers.

## Open obligations

The finite model and capacity arithmetic cover different domains. A general refinement proof still needs to connect each mutex transfer, policy ticket, permit and host call to the modeled actions, including cancellation during I/O and cleanup. The direct contracts cover individual decisions. They assume the Blood layout and the caller's cancellation sample. Proving the standard library, transport, allocator, task runtime and all system failures lies outside these contracts.
