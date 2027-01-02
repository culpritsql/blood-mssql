# DNS candidates, ownership and routing

A DNS answer selects possible network destinations. The configured TLS name and trust roots remain fixed. A [Browser lookup](browser.md) can supply only a port for the queried address. After a successful TCP handoff, the [opening code](../../mssql/connection/connect.blood) never resumes address selection. A verified [routing response](../../mssql/connection/login.blood) ends the current login with a destination for the caller to consider. Following it requires a new decision about identity, credentials and trust.

## Induction over candidate identities

[endpoint.smt2](../../verification/smt/endpoint.smt2) follows an arbitrary original target through [parallel selection](../../mssql/transport/parallel.blood), even when its DNS row, launch position, poll token and cleanup position differ. The [parallel model](../../verification/smt/parallel.smt2) separately checks mask arithmetic, removal, aggregate release counts and the diagnostic slots. The [compiled claim](../../verification/llvm/mssql.claim_attempt.saw) decides whether a readiness event consumes a pending bit.

Z3 checks 13 satisfiable domains, 13 unsatisfiable counterexample queries and 13 satisfiable counterexamples to altered rules. Every free input may take any value satisfying that group's preconditions. Induction uses the properties for every index and every canonical address, including indices other than the one being changed. A concrete descriptor number can be reused after release. Each successful acquisition still has its own identity in the model.

| Group | Property for the original rule | Altered rule |
| --- | --- | --- |
| `membership` | Each retained address has exactly one position, recoverable from a one-based inverse map. Zero means absent. | Skip the most recent entry during duplicate detection |
| `order` | An append keeps all earlier positions and the increasing order of their first source rows | Replace a first occurrence with its duplicate's ordinal |
| `capacity` | Parallel launch accepts duplicates even at 64 distinct targets. Discovery requires unicast on every row. | Charge repeated DNS rows against the cap |
| `launch` | Failed starts create no owners. A synchronous success is a separate winner. An in-progress start receives the next dense slot. | Assign the launch index to the next registered socket |
| `registration` | A failed registration stops launch with its new descriptor still held for cleanup | Transfer the owner only after registration |
| `completion` | Each slot permits at most one completion. Checkpoint failure can spend a claim with no completion. Failed deregistration stops selection. | Leave a refused socket eligible |
| `selection` | Removing a winner preserves every other owner's identity at its final cleanup position | Drop the tail without filling the selected position |
| `drain` | Job zero closes the poller. Every later job consumes exactly its designated loser, even after errors. | Treat a failed close as retaining the owner |
| `terminal` | Each acquired owner is either spent once or transferred once. Only a selected, timely winner with healthy cleanup can transfer. | Forget a winner whose final deadline check fails |
| `binding` | Each TCP offer retains its queried address and configured identity | Trust the advertised server name |
| `retry` | Moving to another address discards the old offer. Malformed replies and release failures stop discovery. | Carry the old TCP port through a refusal |
| `progress` | Every completed, nonterminal discovery operation reduces the remaining number of lookup and dial opportunities | Repeat the same unavailable endpoint |
| `diagnostics` | Preserve every reported failure in exchange, poller, socket order | Lose the socket failure when the other two operations fail |

The initial map is empty. The model adds the first occurrence of each already parsed address in resolver order. The inverse map records what membership means for the vector or set used by the implementation. Launch and cleanup use mathematical counts between zero and 64 for sockets, plus one cleanup job for the poller. A successful registration is required to make an appended socket eligible for readiness. Selection never removes a slot and then consumes another event. These invariants apply to every finite prefix, including arbitrarily many duplicate or stale events. The [retry model](transport-schedule.md) treats clock progress separately.

The [discovery loop](../../mssql/browser/resolve.blood) can try another address after a recoverable lookup failure or a refused TCP connection. Its measure is twice the remaining address count minus one for a current offer. An [unrelated datagram](../../mssql/browser/exchange.blood) leaves that measure unchanged. The model assumes an authenticated TLS channel is still required after selection. The Browser source check alone cannot establish server identity.

The model starts after conversion of complete DNS answers into canonical addresses. It assumes correct standard-library equality, collection operations and resource contracts. In particular, host acquisition failures leave no unreported owner, and each close consumes its argument even when reporting failure. The labels for checkpoint admission, protocol acceptance, error classification and host results summarize calls. The model does not verify the resolver, operating system, TLS implementation or all effectful control flow against LLVM.

