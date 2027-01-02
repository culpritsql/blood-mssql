# Symbolic value contracts

These postconditions execute unmodified Blood LLVM functions from [the codec](../../tds/codec/) through the [local symbolic verifier](../../verification/llvm/README.md). Each contract binds the named primary definition and its dependencies. The expected result comes from a separate specification in Cryptol. Each companion negative run alters one expected result and must fail its first proof with a counterexample to a literal equality postcondition.

## Descriptor construction

The following five contracts each have one symbolic goal. Names link to the specifications. Scalar result discriminants, data encodings and field offsets describe the pinned Blood layout on the tested little-endian 64-bit target.

| Function | Inputs and observations | Wrong expectation |
| --- | --- | --- |
| [varchar_encoding](../../verification/llvm/tds.varchar_encoding.saw) | Every 32-bit collation word and every sort ID. Compare all 2⁴⁰ combinations against 197 locale assignments, 106 SQL sort IDs, UTF-8 precedence and the Unsupported error tag. | Change the Korean CP949 sort from 201 to 202. |
| [fixed_type](../../verification/llvm/tds.fixed_type.saw) | All 27 SQL type discriminators, both payload bytes, every tag and every 16-bit width. Compare both packed return registers including the widened width, absent collation, CLR flag and fixed format. | Use the nullable format. |
| [rowversion_type](../../verification/llvm/tds.rowversion_type.saw) | Every SQL type and format discriminator with arbitrary type payload, optional collation, fixed CLR flag, tag and 32-bit width. Require binary of width eight, preserve every other field and change the encoding to RowVersion. Otherwise require a Protocol error. | Retain ordinary binary encoding. |
| [scaled_type](../../verification/llvm/tds.scaled_type.saw) | Every tag at each legal scale. Check the descriptor of TIME, DATETIME2 or DATETIMEOFFSET, or the Unsupported error tag. | Omit the offset bytes. |
| [rpc_type](../../verification/llvm/tds.rpc_type.saw) | All 27 SQL type discriminators with arbitrary payload bytes, including invalid precision and scale, and every 64-bit byte count. Check every descriptor byte for the supported types, explicit refusal of the four result-only types and precedence of size errors. | Require MAX for exactly 8,000 bytes. |

Input bytes in inactive union fields are symbolic too. Some combinations are unreachable through a current caller. A negative case operating on a helper in isolation is evidence about its postcondition, without implying reachability of that specific example from a SQL request.

## Physical types and collations

The [shared collation specification](../../verification/llvm/collation.saw) enumerates pages separately from the Blood selector. Each of these twelve contracts has one positive and one deliberately altered postcondition. The public methods execute the compiled dependencies that derive their results.

| Contract | Inputs and observations | Wrong expectation |
| --- | --- | --- |
| [ColumnDescriptor.column_type](../../verification/llvm/tds.ColumnDescriptor.column_type.saw) | All 256 octets with only the tag initialized. Compare the ordinal for 37 physical types or the absent mapping. | Exchange VARCHAR and BINARY. |
| [Collation.from_bytes](../../verification/llvm/tds.Collation.from_bytes.saw) and [Collation.bytes](../../verification/llvm/tds.Collation.bytes.saw) | All five input bytes and all 32-bit info and 8-bit sort combinations in the reverse direction. Check both fields and the packed array. | Reverse byte order or move the sort ID to the low byte. |
| [collation_locale](../../verification/llvm/tds.collation_locale.saw) and [Collation.lcid](../../verification/llvm/tds.Collation.lcid.saw) | Extract the low 20 bits of every info word. | Discard the Windows sort nibble. |
| [Collation.flags](../../verification/llvm/tds.Collation.flags.saw), [Collation.version](../../verification/llvm/tds.Collation.version.saw) and [Collation.utf8](../../verification/llvm/tds.Collation.utf8.saw) | Every info word and sort ID, including unrecognized versions and reserved flags. | Shift the flag byte, truncate the version or inspect the wrong bit. |
| [text_encoding](../../verification/llvm/tds.text_encoding.saw) | All tag and collation combinations. The three national tags choose UTF-16LE. The other inputs at this private boundary use the VARCHAR selector. Callers restrict the actual text tags. | Substitute TEXT for NTEXT. |
| [text_code_page](../../verification/llvm/tds.text_code_page.saw) | Each of 20 data encodings. Require the exact page number or Value on binary and rowversion. | Reject UTF-16LE. |
| [Collation.varchar_code_page](../../verification/llvm/tds.Collation.varchar_code_page.saw) | All 2⁴⁰ collation encodings. Compare the page number or Unsupported result. | Ignore the SQL sort byte. |
| [ColumnDescriptor.code_page](../../verification/llvm/tds.ColumnDescriptor.code_page.saw) | Every tag, optional collation discriminator and five bytes, including arbitrary inactive bytes. Observe the page, absence for other storage or Value or Unsupported failure. | Return UTF-8 for national text. |

