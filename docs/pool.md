# Scoped connection reuse

Use a pool when multiple operations share the same login, endpoint and trust anchors. Each healthy return costs one [reset round trip](proofs/reset.md). The next checkout also performs a nonblocking [input probe](proofs/liveness.md).

[Live measurements](pool-performance.md) · [What is verified](proofs/pool.md) · [Runnable server examples](../tests/live/pool_tests.blood) · [Failure examples](../mssql/fault/pool_tests.blood)

## Public boundary

`mssql.Pool` owns its immutable connection configuration and trust anchors. Keep the same host services and TLS provider for the lifetime of that pool. Blood resolves services at the call site, so the application must enforce this. Build a new pool to change the endpoint, credentials, anchors or provider. The constructors accept SQL authentication or an already issued Entra token. They reject integrated login because the pool cannot currently bind a provider to one principal.

Construction validates configuration before storing secrets. A first operation opens the first socket. An acquire at capacity fails immediately. This also applies to a nested operation, so a callback cannot wait for the slot it already owns. There is no background task, wait list or implicit retry. Cancellation is checked before reserving, after acquisition and before transferring control to the caller. A connect has its own absolute login deadline. Each command keeps its ordinary deadline.

`Pool.with_session` gives the callback an immutable borrow of a `PooledSession`. The borrower can issue successive commands, including a scoped transaction, stream or prepared statement. A concurrent call on an occupied session receives a busy error before transmission. The callback cannot extract the raw connection, exchange it for a different connection, return a view into it, commit someone else's transaction, release a pool ticket or close the pool. Ordinary query and execution entry points use the same path.

The result separates the caller's observation from settlement. A successful operation returns its value and a disposition even if resetting that session failed. A failed operation retains its primary driver error and the disposition. An acquisition failure carries no operation result. Recovery or close trouble must never turn a completed command into a candidate for replay. Error formatting discloses the failure stage and kind without query text, database names, parameters, credentials or message contents.

## Using a pool

| Operation | Contract |
| --- | --- |
| `mssql.Pool.open(move config, .{ max_size: 8 })` | Read system trust once. To supply a private trust store, use `open_with_roots(move config, limits, move roots)`. |
| `p.query("SELECT @P1", [.Int(173)])` | Return an owned `PoolReceipt<Result<tds.QueryResult, mssql.Error>>` or fail with `mssql.PoolError` before the command. |
| `p.exec(text, params)` | Use the same receipt layout for the ordered row counts. |
| `p.with_session<T>(body)` | Run several operations on a single borrowed session. Return an owned `T`, including a `Result` for operations that can fail. The final reset is shared by all operations in this callback. |
| `p.stats()` | Snapshot the policy's gauges and counters. A permit can still be held by a retiring socket after its ticket leaves the policy. |
| `p.close()` | Consume the pool, attempt every close and return a vector of shutdown errors. The caller must handle this vector even after another error. |

Choose a positive `max_size`. The two optional limits are `idle_ttl_ns` and `max_lifetime_ns`. A zero value disables that limit. The policy checks idle time on checkout and lifetime on both checkout and return. Expiration never interrupts an active command.

Handle three observations separately.

1. An acquisition failure has a `reason` and any `shutdown` errors. A full pool returns `.Full` immediately. Decide whether to wait or shed work outside the pool.
2. On acquisition success, inspect `receipt.value` for the application result. A command error includes its delivery status. A lost reply can leave the outcome unknown.
3. Inspect `receipt.release`. A retired connection reports `.Closed` with the reason and any rollback or shutdown failure. A successful command stays successful even when reset or shutdown fails.

## Components and ownership

| Component | Sole responsibility | Handoff |
| --- | --- | --- |
| Configuration | Validate limits, login policy and trust anchors. | One immutable source held until pool close. |
| Admission | Reserve an idle slot or the right to open one. | One private ticket and either a connection or a creation request. |
| Physical capacity | Count established, opening and retiring sessions. | One permit acquired before dialing, released after the last close or a failed dial. |
| Checkout | Close expired entries, inspect an idle socket and honor cancellation. | One ready connection, or a terminal failure after disposal. |
| Scoped session | Use the existing connection pin to exclude aliasing during callbacks. | An immutable borrow for the caller. The guard alone regains the connection. |
| Settlement | Decide whether to reset, republish or retire. | Consume the ticket once, report reset and close effects separately. |
| Shutdown | Consume the pool after all borrows end. | Drain and close all idle and retired resources, retaining every failure. |

