# Ownership during login and closure

A successful handshake transfers a single socket and its poll registration into a private channel. The [opening code](../../mssql/connection/connect.blood) can give that owner to a caller only after authentication has returned, including the deferred work that wipes login buffers and [releases the security context](../../mssql/connection/integrated.blood). The common `finish_open` checks for cancellation and expiry at this point. A failed login keeps its original error and skips this last success check.

This note covers the opening and handoff rules in [O01–O08](../conformance.md). It distinguishes three kinds of evidence. A transition model covers arbitrarily long schedules under explicit host contracts. Symbolic execution checks particular compiled functions. Native tests exercise the public constructor and cleanup together.

## Induction over the opening dialogue

[ownership.smt2](../../verification/smt/ownership.smt2) starts with the [transport ownership model](transport-schedule.md). Its nine additional groups, `prelogin` through `abort`, refine the same socket, poller and publication counters. For each group Z3 must find an admitted case, reject a counterexample to the property and produce a counterexample to a deliberately altered rule. The complete file has 14 properties, 14 satisfiable domains and 13 negative controls.

The state at TLS selection still owns the stream and registration. The `prelogin` group checks both edges. A wrong ALPN, cancellation or expiry takes the spent-descriptor path. That path permits no further waits and still requires poller release. A valid or absent ALPN and an admitted deadline establish the initial private login state with zero provider starts, releases and advances.

For every valid nonterminal state and every admitted input the `dialogue` step must satisfy both the transport transition and its resource invariant. It also preserves these login conditions.

* The number of successful provider starts equals releases plus one exactly while a context is held. Each of the two counters lies between zero and one. SQL and bearer authentication never own a context.
* Every bearer send requires the negotiated capability to be present. A present false bit remains usable. An integrated success requires local completion, even if the server reports a successful login.
* A failed opening retains its primary cause while resources are consumed. Publication and transport cleanup both require the provider account to be balanced. Publication can occur at most once.

The connection's authentication mode, negotiated capability and deadline stay fixed across adjacent transitions. Time values range over unsigned 64-bit nanoseconds and never decrease. Cancellation can become visible on any step and stays visible for later unmasked checks. The provider may consume the remaining budget during start, advance or release. A successful start still requires one release if it returns late. A failed start must dispose of partial provider state itself.

| Group | Quantified decision | Deliberate error |
| --- | --- | --- |
| `prelogin` | TLS selection, deadline and initial state | Permit an explicitly wrong negotiated protocol |
| `dialogue` | One step at each control location, with arbitrary service outcomes | Skip context release on refusal |
| `mechanism` | PRELOGIN admission and provider start | Permit a bearer login without the capability |
| `challenge` | At most 16 provider advances, including failed attempts | Admit call 17 |
| `continuation` | A stand-alone continuation has 1–131,071 bytes. A coalesced final token requires completion and zero output | Discard an unsent final proof |
| `release` | Account for additional time and cancellation through provider release | Reuse the pre-release clock sample |
| `publish` | Handoff before expiry and only while uncancelled | Report timeout on a cancellation tie |
| `progress` | Each non-retry step while private decreases a natural number initially 23 | Forget the round consumed by a continuation |
| `abort` | Release the poller, then the stream, even after an uncertain close | Replace an authentication error with a poller error |

Induction gives these safety properties for every finite trace prefix. The progress bound counts dialogue steps. It excludes network retries, blocked service calls and time spent in the caller's session. [Retry progress](transport-schedule.md) assumes eventual time advancement or another terminating event. An uncooperative provider can block the caller. A cancellation arriving after the final checkpoint can race the return.

## Compiled contracts

The [LLVM runner](../../verification/llvm/README.md) checks Blood 0.0.30 development IR, including the documented LLVM 21 optimization passes and [fully assembled returns](compiled-returns.md). The following contracts use the little-endian 64-bit ABI. The 19 targets below have 87 proof cases and 19 separate altered postconditions. Each altered postcondition must fail on an actual model input.

