# Compiled field decoding

[Value representations](symbolic-values.md) · [Code-page replacement](codepage-replacement.md) · [PLP](plp.md) · [Compiled loops](compiled-loops.md)

The [field reader](../../tds/codec/data.blood) uses three length formats. A SQL NULL preserves its declared type. An empty binary value has an active binary tag, a null backing pointer, zero length and zero capacity. A failed operation has an active error category. The [incoming reference](../../verification/llvm/incoming.saw) varies both text switches independently. Every reader uses a read-only symbolic allocation of exactly the supplied size, up to 16 MiB, and every cursor from zero through the end. Checks compare the pointer, allocation length and resulting cursor, including error paths.

## Field boundaries

| Contract | Checks | Scope | Rejected expectation |
| --- | ---: | --- | --- |
| [read_short_length](../../verification/llvm/tds.read_short_length.saw) | 3 | All cursors, widths, encodings and two-byte lengths. Check the nullable prefix, rowversion width, exact length, Protocol failures and cursor position before reading the body. | Increase the accepted length by one. |
| [read_replacing_text](../../verification/llvm/tds.read_replacing_text.saw) | 2 | All short text width and truncation refusals and explicit NULL with a non-text prior. Check the cursor, declared NULL type, previous cell and pending owner. | Advance beyond the length prefix on refusal |
| [decode_short](../../verification/llvm/tds.decode_short.saw) | 2 | Binary lengths 1 to 8,000 and eight-byte ROWVERSION. Vary previous length, sufficient capacity up to 8,000 and both text policies. Preserve the address, capacity and every unused byte across both sides of the 16-byte copy boundary. | Copy from the next source byte |
| [park_text](../../verification/llvm/tds.park_text.saw) | 2 | A zero-capacity donor leaves any owner intact. On empty storage, a live donor of any length within capacity 1 to 8,000 transfers its allocation and exact column with logical length zero. | Alter the retained descriptor or leave a byte live |
| [recover_text](../../verification/llvm/tds.recover_text.saw) | 2 | A buffered owner or different ordinal stays intact. A match returns the same cleared allocation with its full capacity and resets the owner to an empty buffered vector. | Return capacity on a miss or a nonzero length on a hit |
| [read_data](../../verification/llvm/tds.read_data.saw) | 18 | Short UTF-8 and Windows-1252 fields below. All short header and body truncations, width violations and non-NULL rowversion lengths other than eight. Typed NULL in all three formats, empty short binary and odd UTF-16. Every complete VECTOR body whose length disagrees with its dimension count, after the short-field checks. | Advance only one byte on a complete rejected short prefix, or copy the length prefix as payload. |
| [read_legacy](../../verification/llvm/tds.read_legacy.saw) | 17 | Short UTF-8 and Windows-1252 fields below. Every incomplete or illegal span, complete fields with the wrong logical kind, NULL, empty IMAGE, retained IMAGE storage, odd NTEXT and TEXT with odd UTF-16. | Report Protocol for a length exceeding the local limit but allowed by metadata, or copy the four-byte count as payload. |
| [read_plp](../../verification/llvm/tds.read_plp.saw) | 9 | Failures before accepting the first piece, typed NULL, empty binary and empty UDT including the fixed CLR rule. Complete one- and two-piece binary and UDT payloads that fit a retained buffer. | Treat a quota failure as Protocol or copy the chunk count as payload. |
| [decode_data](../../verification/llvm/tds.decode_data.saw) | 12 | Short UTF-8 and Windows-1252 fields below. Empty binary and rowversion at the conversion layer. Text errors determined by byte length alone. | Return the text discriminant for binary. |
| [decode_text](../../verification/llvm/tds.decode_text.saw) | 11 | Short UTF-8 and Windows-1252 fields below. Refuse binary as text for every length. Distinguish invalid and excessive text lengths. | Treat a quota failure as Protocol. |
| [finish_plp_utf8](../../verification/llvm/tds.finish_plp_utf8.saw) | 5 | Empty and all valid one- to four-byte exact-fit payloads. | Reduce the transferred capacity by one. |

The two-byte short prefix is consumed before checking the width. The ordinary reader and the [VECTOR replacement path](native-types.md) use the same validated length and [bounded read](../../verification/llvm/tds.read_span.saw). A complete permitted field is consumed before a conversion failure. An incomplete body leaves the cursor just after the prefix. A NULL consumes two bytes for short data, one for legacy and eight for PLP. A nonzero legacy pointer length requires a single span containing the pointer and timestamp. The four-byte count follows it. A metadata conflict takes precedence over the local 16 MiB limit. The [span proof](../../verification/llvm/tds.read_legacy_span.saw) independently compares borrowed bytes.