These are encoding decisions. They do not prove a specific SQL Server installation emits every admitted combination. The [catalog and character evidence](extended-types.md) distinguishes server observations, code-page tables and rejection behavior.

## Cursor and payload

The [reader setup](../../verification/llvm/readers.saw) allocates precisely the declared number of read-only input bytes. A symbolic memory array supplies arbitrary contents. The initial cursor ranges from zero to the declared length, inclusive, and the length ranges from zero through 16 MiB. No alignment, successful decoding or minimum remaining length is assumed. The postcondition checks the original base and length and the exact final cursor. Failure checks the result discriminant and Protocol error class. Success compares all active output fields. Only in-bounds parts of the expected symbolic input are used to determine results.

| Function | Goals | Additional domain and result | Wrong expectation |
| --- | ---: | --- | --- |
| [read_guid](../../verification/llvm/tds.read_guid.saw) | 1 | All 128 bits and every truncation. Compare both UUID limbs with explicit byte positions. On truncation the cursor advances by 0, 4, 6 or 8 bytes. | Swap the two bytes of the second GUID field. |
| [read_date](../../verification/llvm/tds.read_date.saw) | 1 | An atomic three-byte read produces the unsigned little-endian day ordinal. | Read it in big-endian order. |
| [read_decimal](../../verification/llvm/tds.read_decimal.saw) | 1 | Every legal precision and scale, all width and sign octets and both coefficient limbs. Width must fit the precision. The sign and each successful four- or eight-byte integer read advance the cursor. | Lose the negative sign. |
| [read_time](../../verification/llvm/tds.read_time.saw) | 9 | One partition per scale 0–7 and one for the remaining scale octets. Invalid scales and short fields leave the cursor unchanged. A complete field advances even if it encodes midnight of the next day or later. Compare 100 ns ticks. | Multiply by ten times the correct conversion factor. |

The date and decimal readers return raw values. The separate scalar validator applies calendar, coefficient and negative-zero rules. The reader contracts use the [shared SAW reader setup](../../verification/llvm/readers.saw) with What4 and Z3. Symbolic array models may print as opaque in a counterexample. The checked failure concerns the postcondition even where SAW cannot display the entire model.

After validating the scale, the TIME reader takes the complete three-, four- or five-byte field. It loads the low 24 or 32 bits and includes a fifth octet in bits 32–39 only for a five-byte field. Even using the largest factor with a full five-byte payload, `(2^40 − 1) × 10^7 = 10,995,116,277,750,000,000` fits in a 64-bit unsigned integer. The [integer proof](../../verification/smt/time.smt2) shows the product bound and equivalence of the old ordinal limit and the new tick limit for all legal scales. The reader uses the existing aggregate normalization profile because the original one-iteration instruction combiner did not converge. Its abstract postconditions and the [time writer](../../verification/llvm/tds.push_time.saw) postconditions stay the same.

## Extended values and bulk

These six functions each have one goal. The checks concern the branch decisions and exact results of the compiled helpers. The [wire fixtures](extended-types.md) and [bulk matrices](bulk-format.md) separately exercise their callers.

