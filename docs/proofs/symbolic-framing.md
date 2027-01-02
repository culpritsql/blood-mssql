# Symbolic checks for the wire boundary

The [LLVM verification runner](../../verification/llvm/README.md) checks the functions emitted by Blood 0.0.30 under the input conditions below. Each contract has its own deliberately incorrect outcome. Proof success and rejection of the altered outcome must both appear in the run's evidence.

## Sending packets

The [plan](../../verification/llvm/tds.plan_frame.saw) borrows the payload and validates the packet size, pre-negotiation cap, empty ATTENTION rule and message limit in order. The [entry contract](../../verification/llvm/tds.frame.saw) checks rejection before allocation. A valid plan gives a nonzero capacity and a count of one for an empty body or the ceiling of body length divided by capacity.

[One compiled append](../../verification/llvm/tds.FramePlan.append_packet.saw) takes an arbitrary legal packet index, disjoint payload and destination, an initialized prefix and enough space. The contract passes the packet index and body capacity as zero-extended 16-bit words to the 64-bit interface. A separate solver check proves that truncation and extension are inverses exactly below 65,536, covering both original ranges. Five partitions distinguish the empty packet, the final nonempty packet and the three intervals around a full non-final packet. A symbolic byte position checks the type, EOM, big-endian size, zero SPID and window, packet number modulo 256, copied payload and unmodified bytes outside the append. The [integer argument](../../verification/smt/packet.smt2) relates arbitrary payload and wire offsets to a unique packet. It also checks the count and prefix length used by the compiled contract.

During development, a conditional whole-array expectation failed to distinguish a deliberately wrong packet number. The retained contract reads the observed memory into a fresh array and compares an arbitrary element explicitly. Changing the sequence or payload expectation produced a counterexample. Nine separate altered expectations also failed for other header, trailer, queue, stream and token copies. These controls check individual claims, with no general guarantee about the solver or its memory model. The [compiled owner](../../verification/loops/tds.frame.cfg) has separate checks for the exact reservation, index guard and buffer transfer on success. Its direct calls bind the proven plan and append functions. Allocation success and full machine-checked composition remain open.

## Receiving packets