## Compiled decisions

These seven [SAW targets](../../verification/llvm/README.md) add nine positive cases and seven negative controls. Each control must fail on a concrete counterexample to its altered postcondition. The proofs use the compiler's little-endian 64-bit ABI. Byte slices have their exact symbolic lengths in the range from zero to 2⁶³−1. A reader cursor may be anywhere from zero through the length. Storage for a read-only input is disjoint from the output.

| Compiled function | Checked domain and observation | Negative control |
| --- | --- | --- |
| [portable_instance](../../verification/llvm/mssql.portable_instance.saw) | Inline lengths 0–23 and external lengths through 2⁶³−1 with a nonnegative signed capacity tag. Accept 1–16 ASCII bytes beginning with a letter, followed by letters, digits, dollar signs or internal underscores. | Allow a trailing underscore |
| [browser_matches](../../verification/llvm/mssql.browser_matches.saw) | Every reported field and every expected name of length 0–16 in either storage form. Compare equal-length inputs modulo ASCII letter case, including the 16-byte vector path. | Also fold a punctuation pair |
| [browser_protocol](../../verification/llvm/mssql.browser_protocol.saw) | Every byte field maps to the correct protocol tag for `np`, `tcp`, `via`, `rpc`, `spx`, `adsp` or `bv`, ignoring ASCII case. Every other name gives `Io.Invalid`. | Exchange the final letters of `tcp` |
| [browser_reply](../../verification/llvm/mssql.browser_reply.saw) | A wrong reply code, inconsistent or empty payload, payload over 1,024 bytes or absent final delimiter yields `Io.Invalid`. No requested-instance storage is initialized. | Classify a malformed reply as retryable `NoAddress` |
| [browser_unavailable](../../verification/llvm/mssql.browser_unavailable.saw) | All 20 error kinds, all 13 I/O tags and all 32-bit codes. Only `Timeout`, `NoAddress` or an `Io.Other` with one of four native codes permit fallback. | Retry every `Io.Other` |
| [routing_token](../../verification/llvm/tds.routing_token.saw) | Recognize a four-byte prefix beginning with `E3` and ending in `14` hex. Preserve the cursor and input. The two length bytes may contain anything. | Match a different ENVCHANGE subtype |
| [read_route](../../verification/llvm/tds.read_route.saw) | Before decoding the host, reject every invalid prefix described below with `Protocol` and the precise outer cursor. | Consume one byte of a complete length when the body is truncated |

The [runner](../../tools/llvm/platform.blood) checks the errors that the driver treats as unavailable. Native proofs take `ENETUNREACH`, `EHOSTUNREACH`, `ECONNREFUSED` and `EAFNOSUPPORT` from the host standard library and require a matching target OS. Explicit Apple ARM64 proofs expect `[51, 65, 61, 47]` from the macOS column of Blood’s `std/os/errno_gen.blood`, independent of the host running the solver. The OS definitions and mapping of system failures to those errors remain external contracts.

The route reader starts immediately after the token byte. A complete prefix needs an outer length that fits the remaining input, subtype 20, and a new-value length fitting inside the outer body after its first three bytes. The new value must hold a TCP protocol byte equal to zero, a nonzero port, a nonzero UTF-16 unit count and enough space for twice that count after the five-byte header. When any condition fails, the cursor advances by zero if the length is incomplete, by two if the outer body is truncated, or by the entire outer envelope otherwise. The proof makes no claim about the suffix once those gates pass. Host decoding, old-value checks and duplicate routing tokens have [separate tests](../../tds/response/login_extensions_tests.blood). The Browser contracts likewise leave parsing of a well-framed full record to [protocol tests](browser.md).

## Native checks

The [DNS test](../../mssql/fault/resolution_tests.blood) places one malformed IPv4 string at each of 66 positions among 65 distinct valid answers. Serial selection, parallel selection and discovery must all fail at resolution with `NoAddress` and no handles. Across these 198 calls a malformed last answer takes precedence even over the parallel cap. Using only the first answer fails an assertion.

[One native test](../../mssql/fault/routing_tests.blood) exercises three independent simulated networks. It parses a JDBC string, uses a dedicated trust anchor and drives Blood TLS, PRELOGIN and integrated authentication through `connect_integrated_with_roots`. The resolver returns six rows including a repeated IPv4 address and two equivalent spellings of IPv6 loopback. The four first occurrences produce a synchronous failure, a pending refusal, another synchronous failure and a pending success.

