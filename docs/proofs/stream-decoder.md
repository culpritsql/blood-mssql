# Incremental replies

## Contract

`ReplyStream.new(kind)` starts one unframed Query or Rpc response. The corresponding cancellation kinds allow an already-interrupted response. Login uses the separate buffered decoder. After each transport fragment the driver calls `push`, then drains `next` until it returns `None`. Each event owns its data.

| Event | Meaning |
| --- | --- |
| `Metadata(columns)` | A complete COLMETADATA opens a set. |
| `Row(values)` | One complete ROW or NBCROW follows that metadata. |
| `EndSet(count)` | A DONE-family token closes the set with its optional count. |

All three events are provisional. A later ERROR, omitted completion, broken transport or malformed token can still fail the statement. A client must inspect the terminal outcome before treating any result as complete. After draining the packet carrying EOM, consuming `finish()` returns the terminal `Reply` with diagnostics, environment changes, statement counts, return status and flags. The result has no buffered sets. Terminal failures suppress publication according to the same rules as buffered queries. Structural errors use `ReplyFailure` and preserve the first complete server diagnostic. The existing buffered API continues to publish only at completion.

`discard_events()` permanently suppresses future events, including rows already queued behind an event the caller owns. Continue alternating `push` and `next` through EOM. This leaves the parser, quotas, diagnostics, statement counts and output declarations in force. It avoids reserving row storage and cloning later projections for delivery. Individual data fields may still allocate while they are being validated.

Cancellation calls `interrupt()` after the original request has been sent. This preserves the decoder phase, completed diagnostics, transaction changes and any partial token. Further bytes use the corresponding cancellation grammar and cannot deliver more events. A normal racing response can complete first. The driver must still obtain a separate acknowledgment before reuse.

The [discard tests](../../tds/response/stream/discard_tests.blood) switch after each of 267 prefixes of a 266-byte batch. The remaining stream must produce no more events and the terminal result must agree with the buffered reply after removing its sets. For a 178-byte named call, all 179 cuts run both with and without a subsequent interruption. The tests also interrupt after each of 13 proper prefixes of a direct acknowledgment. Other cases check a missing output and an invalid NULL after a complete ERROR, including the sticky failure and empty row storage.

## Boundaries and work

The scanner recognizes the extent of one token. A fixed token has a fixed target, a sized token uses its length, and metadata and rows advance one field at a time. NBCROW uses the bitmap at the beginning of the token. PLP processing retains the next chunk offset and total consumed length. No allocation uses an untrusted future length. A complete window goes through the existing token decoder once. Incomplete windows wait for more bytes. An unsupported tag, invalid prefix or exceeded budget is a failure. EOM with a partial token is a truncation failure. A terminal failure prevents further parsing.

The decoder retains current metadata, the unread portion of the input and bounded aggregate information. Completed rows leave with the caller. Compaction is amortized across consumed input. A complete row or token may occupy at most 16 MiB. The streaming aggregate limits are 1 GiB, ten million rows and one hundred million cells. Statement counts, result sets, diagnostics, columns and environment changes retain their original bounds. Buffered messages retain their original byte, row and cell limits.

`server_error()` returns an owned copy of the first validated ERROR. This lets a transport failure preserve the server's diagnostic even without EOM. An incomplete field waits during `next()`. EOM with an incomplete field reports a truncated token, while EOM between tokens without final DONE reports missing completion. Both are protocol failures. `finish()` also rejects an unread provisional event. Unsupported leading octets fail on the first byte. Some malformed values are detectable only after the complete token is available.

The unread queue accepts at most `MAX_MESSAGE_BYTES + MAX_PACKET_SIZE` bytes. The extra packet can finish a maximum-length token and begin the next one. An old prefix is compacted only when it is at least as large as the unread suffix, so each byte moved can be charged to a consumed byte. The logical queue including stale prefix therefore stays below twice this limit. Allocation capacity, owned event data held by the caller, a decoded value, and metadata or diagnostics can consume additional memory. The 16 MiB limit applies to a whole wire token including its tag and all prefixes, chunk headers and terminators.

[Token scanning](../../tds/response/stream/window.blood) retains a column index and offset relative to the tag. A partially supplied declaration can revisit its length prefixes, with at most four names in one [extended type](../../tds/codec/window.blood). The [PLP cursor](../../tds/response/stream/plp.blood) reserves the next chunk and records its end even if the body is incomplete. Completing one chunk never restarts earlier ones. [Event decoding](../../tds/response/stream/events.blood) requires exact agreement between the window and the full decoder before exposing any event. These are implementation arguments about bounded work per byte, field and API call. The tests below check the saved positions on witnesses. They do not prove asymptotic runtime or allocation behavior of the compiler and libraries.

## Induction over partially length-prefixed values

[The PLP scanner](../../tds/response/stream/plp.blood) separates the initial eight-byte total from each subsequent four-byte chunk length. Its three results are Pending, More and Complete. Define the offset relative to the beginning of the token. While a total is active, the saved received count is the sum of payload sizes already **reserved**. Some reserved bytes may still be in flight.

