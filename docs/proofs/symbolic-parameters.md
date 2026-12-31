# Compiled parameter and column value contracts

[Symbolic values](symbolic-values.md) · [Column metadata](symbolic-metadata.md) · [PLP frames](plp.md) · [Verification workflow](../../verification/llvm/README.md)

An RPC parameter carries a physical type descriptor, a checked cell and a charge for the complete argument body. The caller retains the value. The [parameter writer](../../tds/codec/parameter.blood) emits the type and the [shared cell writer](../../tds/codec/declared_value.blood) emits length, data and any terminator. The borrowed statement and declaration strings use the same length and terminator routines. A plan no longer owns a separately allocated header.

The direct contracts run the compiled functions. The [cell reference](../../verification/llvm/cells.saw) distinguishes the physical layout from the nominal SQL type used by bulk transfer. The [parameter reference](../../verification/llvm/cell_plans.saw) computes charges from the [RPC type mapping](../../verification/llvm/rpc_layout.saw) and [TYPE_INFO widths](../../verification/llvm/declarations.saw). The oracle checks active fields only, apart from the two raw copy contracts below. Failed operations compare error categories. Diagnostic text is outside their scope.

## Planning

| Subject | Checks | Quantified inputs and observations | Rejected expectation |
| --- | ---: | --- | --- |
| [data_framing](../../verification/llvm/tds.data_framing.saw) | 1 | Either PLP flag and every 64-bit length. Overheads are two, twelve and sixteen bytes. | Charge an empty PLP field only for its total. |
| [scalar_cell](../../verification/llvm/tds.scalar_cell.saw) | 1 | All 32-bit physical widths and 22 formats. A fixed scalar omits the length byte. | Omit the prefix for nullable scalars. |
| [variant_cell](../../verification/llvm/tds.variant_cell.saw) | 1 | Copy all 32 instance bytes and set the option tag. Any initialized instance whose unsigned length plus four fits in 64 bits. | Charge a two-byte prefix. |
| [data_cell](../../verification/llvm/tds.data_cell.saw) | 17 | Vary destination, physical width and fixed CLR flag. Check binary families, text, XML, JSON, VECTOR and mismatched tags. | Reject oversized XML as a type error. |
| [parameter_layout](../../verification/llvm/tds.parameter_layout.saw) | 1 | Copy a 56-byte cell and a 16-byte descriptor. All valid descriptor discriminants and initialized bytes with a nonoverflowing charge. | Add a spurious byte to the total. |
| [variable_parameter](../../verification/llvm/tds.variable_parameter.saw) | 1 | All 64-bit counts for NVARCHAR, VARBINARY, XML, JSON and VECTOR. Check the message limit, physical type and framing, including the 8,000-byte short limit for NVARCHAR and VARBINARY. | Select MAX at exactly 8,000 bytes. |
| [plan_text_parameter](../../verification/llvm/tds.plan_text_parameter.saw) | 10 | Every single scalar in both string layouts, empty and every oversized external length. Include U+0000 at this layer. | Count UTF-16 units as bytes. |
| [plan_parameter](../../verification/llvm/tds.plan_parameter.saw) | 72 | Infer the complete plan or classify validation, ownership and size failures for the cases below. | Classify unsupported typed NULLs as invalid values. |
| [column_value_bytes](../../verification/llvm/tds.column_value_bytes.saw) | 93 | Project the charged size through the declared-column planner. Cover mismatches, fixed and nullable scalars, variable storage and all typed NULLs. | Refuse the nullable representation of NULL. |

The raw copy contracts check the representation across a call. A well-formed SQL_VARIANT can have at most 8,009 bytes. The representable no-overflow range of the helper is much larger. These checks do not certify every raw instance as a valid SQL value.

For non-NULL variable values the independent framing calculation is

```text
short                  n + 2
PLP empty                 12
PLP nonempty           n + 16
```

A declared column can reject an overlong short value, including any nonmatching fixed CLR width at its physical binary layout. A PLP cell must fit the 16 MiB budget including its framing. RPC variable parameters first bound the data alone and include all framing in the charge passed to [parameter_end](../../verification/llvm/tds.parameter_end.saw). The [argument check](../../verification/llvm/tds.argument_end.saw) also accounts for the generated name and status byte.

### Exact partitions

Both planners use the [same scalar inputs](../../verification/llvm/validation.saw) restricted to eligible non-NULL kinds. Eight checks cover legacy dates, DATE, money, both floating-point widths and the remaining eligible tags. TIME, DATETIME2 and DATETIMEOFFSET each have eight legal scales and an invalid-scale check. The observer compares each scale and checks signed minute offsets at the calendar boundaries. A tag-only decision can leave the rest of the allocation uninitialized.

