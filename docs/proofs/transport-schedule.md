# Retry schedules and ownership

The [lifetime replay](../../mssql/lifetime/probe_tests.blood) checks 186 concrete transitions across 45 recorded histories. The following three inductive models cover longer schedules. Each has an initial condition and steps quantified over **every** state satisfying the invariant and every admitted input. Induction therefore covers every finite prefix, with no bound on the number of retries. Only the progress result requires a fairness condition.

The [SMT runner](../../tools/proofs/solver.blood) checks 23 obligations, 23 satisfiable domains and 22 deliberate counterexamples for the retry, ownership and parallel models, including nine groups for [login and handoff](opening-ownership.md). All three are handwritten models. Separate LLVM contracts cover individual compiled decisions, and native executions test whether actual callers follow the models on selected traces.

The compiled [read interest](../../verification/llvm/mssql.has_buffered_input.saw) follows the TLS stream down to the length of the received ciphertext. Every nonzero length counts, even before a complete record arrives. The [write interest](../../verification/llvm/mssql.has_pending_output.saw) compares the cursor with the queued length. The checks supply only those fields. The TLS engine supplies their values and the poller remains an external dependency.

The SAW checks admit arbitrary 64-bit length and cursor words. Blood 0.0.30 emits `!range [0, 2^48)` on the LLVM load in `Bytes.len`. The production claims throughout this chapter therefore require each loaded buffer length below `2^48`. The transmit cursor still ranges over all unsigned 64-bit values, including positions beyond the queue.

## Compiled channel boundaries

With an ordered reader cursor and length, a nonzero partial-packet size
or unread bytes must stop [response inspection](../../verification/llvm/mssql.response_boundary.saw),
[the required boundary](../../verification/llvm/mssql.require_boundary.saw),
[the idle probe](../../verification/llvm/mssql.inspect_idle.saw) and
[the pre-write wait](../../verification/llvm/mssql.wait_until_idle.saw).
The proof allows every valid TLS buffer length in these states. Each call returns
the wire protocol error with the exact message `unrequested bytes after response`.
With an idle reader and zero buffered input, response inspection returns
`Clean` and the required boundary succeeds.

Both functions also run through the buffered read on a live stream.
The TDS reader has consumed its entire queue and handed off the last
message. A partial TLS header or a complete application-data header
with a strict payload prefix still yields a clean boundary. The caller
clears the scratch length, keeps its allocation and preserves the entire
reader and watch. Queue and scratch have separate positive capacities
below 2⁴⁸. No plaintext bytes, socket input or provider operations are
available. Controls change the clean tag, keep the stale scratch length
or substitute a different error kind.

[Transfer](../../verification/llvm/mssql.transfer.saw) rejects a zero packet
size with `NoProgress` for every data length through `2^63 − 1`, the maximum
allowed by the emitted slice precondition. Empty data and any nonzero
packet size succeed when the TLS write cursor has reached or passed the
queue length. The negative control substitutes end of stream.

These checks use disjoint read-only inputs and expose only the specified
fields to the compiled functions. The service table and application bytes
are unreadable. The checks cover exits before I/O. Receiving a buffered
record, making a write and executing a wait require separate evidence.

## Stream ownership across TLS calls

Six [outlined regions](../../tools/llvm/continuation_transport.blood) from
[the driver](../../mssql/transport/transport.blood) have fifteen positive LLVM
checks and six altered postconditions with counterexamples. These claims
apply when the named TLS operation returns. Its behavior and the contents
it supplies remain external inputs.

* The [read handoff](../../verification/continuation/mssql.try_receive.take.saw)
  captures the input length, moves the stream and clears the old slot.
  The [wrapper](../../verification/continuation/mssql.try_receive.cfg)
  selects the socket or buffered read from the two source tags. For every
  pair of unsigned 64-bit lengths and every reported count,
  [read completion](../../verification/continuation/mssql.try_receive.restore.saw)
  accepts a move exactly when the buffer grew by that positive count.
  Blocked and ended return waiting and closed. All four outcomes restore
  the returned stream and clear the returned tuple.
* The [write window](../../verification/continuation/mssql.try_send.window.saw)
  covers every slice length from zero through 2⁶³−1, including a separate
  empty case with a null pointer and uninitialized width slot. The
  [wrapper](../../verification/continuation/mssql.try_send.cfg) retains
  the signed-length assumption. Only nonempty writes use the width, the
  smaller of the remaining length and 16,384. The wrapper moves both
  returned fields and clears their source slots. For every issued width
  from 1 through 16,384, [write completion](../../verification/continuation/mssql.try_send.restore.saw)
  accepts only positive counts through that width. Blocked leaves no count
  and ended reports end of stream. The stream returns on all four outcomes.