Use the pinned first-party Blood `pool` policy for tickets, occupancy and age. Admission binds a ticket to the pool that issued it. Settlement can publish through the same issuer or discard the reservation. Its mutex protects the policy and moves ownership. Never hold it while calling user code, checking a network handle, authenticating, resetting or closing. Capacity also covers expired sockets being closed outside that mutex. A short-lived creation permit failure reports saturation. This prevents a second opener from using the slot of an expired socket before the first owner has finished retiring it. The bound is on logical SQL sessions. Parallel TCP attempts during a single configured multi-subnet connect keep their existing separate limits.

`Conn`, the callback pin and the idle list never own the same resource simultaneously. The configuration, lease ticket, physical permit and retired entries all have explicit lifetime endpoints. The policy's matching-ticket and zero-outstanding-loan preconditions are proof obligations. Never expose a raw ticket or destroy a pool borrowed by an active callback.

## State transitions

1. Reject invalid or cancelled acquisition. Atomically claim a policy slot and drain its retired list. On failure, return without dialing or admitting a borrower.
2. Close every retired owner outside the mutex. A failed cleanup cancels admission and preserves the close failures. On reuse, admit only a quiet healthy socket. EOF, unsolicited input, a partial record, cancellation or probe failure closes the owner and discards its ticket. A caller may choose to acquire again.
3. On creation, reserve physical capacity before DNS or TCP. Release the permit on any failed open. Successful authentication transfers the permit with the new connection. Check cancellation again immediately before invoking the callback.
4. Reclaim the scoped session on every callback exit. Retire a closed, cancelled, busy, uncertain or transaction-bearing session. A pinned transaction has already tried its own rollback. The pool must never commit a borrower's work.
5. For a reusable candidate, require one acknowledged RESETCONNECTION exchange within a bounded deadline. Recheck readiness, absence of an active transaction and cancellation before returning the owner. A failed or late reset always retires it. No user operation runs in this interval.
6. Transfer a successful reset to the policy. If the policy returns a lifetime-expired connection, close it exactly once. Discard all other tickets only after disposing of the owned connection. Never issue another write on a retired channel.
7. Pool destruction consumes the mutex and the policy after all tickets have returned. It closes each resource irrespective of failures in earlier releases.

## Design review and implementation order

The first review found four hazards.

1. An unscoped mutable connection lets a callback exchange the handle for a different login. The public session borrows a private connection pin. Application code never receives a mutable connection or a transferable ticket.
2. Ticket capacity alone misses retiring sockets. Pair each open attempt with a nonblocking physical permit. A successful open moves this permit with the pooled connection until shutdown completes. No permit can be returned by a caller.
3. An ordinary failure return from a callback can skip reset or hide its outcome. Blood's second-class closures cannot name a concrete failure set. Require the callback to return an owned value, including a typed `Result` when needed. The receipt pairs that value with the release decision. A command error, a prior rollback error and a shutdown error can coexist.
4. Closing a pool during checkout would violate the policy's destruction precondition. Borrow the pool for each operation and consume it on close. A task waiting for an application callback holds neither the policy mutex nor a shared connection lock.

The [verification record](proofs/pool.md) distinguishes compiled decisions, abstract ownership models, compiler refusals, failure injection and real SQL Server observations. The general correspondence between all concurrent implementations and modeled schedules remains open.

## Evidence required

* Check the occupancy identity and physical upper bound over create, reuse, retirement, close and failure. Exhaust all small interleavings with two borrowers and capacities one and two. Establish a separate arithmetic induction over arbitrary capacities. A negative control must expose returning capacity too soon.
* Check every combination of command success, server error, cancellation, active transaction, reset failure, lost acknowledgment, expiry and shutdown failure. Prove the policy predicates on the emitted LLVM. Require a witness for each deliberate change to selection, disposition or failure precedence.
* Compile consumer examples against an isolated Git dependency. Refuse escaping the callback, swapping a session, closing the borrowed pool, dropping a pool and using a consumed handle. Exercise the real synchronized owner under ThreadSanitizer.
* Drive a TLS peer through stale input, incomplete records, cancellation before and after transfer, reset interruption, reentry and repeated close faults. Count tickets, permits, registrations, connected peers and actual requests. A failed callback followed by a fresh borrow must respect the selected disposition.
* On disposable SQL Server, demonstrate a reused session ID, removal of temporary tables, read-only session context and altered session settings. Force a checkout at capacity, exercise a failed transaction, then verify the next user's isolation. At shutdown a separate SQL client must confirm that no pooled login or transaction remains.
* Report fresh connect, single operation, multi-operation checkout, retirement and contention separately. Count reset round trips. Assert identical returned values and command counts before reporting latency or throughput.