For DECIMAL, both planners vary the full precision byte, scale, sign and both coefficient limbs. The column planner uses 38 individual precisions and one malformed case. The RPC planner tests 1 and 38 individually. It supplies one unconstrained bit per adjacent pair from (2, 3) through (36, 37), then checks all malformed precisions. This gives 21 DECIMAL checks and 56 scalar checks for RPC.

The other 16 RPC checks cover the following inputs.

- One typed NULL case spans all 27 SQL discriminants and both type payload bytes. One binary case covers lengths below 2⁶³. Two rejection cases cover result-only values and empty SQL_VARIANT handles.
- Six cases cover NVARCHAR and XML. In both inline and external storage one symbolic width covers canonical UTF-8 lengths one through three and a separate case covers length four. The two remaining cases check the null-pointer empty representation and each external length above 25,165,824 and below 2⁶³. Excessive inputs must fail before reading any character.
- JSON uses one case for every inline length through 23 bytes and every external length below 2⁶³. The RPC charges UTF-8 bytes directly. One VECTOR case rejects counts of zero or above 1,998 through 2⁶¹ − 1 without reading elements. Four cases check every float32 bit pattern in vectors of length one through four. Accepted plans check the absent variant marker, payload count, charge, total size and complete descriptor.

The transcript requires eight independent selection proofs for the RPC groups. They check the sampled vector dimensions and invalid count predicate, character layouts, text and unsupported tags, the fixed and floating-point lists, each clock family and its scale split, and both DECIMAL ranges. Each precision selector supplies both possible values to an exact-once check over all precision bytes after its LLVM proof succeeds. The selector verdicts add no LLVM goals and make no claim about vector payloads of lengths 5 through 1,998.

The other 19 column checks cover typed NULLs, empty variant handles and the 17 [data cases](../../verification/llvm/cell_payload.saw). Direct data checks can vary the nominal destination independently. The public column path uses the type and encoding in the physical descriptor.

- Binary, IMAGE and UDT lengths span zero through 2⁶³ − 1. UTF-8 checks include JSON, all inline lengths through 23 bytes and the same external range. A work guard rejects a string longer than three times the available conversion budget before the PLP aggregate check.
- The eight UTF-16 cases cover individual Unicode scalars, including supplementary pairs, for character types, XML and JSON. Oversized XML also checks the precedence of a destination mismatch over the outer byte guard. A separate tag mismatch leaves the payload uninitialized.
- One VECTOR case varies the supplied count through 2⁶¹ − 1 against a different two-byte declared count. Four matching cases check finite values and the charge for one through four words. The [native type proofs](native-types.md) cover the element loops separately and distinguish raw descriptor fields from public constructor bounds.

## Emission

| Subject | Checks | Scope | Rejected expectation |
| --- | ---: | --- | --- |
| [push_column_value](../../verification/llvm/tds.push_column_value.saw) | 20 | Invoke planning and emission together. Check complete binary, UTF-8, single-scalar Unicode, XML, empty and NULL representations. Verify atomicity for the rejection domains below. | Move a MAX binary body one byte later. |
| [write_planned_text](../../verification/llvm/tds.write_planned_text.saw) | 9 | Emit an empty borrowed string or one Unicode scalar in either layout from its admitted short plan. | Substitute units for bytes in the emitted length. |
| [write_planned_parameter](../../verification/llvm/tds.write_planned_parameter.saw) | 25 | Emit typed NULLs, binary, text, XML, JSON and a three-element VECTOR from their plans. Include the type, length, payload and any PLP terminator. | Start the MAX binary body one byte early. |

The [writer reference](../../verification/llvm/cell_writers.saw) assumes a private, initialized destination allocation of at most 16 MiB with space for a successful append. It compares every byte, including the old prefix and unused suffix, and preserves the backing pointer and capacity. The RPC cases construct an independent valid plan. For the two RPC writers, a stock LLVM memory-copy pass lowers the five constant zero collation bytes to a fill, allowing SAW to compare the entire allocation. The column writer receives only a value and a descriptor. Caller-supplied memory and the private output do not alias.

