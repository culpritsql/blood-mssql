# Compiled column metadata contracts

[Symbolic values](symbolic-values.md) · [Executable wire fixtures](values.md) · [Extended types](extended-types.md) · [Verification workflow](../../verification/llvm/README.md)

These contracts cover the codec’s handling of TYPE_INFO and its column declarations under [D01–D06](../conformance.md). The [reader reference](../../verification/llvm/metadata.saw) shares the physical tag and collation projections used by [SQL_VARIANT](../../verification/llvm/variants.saw). The oracle determines a layout from independent byte expressions while SAW executes the compiled production function. All failure checks compare the error category. Diagnostic strings are outside the contracts.

## Inbound descriptors

Each [reader](../../verification/llvm/readers.saw) has arbitrary bytes, a length from zero through 16 MiB and a cursor from zero through that length. Checks retain the original backing pointer and size and establish the exact new cursor. A successful descriptor comparison covers all 16 bytes of WireType. An incomplete field consumes only the complete reads that precede it. A five-byte collation and each two- or four-byte width are indivisible. For a character column the reader can consume its width before discovering that the collation is missing or unsupported.

| Subject | Checks | Scope | Rejected expectation |
| --- | ---: | --- | --- |
| [sort_encoding](../../verification/llvm/tds.sort_encoding.saw) | 1 | All 256 SQL sort IDs, including zero and all reserved entries. | Test the wrong unsupported sentinel. |
| [computed](../../verification/llvm/tds.ColumnDescriptor.computed.saw) and [identity](../../verification/llvm/tds.ColumnDescriptor.identity.saw) | 2 | Each accessor reads its own bit from every 16-bit column flag word. Only those two bytes are supplied. | Read the adjacent flag. |
| [fixed_wire](../../verification/llvm/tds.fixed_wire.saw) | 1 | Every tag, all eleven accepted fixed types and unknown types. | Return Protocol for an unsupported tag. |
| [read_collation](../../verification/llvm/tds.read_collation.saw) | 1 | Every five-byte sequence and truncation. | Reverse the five bytes. |
| [read_nullable_type](../../verification/llvm/tds.read_nullable_type.saw) | 1 | Every tag, every supplied width and missing width. Twelve tag and width combinations are valid. | Leave a rejected width unread. |
| [read_data_type](../../verification/llvm/tds.read_data_type.saw) | 1 | Every tag, width and collation. Check MAX eligibility, the 8,000-byte limit, Unicode parity, character encoding, Unsupported and Protocol. | Leave a consumed collation unread. |
| [read_type](../../verification/llvm/tds.read_type.saw) | 2 | All ordinary type switches, including widened decimal capacity, clock scale and unsupported tags. | Omit the decimal scale from the committed length. |
| [read_table_parts](../../verification/llvm/tds.read_table_parts.saw) | 1 | At count zero the reader needs no initialized input bytes. Check an empty vector and unchanged cursor for every position through the signed 64-bit length limit. | Advance to the end of the backing slice. |
| [read_long_name](../../verification/llvm/tds.read_long_name.saw) | 1 | Every absent, partial or zero unit count and every incomplete body. Check zero length and capacity on empty success. | Commit a lone first length byte. |
| [read_xml_type](../../verification/llvm/tds.read_xml_type.saw) | 1 | Every flag, untyped XML success and incomplete schema names. | Skip the untyped flag. |
| [read_udt_type](../../verification/llvm/tds.read_udt_type.saw) | 1 | Every fixed-CLR bit, invalid width and incomplete qualifier. | Roll back a consumed width on fixed CLR. |
| [read_legacy_type](../../verification/llvm/tds.read_legacy_type.saw) | 1 | IMAGE, TEXT and NTEXT through an invalid width or collation and any missing or oversized table-parts count. | Return Protocol for an unsupported code page. |
| [read_column_type](../../verification/llvm/tds.read_column_type.saw) | 6 | Ordinary types split exhaustively by whether fixed CLR rejects the tag before dispatch, all SQL_VARIANT capacities and the XML, UDT and legacy partitions above. | Consume a tag rejected by the CLR flag. |
| [column_descriptor](../../verification/llvm/tds.column_descriptor.saw) | 1 | Three [completed return words](compiled-returns.md) for all user types, flags, widths, tags and initialized optional collation bytes. | Swap the two 32-bit halves of the first word. |
| [column_descriptor through a caller](../../verification/llvm/tds.observe_column_descriptor.saw) | 1 | Staged observation of all 17 logical bytes, including user type, flags and optional collation. | Swap width and user type. |
| [ColumnDescriptor equality](../../verification/llvm/tds.observe_descriptor_equality.saw) | 1 | Compare a projection against arbitrary metadata using derived equality. [Row comparisons](row-equality.md) cover the enclosing structures separately. | Ignore the fifth byte of a present collation. |