* [Response header](../../verification/llvm/tds.response_header.saw) takes every eight-byte header, every 16-bit packet maximum and every remaining span from 8 through 17,043,528. Type 4, absence of the three client-only status bits, a big-endian size between 8 and the supplied maximum, and EOM on any empty packet are jointly necessary and sufficient. The result contains the exact length and EOM, or a protocol error. SPID, packet number, window and reserved bits are unconstrained. The caller validates the negotiated maximum separately.
* [Initialization](../../verification/llvm/tds.MessageReader.new.saw) starts from arbitrary destination bytes. Each empty 24-byte buffer has a null pointer, zero length and zero capacity. The cursor, pin and mode reset to zero. [Availability](../../verification/llvm/tds.MessageReader.available.saw) checks exact unsigned subtraction for every cursor from zero through the length. The emitted `Bytes.len` load carries `!range [0, 2^48)`, which the contract enforces. A separate [integer proof](../../verification/smt/queue.smt2) checks the subtraction bounds and inverse sum for every ordered pair of 64-bit words. [Idleness](../../verification/llvm/tds.MessageReader.is_idle.saw) and [EOF](../../verification/llvm/tds.MessageReader.finish.saw) agree for every such cursor, length and 16-bit pin, including a continuation with an empty unread suffix.
* [Queue append](../../verification/llvm/tds.MessageReader.push.saw) starts with every cursor and used length through 17,043,528 bytes and a disjoint input length through 2⁶³ − 1. Ten partitions cover refusal, retaining a prefix, clearing a drained buffer, and overlapping or disjoint compaction. Symbolic array postconditions check retained and appended bytes and the complete specified destination. Storage must be private and large enough for both lengths. [Queue arithmetic](../../verification/smt/queue.smt2) gives concrete inhabitants for all ten cases, split and compaction identities, and a relation between physical indices and the unread sequence.
* [Reserved input](../../verification/llvm/tds.MessageReader.push_reserved.saw) takes every ordered cursor and queue length up to the [queue limit](../../verification/llvm/tds.packet_queue_limit.saw), every 64-bit reservation and every supplied `Bytes` length below `2^48`. The latter bound is required by the emitted length load. Eleven outcomes cover invalid reservations, limit refusal, short arrivals with each compaction outcome, and ownership transfers for empty, equal or larger arrivals. Nine further combinations cover null queue or input storage. Each runs with a null payload and again with a live payload of 1 through 16,777,216 bytes. An idle reader has no streaming flag. An active reader has a pin of 512 through 32,767. A live payload requires a buffered pin.
* The reserved input contract checks all three buffer descriptors, their resident bytes, pin and mode. It assumes disjoint allocations with lengths within capacity. The short append path requires space for its result. The contract does not prove allocation growth or failure handling. Two negative controls change the status and the source of the copied prefix. Independent [integer checks](../../verification/smt/queue.smt2) establish coverage and witnesses for the eleven outcomes through `2^63 − 1` supplied bytes. They relate both paths to the same unread sequence and bound the cross-buffer copy by the number of new bytes. Internal queue compaction is separate.
* [One packet](../../verification/llvm/tds.MessageReader.consume_packet.saw) applies the [packet specification](../../verification/llvm/readers.saw) at every cursor in that same queue bound. It quantifies all bytes, all 16-bit requested sizes and pins, both modes and all three delivery choices, every prior payload length up to 16 MiB and preallocated disjoint storage that fits the resulting length. Nine outcomes cover illegal settings, zero bytes, an incomplete header, an invalid header, a buffered budget violation, an incomplete body, an empty final packet, a nonempty final packet and a continuation. Check the exact error or progress discriminant, the head, pin and mode, and all initialized payload bytes. The queue is read-only. Rejection never advances the cursor. A first byte can pin a mode before header validation.
* [Public packet streaming](../../verification/llvm/tds.MessageReader.next_packet.saw) specializes the same specification to eight outcomes. The buffered budget check is unreachable in streaming mode. Only a complete packet transfers the prior allocation and resets the old payload. The EOM flag travels with the bytes. [Transfer in isolation](../../verification/llvm/tds.MessageReader.take_payload.saw) checks both null and allocated storage, leaving all unrelated metadata and payload contents uninitialized so incidental reads fail verification.
* [Borrowed streaming](../../verification/llvm/tds.MessageReader.next_packet_view.saw) checks all eight streaming outcomes at arbitrary queue offsets. The payload allocation, its extent and contents stay with the reader. A present view has the packet's EOM flag, length `count − 8` and each byte from the queue at `cursor + 8`. The altered claim shifts the start back one byte. Three additional successful cases prove pointer identity with queue offset eight when the cursor is zero, including the empty final packet. At a symbolic cursor the contract checks contents and length. It does not assert pointer identity there. Blood's borrow checker enforces the lifetime separately.
* [Public buffered reading](../../verification/llvm/tds.MessageReader.next.saw) separately checks refusal and waiting from queue offset zero before a whole admissible packet, and the empty final packet with an accumulated payload. The single-step proof covers a continuation with data.

### Direct packet refill

The [reader](../../tds/framing/packet.blood) lends its queue to an
append-only callback after draining complete packets. The callback
returns a commit bit. A false result rolls back the visible length.
The unread suffix survives even if the callback appended bytes.
Rollback can leave those bytes in spare capacity.

* Five [begin checks](../../verification/llvm/tds.MessageReader.begin_refill.saw)
  cover the null descriptor, a zero cursor in private storage, a drained
  queue and both disjoint and overlapping moves. For every ordered cursor
  and length up to 17,043,528, they require a zero cursor, the exact old
  unread length as both return value and new length, and the complete
  allocation image after compaction.
* Eight [finish checks](../../verification/llvm/tds.MessageReader.finish_refill.saw)
  start with that cursor reset and any subsequent length below 2⁴⁸
  within its current capacity. The original unread count ranges from
  zero through the queue limit. The queue bytes are inaccessible.
  Shortening the prefix clears the queue and reports Value. An empty
  commit also reports Value. An oversized commit restores the prefix
  length and reports Limit. An interrupted append restores the prefix
  length and succeeds. A positive commit within the bound succeeds.
  The checks include exact static diagnostics and retain the current
  storage descriptor's pointer and capacity.
