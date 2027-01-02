# Driver architecture

**Implemented profile** · [Overview](../README.md) · [Adapter](adapter.md) · [Verification](verification.md)

A caller can use `mssql` without Blood’s SQL abstraction. The optional `sql.Db` provider in the [dialect proposal](../upstream/README.md) reaches the same connection, transaction logic and wire implementation. There is one TDS implementation in this workspace.

## Scope of the first release

The tested baseline uses SQL Server 2025 on Linux, SQL authentication and TDS 8.0 over verified TLS 1.3. It includes parameterized RPCs, multiple result sets, transactions, cancellation, streaming and bulk copy. The [inventory](conformance.md) specifies supported types, messages and deliberate rejections. The [roadmap](backlog.md) distinguishes working client paths from qualification on additional hosts and identity providers.

[MS-TDS revision 42.0](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/) defines framing, authentication exchanges, transaction control, cancellation and result processing. The driver owns connection lifetime and the application decides when to reuse a session.

## Components and dependencies

An arrow means “uses.” The application supplies host services and the TLS provider. The `tds` package has `caps: []`. Its only production dependency is `std`. The two higher packages use its public SQL values. This avoids separate driver and adapter copies of the type system. The protocol is a collection of deterministic functions and private data types. It has no socket, wall clock, callback into the adapter or independent background task.

```mermaid
flowchart TB
    App["Application"] --> API
    App --> SQL["Blood sql.Db"]
    App --> Adapter["mssql.sql · borrowed connection"]
    Provider["Optional Open layer"] -. provides .-> SQL
    Provider --> Adapter
    Adapter --> API
    subgraph Driver["mssql"]
        API["Public API · Config, Conn, Tx"]
        API --> DriverLoop["Connection operations"]
        DriverLoop --> Transport["Transport · encrypted bytes"]
        DriverLoop --> Session["Session · phase and transaction"]
    end
    subgraph Wire["tds · pure protocol"]
        Packets["Packet framing"]
        Request["Request encoding"] --> Types["SQL types and codecs"]
        Response["Response decoding"] --> Types
    end
    DriverLoop --> Packets
    DriverLoop --> Request
    DriverLoop --> Response
    Adapter --> Types
    Transport --> TLS["tls.io and tls.Tls"]
    Transport --> Host["std.sys host services"]
```

| Owner | Inputs → outputs | Boundary |
| --- | --- | --- |
| `config.blood` | Borrowed configuration → validated endpoint and policies | Validates sizes and identities before dialing. Caller owns credentials. |
| `connection/conn.blood`, `connection/exchange.blood` | Public operation → typed result or error | Owns the live transport, session and operation loop. Executes decisions and releases resources. |
| `transport/` | Endpoint and trust roots → verified byte stream | Owns nonblocking socket, poller, partial writes and TLS shutdown. Reports progress, blocking, EOF and faults. Knows no TDS tags. |
| [`pool/`](pool.md) | Limits, admission, scoped operations and settlement | Owns one validated configuration, its trust snapshot, a mutex-protected inventory and permits that cover retirement. |
| `session/` | Current state and observed event → next state and required action | Sole writer of phase, negotiated settings, transaction descriptor and reuse decision. Events include cancellation and expiration. No host calls. |
| `tds/framing/packet.blood` | Message and packet limit ↔ byte chunks | Splits outgoing messages. Reassembles incoming packets through end of message (EOM). Distinguishes incomplete from invalid input. |
| `tds/opening/` | Validated login fields ↔ PRELOGIN and LOGIN7 payloads | Checks option offsets, UTF-16 lengths and login-specific fields. The common response decoder reads login tokens. |
| `tds/requests/request.blood` | SQL, parameters and session snapshot → SQL batch or RPC payload | Owns `ALL_HEADERS`, procedure selection, parameter numbering and declarations. |
| `tds/response/` | Message and expected response kind → results, diagnostics, session events and completion | Checks legal token order, column metadata and all completion flags. Cannot authorize reuse. |
| `tds/types.blood`, `tds/codec/` | Public SQL values ↔ typed wire values | A single type description determines declaration, metadata, length rules and representation. No SQL rendering outside type declarations. |
| `connection/tx.blood`, `connection/tx_scope.blood` | Transaction operation → ordinary requests and checked postconditions | Uses the same connection path as application SQL. Rollback and commit have one implementation shared by both packages. |
| `error.blood` | Failure cause and operation context → public diagnostics | Carries failure stage, execution certainty and server fields. Formatting omits sensitive content. |