| Function | Inputs and observations | Wrong expectation |
| --- | --- | --- |
| [uses_plp](../../verification/llvm/tds.uses_plp.saw) | All 27 logical types and all 32-bit widths. Only the type and width are initialized. XML, UDT and JSON always use PLP. Text and binary need the MAX marker. | Treat IMAGE as UDT. |
| [check_legacy_length](../../verification/llvm/tds.check_legacy_length.saw) | Every pair of 32-bit length and capacity. A field exceeding its declaration is a Protocol error, even if it also exceeds the 16 MiB ceiling. A valid but over-budget length is a Limit error. | Report Limit for both. |
| [check_variant_length](../../verification/llvm/tds.check_variant_length.saw) | Every pair of 32-bit length and capacity. Compare against the smaller of the statement capacity and 8,009 bytes, including the zero-length NULL case. | Lower the protocol ceiling by one byte. |
| [variant_property_count](../../verification/llvm/tds.variant_property_count.saw) | All 256 tag bytes. Distinguish the four accepted property counts, forbidden nesting and unrecognized base types. | Omit the five collation bytes on text. |
| [cell_end](../../verification/llvm/tds.cell_end.saw) | Every pair of 64-bit starting length and additional charge. A 65-bit sum determines admission, successful end offset or Limit, including machine-word overflow cases. | Reject a row that exactly fits. |
| [page_entry](../../verification/llvm/tds.page_entry.saw) | All 256 low-byte positions and every possible row of length zero or 1,024. Decode exactly four ASCII hex digits or return zero for an empty row or any invalid digit. | Rotate the result by eight bits. |

The page lookup uses the standard library's compiled nibble table, checked against separate numeric ASCII ranges. The [generator](../../verification/collations/README.md) produces only the two stated lengths. The proof covers all data of those lengths, including malformed rows. The [domain tests](../../tds/codec/double_byte_domains_tests.blood) check which rows and mappings the actual encoder and decoder select.

## Scalar dispatch and writing

The [scalar setup](../../verification/llvm/scalars.saw) applies the same reader bounds to type metadata and scalar payloads. The raw and checked value readers cover every logical type, all values of the width argument and arbitrary bytes after the type discriminator. The outer decoder owns NULL and width-prefix dispatch. The raw clock specification uses index zero only for unobserved bytes of a short span. The cursor and every observable value use the original position.