The extended readers start with an empty optional metadata slot. It remains empty in every checked branch. For XML and UDT, the name partition reaches the first missing length or truncated body after any prefix of zero-length names. The long final length uses two bytes. For legacy types the checked domain ends at a missing or invalid parts count. The compiled reader can call `read_table_parts` only after a count from zero to four. That callee remains external during this check. Reaching it would abort the verification. Successful owned metadata construction, replacing prior owned metadata and nonempty UTF-16 conversion require separate evidence. [LOB checks](lob.md) exercise complete owned names and other cases.

### Collecting legacy table names

The [compiled loop](../../verification/loops/tds.read_table_parts.cfg) is checked after the direct contracts for both the collector and the long-name reader. Given a successful reservation, [entry](../../verification/loops/tds.read_table_parts.begin.saw) starts with zero names, transfers the pointer and capacity, and enters the loop exactly for a positive count.

For every 8-bit part count, each successful [append](../../verification/loops/tds.read_table_parts.step.saw) copies the next 24-byte string descriptor into the first free slot and preserves every other byte of the requested slice. The vector keeps its address and capacity. The measured length increases by one and the number of unread parts strictly decreases. For the four positions accepted by the wire reader, typed checks also preserve the actual string pointer and both remaining words without initializing any other slot. [Completion](../../verification/loops/tds.read_table_parts.publish.saw) transfers the vector to the successful result.

The reviewed wrapper fixes the failure branch, including the 32-byte diagnostic copy and a single drop of the partial vector. The proof assumes a successful grant and takes successful string reads as inputs to the append. It does not establish nonempty string decoding, allocation or destruction. Controls reject skipping a single name, another iteration after the final append, a nondecreasing rank and a failure tag on publication.

### Predicting the end of metadata

The [name window](../../verification/llvm/tds.name_window.saw) and its [compiled observer](../../verification/llvm/tds.observe_name_window.saw) each cover all seven combinations called by [the type scanner](../../tds/codec/window.blood). XML and UDT have two or three short names followed by a long one. Legacy types have up to four long names. The contract starts at any offset through eleven with arbitrary bytes and at most one packet of carry beyond the message limit. It distinguishes missing length prefixes from a complete length that predicts an end beyond the available data. The direct check requires both words of the returned option, including a zero payload when the end is unknown. The observer separately represents a present offset as one plus that offset. The controls change the absent payload and the predicted end respectively. This argument covers the location of the end. Name contents and allocations are separate obligations.

## Outbound declarations

The [declaration reference](../../verification/llvm/declarations.saw) shares the [RPC default mapping](../../verification/llvm/rpc_layout.saw). The default mapping is separately checked by [rpc_type](../../verification/llvm/tds.rpc_type.saw) and counted in [symbolic values](symbolic-values.md). Declaration inputs span all 27 logical types and both payload bytes, all physical tags, 32-bit widths and user types, 16-bit flags and both collation option tags with every five-byte payload.

| Subject | Checks | Scope | Rejected expectation |
| --- | ---: | --- | --- |
| [declared_data_type](../../verification/llvm/tds.declared_data_type.saw) | 1 | Positive capacity, compatible physical family and collation, MAX and Unicode parity. The caller selects text or binary. The direct check also covers any other logical kind reaching the helper’s nonbinary branch. | Classify unsupported collation as Value. |
| [explicit_wire](../../verification/llvm/tds.explicit_wire.saw) | 1 | Reject unsupported user types and inconsistent metadata. Accept compatible fixed tags and widened decimal declarations. Preserve the NUMERIC synonym while normalizing its capacity. | Replace NUMERIC with DECIMAL. |
| [declared_wire](../../verification/llvm/tds.declared_wire.saw) | 1 | Infer a default only for an empty descriptor and no extra metadata. Reject arbitrary nonzero metadata handles before dereferencing them. | Infer when the nullable bit is set. |
| [bulk_wire](../../verification/llvm/tds.bulk_wire.saw) | 2 | All 27 nominal kinds, name length layouts, descriptors and flags, with no auxiliary metadata box. Check validation, faults and all 16 output bytes on success. | Substitute VARCHAR for the XML mapping to NVARCHAR. |
| [type_info_bytes](../../verification/llvm/tds.type_info_bytes.saw) | 1 | All 27 kinds, 22 formats, tag and width bits, including XML’s two storage forms. | Shorten an eight-byte field by one. |
| [push_type_info](../../verification/llvm/tds.push_type_info.saw) | 3 | Emit the header, including the low width bytes, numeric fields and either an explicit or zero collation. | Clear the final byte of a header without a collation. |
| [Observed type bytes](../../verification/llvm/tds.observe_type_info.saw) | 1 | Read any logical byte after an eight-byte header. | Substitute the preceding byte for the SQL sort ID. |

The bulk checks isolate XML because its physical tag changes for bulk transfer. The partition law assigns every kind byte to exactly one case and checks that XML and INT belong to opposite cases. Both checks call the same compiled conversion function.