Unprefixed filenames are in `mssql/`. The `tds` package owns wire values and events. The adapter may use these values but must never frame or send a request. Private fields alone cannot enforce every boundary inside one Blood namespace. Review forbids writes to session fields outside the transition functions. Dependency checks flag host service access in the protocol, references to `sql` from the driver, and references to private driver representations from the adapter. Use [Blood’s visibility rules](https://github.com/anomalyco/blood/blob/v0.0.30/docs/guide/language.md) and explicit `pub` or `priv` on all declarations.

### Preventing dependency cycles

The [project architecture check](verification-tool.md#dependency-and-ownership-checks) enforces this direction from the compiler map. Shared declarations belong with the innermost consumer. For example, [vector dimensions](../tds/vector_dimensions.blood) are part of the public value model and [DONE status](../tds/response/completion.blood) belongs to response parsing. The codec and the streaming API consume those definitions.

## Public contract

These operations use [the public API](../mssql/connection/conn.blood) and return [owned protocol values](../tds/result.blood). The table summarizes effect requirements and ownership.

| Operation | Contract |
| --- | --- |
| `mssql.connect(config)` | Borrows config, loads system roots and returns a linear `Conn` only after successful login. |
| `mssql.connect_with_roots(config, move roots)` | Takes an explicit nonempty `tls.TrustStore`. Never supplements it with system roots. |
| [`mssql.Pool.open(move config, limits)`](pool.md) | Takes the configuration, resolves trust once and dials on demand. A callback owns the use of one session until settlement. Close the pool when the last borrow ends. |
| `conn.simple_query(text)` | Runs a trusted, parameterless SQL batch and returns a `QueryResult` in server order. |
| `conn.query(text, params)` | Runs a parameterized `sp_executesql` RPC using `@P1`, `@P2`, … and returns a `QueryResult`. |
| [`conn.query_with_notification(text, notification, params)`](proofs/notifications.md) | Adds one query notification header. The optional argument list selects RPC or batch. The application owns the correlation and service. |
| [`conn.receive_notification(queue, wait_ms)`](proofs/notifications.md) | Borrows an idle connection. Owns BEGIN through COMMIT or rollback. Returns one owned broker message or an empty wait. Distinguishes unsent COMMIT, confirmed late completion and uncertain settlement. |
| `conn.stream(query, visit)` | Borrows the connection for the entire call. A visitor can continue, drain or cancel. |
| [`conn.query_stream(query)`](proofs/owned-stream.md) | Takes the connection. An open stream exclusively owns the channel, cursor, original deadline and session. A failed start returns the connection and an error. |
| `stream.next()` | Borrows a single stream to return one provisional event. Delivery stops on exhaustion or failure. |
| `stream.next_into(mut slot)` | Replaces an owned event slot and can reuse its row vector. A stopped stream clears the slot. The caller still owns completion. |
| `stream.for_each(visit)` | Consumes the reader, lends one event at a time to an infallible callback, then finishes. Deadline and cancellation checks run between groups of at most 32 events and at each refill. |
| `stream.finish()`, `stream.cancel()`, `stream.close_checked()` | Consume a stream exactly once. Finish and cancel return the connection and outcome. Close abandons the query and reports shutdown failures. |
| `conn.exec(text, params)` | Uses the same RPC path and returns ordered statement counts. Unexpected row sets produce a shape error after the response is consumed. |
| `conn.begin()`, `commit()`, `rollback()` | Explicit operations for clients that own a transaction across calls, including the adapter. |
| `conn.tx(body)` | Lends a pinned `mssql.Tx` with statement and savepoint access. The scope owns the exclusive `Conn`. The callback cannot replace it, begin another transaction, commit or end the transaction. Commit follows a successful body. A failure triggers bounded rollback if needed and preserves the original error. |
| `conn.scoped_rollback_error()` | Owned copy of a failed automatic rollback from `conn.tx` or `conn.receive_notification`. The caller can inspect the primary error and the rollback error independently. |
| `conn.tx_status()`, `conn.is_closed()`, `conn.database()`, `conn.packet_size()` | Read-only observations. A live session may require rollback. |
| `conn.close()` | Consumes the handle once, including a handle whose transport already failed. No further use is legal. `conn.close_checked()` also returns an optional shutdown error, including one observed during earlier retirement. |

Connection establishment needs `std.sys.Net`, `Dns`, `Poll`, `Clock`, `Random`, `tls.Tls` and, for system roots, `std.sys.TlsRoots`. Request I/O needs `Net`, `Poll`, `Clock` and `tls.Tls`. The caller provides one [TLS provider scope](https://github.com/anomalyco/blood/blob/v0.0.30/pkg/tls/service.blood) around connection, use and close. The pure Blood provider is `tls.Unaudited`. The library never selects it implicitly.

## Completed results

A [completed result](../tds/result.blood) owns its metadata, values, messages and per-statement counts. The [accessors](../tds/result_access.blood) do no I/O. They have no reference to the session. A streamed row has separate ownership and remains provisional until the terminal reply succeeds.

* Traverse `sets` directly for all results. Consuming `into_first_result` returns the first set, even if it has no rows. Consuming `into_row` takes its first row and discards all later sets. Neither operation searches ahead to fill an empty first result.
* `tds.column_index` returns the first matching label. It compares exact bytes by default. An optional `.AsciiInsensitive` mode folds ASCII letters for that lookup. `RowSet.cell` borrows from that same column of a chosen row. `ProcedureResult.output` borrows an output including its ordinal and descriptor by exact server name. Missing values give `None`. SQL NULL is an explicitly typed value. Use the ordinal for a later duplicate or unnamed output.
* `tds.total_affected` adds unsigned counts with checked arithmetic. The sum of an empty list is zero. Callers needing to distinguish an omitted count from zero can inspect the original list. The stock adapter separately requires a nonempty list and signed range.
* Exercise missing, duplicate, empty and Unicode names, missing rows, empty first sets, moved heap data and overflow. Check borrowed lifetimes using a refused consumer and compare server counts across NOCOUNT and triggers against an independent client. Keep these obligations open until exercised.

## A connection and one query

```mermaid
sequenceDiagram
    participant App as Caller
    participant C as Conn
    participant P as TDS and Session
    participant T as Transport
    participant S as SQL Server
    App->>C: connect(config)
    C->>T: Dial, verify identity, offer tds/8.0
    T->>S: TLS 1.3 handshake
    S-->>T: Certificate and handshake completion
    C->>P: Encode PRELOGIN
    C->>T: Encrypted exchange
    T->>S: PRELOGIN
    S-->>T: Options
    T-->>C: Response bytes
    C->>P: Validate options, then encode LOGIN7
    C->>T: Encrypted exchange
    T->>S: LOGIN7
    S-->>T: ENVCHANGE, LOGINACK and completion
    T-->>C: Response bytes
    C->>P: Validate login and install negotiated state
    C-->>App: Linear Conn
    App->>C: query with SELECT @P1 and an integer
    C->>P: Validate and bind using current descriptor
    P-->>C: RPC request payload
    C->>T: Write framed packets and flush
    T->>S: sp_executesql and typed value
    loop Until complete reply
        S-->>T: TLS records containing TDS packets
        T-->>C: Plaintext chunks
        C->>P: Frame, decode and validate
    end
    P-->>C: Completion and session changes
    C-->>App: Owned result or structured failure
    App->>C: close
    C->>T: Release poller, TLS handle and socket
```

1. **Open.** Validate host, port (default 1433), credentials, database, application name, limits and trust roots. Use a single monotonic deadline for resolution, sequential address attempts, TLS, PRELOGIN and LOGIN7. The budget includes synchronous DNS, trust loading and parsing. Check time before the next stage and before returning success. A direct failure from DNS, certificate loading or validation retains priority when a deadline expires during that operation. Cooperative checks cannot preempt a synchronous call. Wall time is only for certificate checks.
2. **Authenticate.** Offer only `tds/8.0` via ALPN. Reject an unexpected selection. [MS-TDS §1.7](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/6809de85-1665-44ad-a459-6f6621e02257) allows absent ALPN. In that case still require verified TLS 1.3 and a valid TDS 8.0 exchange. No plaintext fallback, second TLS handshake, certificate bypass, or credential forwarding on redirects. Validate the complete login reply including `LOGINACK` and final completion before exposing `Conn`.
3. **Bind.** Borrow SQL and parameters for one call. Generate `@P1` through `@Pn` from ordinal positions and declarations from validated types. Encode the statement, declarations and values as distinct RPC arguments. Never rewrite user data into SQL. Bind `NULL` with an explicit type. A zero descriptor and one outstanding request denote autocommit. Validate the complete outbound payload before any write.
4. **Transfer.** TLS records, TCP reads, TDS packets, messages and tokens have independent boundaries. Limit every TLS write to the current TDS packet. Retry only the unsent suffix after a short write. SQL Server 2025 closed connections when separate request packets shared one TLS write in the first live run. Check readable progress during backpressure and bound queued input. Never retransmit plaintext accepted by TLS. Packet lengths include the eight-byte header. All intermediate client packets after login fill the negotiated size. A change to that size takes effect on the next message.
5. **Decode.** Assemble one size-limited message at a time. Parse it with a bounds-checked cursor. Keep request-local column descriptors, rows, counts and diagnostics. Require metadata before rows and account for null bitmaps. Apply validated session events in order, even while discarding rows after a server error. A terminal completion with no more results and a matching message boundary is required for reuse. EOM alone, an error token or an intermediate DONE cannot release a connection. Examine already buffered TLS records for unexpected application data before publishing. Resolve any partial record before the next send.
6. **Return.** Move results to the caller. A result set owns one column list and its rows in ordinal order, including empty sets and duplicate column names. A typed SQL null is distinct from empty text or zero bytes. Preserve the ordinal order of statement counts and the distinction between absent `DONE_COUNT` and zero. Exclude procedure summary counts that would duplicate statement counts. Keep informational messages separate from errors.

Buffered queries return independently owned values under explicit limits. A callback stream borrows the connection for the call. A [pull stream](proofs/owned-stream.md) takes ownership until the caller consumes it. Both expose provisional events. A connection can be reused only after terminal completion or a successful bounded drain.

### Refilling a packet reader

After `next_packet_view` needs more input, `MessageReader.refill` discards consumed bytes and lends the unread prefix to a synchronous append-only receiver. The channel asks TLS to append directly to this queue. Only a positive read commits new bytes. A wait, close or failure restores the original prefix length. The receiver must preserve every existing byte. The reader can reject a shorter prefix but cannot detect or undo an overwrite.

Drain complete packets before refilling. This lets a partial packet move at most once before it is consumed. The total queued input remains limited to 17,043,528 bytes. Callers with a separate mutable input buffer may still use `push_reserved` to append or exchange storage.

Packet validation still runs in `next_packet_view`. A checkpoint separates receipt from delivery, so cancellation can drain bytes already received without publishing a packet. Callers with an immutable chunk can continue to use `push`.

## Resource ownership

| Resource | Acquired by | Handoff and terminal action |
| --- | --- | --- |
| Password and trust | Caller | Borrow a redacted password for login. Move explicit roots into the TLS handshake. Avoid copying secrets and wipe driver-owned login scratch on every exit. The caller retains responsibility for original strings. |
| Socket | Dial attempt | Move the winning descriptor into `tls.io.Handshake`. Each failed attempt releases its descriptor. A consumed handshake owns failure cleanup. |
| TLS state | Handshake | A waiting handshake is driven or closed. The established `tls.io.Stream` owns the socket. Each consuming read or write returns the stream, which must be restored before inspecting the outcome. |
| Poller | Transport | Register a borrowed descriptor. Adjust interests only as needed. Release the registration and poller exactly once on teardown. |
| Live session | Linear `Conn` | Exclusive `mut` access per operation. Retirement takes the live resource once and closes it immediately. Consuming a retired handle performs no second close. |
| Callback transaction | `Conn.tx` | Temporarily replace the original owner with a retired placeholder. An immutable `Tx` borrow owns access to one mutex-protected slot. Move the connection out before I/O, return it with `defer`, restore the caller’s owner once and release any failed transaction. |
| Request and result | Current exchange | Only request-local state holds encoded bytes, parser cursors and partial rows. The caller receives owned complete results. No buffer view survives refill or escapes the call. |

Use `errdefer` during construction, transfer cleanup with each move and `defer` scoped releases. A normal close attempts a nonblocking TLS close notification and disposes any pending close handle. A failed transport is aborted. Cleanup never waits indefinitely. No globals, shared socket copies, hidden retry task or background reader.

## State transitions and failure policy

```mermaid
stateDiagram-v2
    [*] --> Opening
    Opening --> Ready: verified login completed
    Opening --> Retired: failure or cancellation
    Ready --> Sending: validated request
    Ready --> Ready: local rejection
    Sending --> Reading: final packet flushed
    Sending --> Retired: ambiguous or incomplete write
    Reading --> Ready: validated final response
    Reading --> Cancelling: timeout or cancellation
    Cancelling --> Ready: acknowledged and safe
    Cancelling --> Raced: ordinary reply arrived first
    Raced --> Ready: separate acknowledgment
    Raced --> Retired: missing or invalid acknowledgment
    Cancelling --> Retired: ambiguity or cleanup failure
    Reading --> Retired: unsafe response or transport loss
    Ready --> Retired: close
    Retired --> [*]
```

`Opening` contains ordered TCP, TLS, PRELOGIN and LOGIN7 steps. The application cannot access it. `Ready` describes protocol synchronization. Transaction state is separate and constrains which commands may run. `Retired` is terminal. A public operation either leaves a synchronized session or retires it before returning.

| Observation | Result and action |
| --- | --- |
| Invalid options, unsupported parameter or cancellation before sending | Fail locally. No bytes of the request were sent. An existing synchronized session stays usable. |
| Partial or uncertain write | Abort the connection. Never splice an ATTENTION into an unfinished packet. The initial profile abandons a partially sent connection, so it avoids needing in-place recovery with IGNORE and EOM. |
| Cancel or deadline while awaiting a flushed statement | Send one ATTENTION. Discard ordinary results while validating token framing and session changes through a terminal `DONE_ATTN` acknowledgment and EOM. One ordinary reply may arrive first. A successful racing RPC still needs an outer RETURNSTATUS and DONEPROC. A direct acknowledgment may interrupt the procedure. Retire on timeout, malformed response or failed cleanup. |
| Cancellation or deadline after a valid terminal reply | Report `Completed` at the result stage. Withhold returned rows. The driver sends no ATTENTION after completion. A lost statement result poisons an active transaction. A late successful BEGIN retires the unclaimed pin. Preserve confirmed COMMIT and ROLLBACK outcomes. |
| Clean TLS closure immediately after a valid reply | Retire the channel and retain completed operations. A login or a newly opened transaction cannot be handed off without a live transport. |
| Recoverable SQL error | Preserve the first server error and drain through completion under a deadline. Update transaction state. Reuse only after a valid terminal response. |
| Fatal server error, impossible token order, unknown wire width, overrun, premature EOF, TLS failure or uncertain transaction state | Retire immediately. If a server diagnostic was already decoded, keep it with the terminal failure. A failed drain cannot convert a failure to success. |
| Local conversion or shape failure after complete consumption | Return a typed error. Protocol synchronization is preserved. The SQL may already have executed. |

[MS-TDS Attention](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/dc28579f-49b1-4a78-9c5f-63fbda002d2e) distinguishes complete and incomplete requests. Use an independent, finite cleanup budget even inside a cancellation-masked `defer`. If scope cancellation prevents further I/O, retire immediately. Never interpret cancellation as rollback. Never replay a command automatically.

**Transaction policy.** Start in autocommit. Accept an explicit begin only there. Track the eight-byte descriptor delivered by `ENVCHANGE` and include it on every request until the matching commit or rollback. [SQL Server leaves DONE_INXACT unset](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/135d0ebe-5c4c-4a94-99bf-1811eccb9f4a). An active transaction that encounters a server error or cancellation becomes rollback-only. Refuse nested scopes and retire on unexpected transaction replacement or loss. The application must leave transaction control to the driver. Arbitrary SQL that commits itself cannot be undone. Verify that a managed commit actually ends the transaction. A lost commit acknowledgment reports an unknown outcome and retires the session. Rollback failure preserves the triggering error and retires the connection.

**Multiple failures.** During establishment, `Error.cleanup` retains [release failures](proofs/release-failures.md) in observed order. One cause stays inline. Two or more use `.CleanupFailures(group)` with a borrowed `group.causes()` view. A scoped observer captures a socket close error even when the TLS handshake discards its result. After publication, `Error.cleanup` records a failed ATTENTION recovery. A retired owner keeps the [automatic rollback and shutdown diagnostics](proofs/scope.md) separate. Direct close runs under the language's cancellation shield. `close_checked` reports poller, TLS notification or half-close, and socket errors in order. The consuming `close` discards this optional result.

**Diagnostics.** Classify configuration, transport, TLS, protocol, unsupported feature, encoding, decoding, server, timeout, cancellation, transaction, resource limit and closed-handle failures. Preserve SQL Server number, state, class, procedure, line, server and message where provided. Associate diagnostics with their operation. Never log passwords, parameter data, payload dumps or SQL text by default. Server text can contain application values. Keep it accessible explicitly and out of default formatting.

## Configured limits

Use named policy values. Check arithmetic before slicing, narrowing, reserving memory or multiplying row width by count. A peer-controlled count cannot trigger an allocation without a budget check.

| Resource | Default policy |
| --- | --- |
| Packet size | Start at 4,096 bytes. Accept negotiated values from 512 through 32,767. Validate actual packet lengths against header size and the active maximum. |
| Time | One 15 s open deadline, 30 s request deadline, 5 s cleanup deadline. Apply remaining time to each wait. Recheck after interruptions. |
| Memory | Cap outgoing and incoming messages independently at 16 MiB each, across all packets. Limit materialized cell storage and variable payload growth, and check row and token cardinality before every append. |
| Result cardinality | At most 4,096 columns per set, 256 sets, 100,000 rows and 1,000,000 cells per response. At most 4,096 count records and 256 diagnostic records per reply. |
| Parameter count | Conservative ceiling of 2,098 user values, reserving two RPC arguments for the statement and declaration string. [L03](../tests/live/binding_tests.blood) checks the boundary against the target server. |

Limits are driver policies. The protocol’s field widths still apply below a configured ceiling. Never claim these limits bound the process’s total memory, which includes allocator overhead and the TLS implementation. See [measured text expansion](proofs/values.md) and [input queue and request preflight limits](proofs/client-wire.md).