| Function | Goals | Additional domain and result | Wrong expectation |
| --- | ---: | --- | --- |
| [read_scaled_type](../../verification/llvm/tds.read_scaled_type.saw) | 1 | Every physical tag and scale octet, including absent scales. Reject malformed scales before unrecognized tags. Check all 16 descriptor bytes on success. | Use three clock bytes for scale 3. |
| [read_decimal_type](../../verification/llvm/tds.read_decimal_type.saw) | 1 | All tag, capacity, precision and scale octets, plus every cut through the three metadata bytes. A wider capacity is legal. The surrounding dispatch selects the physical tag. | Disallow precision 38. |
| [nullable_width](../../verification/llvm/tds.nullable_width.saw) | 1 | Every logical type, 32-bit declared width and count byte. Missing input leaves the cursor fixed. A present byte is consumed even on a mismatch. A zero count, an exact width or a decimal is accepted. | Move the decimal exception to DATE. |
| [read_constrained_scalar](../../verification/llvm/tds.read_constrained_scalar.saw) | 34 | Read nine scalar families that require a range check. Preserve all IEEE bit patterns, decimal signs and limb lengths, and raw clock and calendar fields. Reject all 18 other types without advancing. | Multiply decoded units by ten. |
| [checked_scalar](../../verification/llvm/tds.checked_scalar.saw) | 86 | Read and validate all 17 scalar forms. Check BIT at its byte and decode integers, money and GUIDs directly. Reject all ten non-scalar types. Check the cursor even on malformed BIT, invalid dates, local-time overflow, non-finite floats, invalid precision, excess coefficient and negative zero. Check all active payload fields on success. | Reverse the two 32-bit MONEY words. |
| [read_scalar_into](../../verification/llvm/tds.read_scalar_into.saw) | 16 | Replace an occupied cell for all 13 fixed-width scalar forms. Retain the old heap allocation on integer and money truncation, invalid BIT and the shared rejection cases below. | Leave the cursor before an invalid BIT, or set the old length to capacity. |
| [read_structured_scalar](../../verification/llvm/tds.read_structured_scalar.saw) | 11 | Replace GUID, REAL, FLOAT, DATE, SMALLDATETIME and DATETIME. Preserve heap storage on GUID truncation, nonfinite floats, all scale-seven modern clock failures and the shared rejections below. | Charge six bytes after all eight leading GUID bytes, or set the old length to capacity. |
| [scalar_type](../../verification/llvm/tds.scalar_type.saw) | 74 | Infer the exact SQL discriminator and both payload bytes for a valid scalar. Reject every invalid scalar, typed NULL and non-scalar with Value. | Emit the Value discriminator without translating it to SqlType. |
| [take_previous_field](../../verification/llvm/tds.take_previous_field.saw) | 3 | All SQL kinds and payloads. Transfer the interior 32-byte value, preserve both neighbors and leave the exact typed NULL. Transfer a real vector pointer without reading its backing storage. Every absent index yields a typed NULL without accessing the row. | Return the left neighbor. |
| [valid_scalar](../../verification/llvm/tds.valid_scalar.saw) | 74 | Every Value tag. Cover all temporal components and scales, money values, floating-point bits, decimal precisions, scales, signs and coefficient limbs. The remaining tags need no scalar-level check. | Drop the last permitted DATETIME day. |
| [push_time](../../verification/llvm/tds.push_time.saw) | 8 | Every 64-bit tick count at each legal scale. Check the low three, four or five bytes of the scaled quotient. | Advance by one second. |
| [push_guid](../../verification/llvm/tds.push_guid.saw) | 1 | Every UUID. Check the individual byte permutations in the first limb and exact order of the last eight bytes. | Preserve network order for the first limb. |
| [push_decimal](../../verification/llvm/tds.push_decimal.saw) | 4 | Every pair of 64-bit limbs, sign, precision and scale. Check the wire sign and the low 4, 8, 12 or 16 bytes of the coefficient. | Force a positive sign. |
| [push_scalar](../../verification/llvm/tds.push_scalar.saw) | 42 | Every Value tag. Compare fixed-width payloads, IEEE floating bits, decimal, UUID, all legal clock scales and both legacy formats. Non-scalar choices return Value without changing any destination byte. | Reverse the two 32-bit MONEY words. |

The [shared validation cases](../../verification/llvm/validation.saw) supply the same Value domain to `valid_scalar`, `scalar_type` and the scalar branch of `variant_parameter_type`. Each proof executes its own compiled function. The remaining tag-only partition deliberately leaves payloads uninitialized. This checks that the classification of those tags does not depend on extra fields.

The assignment proofs start with an integer, money value or GUID. Every fixed-width case checks the cursor and active fields on success, and all 32 bytes of the old cell on failure. Separate rejection cases start with a private binary, IMAGE or UDT allocation through 16 MiB. They check its address, length, capacity and every byte including spare storage. These include unsupported data types, invalid clock scales, all malformed decimal prefixes and nine-byte negative zero. Successful replacement of heap storage lies outside this claim.

The [occupied-cell tests](../../tds/codec/scalar_assignment_tests.blood) pass every incomplete GUID and each incomplete 5-, 9-, 13- or 17-byte decimal through the assignment path. A partial component must preserve the prior text, leave the cursor after the last complete component and report the correct Protocol error. The GUID and decimal controls change a component width. A third control admits a one-tick remainder on a coarser [time grid](../../tds/codec/clock_tests.blood).

The [checked reader](../../tds/codec/scalar.blood) starts with a typed NULL and asks the same scalar decoder used by retained rows to replace it. The fixed selectors determine the integer, floating-point and money widths before symbolic execution. Each check inspects exactly that many payload bytes on success. A failure can place a diagnostic address where the value would have been. Truncation, the success tag and cursor progress remain symbolic in every width case.

