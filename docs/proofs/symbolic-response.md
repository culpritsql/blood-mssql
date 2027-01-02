# Symbolic response decoding

The [runner](../../tools/llvm/run.blood) checks emitted LLVM for the [response decoder](../../tds/response/decoder.blood), [stream](../../tds/response/stream/) and [field readers](../../tds/bytes.blood). Each table entry links to an executable postcondition. A goal is one universally quantified partition of the indicated inputs. Partitions of a function share one or two negative controls. Each altered postcondition must produce a literal-equality counterexample against the same code. The [target files](../../tools/llvm/targets/) name each change.

The checks use SAW with path satisfiability and vacuity detection, no function overrides and no manual LLVM edits. See the [toolchain and trust boundary](../../verification/llvm/README.md) and [reader setup](symbolic-readers.md). Each function receives a legal memory layout for the fields under observation. Hidden fields are either uninitialized, opaque words or deliberately fixed. Opaque words are useful for checking preservation, but are never a claim that arbitrary pointer bits form valid Blood objects. The [shared specifications](../../verification/llvm/response.saw) state the expected type and value extents independently of the emitted instructions. A short physical fragment can have a known endpoint beyond its length. The field scanner may then wait for more bytes without rereading the prefix.

These tables describe 71 functions, 197 positive partitions and 81 negative controls. The type and value window entries reuse existing coverage with shared expectation code. The totals exclude separate evidence for [reader and message arithmetic](symbolic-readers.md), [stream progress](symbolic-streams.md), [compiled response loops](response-loops.md) and [server state](reply-induction.md).

## Reader boundaries and dispatch

