# Owned query streams

## Contract

A function can construct a query with local text and parameters, then return a live reader. The caller can stop reading and still recover or close the connection without leaving an outstanding transaction.

The callback API remains the interface to a scoped transaction, a
prepared statement, raw data or procedure outputs. The pull API covers
the two forms of `StreamQuery` already supported by `Conn.stream`. Its
result owns the entire connection. It borrows no argument and starts no
producer task.

| Operation | Consumes | Produces |
| --- | --- | --- |
| `Conn.query_stream` | One connection | Either an open `QueryStream` or the connection and the bind or send error |
| `QueryStream.next` | An exclusive borrow | One owned `tds.ReplyEvent`, or `None` when delivery stops |
| `QueryStream.next_into` | An exclusive borrow and a caller-owned event slot | Replaces the slot and returns true for an event. Clears it and returns false when delivery stops. |
| `QueryStream.for_each` | One stream and a synchronous visitor | The connection and the statement result after borrowing each remaining event and finishing the stream |
| `QueryStream.finish` | One stream | The connection and the result of draining and validating every remaining token |
| `QueryStream.cancel` | One stream | The connection and the cancellation outcome, including any cleanup failure |
| `QueryStream.close_checked` | One stream | A shutdown error if present. No connection is returned. |

The start result inherits the obligation to consume its linear payload.
An open stream owns exactly one exchange. A call to `next` never takes
the owner away. It yields at most one event. Receiving `None` means that
no more events will be delivered. Call `finish` to distinguish success
from a transport, decoding or server error. The type checker requires
each branch to finish, visit, cancel or close the stream. Keeping an owned event
does not extend the borrow. It stays valid after the next step and after
connection closure.

## Reusing an event slot

A tight loop can pass the previous event back to [`next_into`](../../mssql/connection/query_stream.blood). The driver can reuse the storage of a uniquely owned row. The slot is an ordinary `Option<tds.ReplyEvent>`. Move a value out with `slot.take()` to keep it. A clone kept by the caller must remain readable and unchanged. A row split across packets can reuse the same storage. A retained alias, a wider row or a change of result set can require a new allocation. No particular reuse count is part of the API.

The [packet decoder](../../tds/response/stream/reply.blood) offers two operations. Each returns true only after replacing the slot with a complete provisional event. Each clears the slot before returning a decoding failure, including a stored failure.

| Packet operation | What happens when no new event is available |
| --- | --- |
| `tds.ReplyStream.next_into` | Returns false and clears the slot. |
| `tds.ReplyStream.poll_into` | Returns false and preserves the previous slot. The decoder may still have consumed tokens, including a server error, procedure outputs or discarded rows. |

Use the returned Boolean to decide whether to inspect a new event. Keep polling after every push until the result is false. At the end of the message, call `finish` or `finish_with_outputs` to check the final tokens and server status. A false result alone cannot confirm success.

The client uses `poll_into` across packet reads. Only the next visible event, the end of delivery or a failure can replace the caller's slot. The public `QueryStream.next_into` clears it on every false result and keeps the first failure for `finish`.

The [storage test](../../mssql/fault/query_storage_tests.blood) checks narrow and wide projections over TLS. A separate encrypted reply splits one row across packets. It checks the original spare capacity before and after the split, verifies both rows, consumes EndSet, clears the slot at message end and issues another request on the same connection. For a single packet of 128 rows, each slot read after the first must save at least one allocation compared with ordinary owned reads. The [interruption tests](../../mssql/fault/query_interrupt_tests.blood) advance the clock between decoding and delivery. A rejected row must leave no visible event, the original timeout must reach the caller, and the validated session must handle another query.

## Visiting buffered events

[`QueryStream.for_each`](../../mssql/connection/visit.blood) consumes
the stream and returns the same pair as `finish`. It reuses one event slot.
The visitor runs synchronously and cannot fail, pause or choose a disposition.
Clone an event inside the callback only if it must outlive the borrow. Keep
side effects provisional until the statement result confirms success.

A group starts with one call to `next_into`. The decoder can deliver up to 31
more events from buffered input. Only the outer pull reads from the socket.
A short input or a complete group returns control to the pull path, which
checks the clock and task cancellation again. If a timeout occurs during the
first callback, up to 31 more callbacks may run before it is observed.
The bound counts events. It places no time limit on a callback. For expensive
work or per-event decisions use `next_into` or the [streaming callback](stream-client.md).

A missing event after a successful pull or poll is a protocol failure. A
decoder failure records the same server context as a failed pull. In either
case `finish` owns the terminal decision, session updates and transport cleanup.