The constrained reader checks five fixed-width families, one rejection domain, a symbolic decimal and 27 modern clock cases. The checked reader retains all 14 fixed-field and rejection checks. Validation checks complete decimals at precision 1 and 26 individually, then in 18 adjacent pairs covering the other 36 legal precisions. One complement handles every malformed prefix and invalid precision. Scale, sign, width and both coefficient limbs remain subject to the wire rules. The 51 checked clock classes comprise three invalid-scale checks and two complementary cases at every legal scale for each of TIME, DATETIME2 and DATETIMEOFFSET. One case has a legal clock and all required component bytes. Its complement covers both out-of-range clocks and truncations. Calendar days and offset words remain unrestricted.

The shared [clock identity](../../verification/llvm/scalars.saw) quantifies over unbounded integers. At each scale the positive factor times the positive unit limit equals one day. Every admitted count gives a product below one day, representable in 64 bits and divisible by the factor. The compiled checks include both bounds and divisibility in the expected outcome. They assume neither on entry. The [independent arithmetic model](../../verification/smt/time.smt2) uses a separate factor table.

The [constrained reader](../../verification/llvm/tds.read_constrained_scalar.saw) has one registered selection proof. It checks that unsupported tags are exactly the complement of the nine accepted families within the 27 legal type tags. It compares all 24 completed clock selections with the three required wire tags crossed with scales zero through seven. For every discriminator byte it checks exactly one occurrence of each fixed scalar and each invalid-scale selector in their respective groups. The [checked reader](../../verification/llvm/tds.checked_scalar.saw) adds twelve group proofs and the [variant reader](../../verification/llvm/tds.read_variant_data.saw) adds five. The [transcript checker](../../tools/llvm/transcript.blood) requires the correct label and a valid proof after all compiled checks in each group. These 18 verdicts are separate from the LLVM goal count.

The raw and checked readers use the same [LLVM normalization](../../tools/llvm/extract.blood). After inlining and scalarizing aggregates, jump threading, value numbering and control-flow simplification remove dead branches before symbolic execution. The evidence assumes LLVM preserves defined behavior through those passes. SAW proves postconditions on the normalized module. It provides no independent compiler equivalence proof.

* For every possible tag or precision byte the completed selectors must hit each assigned value once and every other value zero times. The checked reader includes BIT in its fixed group. The variant reader checks BIT separately. The variant reader checks 19 adjacent precision pairs. Its first decimal group covers six precisions and the other four cover eight each. The checked reader has two groups of thirteen and a group of twelve. Its complement check covers malformed prefixes and invalid precisions.
* Each clock verdict also checks the registered scale, both presence cases for each of the three temporal layouts, and the integer identity. The variant reader pairs scales zero and seven, one and six, two and five, three and four. Each joint verdict requires both identities for every integer input. The final checked reader group also covers all three invalid-scale selectors.

The [precision selector](../../verification/llvm/scalars.saw) takes a fresh one-bit choice for each pair. The exact-once proof counts both choices after the LLVM check succeeds. Across the reader groups the eligibility proofs compare the shared length predicate for every 64-bit length with a sign plus one to four 32-bit limbs, capped at 5, 9, 13 or 17 bytes. Both sides of the precision transitions at 10, 20 and 29 participate. The raw and checked readers compare complete-prefix admission for all signs and remaining lengths and exhibit a complete payload at each maximum width. The variant checks cover both DECIMALN and NUMERICN and every scale through the selected precision. These checks are part of the same required partition verdicts. The solver receives no eligibility theorem as an assumption.

The [offset model](../../verification/smt/clock_offset.smt2) considers every 16-bit wire offset and every 32-bit day for a time below one day. It proves that signed minute arithmetic fits in 64 bits and agrees with the earlier unsigned, biased representation at both calendar boundaries. Separate controls expose zero extension of a negative offset and exclusion of the legal lower endpoint.

The [compiled offset validator](../../verification/llvm/tds.valid_offset_time.saw) checks all days, ticks and offsets at each scale from 0 to 7, then all other scale codes together. A legal displacement can move a time across at most one midnight. The nine direct checks use the previous, same or next day accordingly. A separate required law equates this calendar decision to the absolute count of 100 ns ticks for every input within the day, time and offset bounds. Neither the displacement nor the legal scale is a caller precondition. The altered contract excludes the upper endpoint of +840 minutes.

