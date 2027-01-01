# Client proof obligations

The [conformance inventory](../conformance.md) specifies the public promises. The verifier separates objects it can snapshot, such as a session, from objects that own external resources. Replaying a prefix on a fresh deterministic TLS pair is necessary for the latter. Copying a live connection into two successor states would invalidate the ownership property under examination.

## Independent observation points

1. Under O01–O05 the caller owns no connection until endpoint, TLS, PRELOGIN and LOGIN7 all succeed. Observe authentication results, handoff states and the poller and socket counts. Check failures both before and after ownership changes.
2. Under W01–W03 and Q01–Q05 the peer observes request bytes, packet boundaries, transaction descriptor and any ATTENTION. The driver reports a submission outcome. An expired deadline before submission permits no request. A partial write cannot be retried on the same connection. Cancellation after a complete flush needs a fresh recovery budget and final acknowledgment.
3. Under R01–R07 and S01–S03 the caller observes only complete results or an error. Each next request carries the current descriptor. A wrong descriptor, malformed reply, stale response, unsuccessful recovery or lost control acknowledgment makes a session unusable. Recoverable errors must consume through the response boundary.
4. Under A01–A03 the adapter admits only representable bindings and results. Calls preserve batch order, transaction identity, and uncertainty reported by the driver. A failed operation cannot be silently retried by the next layer.

## Compiled ownership and projection checks

The [procedure handoff](../../verification/llvm/mssql.procedure_operation.saw) takes four words of output metadata followed by three words for the encoded bytes. It clears all seven source words, transfers both descriptors in order and checks the presence tag and RPC kind. One case preserves every descriptor bit. Another follows two distinct backing addresses with no initialized elements. The caller must supply valid storage and fulfill its release obligation.

The [session projection](../../verification/llvm/mssql.request_options.saw) reads only the collation, JSON and VECTOR capabilities and Unicode setting. The [database getter](../../verification/llvm/mssql.Conn.database.saw) likewise has access to a single field for static and inline values. See the [complete aggregate checks](compiled-returns.md) for their input domains and the open allocation case. The [poll token](../../verification/llvm/mssql.socket_token.saw) must return the exact 64-bit registration identifier. Its lifetime still depends on the [watch owner](../../mssql/transport/watch.blood).

## Composition

The session contract has no socket dependency. Its state projection retains phase, transaction status, descriptor and the current operation. An independent transition table defines legal actions. The proof checks refusal as well as acceptance, observes each effect, and forbids an ordinary response from discharging an outstanding ATTENTION. Weak fairness assumes that finite deadlines can elapse and control returns from the host.

The transport lifetime contract separately counts pollers, sockets, registrations and pending bytes under a deterministic network. No production transport is copied or serialized. An instrumented peer distinguishes a partial write from a fully accepted write whose ciphertext is still queued.

The [session model](../../mssql/session/session_model_tests.blood) explores 37 states and 346 edges to depth 10. Refinement observes 47 configurations and 388 edges to depth 9. The [lifetime model](../../mssql/lifetime/probe_tests.blood) explores 10 states and 58 edges to depth 5. Its concrete check observes 45 configurations and 186 edges to depth 5. These pairs count different projections of the same operations.

| Boundary | Independent observation |
| --- | --- |
| [Opening and handoff](opening.md) | Both public constructors on real TLS over a simulated network. Deadline, cancellation, release counts and the first request are visible on opposite sides of the connection. |
| [Session decisions](session-decisions.md) | Acceptance, next state, pin identity and failure behavior for the enumerated inputs. |
| [Transport and identity](transport.md) | Packet boundaries under short writes and the distinction between server descriptors and provider identities. |
| [Encrypted exchanges](exchanges.md) | 210 public operations on fresh encrypted pairs. Each case checks outbound bytes, visible results, descriptor, subsequent use and eventual disposal. |
| [Scoped rollback and close](scope.md) | Original errors, ATTENTION, rollback, poll and shutdown failures remain independently observable. |
| [Adapter](adapter.md) | A separate workspace allows adapter calls on a controlled peer without creating a driver dependency on the adapter. |
| [Symbolic execution](../../verification/llvm/README.md) | The compiled phase, clock, command and descriptor decisions are checked against separate functional contracts. |

## Limits

Typed ownership, model exploration, direct finite comparisons, algebraic proofs, deterministic network replays and a live SQL server answer different questions. A call graph links a declaration to a witness and cannot establish that all paths executed. Exhaustive finite models do not quantify arbitrary concurrent programs, host failures or every possible byte string. DNS, certificate loading, TLS, scheduling, the runtime, the compiler and server implementations remain assumptions. No proof of availability under unbounded host delays or exhaustion of system resources is claimed.