The test observes actual simulated descriptor identities. Only the two pending launches receive tokens 0 and 1. Duplicate and out-of-range events cannot finish another socket. The refused descriptor is deregistered and closed. The selected peer receives a login for the original alias. The replies exercise a valid destination, an invalid TLS name and a valid destination when the local provider is incomplete. Only the first reports `Routed`. All three end at login with no published session, one DNS request, one provider start and release, two closed pollers and no remaining client sockets. A serial retry is trapped.

In separate scratch runs, each of four production edits failed by assertion. The edits admitted duplicate IPv4 targets, skipped the local proof for a routing reply, accepted an invalid name or discarded the valid destination.

Run the model and both tests from the workspace root with a private compiler database.

```text
z3 -smt2 -t:3000 -T:30 verification/smt/endpoint.smt2
blood test mssql/fault/resolution_tests.blood mssql/fault/routing_tests.blood --engine native --guard --db "$ENDPOINT_DB" --frozen
```

These fixtures use an isolated test certificate, a simulated network and a test security provider. They cannot establish production DNS availability, physical descriptor reclamation, actual identity-provider behavior or agreement with a live SQL Server.

## Following an approved destination

The [SQL login peer](../../mssql/peer/redirect_tests.blood) keeps IPv4 and IPv6 listeners open on each of two ports. It offers a TCP route from `db.example.test` to `replica.east.example.test`. The caller waits for `connect_with_roots` to return `Routed` and checks both replica listeners for unexpected connections. Its test policy accepts only the exact host and port after clean release. A separate call uses a new SQL user, password, application, database and trust anchor.

On each call the [client trace](../../mssql/fault/candidate_trace_tests.blood) requires one lookup and one completion across two pending sockets. The racing poller and losing socket must close before the winning socket enters TLS. The other peer must receive EOF without data. Each LOGIN7 must carry the expected logical host, read-only intent, SQL identity and application settings. The peer checks the transformed password slot against a fixed vector and searches the whole message for the other password's wire bytes.

The [simulated schedules](../../mssql/fault/redirect_tests.blood) choose IPv4 on the first hop and IPv6 on the second. They exercise these boundaries under virtual time.

| Observation | Required outcome |
| --- | --- |
| A different host or port in a valid route | Return the exact typed address. The caller declines it. |
| A server denial after the route or another packet buffered after DONE | Preserve server diagnostic 2627 or report a protocol error. Neither reply yields a route. |
| The poll returns a readable route exactly at the deadline | Return a login timeout. Cancellation wins a tie and retains both injected close failures. |
| The TLS poller and winning socket report release errors after a valid route | Preserve the route and both failures in order. The caller declines this handoff. |
| The replica's losing socket reports a close error | Revoke the winner before TLS. The loser error remains primary and the winner error appears in cleanup. Both peers see silent EOF. |
| The original certificate or the new certificate under the original trust store | Reject the old name or the new issuer during the handshake. |
| The approved replica with its own certificate and trust anchor | Open one nanosecond before the new 100 ms deadline. Read 42 after another 20 ms under the query budget. |

Each explicit call has its own opening budget. Within a call, DNS, dialing, TLS, PRELOGIN and LOGIN7 share that budget. The tests count releases before disposing of the fixtures and require zero remaining simulated sockets and pollers afterward.

The [kernel loopback race](parallel-dial.md#two-reachable-loopback-listeners) also runs the approved redirect, both identity failures and the successful query. It leaves the winning address family to the host on every call. These are isolated DNS answers and scripted TDS peers. External DNS, separate physical subnets, live SQL Server routing policy and availability-group failover remain open.

Eleven one-at-a-time changes to disposable copies each failed a guarded native check. Eight driver changes performed an extra lookup, substituted the listener port, reused the first TLS name, ignored a trailing packet, gave timeout priority over cancellation, dropped the cleanup report, sent one byte to the losing socket or transferred a winner after release failed. A ninth appended the original password's wire bytes to an otherwise correct replica login and updated the message length. Two fixture changes accepted the other host and reused the listener's password on the replica. These manual controls are separate from the shared mutation inventory.

```text
blood test mssql/fault/redirect_tests.blood mssql/peer/redirect_tests.blood --engine native --guard --db "$ENDPOINT_DB" --frozen
```