* An empty send flushes the stream in place. The
  [done and pending paths](../../verification/continuation/mssql.try_send.flush.saw)
  return a present zero and an absent count, respectively. The wrapper
  reloads the same tag before each conditional destructor. The tag must be
  0 or 1 there and the destructor requires 2. A
  [flush failure](../../verification/continuation/mssql.try_send.failed.saw)
  forwards all 40 error bytes, as do the read and write failure paths.

The three stream transfers each run once with all 128 bytes symbolic
and once tracking the receive, send and ALPN storage as three distinct
opaque pointers with arbitrary other words. Both checks preserve all 320
watch bytes. A separate failure case in each direction leaves the watch
and pending result uninitialized. A second failure case carries ten
distinct watch addresses and all 30 other watch words alongside the
three stream addresses and the I/O detail pointer. The result slot is
unreadable and read-only, so only the error translator may publish the
failure. The pointer checks preserve allocation identities without
reading their contents. The word checks assume initialized memory and
cover arbitrary bit patterns. Host ownership discipline, valid slice
storage and exclusivity during each call remain preconditions.

[Effect checks](../../tools/llvm/continuation_transport_abi.blood) bind
each package specialization and ABI. [Wrapper tests](../../tools/llvm/continuation_transport_tests.blood)
alter routes, slots, widths, releases and signatures. The six symbolic
controls reverse the read source, permit a zero-byte move, shorten the
write cap, reverse flush disposition, shift the failure payload and reject
a full-width write. TLS engine behavior and progress over a sequence of
service calls remain external assumptions.

## Direct checks through the local stream operations

Seven [direct contracts](../../tools/llvm/targets/local_io.blood) execute the
compiled client and the selected stream and wire functions together.
The 40 checks take paths that finish locally. They use no host overrides.
The service slot has no readable contents. Only the packet refill checks
supply readable packet queue bytes. A socket operation, record
operation or wait would reach an unresolved function and fail the proof.

* [try_send](../../verification/llvm/mssql.try_send.saw) flushes zero
  offered bytes when the TX cursor is at or beyond the logical length.
  It clears the TX length, cursor and cumulative sent count and returns
  Some(0). For every positive slice length below 2⁶³ an inactive stream
  instead returns its protocol failure with the original owner restored.
* [try_receive](../../verification/llvm/mssql.try_receive.saw) reports
  the inactive stream failure for either source. On a live stream with
  no TX suffix, a closed peer clears the RX length and returns Closed.
  With an open peer the buffered source returns Waiting for empty RX
  and for two kinds of incomplete input on a stream with a provider
  handle. A one- to four-byte prefix requires no byte reads. With a full
  application-data header, the check exposes only its kind and big-endian
  length, from 1 to 16,640 bytes, and offers any strict payload prefix.
  Both cases retain RX, ALPN, the watch storage addresses and the
  opaque handle, and clear the exhausted one-byte TX queue. RX capacity
  ranges from the used length to below 2⁴⁸. No socket read or provider
  call is available.
  These checks permit any prior plaintext count and grant no write to
  the plaintext descriptor. The inactive failure in both directions
  carries the library's sequence-overflow rule and connected phase.
* [receive_available](../../verification/llvm/mssql.receive_available.saw),
  [collect_bytes](../../verification/llvm/mssql.collect_bytes.saw),
  [supply_input](../../verification/llvm/mssql.supply_input.saw) and
  [relieve_backpressure](../../verification/llvm/mssql.relieve_backpressure.saw)
  carry both socket-read failures through the actual caller. An inactive
  stream retains its protocol cause. A closed peer yields EndOfStream.
  Both clear an arbitrary scratch length, keep the descriptor and leave
  the message reader intact. Both timed callers admit every deadline.
* [Packet refill](../../verification/llvm/mssql.refill_packet.saw) lends
  the packet queue directly to TLS. Peer close and inactive transport
  preserve the exact unread suffix at offset zero. Each runs on a fresh
  reader and on untouched, drained, disjoint and overlapping queues up
  to the 17,043,528-byte limit. The checks include spare bytes, payload
  storage and framing state. Two further checks retain the actual queue
  and payload addresses at head zero for lengths below 2⁴⁸. Neither
  needs readable backing data.

Each case checks the raw words including unused state, then separately
tracks the watch, RX, TX and ALPN addresses. Callers borrowing the whole
channel also track queue, payload and scratch addresses. The raw stream cases
include defensive transmit cursors beyond the queue. The fourteen
negative controls change a write or read status, a cleared TX cursor
or RX length, the end-of-stream cause, the scratch length or the retained prefix.
These checks do not model backpressure at a live socket, authenticated
record processing, the allocator or eventual progress.

Two additional [transfer](../../verification/llvm/mssql.transfer.saw)
checks start a nonempty write with every positive 16-bit packet size,
every deadline and an inactive stream. The entire offered slice may
remain unreadable. The first attempted write fails before a wait,
preserves the transport and passes through the same protocol cause.
The pre-existing zero packet size and empty transfer checks, including
the rejected control on zero packet size, remain in force.