| Decision | Domain and observed fields |
| --- | --- |
| [Constructor mismatch](../../verification/llvm/mssql.prepare_endpoint.saw) | All three authentication tags with the wrong constructor and every deadline. Only the tag is initialized. The result is a configuration refusal before any credential or host operation. |
| [Trust store](../../verification/llvm/mssql.require_roots.saw) | Every anchor count below 2⁴⁸, the compiler's vector length range. Zero alone fails with a trust-stage configuration error. No certificate bytes are inputs. |
| [Server name borrow](../../verification/llvm/mssql.verified_host.saw) | For inline and backed strings with or without a certificate override, return the exact pointer to the selected bytes and the complete byte count. Includes empty names. This establishes selection independently of TLS validation. |
| [Server name observation](../../verification/llvm/mssql.observe_verified_host.saw) | A supplied certificate name wins over the destination. Check every byte and out-of-range probe with inline and ordinary external storage, initializing only the selected name and option marker. A nonempty string starts on a UTF-8 boundary. Name validation is separate. |
| [ALPN](../../verification/llvm/mssql.check_selection.saw) | Absent, inline lengths 0–23 with arbitrary storage bytes, or external with any nonnegative signed capacity, arbitrary length metadata and seven readable bytes. Accept absence or exactly `tds/8.0`. The comparison pass expands `memcmp` into ordinary LLVM loads. The altered contract accepts `tds/8.1` and Z3 supplies exactly that length-seven witness. |
| [Login fields](../../verification/llvm/mssql.login_fields.saw) | All 64 combinations of authentication tag and name storage preserve borrowed pointers, lengths, credential selection, requested packet size, read-only intent, UTF-8 setting and bearer negotiation bit. Bulk capability is always set. |
| [Channel initialization](../../verification/llvm/mssql.open_channel.saw) | Every 448-byte transport image moves intact. The reader and scratch buffers begin empty, with no pending size or stream. |
| [Negotiation accessors](../../verification/llvm/mssql.Conn.packet_size.saw) and [UTF-8 acknowledgment](../../verification/llvm/mssql.Conn.utf8_enabled.saw) | Check all 16-bit sizes and both acknowledgment states. Each read works with just its own bytes initialized, even without an attached channel. |
| [Vacant channel installation](../../verification/llvm/mssql.replace_channel.saw) | Given an absent old channel, install either option including the entire 544-byte replacement. Preserve all remaining bytes of the connection. Releasing a previously held channel is outside this case. |
| [Exchange release](../../verification/llvm/mssql.release_exchange.saw) | Given an empty channel slot and Ready phase, return all 536 bytes of the exchanged channel. Preserve the session, timeouts, text policy and diagnostics. A second check assigns three distinct allocations to the message queue, partial payload and receive buffer. It checks each address, capacity and length after transfer, with the payload bytes left unread. Allocation sizes range from 1 through 2⁴⁸ − 1. Each length ranges from zero through its allocation size. TLS state is opaque. |
| [Abandonment](../../verification/llvm/mssql.abandon.saw) | With an already vacant slot, retire the session, clear the transaction and descriptor and preserve both diagnostics. The [rollback cases](guarded-transactions.md#automatic-rollback-after-owner-restoration) preserve the three strings in a server error alongside a grouped shutdown failure. |
| [Consuming close](../../verification/llvm/mssql.Conn.close_checked.saw) | With no remaining channel, return the original 56-byte shutdown diagnostic even in the presence of a separate rollback failure. The current and saved login environments can each own separate database and language buffers. Check their guards and sized releases independently. One case releases a separately allocated rollback message and returns the precise pointer, length and capacity of a saved I/O message without reading its contents. |
| [Discarding close](../../verification/llvm/mssql.Conn.close.saw) | Consume an already spent connection with independent rollback and shutdown diagnostics. Exercise the same session and saved login releases as the consuming close, including both environments together. The [diagnostic checks](../../tools/llvm/connection_diagnostics.blood) follow the separate rollback and shutdown errors to two independently guarded messages, each released by capacity. Return unit without a second channel release. |
| [Close without diagnostics](../../verification/llvm/exchanges.saw) | For both close methods, initialize only the absent tags for channel, rollback and shutdown plus the four zero string capacities. No option payload or allocator state is available. The checked method returns the absent tag, the other returns unit, and both preserve all 512 arbitrary bytes of caller thread state. |
| [Closure](../../verification/llvm/mssql.Conn.is_closed.saw) and [transaction status](../../verification/llvm/mssql.Conn.tx_status.saw) | For all seven phase tags and three transaction tags respectively, only the indicated field is initialized. Closure means Retired. Rollback-only stays distinct from Active. |
| [Connection pinning](../../verification/llvm/mssql.pin_connection.saw) and [release](../../verification/llvm/mssql.release_pin.saw) | Move every bit of an arbitrary 976-byte owner into a new unlocked slot. Leave an empty retired placeholder with cleared pin, empty diagnostics, strict text decoding and unchanged timeouts. [Statement and transaction scopes](prepared.md) share this transfer. |
| [Rollback guard](../../verification/llvm/mssql.rollback_uncommitted.saw) | Every retired state, including a stale descriptor, and every idle transaction with a valid phase leave the complete owner unchanged. |

Both close methods also consume a rejected rollback or invalid reply with a preceding server diagnostic. Each of the three strings has independent storage, length from 24 to capacity and a capacity divisible by eight below 2⁴⁸. The invalid reply adds a static TDS detail. The [release checks](../../tools/llvm/connection_diagnostics.blood) follow the optional error and server tags through the generated destructors. They bind each capacity test and release to the original message, server or procedure field. A [negative fixture](../../tools/llvm/connection_diagnostics_tests.blood) rejects omitted, redirected or incorrectly sized releases.

The checked close transfers a separate shutdown vector with at least two causes and capacity below 2⁴². Its entries remain unreadable. The discarding close releases a separate I/O string. These direct cases use an empty channel slot, an uncached worker and guarded allocations. They leave physical reclamation and destruction of a returned cause group to the runtime and caller.

The four names for the server, database, application and client each use inline or external storage independently. These layouts give 16 bearer cases and 16 integrated cases. SQL also varies username storage, giving 32 cases. Inline lengths range from zero to 23. External strings have arbitrary lengths, nonnegative signed capacity tags and one readable byte. Nonempty strings begin on a UTF-8 scalar boundary. The integrated byte count ranges from zero to 2⁶³−1 per the compiler's slice assumption. The proof checks borrowed views, leaving the secret bytes and external string suffixes uninitialized. Substituting the UTF-8 flag for read-only intent yields a counterexample with different flag values.

These object-image checks model initialized, disjoint storage. They establish byte movement or field preservation, with inactive bytes unconstrained unless explicitly checked. The [transaction proof](guarded-transactions.md) separately checks restoration of an idle or retired owner from an unlocked slot. Pointer provenance inside an opaque transport, general mutex behavior, actual release of a live TLS stream and allocator correctness remain outside these checks.

### Error ownership

[Rejection](../../verification/llvm/mssql.rejected.saw) and [uncertain completion](../../verification/llvm/mssql.uncertain.saw) cover all 13 stage tags and 20 error-kind tags with arbitrary payloads. Both preserve the cause and start with empty server and cleanup slots. Their outcomes are `NotSent` and `Unknown` respectively. [Wire conversion](../../verification/llvm/mssql.wire_error.saw) and [TLS conversion](../../verification/llvm/mssql.tls_failure.saw) retain the complete original payload for four TDS variants and five non-I/O TLS variants.

For every reply kind, [reply_error](../../verification/llvm/mssql.reply_error.saw) distinguishes login refusal from an unknown receive or Attention outcome. [decoding_error](../../verification/llvm/mssql.decoding_error.saw) also preserves the preceding optional server diagnostic. A negative control that clears its presence tag fails. The I/O error branch consults task-local cancellation. Its LLVM thread-local address intrinsic is outside this SAW run.

## Replay at the publication boundary

The [release tests](../../mssql/fault/provider_release_tests.blood) use Blood TLS, an isolated root, virtual time and a simulated network. The peer sends a valid LOGINACK. The provider reports one successful start and one release. Two native tests cover four traces.

* Reaching the deadline during release returns `Timeout`.
* Delivering cancellation during release returns `Cancelled`, both before expiry and on a tie.
* An earlier missing local proof remains `Authentication` when release expires and receives cancellation. A failing poller close is reported separately.

Each trace requires `Login` and `NotSent`, no remaining client handles and no queued shutdown traffic. Before the final check moved, the independent timeout and cancellation tests both observed a published connection. Removing the new check also fails the [ordinary SQL login replay](../../mssql/fault/open_replay_tests.blood). The two release tests passed under native guard, underflow guard, release, AddressSanitizer, ThreadSanitizer and UndefinedBehaviorSanitizer builds.

From the workspace root with a private compiler database, rerun the model and the constructor tests as follows.

```text
z3 -smt2 -t:3000 -T:30 verification/smt/ownership.smt2
blood test mssql/fault/provider_release_tests.blood mssql/fault/open_replay_tests.blood --engine native --guard --db "$OPEN_DB" --frozen
```

The models treat TLS authentication, incoming TDS parsing, provider results and I/O results as boundary inputs. They assume the host consumes each owner when specified, even if reporting an error. Physical kernel reclamation, certificate validation, authentication mechanisms, compiler correctness and solver soundness remain trusted. The [opening replay](opening.md), [wire checks](opening-extensions.md) and [session contracts](session-decisions.md) test and verify other parts of this path. No end-to-end equivalence between the handwritten transition system and the complete effectful constructor has been established.