* Nine [public entry checks](../../verification/llvm/tds.MessageReader.refill.saw)
  execute a [compiled callback](../../verification/llvm/reachable.blood)
  that appends a disjoint slice and returns either decision. The
  [binding checks](../../tools/llvm/refill_callback.blood) follow its
  function pointer and captured state. Each call increments the callback
  count exactly once. The result, diagnostics, descriptor, cursor and
  every physical byte must agree with the compacted prefix followed by
  the callback's writes. The payload descriptor, packet size, mode and
  padding stay unchanged across all three contracts.

The callback proof needs enough private capacity below 2⁶³ for both the
old queue and the compacted prefix plus the arrival. The latter length
must fit the compiler's 48-bit range. The null queue therefore admits
only an empty arrival. A separate law checks the five shapes against the
cursor's position relative to the midpoint and uses a 65-bit sum to
check admission and the final length.

The six altered expectations change the prefix length, compacted bytes,
rollback after overflow, error kind, call count and publication after
interruption. The [source mutations](../../tools/proofs/refill_mutants.blood)
exercise the [refill tests](../../tds/framing/refill_tests.blood)
and [packet splits](../../tds/framing/packet_stream_tests.blood).
Two more edits challenge the [driver's decision](../../mssql/connection/channel.blood)
to commit. The [fault tests](../../mssql/fault/packet_refill_tests.blood)
must reject publication on a blocked read and on a TLS failure after
the provider appended plaintext.
The public entry proof excludes allocation growth and assumes the
callback leaves every original prefix byte intact. Length checks alone
cannot detect an overwrite.

### Buffered reader handoff

The [emitted loop](../../verification/continuation/tds.MessageReader.next.cfg)
uses a single returning operation, `consume_packet`, with streaming disabled
and the caller's original reader and size. The runner requires the direct
checks for `next`, `consume_packet` and `take_payload`. The client message
reader must in turn pass through this continuation before it can receive
credit. The [routing checks](../../tools/llvm/continuation_buffered.blood)
pin the two status edges and the backedge. There are five positive LLVM
goals and two witnessed changes to the postconditions.

* The [progress region](../../verification/continuation/tds.MessageReader.next.progress.saw)
  maps incomplete to exit 0 and continuation to exit 2. Both leave the
  reader untouched, even without any readable reader fields. Incomplete
  publishes `None` using an all-ones capacity in the three-word byte
  descriptor. Continuation leaves the 40-byte result slot intact and repeats.
  On a final packet the compiled `take_payload` runs inline, publishes
  `Some` and takes exit 1. The source descriptor clears, the queue and cursor fields
  survive and the result holds the original payload by identity. This
  covers both a vacant descriptor and one with distinct backing storage.
  The result’s final inactive word and the padding around its status byte
  remain unchanged on either successful exit.
* The [failure region](../../verification/continuation/tds.MessageReader.next.failed.saw)
  returns the entire TDS error for all four tags without executing the
  progress region. A typed check retains the diagnostic pointer through
  the move. The controls change the continuation exit and the failure tag.
  [Wrapper tests](../../tools/llvm/continuation_buffered_tests.blood)
  change the size, streaming mode, slot selection, ABI and loop edges.

The `receive.buffered` group of the [induction](../../verification/smt/receive.smt2)
uses the same progress and exit codes. Let `n` count completed repeats
within a call. At each loop head the decrease in unread length equals
`8 × n` plus the increase in accumulated body length. Each repeat
increases the held payload by 1 through 32759 bytes, preserves the
buffered mode and size pin, and strictly reduces the remaining capacity.
Thus `9 × n + unread` never exceeds the initial unread length. Final
delivery accounts for one further header, including an empty final
packet. The witness reaches a noninitial repeat filling the reserved
payload exactly. The control repeats with a stale cursor.

The connection between the compiled regions and the integer induction
uses the stated correspondence of the returned tags, sizes and cursor
updates. This is a compositional argument under the packet-step storage
bounds. It does not execute an unbounded loop inside the LLVM solver or
prove growth of an undersized backing allocation.

### From one step to a stream

[Receive induction](../../verification/smt/receive.smt2) treats the three lengths and two pins of the implementation as a state, with unbounded mathematical history counters. The conservation invariant is

```text
accepted bytes = unread + 8 × consumed packet headers + held payload + delivered payload
```

The empty state satisfies it. A successful queue append changes accepted and unread by the same amount. Refusal preserves both. A complete packet moves exactly one header and body, with the body either held or handed off. The source-index obligation tracks an arbitrary position in a concatenated payload back past exactly the preceding headers. A stalled read freezes the chosen settings. Feeding the same suffix and repeating the call gives the same decision as one coalesced read. For a decidable packet, extra queued bytes cannot change its outcome. An accepted continuation removes at least nine bytes, which bounds the number of loop iterations per drain. A stall leaves fewer than 32,767 unread bytes and space for another 16 KiB.

This induction assumes successful storage operations and a stable choice of mode and packet size across fragments. A fragmented header and a coalesced one share the same bytes. It proves length, index and ownership relations in a handwritten model. The link to the symbolic byte-array contracts is reviewed manually. Allocation growth, arbitrary failures during allocation, network progress and the separate reply decoder remain outside this lemma.

## Opening and request bounds

* [The five baseline PRELOGIN options](../../verification/llvm/tds.check_prelogin_reply.saw) cover every admitted baseline token, 16-bit length and first byte. Only one-byte flags need initialized data. VERSION requires six bytes, THREADID accepts zero or four, and the flag checks distinguish an unsupported request for MARS from protocol errors. Table layout and opt-in extension dispatch are separate checks.
* [FEDAUTHREQUIRED](../../verification/llvm/tds.fed_auth_requirement.saw) takes every 16-bit option width and possible first byte. Exactly one byte containing 0 or 1 succeeds and returns that boolean. Every other case gives a protocol error. The [opening checks](opening-extensions.md) separately exercise omission, advertisement and the final echo bit.
* [Integrated security challenge](../../verification/llvm/tds.parse_challenge.saw) takes every symbolic read-only input length from zero through 2⁶³ − 1. The driver's separate message limit remains 16 MiB. Empty and non-0xED inputs produce no challenge. A leading 0xED requires both length bytes and a complete security buffer. Failure is a protocol error. On success the code returns the exact 16-bit little-endian count and remaining length. The content check reads through both actual pointers, comparing all bytes of the half-open input ranges `[3, 3 + count)` and `[3 + count, size)`. The first pointer equals the input address plus three. For a zero-length token the two pointers must coincide, even at end of message. The proof covers byte framing and leaves the token contents uninterpreted. It makes no claim of suffix pointer identity for nonzero counts.
* [Text admission](../../verification/llvm/tds.check_text_budget.saw) quantifies both 64-bit string metadata words. It checks the coarse UTF-8 work limit at 25,165,824 bytes and the limit error. Actual UTF-16 size still needs checking. The high three bits `100` select the inline layout. Even invalid length patterns in the inline tag occupy at most five bits.
* [RPC argument accounting](../../verification/llvm/tds.argument_end.saw) covers both string layouts at decoded name lengths zero through six, every 64-bit starting offset and every 64-bit planned argument size. An independent 66-bit sum includes two one-byte fields and two bytes per ASCII name character. Only totals through 16,777,216 succeed, with that exact new end. Overflow or excess yields a limit error. The caller must supply the correct plan and names.
* [Transaction header](../../verification/llvm/tds.transaction_header.saw) starts from private empty output with a writable extent and matching capacity from 22 through 16,777,216. Every 64-bit transaction descriptor produces all 22 expected bytes, including both little-endian lengths, header type, descriptor and the single outstanding request. Storage identity and capacity remain unchanged.

## Scope of the evidence

These checks use disjoint, aligned allocations and the little-endian tagged layouts emitted by the pinned compiler. Some inputs initialize only the fields read by the contract. They do not prove that a caller supplied a valid session, buffer or string. Later machine code, runtime allocation, external services and actual server acceptance are outside this model. The trusted boundary includes LLVM's extraction, inlining and scalar transformations, SAW's memory semantics and solver results. No verification replaces a callee with an assumed specification.