The writer contracts start with a private, initialized allocation of up to 16 MiB. Its used prefix, capacity and contents are arbitrary, with space for the projected append. Postconditions cover the backing pointer, capacity, exact used length and the entire allocation, including bytes on either side of the append. These checks cover serialization after reserving space. They leave growth, copy-on-write and allocation failure outside the proof. Time writers assume legal scales and BIT uses a canonical boolean. Some inputs, including out-of-range days, fractional ticks and non-finite floats, are deliberately broader than the public writer admits. Only the projected wire bytes are claimed for them. The [arithmetic checks](../../verification/smt/time.smt2) establish why valid clocks fit exactly.

## SQL_VARIANT

The base reader reads the physical tag and property count together
when both bytes are present. A lone tag advances the cursor by one
and reports a truncated byte, even if the tag would be unsupported.
Only a complete header can select a fixed descriptor or a property
reader. The DECIMAL and NUMERIC property bytes advance separately.
The partition law assigns each tag and
remaining length to one case, with a truncated DECIMAL pair and an INT
header as witnesses. Both cases check cursor progress even on failure.

The [independent base layouts](../../verification/llvm/variants.saw) assign the 24 admitted physical tags to 19 logical kinds. Invalid, nested and unsupported forms remain in the input domain. The [wire fixtures](../../tds/codec/variant_tests.blood) exercise complete instances.

| Function | Goals | Additional domain and result | Wrong expectation |
| --- | ---: | --- | --- |
| [variant_properties](../../verification/llvm/tds.variant_properties.saw) | 1 | Every tag byte. Check the property count and parser selection, all sixteen descriptor bytes for resolved scalars, and the error for nested or unsupported bases. | Route binary metadata to the decimal parser. |
| [take_variant_box](../../verification/llvm/tds.take_variant_box.saw) | 2 | Transfer any nonzero tagged handle unchanged. Scalar tags 0–7 yield no box. Require a VARIANT NULL in the selected slot, unchanged neighbors and row descriptor. Every absent index returns no box. | Lose the handle or use a UDT placeholder. |
| [take_variant_storage](../../verification/llvm/tds.take_variant_storage.saw) | 2 | A taken handle survives unchanged with empty storage. Scalar tags 0–7 and absent indices return neither a box nor storage. Check the same row and neighbor guarantees. | Return one byte of storage or use a UDT placeholder. |
| [variant_storage](../../verification/llvm/tds.variant_storage.saw) | 1 | Every tag, 16-bit capacity, optional collation and all five collation bytes. Compare the exact descriptor or Protocol or Unsupported failure. The caller selects the six actual storage tags. | Lower the 8,000-byte limit by one. |
| [read_variant_base](../../verification/llvm/tds.read_variant_base.saw) | 2 | All reader states, tag and count combinations and property bytes. Verify all 16 output bytes on success. A width or five-byte collation is atomic. Decimal property bytes advance separately. | Leave the cursor before a precision byte if the following scale is absent. |
| [read_variant](../../verification/llvm/tds.read_variant.saw) | 6 | All outer lengths, capacities and reader states for NULL, incomplete and oversized bodies, invalid base metadata and rejected payload widths. Preserve the exact outer cursor and distinguish Protocol from Unsupported without accessing the previous value. | Return UDT as the type of the NULL. |
| [read_variant_data](../../verification/llvm/tds.read_variant_data.saw) | 84 | Every scalar base at all lengths. For national text, check empty, one or two UTF-16 units and every fitting odd length. Both text policies must give the exact cursor, active fields and Protocol failures. | Admit 2 as a BIT. Separately flip the low bit of the first UTF-8 byte. |
| [variant_parameter_type](../../verification/llvm/tds.variant_parameter_type.saw) | 76 | Two storage and extraneous-property cases plus the 74 scalar cases. Compare all descriptor bytes and distinguish Value from Unsupported. The storage branch classifies metadata before payload validation. | Treat collation integer one as the raw marker. |
| [variant_payload_bytes](../../verification/llvm/tds.variant_payload_bytes.saw) | 11 | Non-data widths, every Value discriminator, binary lengths, UTF-8 lengths, type mismatches and the early text expansion limit. For Windows-1252 and UTF-16LE check one Unicode scalar at every capacity in both string layouts. | Reject a value exactly at capacity or reject U+0081. |
| [variant_instance](../../verification/llvm/tds.variant_instance.saw) | 1 | Empty Box with arbitrary tag, width and optional collation fails before dereferencing the handle. | Return Protocol instead of Value. |
| [plan_variant](../../verification/llvm/tds.plan_variant.saw) | 1 | The same empty-handle rejection through the RPC planner. | Return Protocol instead of Value. |
| [push_variant_properties](../../verification/llvm/tds.push_variant_properties.saw) | 4 | Every descriptor kind and format, with arbitrary tag, width, scale, precision and optional collation. Write only the selected properties, including the low width word. | Advance one byte too far. |
| [push_variant_header](../../verification/llvm/tds.push_variant_header.saw) | 4 | The same domain with arbitrary instance length and property count. Require the exact tag and supplied count before the properties. | Omit both leading bytes from the final length. |
| [push_variant_data](../../verification/llvm/tds.push_variant_data.saw) | 60 | All 42 [shared scalar cases](../../verification/llvm/scalar_writers.saw) with the rejection case restricted to unhandled tags. Additional cases cover binary, UTF-8, inline text, rejected metadata and one scalar in each string layout for Windows-1252 and UTF-16LE. | Leave the last binary byte unwritten or encode U+20AC as a question mark. |
| [observe_variant_properties](../../verification/llvm/tds.observe_variant_properties.saw) | 1 | For a collated base compare any logical output byte after the real property writer. | Read the preceding byte instead of the sort ID. |
| [observe_variant_header](../../verification/llvm/tds.observe_variant_header.saw) | 1 | For a collated base compare any logical output byte after the real header writer. | Substitute the property count for the base tag. |
| [observe_variant_data](../../verification/llvm/tds.observe_variant_data.saw) | 3 | Any byte after appending inline UTF-8, including empty input, or one ASCII scalar in either layout under Windows-1252. Return a sentinel outside the used extent. | Clear the final byte of a nonempty payload. |