The PLP entry contract applies the advertised capacity to bounded UDT data. A nonzero known total over that capacity can fail before reading any chunk count. A permitted total includes both zero and the unknown sentinel. An empty value needs a zero chunk count and a compatible total. The contract checks a final fixed UDT width mismatch even with a valid empty terminator. The reader borrows a complete first piece when a zero count follows it. A fragmented field follows either the [measure-and-copy path or the append loop](#plp-loop-and-cleanup).

The two conversion entry contracts use uninitialized source storage for rejected lengths from zero through 2⁶³ − 1. Odd UTF-16 lengths return Protocol even when oversized. Even UTF-16 lengths over 16 MiB and oversized custom code pages return Limit. The custom code pages exclude the standard-library CP1252 and UTF-8 paths, which have different entry points.

### Retained binary storage

Three [storage selection checks](../../verification/llvm/tds.take_field_storage.saw) cover short fields up to 8,000 bytes. Text columns accept UTF-16, Windows-1252 or UTF-8. Binary columns accept ordinary bytes or rowversion. For every incompatible pairing, oversized width or absent index, the function must return empty storage without reading any cell.

For compatible fields the proof starts with a single cell and requires the same row with that slot replaced by a typed NULL. A binary cell with capacity 1 through 8,000 and any valid old length transfers the same address, length and capacity. Separate controls exchange the length and capacity or change the address to null. Every inline text marker for lengths 0 through 23 returns empty storage, regardless of the payload bytes. A static text descriptor with zero capacity and length below 24 or above 8,000 does the same for any nonnegative signed 64-bit length, without reading its payload. Moving previous heap text and detaching shared allocations remain outside these checks.

The [shared buffer selector](../../verification/llvm/tds.short_field_storage.saw)
also runs directly on the same binary and nonreusable text descriptors.
Both controls apply to its binary return. The [variant reader](symbolic-values.md#sql_variant)
can supply a previous boxed value after checking the new span and its width.

Two compiled checks exercise the inline and bulk copy paths of a complete
short binary value. They cover every length from 1 through 8,000 and the
eight-byte rowversion case. The prior allocation is uniquely owned, with
enough capacity for the new value and at most 8,000 bytes. Its old length
and contents are independent of the source. The reader must return that
same address and capacity, set the exact new length, copy only the body
and preserve every byte after it. The counterexample changes the source
offset to include the length prefix. Empty, shared, undersized and
oversized allocations fall outside this reuse claim.

Two [legacy IMAGE checks](../../verification/llvm/tds.read_legacy.saw)
cover complete fields with a nonzero pointer length. Two
[PLP checks](../../verification/llvm/tds.read_plp.saw) cover single-piece
binary and UDT fields with an exact or unknown total. Four further checks
cover two nonempty pieces across all combinations of short and bulk moves.
The UDT size must fit its advertised capacity and match any fixed width.
The cursor advances past the IMAGE payload or the PLP terminator.

The [reused allocation](../../verification/llvm/incoming.saw) is private and
independent of the wire. For a nonempty payload of `n` bytes its capacity
ranges from `n` through the smaller of `3n` and 32,767. The old length
can be anything from zero through capacity. Each reader must return the
same address and capacity, set the length to `n`, and preserve every byte
beyond the new payload. For two pieces or a single piece of at most
16 bytes the proof checks an arbitrary index in the allocation. For a
longer single piece it compares the entire allocation. Each reader has a negative control that starts the copy at
the count. The other direct checks for these readers supply an empty
vector, including the empty binary, IMAGE and UDT cases that return a
null pointer and zero length and capacity.

The [PLP extraction](../../tools/llvm/short_field_reader.blood) inlines
the span conversion before the byte helpers. It keeps the first-piece
reader and the shared count reader in a separate LLVM component during
optimization. This prevents a borrowed address and an inactive error byte
from being merged into one integer. SAW checks the relinked component and
caller together.

The PLP proof uses Yices to select feasible paths and Z3 for the long-copy
obligations. An earlier run using Z3 for both reported an array-prefix
failure after simulation with side conditions. The reported UDT had 233
bytes, an old length of 529 and a capacity of 530. A focused Z3 replay
with those sizes and arbitrary payload contents passed. An independent
proof checked an arbitrary byte over the full long-copy domain. A native
replay of the emitted reader also preserved all 297 spare bytes across
binary and UDT values, both total modes and two payload patterns. The
reason for the earlier result remains open.

### Large values and retained storage

The [reader](../../tds/codec/data.blood) can reuse storage from the same
column when replacing an event. A prior allocation is eligible through
32,767 bytes. Contiguous values discard a buffer larger than three times
the observed input. A fragmented binary or UDT value may reuse a private
buffer if it fits the known total or, with no known total, the first piece.
If growth crosses the retention bound for a smaller payload, or the final
capacity exceeds three times the observed length, the reader copies the
body to fresh storage. A declared MAX width never determines the allocation
size.

For a single-piece or measured binary or UDT value, the reader requests
the exact payload length on first allocation and above 32,767 bytes.
If a larger value still fits within one packet, the replacement request
is the greater of the validated length and the previous capacity plus
one quarter, capped at 32,767 bytes. The [UDT tests](../../tds/codec/plp_growth_tests.blood)
check that the fixed width applies to the actual payload.

The [native stream test](../../tds/response/stream/lob_growth_tests.blood)
counts one replacement after the first of sixteen gradually growing
fields. A mutation that disables spare capacity must fail this test.
The same suite checks retained aliases, release of excess storage after
a small successor and interruption immediately before the terminator
confirms or contradicts the declared length.

| Contract | Checks | Scope |
| --- | ---: | --- |
| [plp_allocation_size](../../verification/llvm/tds.plp_allocation_size.saw) | 1 | Check the requested capacity for every pair of 64-bit lengths. Raising the packet cap by one must fail. |
| [take_lob_storage](../../verification/llvm/tds.take_lob_storage.saw) | 2 | For binary, IMAGE and UDT values, transfer the same address, length and capacity through 32,767 bytes. Leave a typed NULL in the vacated slot. An absent index cannot read any row contents. |
| [lob_text_buffer](../../verification/llvm/tds.lob_text_buffer.saw) | 2 | Reject all inline lengths and external static text of at most 23 or over 32,767 bytes through 16 MiB without reading the payload. |
| [first_plp_chunk](../../verification/llvm/tds.first_plp_chunk.saw) | 5 | Check first-piece failures, empty values, a complete span followed by a zero count and a mismatched known total. An incomplete or nonzero next count leaves the first payload borrowed and the cursor at the next count. |
| [measure_plp_bytes](../../verification/llvm/tds.measure_plp_bytes.saw) | 4 | From any initial byte count, stop on a terminator or malformed piece, either immediately or after one more complete piece. Check the final length or error class and the reader position. |
| [next_plp_piece](../../verification/llvm/tds.next_plp_piece.saw) | 1 | At any valid offset, check all returned bytes, the nonempty width, the following count, exact cursor progress and preservation of the input. |
| [append_plp_bytes](../../verification/llvm/tds.append_plp_bytes.saw) | 4 | An initially empty vector with sufficient capacity receives two validated pieces. Check every byte, including any unused capacity, the unchanged allocation and the exact length on all four combinations of short and bulk copies. |
| [copy_plp_piece](../../verification/llvm/tds.copy_plp_piece.saw) | 3 | Check any byte of the assigned piece or unused tail. With a fresh destination, check safety and read back the first byte. Allow null addresses for an empty copy. |
| [copy_plp_bytes](../../verification/llvm/tds.copy_plp_bytes.saw) | 4 | Copy two validated nonempty pieces into a mutable slice. For all four combinations of widths through and above 16 bytes, skip the intervening count and check any byte of the result or unused tail. |
| [decode_plp_text](../../verification/llvm/tds.decode_plp_text.saw) | 3 | Reject odd UTF-16 totals through 16 KiB for any split into two nonempty pieces. Check two ASCII splits in Windows-1252 with retained output. |
| [read_binary_into](../../verification/llvm/tds.read_binary_into.saw) | 6 | Check short binary, rowversion and IMAGE framing. A malformed field or NULL leaves the prior cell untouched. Complete nonempty values reuse sufficient compatible private backing, preserving its address, capacity and unused bytes. |
| [owned_payload](../../verification/llvm/tds.owned_payload.saw) | 2 | With private backing through 32,767 bytes, copy any nonempty body that fits. Check an arbitrary index across the new value and the untouched tail. |
| [decode_lob_span](../../verification/llvm/tds.decode_lob_span.saw) | 3 | Empty binary and UDT values, fixed-width rejection and odd Unicode lengths before the first code unit is read. |
| [plp_binary](../../verification/llvm/tds.plp_binary.saw) | 2 | Transfer the descriptor of a binary or compatible UDT value through 16 MiB. Reject an empty fixed UDT with nonzero width. |
| [decode_owned_utf8](../../verification/llvm/tds.decode_owned_utf8.saw) | 6 | Check both decoding policies on empty input, valid text of one through four bytes, and 24-byte ASCII with capacity through 32,767 bytes. |

The [codec tests](../../tds/codec/lob_storage_tests.blood) cover storage
eligibility, malformed lengths and text policy. The [fragment tests](../../tds/codec/plp_binary_storage_tests.blood)
exercise all cuts through three pieces, fixed UDT errors, known and unknown
totals and values on both sides of the retention bound. The [stream tests](../../tds/response/stream/max_storage_tests.blood)
check replacement across pulls, retained aliases and allocation counts. The
[IMAGE tests](../../tds/response/stream/image_reuse_tests.blood) check NULL,
empty values and the terminal error after a contradictory NBCROW pointer.
These checks leave allocation failure, arbitrary shared backing and
all possible fragmentation schedules open.

### One text allocation per pending set

The [pending set](../../tds/response/rows.blood) can own buffered rows
or one cleared byte vector with its column ordinal. The [replacement reader](../../tds/response/text_spare.blood)
can offer storage only from a prior text cell in a retained row of the
same width. The short field limit bounds the retained capacity at 8,000
bytes across all columns. Explicit NULL and text that fits inline may
release the previous allocation to this owner. An omitted NBCROW cell
bypasses the field reader. Discarding an event neither lends nor takes a
buffer. Clearing resets the length and makes no erasure guarantee.

A buffered result with any reserved capacity takes precedence. Among
waiting text buffers the largest capacity wins, with the first donor
winning a tie. A field uses its own previous allocation first. Only the
same ordinal can take the waiting buffer. A miss affects allocation
frequency alone. Each field still validates its own bytes under the
current decoding policy. Closing the set replaces the pending owner,
even when the wire descriptor vector is reused for the next projection.

The [SMT checks](../../verification/smt/text_spare.smt2) model capacity
selection, matching and changes between streaming, buffering and DONE.
The [compiled projection](../../verification/llvm/tds.stored_rows.saw)
checks transfer of the row vector separately. The compiled contracts
above cover the indicated owner operations and field boundaries. They
exclude allocator behavior, freeing nonempty storage and a full symbolic
sequence of conversions. The [runtime tests](../../tds/response/stream/text_spare_tests.blood)
exercise replacement, mixed columns, both decoding policies, discard,
terminal cleanup and changes of result set with live storage.

### Replacing short Unicode fields

The [capacity rule](symbolic-utf16.md#space-for-the-following-row) applies to new allocations when replacing a cell. In the [short field proof](../../verification/llvm/tds.read_data.saw) the replacement flag is symbolic. The refusal, null, binary storage and code-page cases retain their previous domains. The rule and those cases alone do not prove a successful complete Unicode conversion from every possible prior row.

### Short UTF-8 and Western European fields

The [independent reference](../../verification/llvm/utf8_fields.saw) enumerates every possible partition of zero to four bytes into Unicode scalars, using [RFC 3629 section 4](https://www.rfc-editor.org/rfc/rfc3629#section-4). The direct `decode_text` and `decode_data` contracts each check every byte sequence of these lengths. All valid sequences preserve every byte under both code-page policies. Malformed sequences in strict mode yield Protocol with a 24-byte static diagnostic. The UTF-16 policy varies independently. Each contract also covers the empty Windows-1252 field and all 256 one-byte fields with both policies.

The same partitions pass through `read_data` and `read_legacy` with the encoded length, exact reader position and appropriate result tag checked together. These integration checks start after one arbitrary byte. Ordinary text carries a two-byte count. Legacy text skips a 16-byte pointer and an eight-byte timestamp, both arbitrary, before the four-byte count. A fixed four-byte body slot holds the payload followed by arbitrary unused bytes. The field width is any compatible declared width. The general header and truncation checks above still cover arbitrary positions.

For nonempty successful conversions the checked output includes all three words of the inline string, including the length marker and zero padding. For empty fields the checks distinguish a strict UTF-8 inline marker from the zero length and capacity of the other supported empty cases. The standard library allocates in its malformed UTF-8 replacement path. That allocation and its resulting lossy text remain outside these direct checks.

### Windows-1252 output batches

The [decoder](../../tds/codec/windows1252.blood) measures UTF-8 output in groups of up to four 16-byte blocks. A high octet adds one byte. Some C1 entries add a second. A lane therefore adds at most two bytes and a block adds at most 32. After a group with no extra bytes the decoder can skip a longer ASCII run.

The [width checks](../../verification/llvm/tds.windows1252_size.saw) compare all inputs of lengths 0, 1, 7, 8, 16, 17, 64 and 65 with scalar UTF-8 widths. For the last two lengths the script first checks every entry in its compact cost table against the independent code page. A separate [block check](../../verification/llvm/tds.windows1252_extra.saw) compares all 16 independent octets directly with the scalar widths.

An ASCII word fits in one checked store. If the next complete word is also ASCII, the writer searches for the end of the run and copies the whole prefix. For mixed text each [four-byte store](../../verification/llvm/tds.store_windows1252.saw) advances by one to three bytes, as encoded in the top two bits of the word. The last of `n` stores ends within `3n + 1` bytes. When that space is available the writer can give the packer a fixed 25- or 49-byte view for eight or sixteen inputs. Otherwise it keeps the remaining output bound. Three subsequent input bytes suffice to overwrite all provisional padding and width bits, even for an ASCII tail.

The [packer checks](../../verification/llvm/tds.pack_windows1252.saw) cover every input of lengths one through eight and sixteen. They check the returned length, all encoded bytes and the final provisional word, including its width and padding. The [writer checks](../../verification/llvm/tds.write_windows1252.saw) use an exact-size output view. They cover arbitrary inputs of 1, 7, 8 and 11 bytes, high octets throughout 19 bytes, one ASCII word before a high octet in a 16-byte input and two ASCII words before any final three bytes.

A partition proof uses the completed eleven-byte check to show that its inputs include both the high-only subset and every sequence containing ASCII. It checks that both classes have witnesses and never overlap. For the nineteen-byte high-only case the proof also checks that adding the high bit and extracting the low seven bits are inverse maps on precisely this domain.

The [shared byte check](../../verification/llvm/utf8_fields.saw) chooses an arbitrary 64-bit source position before execution, independently of the input and destination. It proves that the selected index is in range and that every valid position selects itself. At that index it sums the preceding UTF-8 widths and checks every live byte of the scalar. One symbolic position therefore covers all positions in each checked group. The packer and grouped writer also verify the compact C1 index against all 256 entries of the independent reference, preserve the source and descriptor, and check an arbitrary spare byte in backing storage through 48 MiB. The one-byte writer checks all three backing bytes directly. General group sequences remain outside these contracts.

Three additional development checks tested that coverage. Forcing the selected index to zero failed at source position 1 in the two-byte packer. Flipping only the last scalar's third UTF-8 byte failed at position 7 in the eight-byte packer and at position 18 in the writer after two ASCII words. Positions start at zero.

The table compares the scripts at `043b157c` with the symbolic position and What4 term sharing enabled together. Each row reports one uncached replay on the same extracted `aarch64-apple-darwin` bitcode with `saw -T --detect-vacuity +RTS -A32m -RTS`, SAW 1.6, Yices 2.6.5 and Z3 5.4.1. The runs used one SAW worker at a time. Both versions include all 16 direct goals, the partition law and both altered expectations. The focused `symbolic` run also verified the pairwise add instruction and rejected its two controls separately.

| Direct proof | Version | Yices checks | Elapsed | User and system CPU |
| --- | --- | ---: | ---: | ---: |
| Packer | Before | 239 | 103.79s | 89.36s |
| Packer | After | 196 | 53.91s | 52.53s |
| Writer | Before | 526 | 187.59s | 175.07s |
| Writer | After | 443 | 151.22s | 122.23s |

Elapsed time varied with other work on the host. These measurements exclude workspace setup, extraction and the separate instruction proof. The [queue replay](proof-scheduling.md#windows-1252-queue-replay) holds script costs fixed to isolate scheduling.

[Runtime tests](../../tds/codec/windows1252_tests.blood) exercise every final octet at group lengths 1 through 16, unaligned ASCII runs, exact and wider output views around both bounds, both text policies, truncation of short, legacy and PLP fields and storage shared with a retained row. [Mutation controls](../../tools/proofs/value_mutants.blood) drop the C1 extra byte, read only one width bit or skip the first octet in a sixteen-byte group.

### Ownership of the final UTF-8 PLP payload

The [direct contract](../../verification/llvm/tds.finish_plp_utf8.saw) checks the canonical empty vector and all valid one- through four-byte exact-fit vectors. The returned text reuses the original nonempty allocation, byte contents, length and capacity. The negative control subtracts one from that capacity.

Four additional regions with 17 checks and four controls exercise both sides of the capacity choice.

* The [choice](../../verification/composition/tds.finish_plp_utf8.capacity.saw) admits any live vector with length at most capacity and capacity through 32 MiB, plus canonical empty storage. It returns equality of length and capacity. A control substitutes a greater-than-or-equal comparison.
* The [copy](../../verification/composition/tds.finish_plp_utf8.copy.saw) covers all zero- through four-byte payloads with any greater capacity through 32 MiB. It requires the strict switches, exact converted text or Protocol, unchanged descriptor and the original release capacity. The wrong expectation exports the length instead. Spare bytes are uninitialized, and the payload is read-only.
* The [validation](../../verification/composition/tds.finish_plp_utf8.validate.saw) covers every one- through four-byte payload with exact backing. The returned decision agrees with the independent UTF-8 predicate and storage is unchanged. The control accepts all inputs.
* [Publication](../../verification/composition/tds.finish_plp_utf8.publish.saw) accepts a reused reference of any length through 32 MiB or a malformed sentinel with an arbitrary discarded offset. It verifies the pointer, length and capacity transfer or the Protocol diagnostic. Its control changes Text to Binary.

The [checked wrapper](../../verification/composition/tds.finish_plp_utf8.cfg) and [ownership checks](../../tools/llvm/composition_plp_control.blood) track the exact descriptor words, policy slots, branch destinations, three release calls and publication operands. The inlined decoder declares a separate result slot. Both release paths and the empty string stores must respect that slot. Each region retains its reachable helpers, including the text policy comparison shared with the copy path. Copy releases the original allocation after conversion. A nonempty, exact-fit allocation transfers on success and is released on validation failure. Empty exact-fit storage has no allocation. The release ABI and addresses are pinned. The allocator implementation remains trusted. The checks cover two size domains independently, with 32 MiB admitting physical capacity after growth and the normal message bound remaining 16 MiB. Validation and copying of longer fields and the entire row-to-runtime ownership chain remain open.

## Code-page selection and sizing

| Contract | Checks | Scope | Rejected expectation |
| --- | ---: | --- | --- |
| [double_byte](../../verification/llvm/tds.double_byte.saw) | 1 | Every encoding tag. Only CP932, CP936, CP949 and CP950 use pair lookup. | Exclude CP932. |
| [single_byte_size](../../verification/llvm/tds.single_byte_size.saw) | 3 | Empty, every byte in each encoding and policy, and every over-limit slice before reading any input. | Reduce a valid UTF-8 length by one. |

The existing [codepage_scalar contract](../../verification/llvm/tds.codepage_scalar.saw) and these checks share [independent reference tables](../../verification/llvm/single_bytes.saw). ASCII includes NUL. Each defined high byte yields a non-ASCII BMP scalar. Unassigned bytes in supported tables yield Protocol or a three-byte replacement according to policy. For other encoding tags a high byte fails at this helper. The production dispatcher sends only the intended pages to the [single-byte decoder](../../tds/codec/character.blood).

The [compiled budget](../../verification/loops/tds.single_byte_size.budget.saw) covers all representable slice lengths. The [reviewed wrapper](../../verification/loops/tds.single_byte_size.cfg) initializes cursor zero and charge equal to the full input length. For length `n` and cursor `i`, the charge includes one byte for each unprocessed input byte. It lies between `n` and `n + 2i`. The [iteration](../../verification/loops/tds.single_byte_size.step.saw) covers every such state, all twenty encoding tags and both policies. It runs the actual scalar lookup.

* Each admitted character advances exactly one byte and increases the charge by the UTF-8 width minus one. Subtracting the unread suffix gives the exact output length of the consumed prefix. The remaining length decreases by one. At most 50,331,648 bytes are charged.
* An invalid byte stops immediately with Protocol. At end of input the charge is returned. Both exits make the backedge outputs inactive. The caller uses the reloaded values only on the continuing edge.
* Separate controls require rejection of an exact-fit budget refusal, a one-byte excess charge and a decrease by more than one.

## PLP loop and cleanup

The [reader wrapper](../../verification/loops/tds.read_plp.cfg) measures
fragmented UTF-16 and Windows-1252 fields before decoding them. Binary and
UDT fields use the same path when prior storage cannot hold the known total
or, for an unknown total, the first piece. The
[measurement loop](../../verification/loops/tds.measure_plp_bytes.cfg)
starts with the validated first length. Its
[step proof](../../verification/loops/tds.measure_plp_bytes.step.saw)
covers every 64-bit accumulated length, total and capacity. Each continuing
piece must fit both quotas and the 16 MiB limit, grow the count without
overflow and consume at least five bytes. Completion returns the exact
accumulated count. Refusal reports Limit or Protocol at the checked cursor.

The [fragmented text contract](../../verification/llvm/tds.decode_plp_text.saw)
checks rejection of odd UTF-16 totals within the stack buffer. On the
Windows-1252 path it checks two ASCII pieces of 7 and 17 bytes with
output capacity from 24 to 72 bytes. The reverse split uses a 32-byte
allocation and also preserves its eight unused bytes. These checks cover
two pieces. The [runtime tests](../../tds/response/stream/fragmented_text_tests.blood)
exercise the transition to heap storage with 16,382, 16,384 and 16,386
bytes of UTF-16 input.

After successful measurement, the [slice loop](../../verification/loops/tds.copy_plp_bytes.cfg)
fills bounded scratch space. The [vector loop](../../verification/loops/tds.append_plp_bytes.cfg)
builds a fresh binary or UDT value, or temporary text storage for inputs
above 16 KiB. Its caller reserves capacity for the measured payload and
starts with length zero. Each append initializes one piece and increments
the logical length. No allocation uses an unverified length hint.

Both loops start at the first payload byte. LLVM inlines the checked
cursor helper into these two owners before outlining. The byte-copy
routines retain their separate buffer optimization. The
[slice step](../../verification/loops/tds.copy_plp_bytes.step.saw) and
[vector step](../../verification/loops/tds.append_plp_bytes.step.saw)
each require a nonempty piece, a complete four-byte count immediately
after it and sufficient output space. The input cursor advances past both, reducing
the remaining length by at least five bytes. The next width is the
unmodified little-endian count. At any output offset, the proofs check
the copied byte or preservation of the prior prefix and unused tail.
The source stays intact. The slice descriptor stays unchanged, while
the vector preserves its address and capacity and grows by exactly the
payload length. A separate check leaves the destination uninitialized
to detect any read of spare storage.

The [slice copy helper](../../verification/llvm/tds.copy_plp_piece.saw)
operates on disjoint slices with sufficient room. The vector uses the
standard byte append. The direct contracts and steps execute the emitted
implementations. Callers must preserve the validated span from measurement
through copying. Allocation and unbounded composition of the measurement
and assembly loops remain open. The [stream regression](../../tds/response/stream/chunks_tests.blood)
feeds one byte at a time for every partition of payloads from zero through
four bytes. Its negative control replays the beginning of the input in
place of each later piece while preserving the piece lengths.

The [outlined step](../../verification/loops/tds.read_plp.step.saw) executes the actual [chunk reader](../../verification/llvm/tds.read_plp_chunk.saw) inside the PLP loop. The [shared reference](../../verification/llvm/chunk.saw) covers every 64-bit total and declared capacity. The current payload is either empty with no storage or has a private initialized allocation of at most 32 MiB. Its length can range from zero to the full allocation. All failures and terminators are admitted independently of spare capacity. Successful appends require sufficient capacity without growth.

The step has four exits. A valid append consumes four count bytes and at least one payload byte. The remaining input length therefore decreases by at least five. A valid terminator consumes only its four count bytes. Each failure checks the cursor, error class, stored data and retained capacity. One error exit skips release for a zero-capacity vector. The other supplies the actual positive capacity for release. The [reviewed caller](../../verification/loops/tds.read_plp.cfg) passes the original pointer, capacity and byte width one to the deallocator on that edge. Both failure edges then test the caller's prior vector independently and release it if the capacity is positive. The reviewed caller records this cleanup. The step proof ends before these calls and leaves allocation and deallocation outside its scope. A fragmented text field may need growth when appending the first piece before the loop. With an unknown total, a retained binary field can need growth on a later piece.

Three checks split copies at sixteen bytes and include the empty vector. For an allocated buffer the reference chooses an arbitrary in-bounds index. A successful append copies the source byte at precisely that index within the new segment. Every other byte is preserved. The pointer, capacity, two declared bounds and resulting payload length are also checked. The loop controls reject skipping release with positive capacity and increasing the minimum decrease to six. An additional scratch control altered only the last appended byte and produced a counterexample. These three region checks and two permanent controls are additional to the counts for direct and single-byte contracts.

The [normalization](../../tools/llvm/loop_normalization.blood) expands the registered mandatory cleanup functions with the owner before outlining. This exposes the retained capacity on each failure edge. The outlined step is then linked with its chunk helpers. The helper-side byte copy uses the same standard LLVM passes as direct chunk verification. An earlier experimental order applied additional control-flow simplification to the helpers. SAW then reported a one-byte mismatch after 8,388,606 existing bytes and another at byte eight of a ten-byte append after 16,378 existing bytes. Temporary tests replayed the two witnesses and an unknown-total version in development, release and AddressSanitizer builds. All three builds copied the expected bytes. The separately linked proof also checked the complete domain above. The cause of the earlier discrepancies remains unresolved.

## Compiled character conversion

The following twelve direct contracts add 141 checks, six partition laws and twelve negative controls. Five compiled loops contribute fourteen regions with 31 checks and nineteen controls. Each control needs a real counterexample, including a separate change to the decreasing quantity in each loop. The [single-byte](../../verification/llvm/single_bytes.saw) and [double-byte](../../verification/llvm/double_bytes.saw) references use the [pinned tables and license](../../verification/collations/README.md). The latter compares every single-byte assignment and the 0x81 lead row on CP932, CP936, CP949 and CP950 against the Microsoft data. The [complete table tests](../../tds/codec/double_byte_domains_tests.blood) separately enumerate all 65,536 positions in each direction per page.

The inverse and character-byte checks keep all 32 input bits symbolic for each fixed encoding tag. The double-byte lookup keeps all eight low bits symbolic in both high-byte rows. A [partition law](../../verification/llvm/readers.saw) per contract counts each completed LLVM call. It requires exactly one check per legal encoding tag in each row, and none for any other tag. Starting with CP1252 for the inverse and CP936 for the lookup exposes the altered mappings in the first call.

The next-character, size and strict decode contracts each prove a second kind of [partition law](../../verification/llvm/double_bytes.saw). Four free bits select every tag without a double-byte table. Two free bits select tags 16 through 19. The law checks the domain selected by each completed call for all 256 candidate tag bytes and both input shapes. On a strict character failure the checks distinguish truncation from an undefined pair by the Protocol tag, the diagnostic length of 29 or 39 bytes and a zero capacity marker. The message contents and pointer identity remain outside these checks.

| Contract | Checks | Inputs and observations |
| --- | ---: | --- |
| [decode_single_byte](../../verification/llvm/tds.decode_single_byte.saw) | 3 | Empty, oversize and every strict invalid byte between arbitrary ASCII neighbours, including NUL. |
| [inverse_codepage](../../verification/llvm/tds.inverse_codepage.saw) | 20 | Every encoding tag and 32-bit input, exact high byte or zero. |
| [character_byte](../../verification/llvm/tds.character_byte.saw) | 20 | Every encoding tag and 32-bit input, ASCII identity, exact high byte or Value on a miss. |
| [decoded_word](../../verification/llvm/tds.decoded_word.saw) | 40 | Every low byte with high byte zero or 0x81, all encoding tags. |
| [next_character](../../verification/llvm/tds.next_character.saw) | 4 | Any terminal byte, any ASCII byte or assigned single byte at any valid position through 16 MiB. At position zero, every 0x81 pair in fields of 2 bytes through 16 MiB, with later bytes uninitialized. Both policies, exact scalar or Protocol and cursor. |
| [double_byte_size](../../verification/llvm/tds.double_byte_size.saw) | 6 | Empty and oversize inputs, every one-byte field and every 0x81 pair. A retry of an ASCII trail after a replacement costs one additional byte. |
| [decode_double_byte](../../verification/llvm/tds.decode_double_byte.saw) | 6 | Empty or oversize, truncation and invalid 0x81 pairs in strict mode. The successful allocation path for nonempty input is outside this direct check. |
| [encoded_word](../../verification/llvm/tds.encoded_word.saw) | 4 | All raw 32-bit inputs outside the non-ASCII BMP, all inputs on unrelated tags, U+3000 and U+20AC across pages and U+FF61 through U+FF9F on CP932. |
| [encoded_double_byte_size](../../verification/llvm/tds.encoded_double_byte_size.saw) | 6 | Both string layouts, every ASCII and supplementary scalar, and a mixed field containing any ASCII byte followed by U+3000 and U+20AC. |
| [push_double_byte](../../verification/llvm/tds.push_double_byte.saw) | 6 | Same fields, exact committed prefix on success and failure, arbitrary observed byte in the original allocation. |
| [encoded_text_bytes](../../verification/llvm/tds.encoded_text_bytes.saw) | 12 | Every external length under or above the UTF-8 work guard. Every tag above that guard. Every scalar on UTF-16, ASCII on all other tags and the mixed field on the double-byte pages. |
| [push_encoded_text](../../verification/llvm/tds.push_encoded_text.saw) | 14 | Raw UTF-8, one ASCII byte on every page, every UTF-16 scalar and the mixed field, each in both layouts. |

For output, the mixed field makes the first successful byte, the two-byte big-endian code and the final character independent observations. CP932 rejects the euro sign after a representable prefix. CP936 uses one byte for it, CP949 and CP950 use two. The low-level writer can commit that prefix. Callers must preflight before writing. The measurement guard rejects more than three input bytes per declared byte before inspecting the payload. A later check compares the actual encoded size with the column width.

The writers assume initialized, disjoint storage with enough room. The usual range is every fitting position and capacity through 16 MiB. For inline UTF-8 and inline ASCII copies, all 24 initial destination bytes and all fitting offsets vary in a 24-byte buffer. The external UTF-8 proof covers each byte sequence and length through the field cap. UTF-16 and mixed-field checks observe an arbitrary byte of a nonempty destination.

### Single-byte encoding

The compiled encoder uses 9,728 bytes of generated constant data across the twelve single-byte pages. The [generator](../../verification/collations/reverse.blood) refuses ASCII aliases, repeated scalars and any high-byte mapping outside its 256 blocks of 64 positions. The [independent reference](../../verification/llvm/single_bytes.saw) searches all 128 high-byte positions of each page in byte order. It reads no generated reverse bytes. Each direct contract covers all 2³² input words and all twenty encoding tags, including unrelated tags and inputs outside Unicode. The character check also verifies the Value tag, diagnostic length and zero capacity marker on failure. The controls remove CP1252’s U+0081 mapping and admit U+1F600.

[Executable tests](../../tds/codec/code_pages_tests.blood) compare each page to the strict decoder at all 16,384 indexed positions, check six out-of-range values per page and enforce no new allocations in a reserved output path. A rejected sizing pass leaves existing bytes intact. A low-level writer called without prior validation can commit the representable prefix before failing.

#### Runtime comparison

On macOS 26.7.5, arm64 Apple M4 Pro, Blood 0.0.27 release builds, an isolated benchmark compared the former per-pass map, the block index and a sorted binary search. All 24 fixtures agreed on lengths, errors and 1,142,800 output bytes, including committed prefixes. Inputs included short literals, repetitive text, multiple scripts, multiline values, 1%, 10%, 50% and 95% high-byte mixes on CP1252 and early or late astral failures. Preparing the source and reserving the destination were outside the timed interval. Each non-ASCII map build cost five allocations and 3,816 bytes per pass. The block index and sorted search allocated zero bytes in every measured pass.

The first sizing call for `é` took 2,417 ns with the map and 542 ns with the index. The subsequent first write took 1,000 ns and 83 ns. These are medians across 32 fresh processes per build. Warm measurements alternated the three builds in eight runs with 18 timed batches per input after warm-up. Across long inputs, median paired time ratios for sizing and writing with the index ranged from 0.854 to 1.002 relative to the map. Sorted search reached 3.209 on the 95% mixture. These measurements include timer granularity and other work on the host. They describe this comparison only.

### Loop composition

* [Single-byte sizing](../../verification/loops/tds.encoded_text_bytes.step.saw) and [writing](../../verification/loops/tds.push_encoded_text.step.saw) each check the terminal edge and all four UTF-8 scalar widths at any position in a string shorter than 2⁶³ bytes. The iterator consumes the canonical scalar before calling the separately checked character converter. Each continuation strictly decreases the unread byte count. Both loops propagate the complete error payload, including a separate live-pointer case with uninitialized padding.
* A [successful conversion](../../verification/loops/tds.encoded_text_bytes.charge.saw) increases the measured count by one. The prior count cannot exceed the consumed prefix, so the new count fits and stays within the new prefix. The [append](../../verification/loops/tds.push_encoded_text.append.saw) writes exactly the returned byte at the old end. Each other byte, the pointer and capacity stay unchanged for every initialized, private destination through 16 MiB with at least one free byte. The failure edge skips that append. These two induction arguments assume valid string boundaries, correct initialization and sufficient reservation on the writer path.
* [Double-byte sizing](../../verification/loops/tds.double_byte_size.step.saw) checks the loop guard and final result, unchanged propagation of all 32 diagnostic bytes and the exact increase for every BMP word. With position `p < n` and charge at most `3p`, the new charge is at most `3(p+1)`. The difference between `3n` and the charge strictly decreases. Carrying the bound to the next iteration requires successful [character reads](../../verification/llvm/tds.next_character.saw) to advance at least one byte.
* The [single-byte](../../verification/loops/tds.decode_single_byte.step.saw) and [double-byte](../../verification/loops/tds.decode_double_byte.step.saw) steps execute the actual append for externally stored fields. For single-byte input the independent mapping determines admissibility, scalar and byte width at any position. For double-byte input the local premise is a successful read of a valid BMP scalar. Both prove the exact new length and unchanged pointer and capacity, including with uninitialized destination storage. Unread input decreases by one in the single-byte loop. Free output capacity decreases by the UTF-8 width in the double-byte loop.
* The [independent append model](../../verification/llvm/append_bmp.saw) checks a universally chosen byte throughout a reserved buffer of 24 through 50,331,648 bytes. The initialized case checks the full frame, including unaffected bytes before and after the write. It covers each canonical width from one to three bytes. The [failure region](../../verification/loops/tds.decode_double_byte.failure.saw) preserves the 32-byte error payload for a non-owning string and empty byte store. The [guard](../../verification/loops/tds.decode_double_byte.guard.saw) checks the loop decision without access to the output while input remains.

### Code page storage

The [builder](../../tds/codec/codepage_text.blood) uses inline strings through 23 decoded bytes. For larger results it writes into one pre-sized byte buffer and transfers ownership after UTF-8 validation. An ASCII fast path is available on the supported legacy pages after checking the field limit. [Budget tests](../../tds/codec/codepage_storage_tests.blood) check short and external fields, embedded NUL, input release and rejected suffixes.

| Compiled target | Checks | Scope |
| --- | ---: | --- |
| [page_text](../../verification/llvm/tds.page_text.saw) | 1 | Empty builder state for every planned length through 23 |
| [append_page_scalar](../../verification/llvm/tds.append_page_scalar.saw) | 3 | Every canonical BMP scalar width and any fitting position in the external buffer domain above |
| [finish_page_text](../../verification/llvm/tds.finish_page_text.saw) | 2 | Bit-for-bit transfer of all 23 inline bytes and length tag. External pointer, length, capacity and contents for a 24-byte allocation containing any 22 ASCII bytes and a canonical two-byte scalar |

Both finalization partitions also run inside the single-byte finish region and the double-byte guard. The independent solver replay for the three helpers, two decoders, two sizing functions and character reader checked 23 direct properties and 22 regional properties with 22 negative controls. These are counts of obligations within this group. They overlap other rows in this document.

The loop arguments assume successful reservation and the stated character-reader conditions. Inline appends, general allocation and release, all external finalization sizes, the complete ASCII shortcut and double-byte lead rows other than 0x81 remain open proof obligations.

An earlier experiment on the separate UTF-8 writer, copying an inline string into an arbitrary-capacity destination, produced contradictory byte observations in SAW. Temporary Blood tests exercised the reported three-byte `@88` input and a NUL after 4,198,463 existing bytes, plus each inline length. All published bytes matched in development, release and AddressSanitizer builds. The requested 129-byte allocation rounded to 192 physical bytes. These replays cannot observe private unused capacity or guarantee the compiler's internal string layout. The reason for the earlier mismatch remains open, so the byte claim for that copy is limited to the stated 24-byte destination.

## Scope

These eight direct functions contribute 66 checks and eight negative controls. The four PLP ownership regions add 17 checks and four controls. The existing scalar contract was rechecked with its question-mark substitution and remains counted in its original family. The single-byte sizing proof adds two compiled regions with four checks and three controls. Each control needs an actual solver counterexample. The proof of composition across the checked wrapper remains a reviewed argument.

The [extraction profile](../../tools/llvm/extract.blood) uses stock LLVM outlining of cold allocation paths and one final control-flow simplification for the field readers and text converters. The larger inlining threshold on the four short text paths completes the standard-library Windows-1252 aggregate before its uses. This profile preserves their primary symbols. It resolves operand bundles unsupported by SAW 1.6 and avoids introducing an unsupported saturating subtraction intrinsic. Coverage assumes the compiler, target layout, optimizer, SAW and solver. The claims exclude general payload allocation, the standard-library string builder and arbitrary complete row conversion. [Executable tests](../../tds/codec/codepage_replacement_domains_tests.blood) exercise additional byte combinations.