1. Before the first total, there is no reservation. An incomplete total preserves the cursor. NULL completes immediately. Any other accepted total leaves a count of zero, advances eight bytes and reserves room for the four-byte terminator. A positive known total also requires at least one nonempty chunk and enough space for its data.
2. Suppose received ≤ offset ≤ 16,777,216 and, for a known total, received ≤ total. An incomplete length leaves these facts unchanged. For a nonzero length n, the scanner advances by 4 + n and increases received by n only when a subsequent terminator fits and the declared total is respected. Both quantities can be added safely because n fits 32 bits and the earlier offset is bounded. The new offset still exceeds or equals the new received count. No payload needs to be present for that reservation.
3. A zero length advances four bytes and completes exactly when the total is unknown or received equals the declared total. A failed transition does not move the cursor. Every More strictly advances a bounded offset, so a call cannot loop forever. Pending requires another fragment. Repeating an unchanged incomplete prefix cannot manufacture progress.

The [resume tests](../../tds/response/stream/progress_tests.blood) independently check every pair of ordered proper prefixes of a 28-byte field-bearing prefix, including equal cuts, for both a known and an unknown total. These 812 runs verify the saved count and offset at both cuts and the final boundary before another field. The initial offset is three bytes into the token. Separate cases check NULL, a missing active header, impossible totals, early termination, excess data, oversize chunks and cursor preservation. This induction covers the reservation algorithm. The complete value decoder must still establish payload validity before a row is published.

## Exact cursor and output checks

The [finite model](../../tds/response/stream/model_tests.blood) uses one independent 44-byte Query response. Its three tokens end at offsets 13, 31 and 44. They describe a VARBINARY(MAX) column, a one-byte PLP payload equal to the DONE tag, and a final count of one. At every reachable offset the model offers every positive prefix of the remaining bytes, one event read, interruption and EOM. It also permits repeated reads, repeated interrupts and EOM with undrained data. A closed stream admits only rest. Interruption suppresses further events but continues decoding. An interrupted, complete race must return an empty result with no acknowledgment.

| Check | States | Edges | Depth |
| --- | ---: | ---: | ---: |
| Exhausted abstract graph | 185 | 3,707 | 5 |
| [Concrete output refinement](../../tds/response/stream/refinement_tests.blood) | 597 | 10,641 | 5 |

The observation records supplied and consumed offsets, cancellation and ownership of the stream. The refinement also distinguishes concrete scanner progress, queue bytes and head, all pending fields, limits and reply state. Snapshots omit allocation capacity and the last output. Every incoming edge checks that output separately and checks that no completed row or set remains buffered. With weak fairness of reads, a fully supplied model stream eventually consumes the final token or closes. This does not assume that the transport eventually sends bytes. Negative controls expose the row one byte before PLP termination and restore a cancelled count. Both must produce output disagreements.

## Additional evidence

* The [split fixtures](../../tds/response/stream/splits_tests.blood) and [extended types](../../tds/response/stream/extended_tests.blood) compare owned events and final replies to buffered decoding at all 787 two-fragment cuts of four messages of 266, 49, 132 and 336 bytes, including empty fragments. The fixtures cover multi-set batches, RPC return status, bitmap ordinals across a byte boundary, XML, UDT, TEXT, NTEXT, IMAGE and sql_variant. A separate byte-at-a-time case combines 39 base field witnesses. Independent expectations check extended names, type descriptors, values and typed NULLs. A fixed or variable UDT is tested against 36 UserType witnesses and both PLP total forms at payload lengths zero through three.
* The [error and cancellation checks](../../tds/response/stream/failure_tests.blood) cover all 266 proper prefixes of the mixed batch, all 113 cuts in a late failure after EndSet, every unsupported leading octet in four reply modes, and 312 interruption positions across ordinary and acknowledged Query and Rpc exchanges. An acknowledgment must still be incomplete when interrupting. Further probes check discarded scalar validation, stale nested RPC status, malformed diagnostic envelopes, sticky errors, post-terminal data and login-only forms.
* The [PLP partitions](../../tds/response/stream/chunks_tests.blood) cross every chunk composition of zero through four bytes with each total zero through four and the unknown marker. Exactly 32 of 96 cases produce one row. The [limit checks](../../tds/response/stream/limits_tests.blood) use synthetic counters near the aggregate byte, row and cell limits, real 256-set histories, extreme declared totals and chunks, and 1,024 one-byte chunks delivered one byte at a time. A real 2,100-row stream supplies 16,806,313 bytes before DONE without retaining completed rows. It runs on both native and VM lanes.
* The [fuzz property](../../tds/response/stream/fuzz_tests.blood) compares terminal acceptance and diagnostic retention for mutated, truncated, extended and fragmented inputs in the common small-message domain. Successful retained replies must also match every buffered row and column. This is sampled evidence.

The exact result applies to the stated one-message model and its action alphabet. The remaining fixtures do not exhaust all payloads or histories. Buffered decoding shares the token grammar and value codecs, so agreement alone cannot establish that the shared semantics are correct. See [server wire checks](server-wire.md) for separate field and ordering obligations. Packet framing, connection deadlines, cancellation delivery, session reuse, operating-system I/O and interoperability with an actual server lie outside these checks.

Run from the workspace root with Blood 0.0.28.

```text
blood test tds/response/stream --frozen --engine native --guard
blood test tds/response/stream --frozen --engine vm
blood test tds/response/stream --frozen --engine vm --tag fuzz --fuzz 512
blood lint tds/response --frozen
```
