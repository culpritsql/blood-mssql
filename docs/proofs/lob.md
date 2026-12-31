# XML, CLR and legacy LOB boundaries

[MS-TDS 42.0](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/) §§2.2.5.5.2–3 and 2.2.7.4 define CLR and XML metadata and the table names on TEXT, NTEXT and IMAGE columns. Sections 2.2.7.15 and 2.2.7.20 define NBCROW and ROW. [The codec](../../tds/codec/column.blood) retains descriptive names once per column. XML and CLR values use [PLP](plp.md). A non-NULL legacy value has a one-byte pointer length, the pointer, an eight-byte timestamp, a four-byte length and its body. The client exposes only the decoded body. A zero pointer length represents NULL. An empty non-NULL body keeps its type. In NBCROW the bitmap can omit NULL cells entirely.

## Compiled contracts

[LLVM verification](../../verification/llvm/README.md) runs 19 symbolic goals on the compiler output and checks three deliberately false postconditions. These are additional to the PLP goals.

| Contract | Goals | Domain and result | Rejected expectation |
| --- | ---: | --- | --- |
| [type_window](../../verification/llvm/tds.type_window.saw) | 15 | Every octet sequence of length 0 through 16 MiB + 32,767. Check exact error class, need for more prefix bytes, or total metadata size. The partition covers XML, UDT, all other ordinary and unsupported tags, and six part-count classes each for IMAGE and TEXT/NTEXT. | End at the final name count and omit its body. |
| [value_window](../../verification/llvm/tds.value_window.saw) | 1 | Same byte domain crossed with every 32-bit width, all 27 logical types and 22 storage forms independently. Check error class, absent prediction or precise length, including short sentinels, legacy NULL and the PLP dispatch guard. | Subtract the timestamp from a present LOB. |
| [read_legacy_span](../../verification/llvm/tds.read_legacy_span.saw) | 3 | Every byte sequence and absolute cursor satisfying `0 ≤ position ≤ length ≤ 16 MiB`, every 32-bit width. Check status, Protocol versus Limit, exact cursor after each possible failure, NULL, length and all returned payload bytes. | Start the returned data one byte early. |

For `read_legacy_span`, the first proof compares every returned payload byte. Two complementary proofs check the same status, cursor and slice formula. They split on whether the pointer byte is present, is nonzero and leaves room for the four-byte count after the pointer and timestamp. The negative control still shifts the payload start by one byte.

The [shared type extent model](../../verification/llvm/response.saw) checks each earlier name prefix as well as the final count. Each name advances by its positive prefix size plus twice its code-unit count, so seeing the last count entails those earlier bounds. The [wire.name_bytes proof](../../verification/smt/wire.smt2) checks the shift arithmetic against multiplication for every byte pair. The zero-based RETURNVALUE type offset is 11 plus twice the name length in code units, ranging from 11 to 521. A short name including its prefix occupies 1 through 511 bytes and a long name 2 through 131,072. Swapping the two length bytes would turn a 256-unit name into one unit.

The scanner can see one packet beyond the token budget. A predicted length can exceed the current fragment. The outer [token scanner](../../tds/response/stream/window.blood) checks the token limit and waits for all required bytes. The [window functions](../../tds/codec/window.blood) inspect prefixes and leave semantic checks to the decoder. The metadata contract uses ordinary LLVM inlining to eliminate intermediate aggregate returns before symbolic execution. The symbolic array in the specification is total, while the actual input allocation ends at the declared length. Every missing byte must have an outcome independent of its hypothetical value beyond the allocation.

The [reader](../../tds/codec/data.blood) consumes the pointer length, pointer plus timestamp, data length and body as separate operations. A partial operation commits no bytes. A complete length commits four bytes even on later rejection. A metadata contradiction takes precedence over the local 16 MiB limit. SAW checks the entire nonempty returned span through its actual pointer. The comparison normalizes its unused array tail to zero. This proves byte contents and readability for that span. Allocator identity and heap behavior are outside this contract.

## Arithmetic and executable checks

The [lob.name_chain proof](../../verification/smt/lob.smt2) covers all 256 type tags, XML flags, table-part counts and unsigned 64-bit fragment lengths. Earlier names independently choose a one- or two-byte count. This includes all supported layouts, even when a name is empty. The proof checks strictly increasing offsets, the 524,299-byte ceiling and no wrap from any origin through 16 MiB + 32,767. The explicit earlier checks and the single final-prefix check agree for all inputs. Mistaking one byte of the final count for two admits a four-part IMAGE counterexample.

[Seven Z3 obligations](../../verification/smt/lob.smt2) bound the name recurrence by 524,299 bytes, connect count visibility to body completeness, relate a legacy prediction to the exact committed cursor, exclude negative signed lengths under legal capacities and check fixed, variable and large CLR termination rules. Each obligation has a satisfiable guard, an unsatisfiable negation and a satisfiable changed rule. The CLR equations take the cumulative committed byte count from the [PLP invariant](plp.md). The correspondence between equations and code is reviewed separately.

- [Name fixtures](../../tds/codec/lob_names_tests.blood) use 136 rotating count combinations and eight wide cases. They place empty names, supplementary scalars and the maximum 255 or 65,535 code units in their respective positions. The 1,197 negative reads truncate a prefix or body or introduce a leading low or trailing high surrogate. Each checks both the cursor and absence of stale or partially published metadata.
- [Legacy fixtures](../../tds/codec/lob_geometry_tests.blood) compare 37,233 pointer-length and cut pairs with an independent absolute cursor, plus 99 width and count pairs. The projections exercise all three legacy types, empty and NULL, UTF-16, UTF-8, CP1252, CP932, source release and invalid encoded bodies.
- [CLR fixtures](../../tds/codec/lob_clr_tests.blood) compose metadata and value decoding for every width from 1 to 8,000. Both fixed and variable forms receive NULL and both kinds of PLP totals at width minus one, width and width plus one. These 112,000 decisions supplement the [131,072 metadata cases](../../tds/codec/column_tests.blood). Separate checks exercise the 892-byte hierarchyid declaration, the large sentinel across 65,535 bytes, and exact error precedence before missing payloads.

The [stream fixtures](../../tds/response/stream/extended_tests.blood) check mixed rows, fragmentation and zero UDT user type. [Live scenarios L15 and L16](../../tests/live/extended_types_tests.blood) exercise real SQL Server values. The formal contracts do not prove CLR execution, XML document semantics, heap allocation, every string conversion, or SQL Server availability. The driver accepts the Unicode text XML representation described by §2.2.5.5.3 note 14 and preserves CLR bytes without loading assemblies.

## Local release comparison

A synthetic unframed IMAGE reply ran through `tds.decode_reply_detailed` before and after separating the borrowed legacy span from materialization. Blood 0.0.27 `fcb6d629` used release mode on an Apple M4 Pro, arm64 macOS 26.7.5 `25G450`. Each case alternated process order across 24 paired runs. One discarded warmup preceded eight measured decodes per process. Each reply was checked for the expected status and representative values. Every fourth cell was NULL.

| Reply | Median before (µs) | Median after (µs) |
| --- | ---: | ---: |
| 65,536 rows, empty bodies | 1,326.5 | 1,314.5 |
| 65,536 rows, two-byte bodies | 2,128 | 2,148 |
| Same row count, malformed final length | 4,543 | 4,291.5 |
| 16 rows, 1 MiB bodies | 266.5 | 270 |

These timings are local observations on a shared machine with concurrent solver activity. They provide no performance guarantee. The framing extraction performs no allocation.
