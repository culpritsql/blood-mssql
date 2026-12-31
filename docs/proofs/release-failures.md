# Release failures and ownership

An operation can fail before cleanup begins. For example, a SQL Browser
request can time out, then both the poller and UDP socket can report close
errors. The caller sees the timeout at `.Resolve` and both release failures
in poller, socket order. The driver consumes both handles exactly once.

## Reading a report

[Error.cleanup](../../mssql/error.blood) holds failures from opening a
connection. During command cancellation it describes a failed ATTENTION
recovery. [Conn.close_checked](../../mssql/connection/conn.blood) consumes
the handle and reports shutdown failures, including those from an earlier
retirement. Plain `close` discards that report. A scoped transaction
keeps its [rollback result](scope.md) separate.

| Report | Meaning |
| --- | --- |
| `.None` | No failure was reported at this boundary. |
| `.Some(cause)` for a single cause | The original error kind and payload are available directly. |
| `.Some(.CleanupFailures(group))` | Borrow `group.causes()` to inspect every cause in release order. The first is at index zero. The view cannot outlive the group. |

**Migration.** Add `.CleanupFailures` to exhaustive matches on `ErrorKind`.
Code that used to inspect only the first cleanup failure must also handle
the group when several releases fail. The driver's display writes
`Cleanup failures`. Individual causes can contain private details, so
applications should avoid logging their payloads.

## Release order

The first error keeps its stage, delivery outcome and server diagnostic.
If the operation succeeded but cleanup prevents handoff, the first release
error becomes primary. Further release failures append in order. A close
error consumes the resource even when the host cannot say whether the
peer received the notification. The driver never retries the close.

| Owner | Order on failure |
| --- | --- |
| [Browser exchange](../../mssql/browser/exchange.blood) | Poller, then socket. Either failure prevents dialing or moving to the next address. |
| [Parallel dial](../../mssql/transport/parallel.blood) | Preserve a prior deregistration failure. Close the queue, then each loser in the order after swap removal. Close a selected winner too if handoff is unsafe. |
| [Handshake](../../mssql/transport/handshake.blood) | A registration failure releases the poller before the socket. When the TLS provider consumes the socket first, a scoped [observer](../../mssql/transport/handshake_report.blood) forwards the close and records only that descriptor's failure. The driver then releases the poller. |
| [Established transport](../../mssql/transport/transport.blood) | Release the poller. On graceful shutdown, attempt one nonblocking TLS notification and half-close only after a complete flush. Always consume the stream or wire and close its descriptor. |

The TLS provider clears its pending output on refusal to queue the alert.
The driver checks for this before flushing. Pending output after a
nonblocking attempt is best effort. There is no wait for peer shutdown.
[Pool settlement](pool.md) preserves shutdown diagnostics by connection.

## Storage and cost

The first cause stays inline. On a second failure, `record_release` moves
both into a private vector. Further failures extend the same flat group.
Only individual causes enter the collector. No report owns a connection,
socket or poll registration.

On the checked 64-bit target this keeps `ErrorKind` at 48 bytes, `Error`
at 208 and `Conn` at 1,016. A design with an additional vector on every
error grew `Error` to 232 bytes and `Conn` to 1,040. The scoped handshake
observer costs one shared allocation per new connection. Paired native
replays measured 157 allocations and 43,312 bytes before the change and
158 allocations and 43,376 bytes after it on a successful open. Login
denial and options timeout each added the same 64 bytes. These counts
measure the simulated open path, without a network latency claim.

## Evidence and limits

* The [endpoint model](../../verification/smt/endpoint.smt2) checks every
  combination of exchange, poller and socket failure. The [parallel model](../../verification/smt/parallel.smt2)
  bounds the report at 67 entries including the primary. The [release model](../../verification/smt/release.smt2)
  checks retention of arbitrary 48-byte causes, primary selection and
  filtering by descriptor identity.
* [Compiled append checks](../../verification/llvm/mssql.record_release.saw)
  cover the first failure, promotion, spare capacity and growth. Full
  buffers of 2, 4, 8, 16, 32 and 64 initialized causes check the actual
  retained bytes and appended payload. The six symbolic classes cover
  full counts from 2 through 127 for the allocation and descriptor
  checks. Unknown or uninitialized bytes make a weaker claim than
  byte-for-byte preservation.
* The [growth laws](../../verification/llvm/growth.saw) check the two
  word identities used in [preparing the allocator](../../tools/llvm/vector_growth.blood)
  and the disjoint capacity classes. The contract uses the checked
  uncached runtime path, empty slab interval, fixed thread and successful
  allocation. The [dial](../../verification/llvm/mssql.record_dial_close.saw),
  [discovery](../../verification/llvm/mssql.discovery_failure.saw) and
  [borrow](../../verification/llvm/mssql.CleanupFailures.causes.saw)
  contracts check separate boundaries.
* Native tests exercise [64 distinct socket failures](../../mssql/fault/transport_schedule_parallel_tests.blood),
  [handshake exits](../../mssql/fault/transport_schedule_close_tests.blood),
  [cancelled shutdown](../../mssql/fault/scope_close_tests.blood),
  [Browser release](../../mssql/fault/browser_cleanup_tests.blood) and
  [owned reports and redaction](../../mssql/display_tests.blood).
  [Compiler refusals](../../tests/refusals/ownership.blood) check private
  storage and escaping a borrowed view.

The system can only report failures surfaced by its services. The proof
still needs to connect each release site to the caller across all runtime,
allocator, scheduling, descriptor reuse and cancellation paths. A
successful local close cannot establish receipt by a remote peer.