The [fault tests](../../mssql/fault/query_visit_tests.blood) cover the group
boundary, split input, cancellation, timeout, late failures and connection
reuse. [Mutation tests](../../tools/proofs/visit_mutants.blood) exercise
the failure branches. The compiled checks cover the
[terminal observer](../../verification/llvm/mssql.QueryStream.for_each.saw)
and [one bounded group](../../verification/llvm/mssql.visit_buffered.saw).
They use a specific callback. They leave arbitrary callbacks, repeated
groups and real I/O scheduling outside the [proved cases](symbolic-exchanges.md).

## Ownership and dependencies

The client owns request encoding, the socket, deadlines, session state and
result publication. The TDS layer owns the incremental grammar and
returns owned metadata, rows and set boundaries. Neither the TDS package
nor the SQL adapter imports a task scheduler for this feature.

1. Prepare using the current connection settings and one absolute request
   deadline. Validate arguments and create the decoder before taking the
   channel. On any failure return the connection and the original error,
   including its submission outcome. Release the request bytes on every
   path. After a successful flush keep only the response contract.
2. While streaming, the connection slot is empty. The exchange owns its
   channel, packet reader and incremental cursor. The only paths back to
   the connection are controlled completion, checked interruption or
   retirement. There is no shared session lock, pool checkout or queue of
   rows. The caller chooses when to request the next event.
3. Pull one event with the existing stream cursor. Consume buffered events
   before another read. Charge row, cell, partial-token and byte budgets
   on both delivery and discard. Keep the original deadline between
   calls. Time spent holding an event therefore counts against the
   request. A suspended stream cannot notice cancellation until the
   owner resumes or consumes it.
   When a read fails, remember its first failure and stop delivering.
   After a read failure or exhaustion, repeated calls yield `None` without
   polling, reading or changing the deadline.
4. Share terminal validation, session updates and transport release with
   callback delivery. Discarding unread events still requires a valid EOM,
   final DONE, transaction state and clean channel boundary. On failure
   preserve the first error and any independently observed cleanup error.
   Both `cancel` and `finish` handle a remembered read failure before
   considering a new cancellation or checking for a successful reply.
5. On cancellation after a complete packet sequence, validate the ordinary
   response without sending a second request. Before EOM use the existing
   bounded ATTENTION procedure, including the racing reply and split
   token paths. A missing or malformed acknowledgement retires the
   connection. Never issue an automatic retry.
6. Explicit abandonment consumes the entire owner and closes the
   unsynchronized channel without sending another request. A successful
   close says nothing about whether SQL Server ran the statement.