The header and property writers use the same no-growth setup as the scalar writers. For scalar and uncollated branches, direct postconditions compare the entire allocation. The five-byte collation copy passes through a stack array. SAW could not recover the complete symbolic destination array after that copy. The direct contracts therefore compare the full contents of a 20-byte allocation at every fitting cursor and check pointer, capacity, final length and return status for arbitrary fitting buffers up to 16 MiB.

The [staged observers](../../verification/llvm/reachable_tds.blood) call each production writer directly and read a symbolic index through `Bytes.view_of()`. For every 64-bit index they return the expected byte in the complete used prefix or 256 outside it. This covers prior bytes, tag, count, collation, width and inline UTF-8 payload at every fitting offset. Bytes beyond the logical end of arbitrary collated headers and inline text destinations remain unobserved.

For the payload writer, owned binary and UTF-8 inputs have equal length and capacity from zero to 8,000. The bytes are arbitrary. UTF-8 here means byte preservation on the selected copy path. Inline strings use 0 to 23 bytes and a length marker. The direct inline proof checks all bytes of a 32-byte destination at every fitting cursor and the descriptor on every fitting allocation through 16 MiB. Missing collation and unsupported narrow collation leave the buffer unchanged.

The Windows-1252 length check starts with one scalar in canonical UTF-8. Its [independent index](../../verification/llvm/single_bytes.saw) supplies the high-byte mappings. ASCII, including NUL, and every mapped scalar occupy exactly one byte at any positive width. A zero width or unrepresentable scalar requires a Value error. A separate [partition check](../../verification/llvm/readers.saw) covers both inline and external storage for one to three UTF-8 bytes and for four bytes.