The [wire reader](../../tds/codec/type_info.blood) permits zero when receiving a short column capacity. The [declaration path](../../tds/codec/declared_type.blood) requires a positive capacity for outgoing character and binary columns. The contract checks each direction separately.

The output allocation is private, initialized and large enough for the append. Every capacity through 16 MiB and every fitting cursor is admitted. Noncollated writers compare the entire allocation. For collated headers the direct proof checks the descriptor at all capacities and the contents of a 20-byte allocation at every fitting cursor. The staged reader covers the prior prefix and all appended bytes, with sentinel 256 outside the used extent. Unused bytes in arbitrary collated allocations and any buffer growth are outside this result.

## Column names and complete headers

The [name inputs](../../verification/llvm/column_names.saw) share the canonical UTF-8 scalar construction used by [push_utf16](../../verification/llvm/tds.push_utf16.saw). Length in bytes, length in UTF-16 code units and the number of characters can all differ. One supplementary character contributes four UTF-8 bytes, two code units and four wire bytes.

| Subject | Checks | Scope | Rejected expectation |
| --- | ---: | --- | --- |
| [column_name_units](../../verification/llvm/tds.column_name_units.saw) | 11 | Every single scalar in each string layout, empty, external ASCII lengths 1–15 and the outer byte guard. | Add one to the code-unit count. |
| [column_metadata_bytes](../../verification/llvm/tds.column_metadata_bytes.saw) | 11 | The same names crossed with every wire layout. Include UserType, Flags, TYPE_INFO and the length-prefixed name. | Charge a single byte for each UTF-16 unit. |
| [push_column_metadata](../../verification/llvm/tds.push_column_metadata.saw) | 19 | Every flag word and wire layout. Check single-scalar and empty appends in the allocation domains below. Check rejection before the first write. | Reverse the two flag bytes. |

The two sizing functions check each canonical UTF-8 width from one through four separately in both inline and external storage. The scalar zero is rejected. Empty uses the null-pointer representation. A separate partition permits every external length above 384 and below 2⁶³. Its backing bytes are uninitialized, so a dependency on their contents would fail the check. The ASCII partition includes all data at each length from one through fifteen, including any number of embedded NULs.

The header writer checks UTF-8 widths one through three together using a symbolic width. Width four produces a surrogate pair and has its own check. Both storage layouts use the same scalar oracle as the sizing functions. An independent law verifies the two width sets for every possible width byte and the layout selectors that completed in each of the three allocation checks. Each also covers the empty name.

For uncollated headers, the writer contracts compare every byte of the initialized allocation for every fitting offset and capacity through 16 MiB. For collated headers they compare all bytes of a 20-byte allocation starting with one existing prefix byte. A separate check verifies the output pointer, capacity and cursor for arbitrary fitting capacities through 16 MiB. On error the pointer, capacity, used size and entire initialized storage must survive unchanged for every capacity through 16 MiB. The rejection partitions cover NUL as a single character in both layouts, external ASCII with at least one NUL through length fifteen and every oversized external length. Empty spare capacity is allowed on failure.

At the 128-unit boundary, the compiled search uses vectorized code whose LLVM contains an intermediate poison value that Crucible cannot evaluate. [Executable checks](../../tds/codec/column_header_tests.blood) cover that boundary independently.

- For each UTF-16 length from zero through 129 units there is a BMP fixture at every possible UTF-8 length, from one to three bytes per unit. These 16,900 pairs include every edge of the 384-byte guard.
- At exactly 128 units, all 65 possible counts of supplementary characters have a separate fixture. Adding a final ASCII character must fail.
- For every ASCII length from one through 384, a single NUL appears at every possible offset in turn. These 73,920 fixtures check rejection before writing the header.

Successful fixtures compare a literal column prefix and independently constructed UTF-16LE payload. Failed fixtures check the error, length and existing byte. These finite checks cover length classes and selected contents. The combined result leaves arbitrary multi-character Unicode names outside the compiled proof.

## Evidence boundary

The [staging source](../../verification/llvm/reachable_tds.blood) calls the real descriptor constructor and wire writer. LLVM lowers the constructor’s aggregate return through intermediate poison values that Crucible cannot interpret directly. The staged call stores the public fields in their destination, where the normal optimizer can eliminate the intermediate aggregate. It observes 17 logical bytes and leaves three padding bytes unconstrained. The writer observation also avoids relying on whole-array recovery after a stack copy.

The tables cover 22 direct production functions and three staged observers, with 71 symbolic checks and 25 deliberately false postconditions. Each negative check must produce a solver counterexample at the altered expectation. The [verification workflow](../../verification/llvm/README.md) runs each positive script with antecedent satisfiability checks. The evidence depends on the compiler, target layout, optimizer, SAW memory semantics, solver and stated input domains. It does not establish all caller invariants, allocation behavior, unbounded parsing or server acceptance.