After a successful send, [start_delivery](stream-client.md#cursor-and-channel-acquisition)
lets the decoder reuse the packet reader’s empty payload allocation.
[finish_delivery](stream-client.md#terminal-cursor-ownership) offers the
consumed decoder queue back to the reader before terminal validation.
The [exchange](../../tds/transfer/input_buffer.blood) requires an idle
reader with no pending payload, a fully consumed queue, no sticky decoder
error and both capacities at or below 32,767 bytes. It clears the entire
decoder queue allocation, including spare capacity, before swapping
descriptors. Cancellation and a remembered read failure take the stop
path without this second exchange.

## Review and verification plan

A borrowed result would tie the stream to the query builder's stack.
A producer channel can read far past a caller that has already stopped.
An early design moved the exchange with each event. On Blood 0.0.27,
destructuring a multi-field enum in that design could copy the channel's
buffers on every read. With a single 2,048-row packet the initial design
allocated 63,912,508 bytes cumulatively. Keeping the reader in place
brought that to 194,593 bytes. The callback path allocated the same
amount. Qualify narrow and wide rows on both paths in the same process.

A suspended exchange has no child task. Recovery starts on the consuming
call, which may be later than the failed read. A caller that wants the
connection back promptly must call `finish` or `cancel` promptly. Explicit
abandonment via `close_checked` forgoes the query outcome, including a
pending error, and returns only the shutdown status.

* Compile a consumer that returns the stream after local SQL and values
  have been destroyed. Require separate compiler refusals for dropping a
  stream after a read, using a moved connection and reading after a
  terminal operation. Cover private state and reuse after completion.
* Refine a finite transition model with both delivery directions, early
  completion and failing recovery. Model the owner count, request
  submission, at-most-once ATTENTION and the condition for returning a
  reusable connection. Give each property a reachable guard and a
  counterexample to a deliberately wrong decision. Inspect the compiled
  handoffs separately.
* Use paired TLS transcripts for bind rejection, failure during submission,
  fragmented packets, metadata and row retention, empty and multiple
  results, malformed tails, ordinary server errors, early finish, cancel
  on either side of EOM, ignored ATTENTION, shutdown failure and task
  cancellation. Observe an empty socket and poller inventory after close.
  A mutation must fail on the intended ownership or protocol assertion.
* Exercise both query forms on the live encrypted SQL Server connection.
  Read past multiple result sets, drain an early stop, observe a late
  error and reuse the same SPID after a complete handoff. Cancel a request
  withheld by the server, check its effects independently and account for
  every live session at teardown. Compare retained bytes, terminal counts
  and status with the callback API.
* Record what is proved and which compiler paths, input lengths and
  schedules remain open. No finite replay proves all failure timings.

## Evidence and limits

* Four additional obligations in the [pull model](../../verification/smt/pull.smt2)
  follow a caller-owned event through arbitrary refills. A logical ID
  distinguishes successive events even when they share an allocation.
  The slot can change on actual delivery or decoder failure. Every
  successful refill preserves the previous event and decreases remaining
  stream bytes plus one for an outstanding EOM. This rank counts an
  empty final packet and relies on rejection of empty continuations.
  Returned effects and progress are assumptions. No bound on time
  spent waiting for input follows from this arithmetic.
* Only a delivered event that passes the second checkpoint may reach
  the caller. The ownership ledger counts one retirement of a prior
  event if present. A newly decoded event can require a second retirement
  when cancellation or timeout intervenes. The counts apply to logical
  events, including moves into a reused row. They do not model allocator
  reference counts, individual cell destruction or caller-held aliases.
* The [pull model](../../verification/smt/pull.smt2) checks the finite
  ownership and delivery decisions. Each property has a satisfiable
  guard, a proof by contradiction and a reachable incorrect decision.
  These obligations assume a single owner, event suppression during drain
  and the stated host outcomes. A terminal reply, accepted session changes,
  a known statement outcome and a reusable channel are distinct. A confirmed
  automatic rollback on finish can retire a channel and still report a
  completed failure. A clean peer close can also follow a successful query.
* The [compiled reader](../../verification/llvm/mssql.QueryStream.next.saw)
  and its [slot entry](../../verification/llvm/mssql.QueryStream.next_into.saw)
  check both stopped states with just the stream's progress byte initialized.
  The slot can be empty, hold an arbitrary EndSet image or hold an empty
  metadata or row vector with zero capacity. The entry returns false and
  clears the slot.
* The [value wrapper](../../verification/continuation/mssql.QueryStream.next.cfg)
  binds the borrow to its empty local slot. The [slot control graph](../../verification/continuation/mssql.QueryStream.next_into.cfg)
  checks both checkpoint calls and the decoder, refill and failure paths.
  Its [proof obligations](symbolic-exchanges.md#the-borrowed-event-slot)
  track the event pointer, saved diagnostics, end state and owned error
  across returned effects. They assume disjoint owners, valid effect
  results and the pinned ABI.
* The public `cancel` entry forwards its result slot, stream and host
  unchanged. The [interruption proof](../../verification/continuation/mssql.interrupt_query.cfg)
  verifies the [move](../../verification/continuation/mssql.interrupt_query.unpack.saw)
  of all 2,296 owner bytes into five disjoint slots and the clearing of
  local staging storage. Its [decision](../../verification/continuation/mssql.interrupt_query.choose.saw)
  reads no error payload in Reading or End. Failed preserves the original
  error. After cleanup the [return](../../verification/continuation/mssql.interrupt_query.publish.saw)
  pairs the connection from release with the error from the stop handler.
  Each step has a separate pointer check for a heap diagnostic. This
  proof assumes the calls return. It does not execute the request
  destructor, TLS stack or runtime cancellation machinery.
* The [shield model](../../verification/smt/shield.smt2) quantifies the
  control word before and after the effect. Entry increments the low
  32 bits with saturation. Exit restores the saved depth and preserves
  the current high bits, including nested cleanup. The
  [wrapper checks](../../tools/llvm/continuation_shield.blood) independently
  check the exact field offsets, operands and ordering in this caller.
  The runtime's interpretation of that control word remains an assumption.
* [Exchange contracts](symbolic-exchanges.md) cover rejection of an
  invalid terminal reply and transport of the original failure outside
  recovery. They leave the full recovery path and general heap lifetimes
  open. In particular, proving the cursor can return an event does not
  establish that an arbitrary network schedule eventually produces one.
* [Scripted exchanges](../../mssql/fault/query_stream_tests.blood)
  check row and metadata lifetime, late errors, multi-set publication
  and failed starts. [Interruption tests](../../mssql/fault/query_interrupt_tests.blood)
  check sticky failure, pauses, double timeout, cancel races, retirement
  and checked shutdown. The [allocation comparison](../../mssql/fault/query_storage_tests.blood)
  checks the same payloads through both delivery APIs. The
  [retention tests](../../mssql/fault/query_heap_tests.blood) read
  heap-backed metadata and values after ATTENTION, reuse and close,
  plus a long diagnostic after failures in recovery and shutdown.
  [Terminal tests](../../mssql/fault/query_terminal_tests.blood)
  check the final DONE, rollback descriptor, TLS close and late cleanup
  on both finish and cancellation. The tests inspect the order and
  number of releases while cancellation remains pending.
* [SQL Server tests](../../tests/live/owned_stream_tests.blood) exercise
  encrypted batch and parameter traffic, retained events, early drain,
  a late error and cancellation of a suspended command. A separate
  observer checks the cancellation and the absence of the delayed write.
  These tests cover the selected server version and transcripts. They
  cannot establish behavior for every legal TDS byte stream.

## Refinement through an encrypted peer

A linear stream cannot be copied to explore another branch. Capture one
ordinary observation per edge, release every live resource, then let
[`verify`](../../mssql/fault/query_probe_tests.blood) explore the finite
graph using those observations. Build each edge from a fresh TLS pair by replaying the prefix from the opening send.
Share only immutable trust and identity configuration. A probe snapshot
contains only a control position. A missing or duplicate sample fails.

The [state machine](../../mssql/fault/query_model_tests.blood),
[replay](../../mssql/fault/query_replay_tests.blood) and
[expected results](../../mssql/fault/query_oracle_tests.blood)
use three independent single-packet fixtures. One contains metadata,
one INT row and DONE_COUNT. One has the same provisional events and a
duplicate-key error after DONE_MORE. One ends in an unsupported token
after the row. At each reachable position exercise `next`, `finish`,
`cancel` and `close_checked`. The two complete messages have five
positions each. The malformed message has four, including sticky failure.
This gives 56 measured edges. Exhaustion and failure permit repeated
`next` calls. An owner returned or closed has no further stream calls.

Compare every provisional value and full final result. For failures
compare cause, stage, outcome, cleanup and server diagnostic. A cancel
before the first read sends ATTENTION and can race the ordinary reply.
Once the packet is buffered it must be validated without another send.
A read failure precedes a later cancel. Independently parse the bytes
on the peer, test the next operation on every returned connection and
count socket and poller ownership at each boundary. An already retired
connection must reject work locally.

Assume fair choice of an enabled finish, cancel or close. Under that
assumption every open state must eventually release the stream. Check
that retaining the owner on every exit invalidates the liveness claim.
Substitute an early count, suppress a diagnostic and restore a damaged
connection to check the output and state oracles independently.

This graph starts after a successful send. It covers the chosen reply
shapes, including every public action at each defined position. The
measured self-loops rely on the compiled stopped-state proof for repeated
reads. Arbitrary network timing, memory allocation failure and unbounded
payloads remain outside this finite comparison.

## Fragmented diagnostics and completion

The [split-reply test](../../mssql/fault/query_prefix_tests.blood) starts
with a provisional row and EndSet. The 57-byte batch tail carries errors
2627 and 1205 followed by DONE_ERROR. The 18-byte RPC tail carries
RETURNSTATUS(−1) and DONEPROC after a counted DONEINPROC. Every proper
prefix, including the empty prefix, reaches both `finish` and `cancel`
on a fresh encrypted pair. Four deliveries per cut give 600 schedules.

| Delivery | Required result |
| --- | --- |
| The next packet completes the reply | Finish reports Server with the first diagnostic for the batch, or the exact status and one count for the RPC. Cancel reports Cancelled and Completed. |
| The prefix ends the message | A missing DONE at a token boundary or a truncated token within one. Cancel records the fault as cleanup. Retire. |
| A timeout precedes a racing ordinary reply and a separate ATTENTION acknowledgment | The timeout survives either consuming operation. Keep or recover the first diagnostic and allow another request. |
| A timeout precedes a racing reply missing the last DONE byte | Keep the timeout, add the truncation as cleanup and retire. |

Each interrupted read reports 2627 only after its whole token has
arrived. A repeated pull cannot replace the failure. The peer checks the
exact request bytes and one ATTENTION only on the timeout paths. Every
returned owner must pass a distinct query or refuse it locally, then
release its poller and both socket owners.