The corresponding CHAR and VARCHAR writes use SQL sort 52. For non-ASCII input the writer must append the exact mapped byte or return a Value error. Every unaffected byte, the allocation pointer, capacity and final length are checked on initialized, fitting buffers through 16 MiB. ASCII takes the copy path. The direct check compares all 32 destination bytes at every fitting cursor. The staged observer checks the descriptor and every logical byte through 16 MiB, leaving spare bytes outside that check. The writer partition separates ASCII from the other three UTF-8 widths. These Windows-1252 checks cover one scalar at a time.

For NCHAR and NVARCHAR, the size contract checks every 32-bit byte capacity.
One scalar in the Basic Multilingual Plane needs two bytes and a supplementary
scalar needs four. Insufficient capacity must return Value. The writer accepts
both physical tags with any five supplied collation bytes. The
[scalar reference](../../verification/llvm/readers.saw) constructs the UTF-8
input and independently computes the UTF-16LE result, including surrogate
order. The proof compares an arbitrary byte of the entire initialized
allocation through 16 MiB and checks its pointer, capacity and new length.
Both checks cover inline and external input. The metadata contract separately
rejects odd declared widths and the raw collation on binding.

The outer reader checks the length prefix before committing the full body. A truncated prefix advances no bytes, an invalid length or incomplete body advances four, and an admitted body is consumed even if the bounded inner reader rejects its descriptor or its width. Both text policies are included.

The data reader has one all-descriptor width check, one BIT check at every length and 19 DECIMAL checks with two symbolic precision choices per check. Both physical decimal tags, every legal scale and all payloads are included, covering narrower encodings, sign, every limb and rejection of negative zero. The [shared scalar projections](../../verification/llvm/scalars.saw) add twelve fixed-width cases and 48 clock cases. These use exact metadata widths and arbitrary physical tag bytes. Each clock scale has a complete and a malformed partition. The same eight arithmetic lemmas run for both checked readers. Five groups distribute the 38 precisions without overlap. Four groups each cover two clock scales. The last covers the other fixed-width payloads.

For NCHAR and NVARCHAR, the data reader receives the remaining payload and an even width of at most 8,000 bytes. It consumes all admitted bytes before reporting Protocol on odd lengths or unpaired surrogates. The one- and two-unit checks compare the complete inline UTF-8 representation against the [shared scalar oracle](../../verification/llvm/response.saw), including valid surrogate pairs. The empty case checks the text tag and zero length and capacity. Neither the physical tag nor the collation is readable during these checks. The [UTF-16 reader profile](../../tools/llvm/utf16_reader.blood) shares the checked conversion with [diagnostics](symbolic-response.md). Longer even payloads, narrow text, binary conversion and publication of the resulting box remain outside this proof.

A complete binary or Windows-1252 base has no invalid byte sequence. The reader
checks the entire field and the base width before taking a previous value.
The [storage selector](symbolic-data.md#retained-binary-storage) limits retained
capacity to 8,000 bytes. Other bases must decode successfully before replacement.
Every successful result carries the current tag, width and collation.

The [replacement tests](../../tds/response/stream/variant_storage_tests.blood)
exercise retained aliases, moved values, empty handles, truncation, malformed
payloads and the code-page policy. Native counters check an existing scalar box
and a binary to Windows-1252 to binary transfer with sufficient capacity.
The compiled checks treat the tagged handle as an opaque word. They cover its
transfer and the empty-box branch, where bit zero is set. Reading the live
pointee, allocating a new box or writing through a tagged address remains outside
the compiled contracts.

## Trust boundary

The registry assigns 660 positive symbolic checks and 66 deliberately false postconditions to the 56 production functions and three staged observers linked from this page. The [PLP](plp.md), [column metadata](symbolic-metadata.md) and [parameter](symbolic-parameters.md) contracts are counted separately. The evidence depends on the specified representation, emitted LLVM and its ordinary optimization passes, SAW's LLVM semantics, the symbolic memory setup and the solver. A proof does not establish correct source lowering, all call-site invariants, allocation behavior in the surrounding application or the behavior of SQL Server. [Finite domains and model checks](values.md) exercise more of the wire path and the server lab supplies separate evidence about actual exchanges.