- The 20 column checks include eight cases over copying and rejection plus 12 Unicode cases. Three groups cover a short NVARCHAR width that admits the payload, NVARCHAR(MAX) and XML. For each of the two string layouts, UTF-8 widths one through three share a symbolic width and width four runs separately. The [layout law](../../verification/llvm/readers.saw) checks all 256 candidate widths and the completed storage, XML and PLP selectors.
- The column writer covers every nonempty binary and UTF-8 byte stream fitting a short width of 1–8,000 or the PLP limit. The copied bytes include impossible UTF-8 strings. The byte-copy result confers no validity on such strings. Empty strings and binary vectors use null pointers.
- Typed column NULLs span all type pairs and physical formats. A forbidden NULL, incompatible tag, overlong short field or failed cumulative budget check must leave all output bytes and the descriptor unchanged. Oversized UTF-8 checks distinguish a conversion work bound from the aggregate charge.
- Three named binary checks cover lengths from zero through 16,777,197 bytes. The last length admits the three-byte type and sixteen bytes of PLP framing at offset zero. The containing RPC has more framing and a smaller effective maximum.
- Two JSON checks cover an empty payload and all nonempty external byte arrays through 16,777,199 bytes. The field includes the one-byte type and PLP framing. They establish byte transport only. One VECTOR(3) check compares the type, length, vector header and three arbitrary float32 words. The planner checks finiteness before emission.
- Nine named checks cover all 23 supported typed NULLs. A symbolic type covers the fifteen layouts with a two-byte descriptor and a zero marker. Eight checks select the other tags individually. All nine retain arbitrary admissible type arguments, destination contents, cursor and capacity.
- A separate [partition law](../../verification/llvm/tds.write_planned_parameter.saw) checks all 27 SQL tags against the admission rule and the singleton checks that actually ran. Type arguments (1, 0) give a legal witness for every supported tag, including DECIMAL(1,0), VECTOR(1) and temporal scale 1. Each witness fits an empty ten-byte destination and selects exactly one check.
- Ten checks cover NVARCHAR and XML. Each type includes an empty external string and every single Unicode scalar in either storage layout. For each layout one check covers canonical UTF-8 widths one through three and one covers width four. The same partition law verifies these widths, the two value tags and the layouts that passed. XML uses the untyped schema flag and PLP. The borrowed NVARCHAR cases include every single-scalar UTF-16 length. SQL statement NUL policy belongs to the calling request layer.

### Byte observations

The typed column NULL, column Unicode, named Unicode and VECTOR(3) contracts choose an arbitrary 64-bit index before the call. At any index below the capacity the observed output byte must equal the corresponding byte in the independent frame. The pointer, capacity and length remain obligations even on failure with zero capacity. Other emission checks compare the complete allocated prefix directly.

An earlier whole-array XML comparison reported a mismatch for U+EF80 at offset 8,388,605 with capacity 10,485,761. Replaying those inputs in development, release and AddressSanitizer builds produced the expected 20 bytes `f10002000000000000000200000080ef00000000` and preserved the prefix. The in-bounds index proof agreed on every byte. Replacing the expected UTF-16 low byte produced a counterexample at 8,388,619. The scope is the allocated memory. The cause of the earlier disagreement is unresolved.

## SQL declarations

RPC and bulk requests share a [formatter](../../tds/codec/sql_declaration.blood). Its callers select type names from a closed list and validate dimensions. The [reference](../../verification/llvm/sql_declarations.saw) computes each decimal digit independently by division and remainder.

| Subject | Checks | Scope | Rejected expectation |
| --- | ---: | --- | --- |
| [push_parameter_declaration](../../verification/llvm/tds.push_parameter_declaration.saw) | 34 | VARCHAR, NVARCHAR and VARBINARY short and MAX spellings, JSON, VECTOR dimensions 1–1,998, legal temporal and DECIMAL dimensions and the remaining SQL types. Check bytes after a four-byte prefix and lengths after arbitrary prefixes. | Replace `varchar(max)` with `varchar(min)`. |
| [append_parameter_name](../../verification/llvm/tds.append_parameter_name.saw) | 10 | For each of the 2,098 permitted indices and every prefix length and sufficient capacity through 16 MiB, check the exact returned start, backing address, capacity and new length. Check every digit, comma and prefix byte separately at origin zero for the first name and after seven arbitrary bytes for later names. The partition law uses the five completed selectors and requires the right separator and digit width exactly once per index. | Advance the one-based ordinal by an extra unit. |
| [push_sized_type](../../verification/llvm/tds.push_sized_type.saw) | 7 | All single dimensions from 0 through 8,000 and all 779 DECIMAL precision and scale pairs. | Close the declaration with a comma. |

The contracts use private, initialized external storage of at most 16 MiB with enough space for each successful append. They check pointer, length and capacity. They exclude inline storage and allocation during growth.