| Function | Goals | Inputs and postcondition |
| --- | ---: | --- |
| [read_utf16](../../verification/llvm/tds.read_utf16.saw), [read_short_text](../../verification/llvm/tds.read_short_text.saw) | 2 | Every empty, missing or truncated field in the specified reader range. A missing prefix leaves the cursor still. A present short prefix advances once. Empty payloads consume exactly zero bytes. |
| [read_environment_text](../../verification/llvm/tds.read_environment_text.saw), [read_packet_change](../../verification/llvm/tds.read_packet_change.saw) | 2 | Stop before complete nonempty text decoding. Cover both environment text prefixes, zero to two previous changes with any tag, every kind, wrong timing and duplicate packet size offers. |
| [parse_packet_size](../../verification/llvm/tds.parse_packet_size.saw) | 2 | Every string of zero to seven bytes in inline or static storage, including every canonical legal size, packed four-byte decimals, malformed signs, overflow and leading zeroes. A base-ten fold must match the result or Protocol. Longer noncanonical forms and the eight-byte parser are outside these checks. |
| [accept_environment](../../verification/llvm/tds.accept_environment.saw) | 1 | Non-text subtypes, including collation, transaction changes, unsupported identifiers and the 256-change limit. Check cursor and length at every index with spare capacity for a successful append. Inspect the active new payload at index zero. |
| [accept_login](../../verification/llvm/tds.accept_login.saw), [read_server_message](../../verification/llvm/tds.read_server_message.saw) | 8 | All login interfaces, negotiated and program version words, and prior acknowledgment states. Diagnostic severity, state, number and line, including empty and incomplete text fields. Also check deferred display decoding, three independent ASCII fields and UTF-16 handling in each field. |
| [read_feature_ack](../../verification/llvm/tds.read_feature_ack.saw) | 1 | Whole function for every duplicate and every suffix up to seven bytes. The [compiled step](../../verification/loops/tds.read_feature_ack.step.saw) proves every remaining length, cursor, request, prior admission and byte sequence for FEDAUTH, UTF-8, JSON and VECTOR. On every backedge the cursor advances within bounds and the count of vacant slots drops by one. The [reviewed wrapper](../../verification/loops/tds.read_feature_ack.cfg) binds the duplicate guard, initial padding, marker and latch. |
| [login_token](../../verification/llvm/tds.login_token.saw), [decode_login](../../verification/llvm/tds.decode_login.saw) | 10 | UTF8_SUPPORT placement and routing prefixes through twelve bytes. The public parser covers all prefixes of eight empty-program-name replies. These include no feature, FedAuth or UTF-8 alone, both orders of that pair, JSON alone, VECTOR alone and all four together. Check authorization, enabled flags, terminal fields and error classes. |
| [NativeTypes.incoming](../../verification/llvm/tds.NativeTypes.incoming.saw), [IncomingTypes.capabilities](../../verification/llvm/tds.IncomingTypes.capabilities.saw) | 2 | Every pair of JSON and VECTOR permissions with either UTF-8 session setting. JSON encoding is disabled, UTF-8 or UTF-16LE. Either active encoding grants the JSON capability on the reverse projection. |
| [resolve_incoming_type](../../verification/llvm/tds.resolve_incoming_type.saw) | 1 | All UserType words, physical layouts and six incoming profiles. Admit native types only after negotiation and select UTF-16LE for JSON when required by the session. Preserve the format of ordinary text. |
| [parse_sized_token](../../verification/llvm/tds.parse_sized_token.saw) | 5 | Check the outer cursor even when an inner reader fails. Cover every incomplete envelope for all five token tags, diagnostic quota exhaustion, messages and login acknowledgements up to the first complete nonempty text field, and ORDER paths finishing by the second ordinal. For collation and transaction changes, unsupported identifiers and the change quota, check every reserved index and inspect the first slot. A valid inner change or acknowledgement can update private state before trailing bytes cause refusal. Change the diagnostic cap to allow entry 257 and a counterexample at 256 prior messages must result. |
| [read_sized_token](../../verification/llvm/tds.read_sized_token.saw) | 3 | Every truncated outer size, exhausted diagnostic quota and empty-text LOGINACK or diagnostic body through 12 or 15 bytes respectively. Observe exact progress and reject trailing bytes in the inner body. The diagnostic case also varies the available prefix and preserves the numbers and codes of the first ERROR. |
| [resolve_user_type](../../verification/llvm/tds.resolve_user_type.saw) | 1 | All UserType words, widths and SQL and storage kind discriminants. A rowversion narrows only an eight-byte binary and a UDT requires UserType zero. Test the reserved VECTOR identifier and its two permitted text fallbacks when native VECTOR is disabled. |
| [read_column](../../verification/llvm/tds.read_column.saw), [begin_rows](../../verification/llvm/tds.begin_rows.saw) | 2 | First-column prefixes through the name count for fixed scalars, DATE, nullable scalar widths including both MONEYN widths, JSON, VECTOR and unknown tags. Vary flags, UserType, profile and name length. Compare both append slots with capacity one. Separately preserve the whole decoder on placement, quota, count and minimum-length rejection before reserve. |
| [replace_fixed_row](../../verification/llvm/tds.replace_fixed_row.saw) | 6 | Check layout or width rejection, an exact empty row, and a rejected BIT retaining its occupied binary, IMAGE or UDT slot and every byte of its allocation. Two fixed INTs cover both complete, only the first complete, or neither complete. The postconditions check the result, exact cursor, installed values, unchanged suffix and spare slot. See [fixed-row replacement](response-loops.md#reusing-an-exact-row). |
| [read_row](../../verification/llvm/tds.read_row.saw) | 3 | For nine nullable fixed INT columns, every 38-byte input, both row encodings and every bit of both bitmap octets. Partition by whether the NBC bitmap omits all nine values, with one predicate and its negation. Check the exact cursor and empty caller-owned row after discard. Reject truncated NBC bitmaps before allocation and leave the supplied empty vector intact for widths from 1 through 4,096 and both retention choices. |
| [stored_rows](../../verification/llvm/tds.stored_rows.saw) | 2 | For a buffered result, preserve the base, length and capacity through every transfer with length at most capacity below 2⁴⁸. This includes reserved but empty storage. For the zero-capacity spare, return an empty row vector through the byte disposer. |
| [accept_row](../../verification/llvm/tds.accept_row.saw) | 1 | One fixed INT or nullable-width INTN column, every prefix and offset, both declared nullabilities, all row and cell quotas, prior active row phases and four text policies. Failure, cancellation or explicit event discard suppresses storage. The discard path lends an initially empty vector to [consume_row](response-loops.md#committing-one-decoded-row). Advance both counters and enter Rows only after valid decoding. A NULL carried in an NBC field is illegal even if the column is nullable. |
| [decode_token](../../verification/llvm/tds.decode_token.saw) | 1 | Every ROW and NBCROW rejection for absent metadata or an exhausted row or cell budget. Every sized subtype and metadata when fewer than two bytes remain. No decoder or reader movement. |
| [read_reply_token](../../verification/llvm/tds.read_reply_token.saw) | 3 | All fixed and unknown tags before Final with empty pending rows and spare count capacity. All tags after Final. Every flag, status and count through thirteen bytes. Also check the variable-token refusals below. |
| [decode_reply](../../verification/llvm/tds.decode_reply.saw), [decode_reply_detailed](../../verification/llvm/tds.decode_reply_detailed.saw) | 3 | Prefixes of RETURNSTATUS followed by any completion, and one trailing byte after a terminal marker. Check status suppression on cancellation and error. The detailed operation retains the first diagnostic across malformed or unsupported suffixes, and rejects oversized messages before parsing. |

The [row append check](../../tools/llvm/row_append.blood) isolates the one
buffering block containing LLVM's disjoint-storage bundle in `accept_row`.
It matches the incoming branch, the transfer of the pending owner, the
24-byte append, the store back to the same field and the outgoing branch.
The isolated call has seven checked arguments and no implementation.
A path reaching that call fails verification. This restriction also applies
when a stream or token proof selects `accept_row`. The [row storage checks](symbolic-data.md#one-text-allocation-per-pending-set)
cover the projection used by buffering and DONE separately. Successful
growth of the buffered result remains outside these checks.

Two rejection contracts also enter through the wire identifier at any
reader position in a message of at most 16 MiB. They check the cursor,
the protocol or limit error, the unchanged input and all 336 decoder bytes.

- For ROW and NBCROW, cover absent metadata and the row and cell
  ceilings. For COLMETADATA, cover misplaced headers, the set ceiling,
  incomplete, missing and excessive widths, and any width whose columns
  cannot each have eight bytes. No column allocation is required.
- For all five length-prefixed token types, cover every truncated size
  or payload. A complete ERROR or INFO with all 256 diagnostic slots
  already taken must consume the entire envelope before failing.
  A prior final DONE prevents even the identifier read in the source.
  These partitions check the unchanged cursor on that path.

The active decoder fields have in-range phase, kind and pending-state
tags, at most 256 sets and diagnostics, and fewer than 2⁴⁸ pending wire
entries. The row and cell counters range over all unsigned 64-bit words.
Valid variable payloads and growth are outside these rejection checks.

### Change storage

The [environment reader](../../verification/llvm/tds.accept_environment.saw)
and [token dispatcher](../../verification/llvm/tds.parse_sized_token.saw)
each use one input space for the prior count `n` from 0 to 256.
All counts retain the cursor, error and vector checks. Additional
observations are conditional on `n == 0`. For a valid first append they
read the stored change tag and either the 64-bit transaction descriptor
or all five collation bytes. Write `P` for all common
postconditions and `F` for these active-field checks. Requiring
`P && (n != 0 || F)` for every count is equivalent to checking `P`
for every count and `P && F` again on the subset with `n == 0`.
Failed changes require no initialized destination. The two reader
controls independently omit the count increment and alter the expected
transaction descriptor by one.

### Procedure return metadata

The proof checks all 256 type tags against ten physical families, with
a witness tag for each family. A second check
assigns each tag to exactly one of three branches and compares it
with the branch selected by its family. Fixed and unknown tags need
no suffix. VARCHAR and CHAR need a code page lookup. The other eight
families share one simulation with symbolic type predicates.

Every branch keeps the cursor, error, descriptor, name and nullability
checks. For each witness tag, a prefix length of zero with all other
inputs zero satisfies the shared preconditions, including the exclusion
of typed XML. The verifier also checks each branch for vacuity.
The finite checks run inside the script and issue no separate receipts.

### Diagnostic payloads

A display field can fill all 65,535 UTF-16 units before the server,
procedure and line fields arrive. The direct message proof checks the
cursor and protocol failure for every complete nonempty display followed
by absent, empty or truncated names and an incomplete suffix. If the
reader stops immediately before the first name length, it supplies only
the eight-byte header and leaves the entire display area unreadable.

A separate 104-byte record carries three independent 15-character ASCII
fields, including embedded NULs, any valid severity and arbitrary number,
state and line. The final zero to four line bytes are logically available.
Only a complete line succeeds. Check all three inline descriptors on
success, the exact cursor on both paths and preservation of the input.

Three more partitions place every sequence of one or two UTF-16 units
in the display field, server name or procedure name. Both other fields
are empty. The logical record is 16 or 18 bytes in an 18-byte input.
A valid surrogate pair encodes one supplementary scalar. Each unpaired
surrogate in the display becomes U+FFFD. In either name it causes a
protocol failure at the end of that field. The checks cover the exact
cursor, input preservation and the returned fields on success, including
the UTF-8 bytes and length of the nonempty string. General combinations
of lengths, longer Unicode data and heap-backed results remain open.
The [UTF-16 contracts](symbolic-utf16.md) use the same scalar oracle for
the conversion routines.

The [UTF-16 reader profile](../../tools/llvm/utf16_reader.blood) checks
the conversion shared by diagnostics and [sql_variant](symbolic-values.md).
It uses only the linked program and standard LLVM passes. The simpler
profile leaves a call to the short non-ASCII conversion unresolved.
Retaining that path without separate normalization exposes intermediate
poison fields in aggregate returns that SAW 1.6 cannot evaluate.
The runner separates the retained `std.utf16` functions for scalarization
and cold-block splitting, then links them back with the original caller.
It checks the pinned short conversion signature, both call sites and
the two attribute groups for this toolchain. LLVM's `forceattrs` may
remove `noinline` from that helper alone. The runner compares the entire
printed modules before the final inline pass. Only that definition's
attribute summary and group reference may differ. The optimizer consumes
LLVM's own output. No helper is replaced with an assumed specification.

## Incremental decoding

| Function | Goals | Inputs and postcondition |
| --- | ---: | --- |
| [ReplyStream.new](../../verification/llvm/tds.ReplyStream.new.saw), [ReplyStream.raw](../../verification/llvm/tds.ReplyStream.raw.saw) | 2 | Every reply kind, text policy and incoming profile. Ordinary streaming rejects login. Raw streaming accepts Query and Rpc. Check the initial mode and all active fields. |
| [raw_payload_type](../../verification/llvm/tds.raw_payload_type.saw), [project_raw_column](../../verification/llvm/tds.project_raw_column.saw) | 3 | Select the raw family for every logical type. At width one vary the private wire descriptor, with capacity one through 1,024. Check that the selected reader preserves the public metadata and the field envelope. Other widths must leave the entire pending descriptor untouched. |
| [ReplyStream.discard_events](../../verification/llvm/tds.ReplyStream.discard_events.saw) | 1 | Either prior discard flag and arbitrary remaining descriptor bytes. Only byte 334 is set. The complete 472-byte postcondition preserves reply kind, diagnostic and partial-token state. |
| [publish_events](../../verification/llvm/tds.publish_events.saw) | 1 | Every kind, failure bit and discard bit. A successful ordinary reply remains eligible for events only before discard. The terminal retention decision is independent of this preference. |
| [ReplyStream.server_error](../../verification/llvm/tds.ReplyStream.server_error.saw), [check_stream](../../verification/llvm/tds.check_stream.saw), [stop_stream](../../verification/llvm/tds.stop_stream.saw) | 3 | Static or inline strings in any combination, every error class and both diagnostic alternatives. Return the prior message and cause, and preserve the queue and pending call when recording the first failure. |
| [type_window](../../verification/llvm/tds.type_window.saw), [output_header_end](../../verification/llvm/tds.output_header_end.saw) | 30 | Every tag, including unknown ones, at the beginning of a field and again after any permitted RETURNVALUE name prefix. Partition XML, UDT, ordinary tags and both legacy table-name layouts with counts zero through four and invalid counts. Compare exact sizes, incompleteness and errors. |
| [metadata_window](../../verification/llvm/tds.metadata_window.saw) | 17 | Every width and offset at count, size and flag guards. For width one check every type family through the trailing name length. The ordinary last-column case also varies the previous offset and all legal widths. Earlier columns and unbounded repetitions are outside this loop partition. |
| [value_window](../../verification/llvm/tds.value_window.saw), [scan_value](../../verification/llvm/tds.scan_value.saw) | 3 | Every non-PLP logical and physical family, width and fragment, including legacy pointers and variant lengths. Verify the endpoint, waiting, type errors and token-size limits with arbitrary offsets in the scanner. |
| [scan_plp](../../verification/llvm/tds.scan_plp.saw) | 3 | All partial-length-prefixed totals, NULL and unknown totals, token offsets, and fresh or resumed counts with received bytes bounded by the offset. Follow at most one new nonempty chunk before a missing or zero next header. Check progress, limits, cursor, open state and count. |
| [advance_input](../../verification/llvm/tds.advance_input.saw) | 1 | Every nonoverflowing cursor addition, including zero and the word limit. Check the entire 472-byte stream image. Only the cursor and active scanner fields change. A positive token that fits strictly reduces the unread suffix. |
| [column_extent](../../verification/llvm/tds.column_extent.saw) | 1 | Every logical type, wire format and 32-bit width. Check whether a field contributes to the bound and the full returned option. |
| [token_window](../../verification/llvm/tds.token_window.saw) | 3 | Fixed and length-prefixed dispatch, an exact ROW endpoint including a short packet, and a fresh bounded ROW or NBCROW with sufficient input. Check quotas before consulting field bytes. |
| [window_failure](../../verification/llvm/tds.window_failure.saw) | 2 | Preserve the error record outside a bounded row. For a failed scalar followed by a short binary field, check which error wins for every length prefix, including the NULL marker. |
| [commit_token](../../verification/llvm/tds.commit_token.saw) | 2 | Every token family, payload byte, raw bit and reader position up to 16 MiB. Check the exact input boundary, the pending wire descriptor, raw projection for one column and its absence for every other width, and all progress fields. A bounded row may leave an unread suffix and advances only by the tag and consumed payload. A pending span or any other unread suffix rejects before accessing an arbitrary procedure address. Successful commits here assume no procedure. The [outer receipt check](../../verification/llvm/tds.check_outer_outputs.saw) covers all counts and phases separately. |
| [advance_control](../../verification/llvm/tds.advance_control.saw) | 2 | One non-row step at an arbitrary queue position for RETURNSTATUS, unsupported tags, LOGINACK, incomplete sized tokens and completions, and COLMETADATA through the first nine bytes. Check progress or error, cursor, scan, status, pending rows and all 40 prior event bytes. Separately close a pending set and publish EndSet. |
| [advance_reply](../../verification/llvm/tds.advance_reply.saw), [ReplyStream.next](../../verification/llvm/tds.ReplyStream.next.saw) | 6 | RETURNSTATUS and every incomplete next completion preserve the cached row end, phase of pending rows and all five words of the prior event slot. Test separately an empty queue or any one-byte prefix at an empty row boundary. Account for every phase and text policy, all incoming type settings, exhausted set quota and retained errors with static or inline strings. Check all 32 bytes of a previously stored error on return. No procedure is active. The retained and suppressed row, diagnostic and stopped-stream checks below also apply. |
| [ReplyStream.next_into](../../verification/llvm/tds.ReplyStream.next_into.saw) | 6 | Check the same typed boundary, diagnostic, stopped stream and two row cases as `next` with a vacant slot. The Boolean agrees with event presence. Rejection, suppression and incomplete input leave the slot empty. The sixth partition supplies a previously allocated row. |
| [ReplyStream.poll_into](../../verification/llvm/tds.ReplyStream.poll_into.saw) | 7 | Check the same decoder boundaries, diagnostic and stopped stream with a vacant slot, EndSet or zero-capacity vector. Failure clears the slot. A successful poll without a visible event preserves the prior tag and active payload. Also cover delivered and suppressed rows with both vacant and allocated slots. |
| [row_storage](../../verification/llvm/tds.row_storage.saw) | 4 | Suppression returns an empty descriptor and preserves any initialized 40-byte slot. On delivery, a prior row transfers its three opaque words exactly and vacates the slot. Vacant slots, EndSet and zero-capacity vectors yield an empty descriptor. These bit-pattern cases require no pointee. A separate case binds the returned descriptor to a fresh pointer, checks equality against the allocation supplied in the prior row and checks its length and capacity. The 8-byte-aligned storage covers any positive capacity below 2⁵⁹ with 32 bytes per slot and an 8-byte guard. All lengths up to capacity are included. Storage is read-only and uninitialized, so selection cannot depend on payloads, spare bytes or the guard. |
| [take_event](../../verification/llvm/tds.take_event.saw) | 8 | Publication and suppression for metadata and closed sets under both discard settings. Check the end count and set counter. Row tokens leave the pending row descriptor untouched because the caller transfers each decoded row directly. Suppressed metadata can have 0–4,096 columns with no readable payload. Published metadata is empty with any valid spare capacity. Replay the three shapes with scanner, queue, procedure, cursor and cumulative input unavailable, then with arbitrary initialized words in those positions. Two more cases retain the spare column index and opaque byte descriptor while the result owns zero or one closed set. These fields must survive publication and suppression unchanged. A second control rejects an empty metadata event that aliases reserved source storage. Deep copying of nonempty columns is excluded. |
| [ReplyStream.finish](../../verification/llvm/tds.ReplyStream.finish.saw), [ReplyStream.finish_with_outputs](../../verification/llvm/tds.ReplyStream.finish_with_outputs.saw) | 2 | Drained queue, empty collections and no named call. Active strings mix static and inline storage. Final is necessary and a stopped stream retains its original error and diagnostic even after Final. Failure and cancellation suppress status. Ordinary streams yield no procedure outputs. |
| [ReplyStream.next_batch](../../verification/llvm/tds.ReplyStream.next_batch.saw) | 5 | An empty queue or any first octet, every phase, raw and discard bit, reply kind and set quota. Only a non-raw Query or Cancel is eligible. A sticky error precedes a mode failure. The row phase is empty. All text and incoming type settings vary. Active strings use static or inline storage. A stored error is checked in full on return. Also check retained and suppressed rows and diagnostic delivery below. |
| [advance_batch](../../verification/llvm/tds.advance_batch.saw) | 2 | One RETURNSTATUS or DONE family token at the queue head, through 17 arbitrary available bytes including a suffix. Every status value, flag, command, row count and prior failure state. Verify the event payload, cursor, set closure, phase and statement count. The arbitrary cached row end resets only on closing an open set. The vectors have a spare slot and set descriptors own no live row storage. |
| [batch_event](../../verification/llvm/tds.batch_event.saw) | 1 | Each INFO or ERROR with empty strings, all numeric fields and severities, declared lengths through 15 bytes and all available prefixes through byte 17. Check the distinct event, its fields and the same aggregate state as the typed diagnostic reader, including earlier ERROR identity. |
| [BatchDone.more](../../verification/llvm/tds.BatchDone.more.saw), [BatchDone.failed](../../verification/llvm/tds.BatchDone.failed.saw) | 2 | All 65,536 DONE flag words. Read MORE independently of the two error bits. |

The control-step checks start before the final DONE and without a named
procedure output plan. An admissible metadata prefix can record the
three-byte tag and count without consuming the token. A complete, permitted
RETURNSTATUS consumes five bytes. The publication case supplies a query
with spare set and count storage and one pending column. It checks the
optional row count and replacement of a vacant slot, EndSet or zero-capacity
vector, even with an invalid next byte. Separate controls shorten the
status advance and report consumption instead of publication. These direct
checks leave named RETURNVALUE handling to the [output contracts](#procedure-outputs)
and the [stream loop](response-loops.md).

All four pulls additionally [decode a retained row](../../verification/llvm/reservations.saw)
from byte one of a 13-byte queue. The [row oracle](../../verification/llvm/response.saw)
chooses every valid ROW and NBCROW of a fixed INT and INTN(4), including
both nullability flags, all bitmap padding bits and every active value.
The scan can start fresh, at either column or at the already known end.
The typed case accepts query and RPC without an earlier failure. The
ordered query can follow an ERROR. Its original diagnostic and failure
bit must survive delivery.

The LLVM queue still occupies exactly 13 read-only bytes. The oracle takes
those bytes from the prefix of an arbitrary array. A separate [projection
law](../../verification/llvm/tds.ReplyStream.next_batch.saw) proves that
every 13-byte input embeds in such an array and that zeroing all later
bytes preserves the failure stage, cursor, null decisions and both
four-byte reads. This lets Yices check the delivery obligations without
a symbolic array update. Each compiled entry still runs its own checks
and controls.

These calls include the [uncached allocation](response-loops.md#committing-one-decoded-row)
with one spare row descriptor and no active named call. They require a
fresh two-cell vector, the exact active value bytes or typed nulls, a
reset scanner and a charge of one row and two cells. The pending rows
vector stays empty. The cursor stops before at least one arbitrary
trailing byte. Independent controls at each entry point substitute a
non-row event tag. The observations stop before the caller drops the row.

The [stream dispatcher](../../tds/response/stream/events.blood) tests the two row tags before processing control tokens. A control token can require another packet, consume bytes without publishing, or replace the event slot. The decoder loops only after consumption. Both row and control paths check the frame boundary and procedure ordering before publishing.

The [reuse check](../../verification/llvm/reservations.saw) starts with
one or two arbitrary INTs in a unique two-cell allocation. Delivery through
`next_into` and `poll_into` must reuse the exact pointer and capacity, keep the guard word,
fill the active cells and record zero allocations. A suppressed row in
`poll_into` must retain that same allocation with its previous width,
live cells and guard word. Each [slot test](../../tds/response/stream/slot_tests.blood)
uses the public interface. The tests additionally retain aliases across
reuse, replace occupied slots holding heap values, and exercise raw bytes,
partial rows, late errors, discard and interruption. Arbitrary heap payload
lifetimes and aliased growth remain outside the compiled reuse check.

The [scalar replacement tests](../../tds/response/proof/fixed_cell_tests.blood)
start with owned binary and text fields. They compare retained-row reads
with independent fixtures and the scalar reader at every truncated prefix.
They include the four-byte SQL_VARIANT length, typed ROW nulls and NBCROW
omissions. A rejection releases both old fields and resets the row.

The complementary row cases stop the queue at the computed row end.
A typed pull must suppress the row after an ERROR, during cancellation
or after discard. An ordered pull must suppress during cancellation
or discard, and must still deliver after an ERROR alone. These
suppressed paths must consume the entire row, apply the same charges
and scanner reset and return no event with zero heap allocations.
The same input and policy domains apply. The mode here is non-raw.
No named procedure or visitor is active.

On an already stopped stream, all three pulls and the [push and interrupt](symbolic-streams.md)
checks return the complete retained cause and first diagnostic and preserve
the entire stream. These checks supply no readable queued bytes or procedure
state. Only the sticky bit and the static or inline string representation
conditions constrain the initial 472 bytes.

## Procedure outputs

| Function | Goals | Inputs and postcondition |
| --- | ---: | --- |
| [read_return_header](../../verification/llvm/tds.read_return_header.saw) | 2 | Every ordinal and contract size through 2,100. An input, occupied or out-of-range slot rejects before its name. For an unused output, cover empty or incomplete names against the inline declaration `@q`. Separately, a call with no outputs rejects any complete ordinal without reading the receipt table or suffix. |
| [read_output_type](../../verification/llvm/tds.read_output_type.saw) | 3 | Every type tag, UserType, flag word and short metadata prefix through fourteen bytes. Vary declaration, profile, collation, width and nullability and track a static name of at most 128 bytes. Include JSON encoding, VECTOR dimensions and the downlevel VECTOR text rules. Exclude typed XML requiring schema names. |
| [scan_output_value](../../verification/llvm/tds.scan_output_value.saw), [scan_output](../../verification/llvm/tds.scan_output.saw) | 10 | Six cases start with a parsed header. Each scanner checks a concrete INTN prefix and partitions arbitrary fields into legacy LOB tags and all remaining tags. Measure any non-PLP field or resume a cached endpoint, including PLP. Check that waiting, sizing errors and budget refusal preserve the pending output and accumulated charge. A short token cannot wait once the shared 16 MiB limit is reached. Four additional cases cover a fresh header and successful or refused INT or INTN receipt below. |
| [read_return_value](../../verification/llvm/tds.read_return_value.saw) | 1 | A duplicate RETURNVALUE in any slot of a 1–2,100-entry contract must stop after the ordinal. Check preservation of every byte of the writable vector, count and previous ordinal. |
| [complete_return](../../verification/llvm/tds.complete_return.saw) | 2 | A previously authorized INT or INTN output in the middle of three slots. Preserve both neighbors. On success move the complete column with the exact scalar bits or typed NULL and update receipt bookkeeping once. On refusal preserve all three slots. Vary static and inline names, both native capabilities and the previous large-output marker. |
| [procedure_token](../../verification/llvm/tds.procedure_token.saw) | 1 | After RETURNSTATUS, every completion, status, count and duplicate return status. An inner DONEPROC with MORE cannot keep prior output receipts. Probe truncated and out-of-contract RETURNVALUE ordinals in every phase. |
| [empty_returns](../../verification/llvm/tds.empty_returns.saw) | 1 | With an empty output map, check the empty receipt descriptor, zero received count, absent previous ordinal and clear large-value flag. |
| [finish_procedure](../../verification/llvm/tds.finish_procedure.saw) | 1 | All completion phases with zero received outputs and 0–2,100 expected. Static empty slots avoid allocator calls. A failure or ATTENTION permits missing values. Cancellation and failure suppress status. |
| [decode_procedure](../../verification/llvm/tds.decode_procedure.saw) | 2 | Empty contract, all caller kinds, oversize messages and every prefix of RETURNSTATUS with a completion, duplicate status or unauthorized output. Check status ownership, failure and cancellation. |

With no pending header, `scan_output_value` waits through every split
of INT and INTN metadata, including arbitrary name contents and all
one-byte name lengths. The available slice can already contain the
payload and later tokens. Once metadata is complete, an out-of-range,
input-only or duplicate ordinal must fail without installing a pending
header. Check every 16-bit ordinal, declaration map length from zero to
2,100, earlier charge and both scanner and output descriptors. The
declaration and receipt tables are read-only on these paths. The
complete-header case excludes a valid unoccupied output declaration.

The three additional `scan_output` checks start with an authorized
integer header for `@q` at ordinal one of three. The complete field can
be followed by arbitrary bytes up to the queue limit. The scanner either
measures the field or resumes a cached endpoint. Inputs include every
INTN prefix, both nullability settings, every signed 32-bit value, all
text decoding policies and all prior charges from zero through 16 MiB.

- A field over budget retains its pending header and all receipt state.
- A field within budget with a malformed width or a forbidden NULL
  consumes the pending header. No value is published or charged.
- A valid field within budget moves to the middle slot. Check the returned
  endpoint, the exact charge including the header and both untouched
  neighbors. A trailing token cannot count toward this charge.

These receipt checks assume prior declaration, name and ordering
validation. They also allow independent state combinations that those
earlier checks would exclude. In `ReturnValues`, capability bytes 36
and 37 must survive. Byte 38 records whether the previous output was
large. A successful integer receipt clears that flag. Failure preserves
it. This proof excludes header interpretation, ownership of heap names
and publication of the final result.

## Extraction of column and output metadata

The [reader profiles](../../tools/llvm/targets/results.blood) for
`read_column` and `read_output_type` and the separate helpers in the
[`begin_rows` loop](../../tools/llvm/iterations/rows.blood) use a reduced
LLVM inlining threshold of 3,000. With 5,000 the optimizer splits a pointer to a
constant error message into shifted integer fragments. SAW cannot
interpret those fragments. The smaller threshold keeps the string
intact. Both contracts still include unsupported inputs. This setting
applies to the proof artifacts only. The driver build is unchanged.

## Assumptions and outstanding cases

Both public pulls also start three bytes into a queue with an empty
scanner and no active rows or named call. Each reads any prefix of one INFO or ERROR with empty
text fields and up to one arbitrary trailing byte. The declared length
ranges over all 16-bit words. The message number, line, state, severity,
phase, failure flags and diagnostic budget all vary. An ordered event
carries the current message. The reply retains its first error and
appends INFO to zero or one prior entries with spare capacity. Check the
active fields, untouched INFO slots, failure and fatal flags, head and
accounting, and the sticky cause tag with the retained error on failure.
A complete high-severity INFO can charge a diagnostic slot before
rejection. An incomplete frame waits without advancing the head unless
a final DONE already forbids more input.

Ordered delivery stops at the event and leaves a trailing byte to the
next pull. Typed and raw delivery, discard and interruption consume the
diagnostic without an event and classify that byte in the same call.
An invalid trailing tag must preserve the charge and the first ERROR,
including an ERROR just received. Check that the retained diagnostic
also appears in the returned failure. The ordered entry point covers
query and cancellation modes. The typed entry point also covers RPC and
its cancellation with either raw or discard flag.

The [ordered pull](../../tds/response/stream/batch.blood) shares first-byte, diagnostic and row oracles with the typed path. Its local proofs exclude arbitrary strings, wider retained rows and execution of visitor code. The [ordered history model](reply-induction.md#ordered-sqlbatch-projection) separately checks event order and delivery cutoffs. The [wire fixtures](../../tds/response/stream/batch_tests.blood) and [encrypted driver cases](../../mssql/fault/batch_tests.blood) exercise complete calls.

The direct row checks use LLVM's ordinary loop extraction and cold block outlining passes. Both the extracted loop and outlined blocks remain in the verification module. Discarding a successfully parsed row avoids allocating an owned vector. The postconditions still follow the production read, value drop and state transition paths. The retained projection uses [checked thread bindings](../../tools/llvm/allocated_reader.blood). Growth of a nonempty result vector and dynamic cell ownership remain open.

For a nonempty receipt table, the [fill step](../../verification/loops/tds.empty_returns.step.saw) starts after a successful allocation. The [compaction step](../../verification/loops/tds.finish_procedure.step.saw) checks which outputs require growth, and the [append step](../../verification/loops/tds.finish_procedure.append.saw) assumes enough space for the next output. Allocation, growth and the boxed state in [ReplyStream.for_procedure](../../tds/response/stream/procedure.blood) remain outside these proofs. The Blood allocator can reach the thread-local runtime intrinsic `llvm.threadlocal.address.p0`, which this SAW version cannot execute.

These obligations are local to the stated input classes. The [history model](reply-induction.md) separately covers arbitrary token histories under its parser and resource premises. The [wire tests](server-wire.md), [stream tests](stream-decoder.md) and [procedure tests](procedures.md) cover concrete allocations, nonempty strings, split tokens, multiple results and later failures. These sources of evidence do not imply a machine-checked proof of every path through the complete client, its allocator or its compiler.