## Cancellation and I/O error routing

The [TLS error route](../../verification/continuation/mssql.tls_failure.route.saw)
covers all six valid error tags with arbitrary payloads. The five non-I/O
tags preserve all 40 bytes. Tag 4 alone passes the embedded 32-byte fault
to [I/O error handling](../../mssql/transport/dial.blood) with the result
slot untouched. A separate [direct contract](../../verification/llvm/mssql.tls_failure.saw)
covers the entire non-I/O return. It also executes the I/O route under the
empty or masked scope below. For the twelve non-timeout kinds, three
cases preserve the complete error or a [static or owned message](transport.md#recording-a-handshake-close)
with its actual pointer. A separate timeout case consumes an inline or
non-owning message with only capacity and kind words initialized. The
controls change the outer tag or reverse the non-I/O payload.

Read, write and flush failures each have
an additional LLVM obligation for an I/O fault whose detail refers to a
distinct unreadable allocation. The route checks this pointer independently
through the two 39-byte temporaries in the emitted code.

The [I/O wrapper](../../verification/continuation/mssql.io_failure.cfg)
asks the runtime for cancellation once. Its
[true branch](../../verification/continuation/mssql.io_failure.cancelled.saw)
runs the linked fault destructor before publishing `Cancelled`. One check
makes only the capacity of an inline or static message readable. Another
supplies a timeout with a separate borrowed detail pointer and no access
to its bytes. In both cases the destination's other 47 bytes stay unchanged.
The region starts after a true runtime observation. It makes no claim
about obtaining that observation or freeing heap storage.
On the false branch
the [classifier](../../verification/continuation/mssql.io_failure.classify.saw)
checks all 13 valid I/O kinds. Only `TimedOut` asks the wrapper to release
the original fault before [publishing the timeout](../../verification/continuation/mssql.io_failure.timeout.saw).
The other 12 retain all 32 bytes and the original detail pointer in the
I/O error. Results include all padding bits in initialized input records.

A [direct check](../../verification/llvm/mssql.io_failure.saw) also executes
the compiled cancellation probe on one thread when the scope is empty
or interrupts are masked. Its
three cases preserve every runtime byte. They cover the complete output
image, the identity of a moved message pointer, and timeout with only the
capacity and kind words initialized. On timeout, the proof admits inline
or static text. The [driver test](../../mssql/fault/io_failure_tests.blood)
includes an allocated message and runs without a task scope. The two task-slot reads
use the [checked address expansion](../../tools/llvm/task_scope.blood).
SAW represents the runtime address as a pointer, which the LLVM unsigned
addition intrinsic cannot accept directly. The checker binds the two
64-bit loads at offsets 72 and 80 to the current thread's 512-byte block.
Both original overflow branches remain. A [separate law](../../verification/llvm/bulk_targets.saw)
checks the sum and carry against 65-bit addition, including wraparound.
Walking an active scope chain and reclaiming heap memory remain outside
this direct contract.

The two error owners contribute five LLVM checks in three regions.
Counterexamples reject routing a different TLS variant to I/O, changing
the timeout discriminator and returning cancellation after a timeout.
[Independent controls](../../tools/llvm/continuation_fault_tests.blood)
pin the cancellation branch, direct calls, release ordering, ABI, and
the requirement to verify the I/O continuation before its TLS caller.
The cancellation arm is checked structurally in the exact wrapper.
Runtime cancellation, the memory manager and the two compiler destructor
calls remain outside symbolic execution. The wrapper requires a single
destructor call on each replacement path and none on the retained path.


## Channel input and backpressure

Six [channel owners](../../tools/llvm/continuation_channel.blood) contribute
31 checks and 18 counterexamples in 18 LLVM regions. The checked wrappers
pin each status branch, source and destination, and require the appropriate
earlier proofs before using the next continuation.

* [Socket input](../../verification/continuation/mssql.receive_available.cfg)
  clears only the scratch length before calling `try_receive` with the
  socket source. The [progress region](../../verification/continuation/mssql.receive_available.status.saw)
  returns true for bytes and false for waiting. A closed stream reports
  end of stream. The [clear region](../../verification/continuation/mssql.receive_available.clear.saw)
  checks all 67 channel words. Only the scratch length changes, even when
  the following read fails.
* [Frame collection](../../verification/continuation/mssql.collect_bytes.cfg)
  calls the reader exactly once after progress. Its
  [scratch view](../../verification/continuation/mssql.collect_bytes.view.saw)
  forwards the original pointer and every positive length through the
  capacity, which is below 2⁴⁸. Two additional checks require the empty
  sentinel at zero length, both for a retained buffer and for a null
  pointer with zero capacity. No payload bytes are read.
  [Push](../../verification/llvm/tds.MessageReader.push.saw) is a separate
  direct prerequisite with its own disjoint storage and capacity conditions.
  The channel publishes true on success and preserves all four wire-error
  variants, including the diagnostic pointer, on failure.
* [Packet refill](../../verification/continuation/mssql.refill_packet.cfg)
  passes the same queue to the [reader helpers](symbolic-framing.md)
  and the socket receive. It preserves the original prefix length across
  the call. Only [positive progress](../../verification/continuation/mssql.refill_packet.progress.saw)
  commits an append. A [failed receive](../../verification/continuation/mssql.refill_packet.failed.saw)
  retains all 48 diagnostic bytes, including any I/O detail pointer.
  After queue admission the [status check](../../verification/continuation/mssql.refill_packet.status.saw)
  forwards a failure, publishes success or EndOfStream, or leaves the
  result untouched and waits with the original deadline.
  [Queue rejection](../../verification/continuation/mssql.refill_packet.rejected.saw)
  releases a pending receive failure exactly once before
  [reporting the wire error](../../verification/continuation/mssql.refill_packet.wire.saw).
  The wrapper checks this destructor's ABI and call site. Its body and
  allocation growth remain external.
* [Supply](../../verification/continuation/mssql.supply_input.wait.saw)
  waits when a read makes no progress. [Backpressure](../../verification/continuation/mssql.relieve_backpressure.wait.saw)
  also requires pending output. A positive read bypasses the queue even
  when its cursor fields are unreadable. For every transmit cursor and
  valid queue length, [interest](../../verification/continuation/mssql.wait_for_stream.interest.saw)
  includes read readiness and adds write readiness exactly when the cursor
  precedes the queue end. The wrapper retains the borrowed descriptor,
  watch, original deadline and result slot at the `wait_ready` call.

All five fallible transfers preserve the earlier failure's 48 bytes.
A separate obligation in each tracks the original I/O detail allocation.
The altered postconditions cover flags, error tags, scratch length,
inverted readiness and equality at the output cursor. [Control tests](../../tools/llvm/continuation_channel_tests.blood)
alter the wrappers and declarations. The checks assume valid descriptors,
storage for the claimed data, distinct live owners, and valid return tags.
Poll results and allocator growth remain outside these regions.


## Waiting for an established socket

The [direct check](../../verification/llvm/mssql.set_interest.saw) lets
only the registered mask byte be readable in the watch. For every
32-bit descriptor and all 256 masks, requesting that same mask succeeds
without a poll operation. The [two continuations](../../tools/llvm/continuation_poll.blood)
add 14 symbolic checks in eight regions. Each region and the direct check
also require a witnessed failure of an altered postcondition.

Two [direct clock contracts](../../tools/llvm/targets/channel_clock.blood)
start with an unchanged registration. For every descriptor and mask,
[wait_ready](../../verification/llvm/mssql.wait_ready.saw) reaches the
first budget check with no mutable watch fields and no readable event
storage. [wait_for_stream](../../verification/llvm/mssql.wait_for_stream.saw)
also computes the interest from the actual transmit cursor. Its admitted
mask includes readable and adds writable only while sent is less than
queued. The check covers equality and defensive cursors beyond the queue.

Each caller has one check at the exact deadline and one after it.
Both must return a timeout under the [clock assumption](deadlines.md),
preserve all masked thread slots and consume exactly one sample.
Two independent counterexamples per caller change the return status
and the reported cause. None of the four paths can reach the operating
system poller. Registration changes and nonexpired waits are separate
continuation checks below.

The [registration wrapper](../../verification/continuation/mssql.set_interest.cfg)
checks all pairs of current and requested masks. Only a difference can
reach `Poll.modify_fd`. It receives the borrowed descriptor, token 1 and
requested mask. On success the [install region](../../verification/continuation/mssql.set_interest.install.saw)
updates only byte 312 of the 320-byte watch returned by the host. Failure
bypasses that store and transfers the four I/O words to
[io_failure](../../verification/continuation/mssql.io_failure.cfg).
A separate check tracks the original detail pointer.

The [wait wrapper](../../verification/continuation/mssql.wait_ready.cfg)
requires successful registration before checking the deadline. It
preserves the registration or deadline failure and never polls on either
failure. For every unsigned 64-bit budget the
[timeout region](../../verification/continuation/mssql.wait_ready.timeout.saw)
limits the wait to the smaller of the remaining duration and 50 ms.
It clears only the event count. Two pointer checks retain the poller and
event allocation with length at most capacity below 2⁴⁸, covering empty
storage and positive capacity even when the previous length was zero.

Every positive count succeeds. A zero count or an interrupted poll
rechecks the original deadline. The [error decision](../../verification/continuation/mssql.wait_ready.interrupt.saw)
ranges over all 13 assigned I/O kinds and every 32-bit code. It retries
only kind 6 with code 4. The wrapper drops this error once and forwards
every other error to the I/O classifier. [Negative tests](../../tools/llvm/continuation_poll_tests.blood)
change the call arguments, result tags and retry edges.

The same post-call premises apply after each finite retry prefix. The
[budget check](../../verification/continuation/mssql.time_left.cfg)
constrains each separate observation. Each retry gets its own observation.
Eventual readiness and prompt cancellation remain unproved. The OS operations, actual elapsed time, memory management and the
availability of a valid watch on return remain external premises.


## Plaintext windows and send retries

Nine [compiled regions](../../tools/llvm/continuation_transfer.blood)
have twelve positive checks and nine witnessed counterexamples. The
[send](../../verification/continuation/mssql.send_all.cfg) and
[bulk](../../verification/continuation/mssql.send_bulk_packet.cfg) wrappers
check the original deadline. A failed checkpoint publishes its cause and
cannot reach the writer. Success passes the original channel, bytes,
length, deadline and services to
[transfer](../../mssql/connection/channel.blood). The former chooses the
4096-byte default. The latter narrows the actual packet length to 16 bits.
That conversion is exact for a single valid TDS packet. The caller must
establish this length bound. An ordinary SQL exchange can call transfer
directly with the negotiated capacity.

The [loop](../../verification/continuation/mssql.transfer.cfg) is checked
at its real backedge. The [routing checks](../../tools/llvm/continuation_transfer_control.blood)
bind the entry values, the two packet cursors, the retry flag and the
effect operands. Each return takes the branch selected by its status.
The checkpoint, send and backpressure failure regions publish the original
48-byte cause. Send and backpressure also have separate checks using a
typed pointer for the diagnostic allocation.

* The [admission check](../../verification/continuation/mssql.transfer.admit.saw)
  rejects exactly zero across all unsigned 16-bit widths. For every
  64-bit sent position, admitted plaintext length, TLS transmit cursor
  and valid queue length, the
  [pending test](../../verification/continuation/mssql.transfer.pending.saw)
  exits if neither plaintext nor ciphertext remains. Otherwise the first
  attempt proceeds immediately and every retry requires a checkpoint.
  Remaining plaintext alone suffices even with no readable cursor fields.
* For every ordered triple of 64-bit sent position, old packet end and
  total length, [offer](../../verification/continuation/mssql.transfer.offer.saw)
  reuses an incomplete packet's end. At a boundary it chooses the lesser
  of the packet width and the remaining plaintext. The wrapper offers
  exactly this suffix. The earlier send checks limit each nonempty TLS
  write to 16384 bytes.
* [Advance](../../verification/continuation/mssql.transfer.advance.saw)
  adds the accepted count when representable. It leaves the result slot
  untouched on a blocked send. The wrapper only credits the returned
  position on the accepted edge. Following successful backpressure
  relief it retries from the same position, including on an empty flush.

The [integer induction](../../verification/smt/transfer.smt2) covers all
positive 16-bit widths, including final bulk packets under 512 bytes.
It establishes the order and addition bounds above using the checked
accepted-count limit. Its ghost packet start tracks partial acceptance
across arbitrarily many retries. An empty flush cannot advance the
plaintext cursor. The induction assumes an initially valid framed input
with the selected packet boundaries. The compiled wrappers also require
the emitted nonnegative slice length, live disjoint storage, valid
returned variants and a valid initial checkpoint at a direct transfer
call. The service operations themselves remain external. There is no
claim of eventual progress, delivery or recovery of an uncertain send.
[Control tests](../../tools/llvm/continuation_transfer_tests.blood)
substitute wrong cursors, deadlines, checkpoint branches and loop inputs.

## Request admission and send outcome

At [`send_request`](../../verification/continuation/mssql.send_request.cfg)
the [wrapper checks](../../tools/llvm/continuation_request_control.blood)
follow both successors of every effect. A request must pass the first
checkpoint, a quiet-channel wait, a second checkpoint and the session's
`Start` transition before exposing its frame. All three deadline checks
and the transfer use byte 72 of the original request. A successful
transfer alone permits `Flushed`. Its success is the sole ordinary
return. The schedule requires both the wait and transfer continuations
and the compiled session decisions.

* A failure through `Start` is `NotSent` at stage `Send`. The
  [idle failure](../../verification/continuation/mssql.send_request.idle.saw)
  checks the real retirement on every input phase and pin tag in the
  session model. It marks the session closed, clears the pin and
  descriptor, and preserves every other bit. The first checkpoint has no session argument
  in its [refusal region](../../verification/continuation/mssql.send_request.early.saw).
* The [frame view](../../verification/continuation/mssql.send_request.view.saw)
  checks the embedded descriptor at byte 48. Every positive length
  below 2⁴⁸ forwards the original pointer and length. A length of zero
  selects the runtime's empty buffer regardless of the stored pointer.
  The proof leaves payload bytes, capacity and the remaining request
  fields unreadable. The caller supplies the session's packet size and
  the same channel and host.
* Errors in transfer or `Flushed` become
  [`Unknown` at `Send`](../../verification/continuation/mssql.send_request.uncertain.saw).
  The [cause checks](../../verification/llvm/exchanges.saw)
  preserve every bit of each six-word cause and separately keep a true
  pointer at each possible diagnostic position. The result carries no
  server or cleanup diagnostic at this boundary.

Each region rejects an altered postcondition. The
[wrapper tests](../../tools/llvm/continuation_request_tests.blood)
substitute deadlines, branch targets, events, byte counts, storage
addresses and status layouts. These checks assume disjoint valid
owners, a stable immutable request, well-formed status tags and
returning host effects. They establish the caller's decisions,
independently of how many bytes reached the peer or whether it
executed a command.

## Channel readers

The [packet](../../verification/continuation/mssql.read_packet.cfg) and
[message](../../verification/continuation/mssql.read_message.cfg)
wrappers bind four compiled regions each. Their sixteen positive goals
and eight altered postconditions cover one iteration of each
[reader](../../mssql/connection/channel.blood). The wrapper checks include
the backedge, call identities, distinct stack slots and the normalized
metadata describing the status tags.

* A checkpoint gates every attempt, including the first one and each
  return from successful input supply. Failure publishes its original
  cause without asking the reader for a packet or message.
* The wrapper calls the matching TDS reader on the channel's message
  buffer with the original packet size. A framing failure carries all
  four TDS error variants into the channel error. A separate check
  retains the diagnostic pointer and its length and capacity.
* The [packet](../../verification/continuation/mssql.read_packet.ready.saw)
  and [message](../../verification/continuation/mssql.read_message.ready.saw)
  success regions choose exactly between returning the payload and
  requesting input. A complete raw-slot check includes the end-of-message
  byte on packets and untouched bytes outside the result. A typed check
  follows the address and length of a packet view and all three words
  of an owned message descriptor. A third check supplies only the
  absence indicator, leaving all inactive payload fields unreadable.
  Packet views use a zero tag. Owned messages use an all-ones capacity,
  so zero capacity still denotes a present empty message. The packet
  wrapper rejects any drop of borrowed storage. Neither valid outer
  result tag reaches the owned message's unresolved destructor.
* Only an absent payload can request more input. Packet views use
  [packet refill](../../tools/llvm/continuation_refill.blood) and owned
  messages use `supply_input`. Both retain the same channel, deadline
  and service argument. A failure returns its cause, including an
  independent check on the address of an I/O diagnostic.

[Routing tests](../../tools/llvm/continuation_read_tests.blood) change the
reader, slot order, extent, deadline and branches. The runner requires
the matching input continuation and the corresponding
[framing checks](symbolic-framing.md). At these caller boundaries the
actual returns are external inputs, with valid tags and disjoint live
storage. The typed pointer proofs do not require reading payload bytes.
The checks describe finite paths through the loop. They assume neither
success nor eventual progress from polling, TLS or the server.

## Idle and completed responses

Thirteen [continuation regions](../../tools/llvm/continuation_idle.blood)
supply twenty-two positive checks and thirteen witnessed changes to the
postconditions. The wrappers require the earlier receive and wait
continuations. They bind every status to its own call site, preserve
the channel and original service arguments, and check branches
independently of the complete reviewed control flow.

* [Inspecting a completed response](../../verification/continuation/mssql.response_boundary.inspect.saw)
  checks every cursor through the valid queue length, every packet pin
  and every valid buffered-input length. A nonzero pin or unread TDS data
  fails before reading TLS. With a drained reader, no ciphertext returns
  `Clean` directly. Otherwise the [wrapper](../../verification/continuation/mssql.response_boundary.cfg)
  clears the scratch length before one buffered-only read. The verifier
  applies the [same clearing contract](../../verification/continuation/mssql.receive_available.clear.saw)
  to the independently compiled region in each caller.
  [Waiting stays clean](../../verification/continuation/mssql.response_boundary.outcome.saw).
  Closure becomes `PeerClosed`. Unrequested plaintext fails.
* [Requiring another usable request](../../verification/continuation/mssql.require_boundary.outcome.saw)
  accepts only `Clean`. A peer close now yields `EndOfStream`. The
  [idle probe](../../verification/continuation/mssql.inspect_idle.cfg)
  consults the socket only after passing this gate. Any newly returned
  application data fails before checking the TLS queue. Without new
  plaintext, a nonzero buffered length signals a partial record.
* The [write gate](../../verification/continuation/mssql.wait_until_idle.cfg)
  publishes success only for quiet input. The [partial-record path](../../verification/continuation/mssql.wait_until_idle.outcome.saw)
  leaves the result slot untouched. The wrapper waits on the original
  stream, checks the same deadline and retries the inspection only
  after both operations succeed.

Each wire refusal checks its exact literal bytes including the NUL,
the pointer, logical length, capacity and untouched output bytes.
Each interior diagnostic address is tied to its own output
allocation. Each failure transfer retains the 48-byte cause. Every
transfer that can carry an I/O fault also has a typed pointer check.
[Control tests](../../tools/llvm/continuation_idle_tests.blood)
alter the buffered-only flag, scratch placement, deadlines, status
branches, backedge and proof dependencies. The checks apply for valid
return tags and separately owned caller storage. They assume the
readiness and TLS operations return according to their contracts.
They do not require or imply that a partial record will ever complete.

## Host contracts

* A monotonic unsigned 64-bit clock can return equal samples and can jump past the deadline. The caller retains one absolute deadline for the operation. Successful, interrupted or empty waits can return late. A poll timeout bounds the requested wait only.
* A poll queue borrows registered descriptors. Closing the queue consumes the queue alone. A close attempt consumes its own handle even when it reports an error. An error leaves the underlying OS result uncertain. Retrying the raw descriptor number could close an unrelated resource after reuse. See the pinned [Poll](https://github.com/anomalyco/blood/blob/c28f09053cb2fdabfd3bd6ee6aa8222ad3614309/std/sys/poll.blood) and [Net](https://github.com/anomalyco/blood/blob/c28f09053cb2fdabfd3bd6ee6aa8222ad3614309/std/sys/net.blood) services.
* Each successful connect start supplies one uniquely owned descriptor. A failed start retains none. A failed asynchronous completion leaves its descriptor owned by the caller. The vector preserves distinct live entries and implements the documented swap-removal operation.
* The pinned [TLS adapter](https://github.com/anomalyco/blood/blob/c28f09053cb2fdabfd3bd6ee6aa8222ad3614309/pkg/tls/io/stream.blood) consumes its descriptor on failed construction or failed handshake advance. A waiting handshake keeps ownership. Opening transfers it to one stream. Read and write return their stream on all flow results. TLS close can hide a lower-level close error.
* A host call may fail but must return for cleanup or further checkpoints to run. This includes a TLS advance that can itself perform several reads. Progress assumes the task runs and any infinite retry sequence eventually leaves each clock value. Cancellation is cooperative. There is no wall-clock bound on an unresponsive provider.

## Retrying an operation

[retry.smt2](../../verification/smt/retry.smt2) uses mathematical integers with clock samples, lengths and deadlines in the unsigned 64-bit range. Ghost counters need no machine representation. At each checkpoint the model partitions elapsed time into work and poll time, retains the original deadline, tracks a single outstanding poll episode and counts positive advances of a bounded byte prefix. A blocked or polling step never advances that prefix. An interrupted poll with a dirty event count earns no wake. A wake can be spurious and lead back to polling.

The next checkpoint admits exactly one of work or another poll while the elapsed time remains below the original budget and cancellation is absent. Cancellation wins a tie with expiry at a checkpoint. [wait_ready](../../mssql/transport/watch.blood) can return late readiness before the next [handshake](../../mssql/transport/handshake.blood) or [channel](../../mssql/connection/channel.blood) checkpoint. [wait_for_attempt](../../mssql/transport/parallel.blood) checks before returning normally. A fatal poll error exits through [io_failure](../../mssql/transport/dial.blood) directly. That path preserves an ordinary I/O error even on a late return unless cancellation is observed.

For a continuing step the pair of remaining nanoseconds and remaining same-time steps decreases lexicographically. At an equal sample the second term decreases. After a clock advance the first term decreases and the second can be arbitrarily large again. The second term counts a finite run under the progress assumption, with no fixed bound and no runtime counter. Without that assumption repeated zero-time interruptions could persist indefinitely. This proves eventual exit from the modeled retry loop, including by error. It gives no guarantee of successful delivery.

The [deadline lemmas](../../verification/smt/deadline.smt2), [compiled remaining-time contract](../../verification/llvm/mssql.remaining_ns.saw) and [sender proof](transport.md) address the arithmetic of each admitted step. This schedule proof leaves successful termination, packet boundaries and TLS byte acceptance to those separate checks and the host contracts.

## One socket and its watch

[ownership.smt2](../../verification/smt/ownership.smt2) starts at one raw descriptor, no queue, no TLS acceptance and no client handoff. The transition relation follows socket preparation, registration, pending and waiting handshakes, peer selection, transport use, publication and retirement. Each resource satisfies

```text
acquired = still owned + successful close attempts + close attempts with uncertain result
```

The descriptor starts acquired. The poller is acquired at most once. A successful TLS check precedes publication, and publication occurs at most once. The channel state abstracts subsequent login and use. The [opening tests](opening.md) check the intervening protocol separately.

Registration failure retires the queue before closing the raw socket. A failed TLS constructor or advance, abandonment of a pending handshake or rejection of an opened stream can instead spend the descriptor first. The [handshake observer](../../mssql/transport/handshake_report.blood) forwards the descriptor close and retains a reported error only for the connected socket. The resulting **spent** state still owns a queue but has no valid socket. The model exhibits a path there after a successful wait, refuses all three wait transitions there, and admits only queue retirement. An established [transport](../../mssql/transport/transport.blood) retires its queue before disposing the stream. Once only one resource remains in cleanup, either outcome of its release consumes the last obligation. The terminal state has no successor. This is a control-flow property. The driver has no public operation that attempts a wait on an already spent registration.

## Parallel selection and diagnostics

[parallel.smt2](../../verification/smt/parallel.smt2) uses 64-bit bit vectors. Before selection, pending and spent tokens partition the dense vector prefix. Every append below capacity creates a fresh bit. Each eligible claim consumes a live bit at an index below the current length and leaves the remaining allocation unchanged. Late and repeated events cannot revive it. The model uses a shift by 64 to describe a full mask. The [driver](../../mssql/transport/parallel.blood) only shifts by checked indices below 64.

After selection, swap removal induces a bijection between the remaining slots and the old losers, including when the winner is already last. Event processing stops. In a separate induction, the first cleanup job is the queue, followed by every loser. Each release decreases the remaining job count even on failure. The sequence retains all reported failures, up to 67 entries including the primary, a deregistration error, poller close and 64 socket closes. The winner transfers only if both deadline checks and all required releases succeeded. Otherwise it too is consumed. The final count balances acquired sockets against release attempts plus at most one handoff.

Two [LLVM contracts](../../verification/llvm/README.md) check parts of this argument on the pinned build.

* [claim_attempt](../../verification/llvm/mssql.claim_attempt.saw) covers all masks, token values, canonical readiness flags and padding. See [parallel dial](parallel-dial.md) for the independent index oracle.
* [record_dial_close](../../verification/llvm/mssql.record_dial_close.saw) checks an empty diagnostic, preservation of a primary with an empty cleanup slot, promotion of a single secondary cause to a pair, and an append to a pair with spare space. A fresh primary has stage Dial and outcome NotSent. The checks preserve the server payload and previous reports. See [release failures](release-failures.md) for the allocation assumptions and checks on larger groups.

## Production replays

| Native fixture | What it observes |
| --- | --- |
| [Wait schedules](../../mssql/fault/transport_schedule_tests.blood) | Per waiter, all 27 length-three words over quiet, interrupted and ready, followed by each of four terminal outcomes. Four more traces synchronize cancellation with the terminal poll. One trace alternates 257 interrupt and readiness pairs before the final poll. The 226 runs check requested intervals, admitted work, final clock, call count and typed errors. A deliberately dirty interrupted event vector exceeds the normal Poll contract. |
| [TLS and watch order](../../mssql/fault/transport_schedule_close_tests.blood) | Six early exits, each with normal releases and with both close calls reporting errors. A malformed record is readable before cutoff, at cutoff or at simultaneous expiry and cancellation. The three outcomes distinguish the next real TLS checkpoint. The trace records all waits and both release attempts, including the actual socket ID. Two further traces exercise graceful and abortive disposal of an authenticated stream. |
| [Parallel cleanup](../../mssql/fault/transport_schedule_parallel_tests.blood) | Six full races use winner indices 0, 31 and 63 and both queue close outcomes. All 64 socket closes return distinct heap-owned diagnostics. Check every launch, selection, queue retirement, loser in swap-removal order, final winner revocation and every retained error. |

These tests use simulated sockets and virtual time. Native sibling cancellation uses a bounded rendezvous. No database or external listener is involved. The four tests passed on Blood 0.0.27 under guard, release, AddressSanitizer and UndefinedBehaviorSanitizer. Nine temporary implementation mutations each failed at a regular assertion. They changed the wait cap, retained interrupted events, omitted the parallel checkpoint, inverted cancellation priority, omitted the TLS checkpoint, added a wait after descriptor consumption, reversed stream release order, removed the wrong winner or overwrote the first cleanup error. These source controls were run in an isolated copy.

Run the following checks from the workspace with a private compiler store in `SCHEDULE_DB`. The [SMT suite runner](../../verification/smt/README.md) checks exact ordered transcripts. The native tests need service layers excluded from the pure VM run.

```text
blood test mssql/fault/transport_schedule*_tests.blood --engine native --guard --db "$SCHEDULE_DB" --frozen
blood lint mssql/fault/transport_schedule*_tests.blood --db "$SCHEDULE_DB" --frozen
z3 -smt2 -t:3000 -T:30 verification/smt/retry.smt2
z3 -smt2 -t:3000 -T:30 verification/smt/ownership.smt2
z3 -smt2 -t:3000 -T:30 verification/smt/parallel.smt2
```

The inductions assume the stated transitions and host contracts. The replays leave other interleavings, actual kernel reclamation, clock behavior, TLS internals, allocator correctness, compiler correctness and whole-program equivalence outside the proof.