- For the RPC formatter, 32 checks compare the complete used bytes after any four-byte prefix such as `@P1 `. They cover 22 literals, three clock types at scales 0 through 7, three partitions of DECIMAL by digit count and four partitions of VECTOR by dimension length. The physical text tag selects [VARCHAR or NVARCHAR](prepared.md). Another check measures the exact append length after any admitted prefix and bounds it by 17 bytes. That check does not compare contents. The final check rejects TEXT, NTEXT, IMAGE and UDT with Unsupported and leaves every allocation byte and the descriptor unchanged, even when full.
- The dimension checks vary the name over all byte strings of length 4 through 14 and the prefix over all strings of length 14 minus the name length. The opening parenthesis lands at byte 14. They compare the prefix, name, punctuation and each digit. The four single-dimension partitions include the transition to the wide integer formatter at 100.
- The three DECIMAL cases use symbolic five-bit inputs for each argument. The one-digit case projects a digit modulo ten. The two-digit case adds ten. SQL bounds and the scale relation still apply. The partition law reconstructs every legal pair from these inputs and requires exactly one successful check with the expected two widths and total length, including the comma.
- [Executable tests](../../tds/requests/declaration_tests.blood) parse 40,000 short bulk declarations, counting byte lengths for binary and narrow types and UTF-16 units for national types. They compare all 779 legal DECIMAL declarations with bulk metadata widened to 17 bytes. Rejected types leave both short and long RPC signatures usable for the next declaration.

### Allocation and timing measurements

The [RPC planner](../../tds/requests/request.blood) keeps at most one declaration inline and [reserves up to 52,450 bytes](client-wire.md#planning-without-per-value-allocations) for multiple arguments. A temporary release harness compared direct appends and this reservation with the immediately preceding planner, which already avoided per-parameter header allocations. The builds used Blood 0.0.27 `#fcb6d629` on macOS 26.7.5, arm64 Apple M4 Pro. All 28 payloads from 14 input shapes encoded as both RPC and procedure calls were byte-identical across builds, totaling 320,388 bytes per build.

Inputs were built before measuring heap allocations and cumulative allocated bytes around each encoder. Stored procedure counts and bytes were unchanged. The final column gives the RPC time divided by the earlier time.

| Arguments | Allocations before → after | Bytes before → after | Time ratio |
| --- | ---: | ---: | ---: |
| None | 1 → 1 | 104 → 104 | 1.072 |
| One INT | 2 → 2 | 272 → 272 | 1.028 |
| 32 INT | 10 → 3 | 6,912 → 6,680 | 0.905 |
| 32 NULL DECIMAL(38,12) | 11 → 3 | 8,688 → 7,192 | 0.757 |
| 32 DECIMAL(18,4) | 11 → 3 | 8,688 → 7,192 | 0.793 |
| 32 DATETIMEOFFSET(6) | 10 → 3 | 9,640 → 8,216 | 0.839 |
| 32 mixed values | 10 → 3 | 8,616 → 7,192 | 0.881 |
| 32 XML | 10 → 3 | 8,448 → 8,216 | 1.056 |
| 2,098 INT | 20 → 3 | 375,822 → 369,622 | 0.965 |

Each ratio is the median of eight paired process ratios with alternating build order. Each process warmed up, then timed 48 batches including output equality checks. The median time per encode used 8,192 encodes per batch for zero or one argument, 512 for 32 arguments and eight for 2,098 arguments. The shared machine and the allocator can affect these results.

An earlier experiment measured removal of per-parameter header allocations before changing the declaration formatter. Against that earlier baseline, the 32 XML RPC case took 8.0% longer across paired medians and was slower in all eight pairs. The corresponding procedure took 5.4% less time and the combined process retired 8.5% fewer instructions. The cause of the XML timing difference remains unresolved. The two comparisons use different baselines.

## Boundaries and evidence

These fourteen direct functions contribute 292 compiled checks and fourteen false postconditions. Each altered expectation must give a solver counterexample. The additional shared [finish_value](../../verification/llvm/tds.finish_value.saw) contract replaces the former RPC-only suffix check and is counted in [PLP](plp.md). Related metadata, scalar and argument checks are counted in their own families.

The result depends on the compiler, target layout, stated memory assumptions, LLVM optimizer, SAW and solver. The writer contracts do not quantify arbitrary Unicode strings, all legacy character conversions or a successful boxed SQL_VARIANT through the full caller. Separate [variant checks](symbolic-values.md), [request fixtures](../../tds/requests/request_fixtures_tests.blood) and [size boundaries](../../tds/requests/request_limit_tests.blood) exercise additional paths. The contracts do not establish allocator behavior, every caller, complete request assembly or SQL Server acceptance.
