# Outbound UTF-16 counts and writes

[Loop method](compiled-loops.md) · [Request sizes](symbolic-access.md#text-byte-budget) · [Reply conversion](symbolic-utf16.md)

The [production helpers](../../tds/bytes.blood) measure UTF-16 code units and emit UTF-16LE into a caller-owned buffer. Both use the same ASCII eligibility check. The general counter assigns each UTF-8 start byte the complete UTF-16 width of its scalar. The general writer walks whole scalars, including supplementary pairs. SQL text, parameter metadata and scalar text payloads reuse these operations.

## Compiled scope

The 82 positive goals and 34 counterexamples include the text budget and the `text_bytes` checks also described under [result access](symbolic-access.md#text-byte-budget). Each direct script and each outlined region has a counterexample for a changed result. Five additional mutations change progress in the designated steps. All scripts retain contradictory-precondition detection.

| Compiled subject | Direct goals | Regions | Region goals | Rejected changes |
| --- | ---: | ---: | ---: | ---: |
| [ASCII eligibility](../../verification/llvm/tds.can_widen_utf16.saw) | 2 | 8 | 10 | 10 |
| [ASCII widening](../../verification/llvm/tds.push_ascii_utf16.saw) | 2 | 5 | 10 | 7 |
| [Unit count](../../verification/llvm/tds.utf16_units.saw) | 10 | 3 | 6 | 5 |
| [Append](../../verification/llvm/tds.push_utf16.saw) | 16 | 1 | 5 | 3 |
| [Input guard](../../verification/llvm/tds.check_text_budget.saw) | 1 | 0 | 0 | 1 |
| [Wire byte count](../../verification/llvm/tds.text_bytes.saw) | 10 | 6 | 10 | 8 |

## Eligibility and byte counts

The [gate](../../verification/loops/tds.can_widen_utf16.cfg) enters widening only for strings at least 16 bytes long with every high bit clear. Direct checks quantify arbitrary bytes for all 0–23 byte inline and 0–128 byte external strings. The [route](../../verification/loops/tds.can_widen_utf16.route.saw) verifies the exact source pointer, length and size class. External lengths extend through 2⁶³−1 in the regional checks.

For longer strings let `p` denote the length of an accepted ASCII prefix. The [wide scan](../../verification/loops/tds.can_widen_utf16.wide.saw) advances by 256 if all bytes are ASCII. A miss hands the same position to the [64-byte scan](../../verification/loops/tds.can_widen_utf16.step.saw), which advances by 64 or reports the first failing block. The [tail](../../verification/loops/tds.can_widen_utf16.tail.saw) skips an exhausted string or checks the last 64 bytes. Any overlap is in the accepted prefix. Each successful step removes exactly its block width from the remainder. The [publisher](../../verification/loops/tds.can_widen_utf16.publish.saw) reports whether the accepted prefix reaches the end.

For mixed or short input, the [unit count step](../../verification/loops/tds.utf16_units.step.saw) and [wire size step](../../verification/loops/tds.text_bytes.step.saw) use [one byte formula](../../verification/llvm/utf16_blocks.saw). Continuations 0x80–0xBF contribute zero, bytes 0xF0–0xFF contribute two and every other byte contributes one. The contracts allow arbitrary bytes. With at least 16 remaining the vector consumes 16, otherwise the tail consumes one. The maximum lane sum is 32. For any previous count at most `2p`, the result stays within twice the updated position without overflow. Remaining bytes strictly decrease.

The interpretation as UTF-16 units requires valid UTF-8. For each canonical one-, two- or three-byte scalar exactly one lead contributes one. A canonical four-byte scalar contributes two. The [single-scalar checks](../../verification/llvm/tds.utf16_units.saw) include all four widths in both storage forms. The complete count checks for inline and external storage also compare every arbitrary 16–23-byte input against the byte formula. A partial block may end immediately after a four-byte lead, so its count can exceed the consumed byte count. Regrouping the sum over complete scalars gives at most one unit per input byte at the end. [Budget admission](../../verification/loops/tds.text_bytes.entry.saw) limits the work to 25,165,824 input bytes. [Publication](../../verification/loops/tds.text_bytes.publish.saw) can therefore double the final count. The caller separately admits the result against its wire budget.

## Destination and overlap

The [ASCII writer](../../verification/loops/tds.push_ascii_utf16.cfg) assumes an exclusive buffer of at most 16 MiB and capacity for `2n` bytes after the current end. Its input has `16 ≤ n ≤ 8,388,608` bytes, disjoint from the destination. Widening itself accepts all octet patterns. The caller uses the operation only for ASCII. The direct script takes exactly 16 arbitrary input bytes and an arbitrary used length and reservation in that domain.

1. [Reservation](../../verification/loops/tds.push_ascii_utf16.reserve.saw) checks the computed end in widened arithmetic, the suffix extent and the starting index for reverse zero fill. The [zeroing step](../../verification/loops/tds.push_ascii_utf16.zero.saw) sets the indexed byte to zero and preserves a zero suffix at a universally selected byte. The backward index decreases except at zero, where the owner discards the wrapped predecessor.
2. [Publication](../../verification/loops/tds.push_ascii_utf16.publish.saw) updates the logical end. The [slice setup](../../verification/loops/tds.push_ascii_utf16.begin.saw) checks the returned suffix contents, its length, the last legal load offset and the number of blocks `ceil(n / 16)`.
3. At block `i` the [widening step](../../verification/loops/tds.push_ascii_utf16.step.saw) writes 32 bytes starting at twice `min(16i, n − 16)`. Every low byte equals its input byte and every high byte is zero. A universally selected destination byte checks both the exact write and preservation outside it. A correct prefix of `16i` units extends to `min(16(i + 1), n)`. Repeated positions in the final overlapping store have identical contents. The number of blocks remaining decreases by one.

Each ASCII writer check runs with arbitrary prefilled capacity and separately with no readable initial bytes. The latter checks that the code can run on a fresh reservation. The [scalar fallback](../../verification/loops/tds.push_utf16.step.saw) retains the prior checks for each canonical UTF-8 width and the empty remainder. It appends one BMP code unit or two supplementary units, preserves the surrounding bytes and advances to the next scalar boundary.

The complete [append checks](../../verification/llvm/tds.push_utf16.saw) also cover every 17-byte string consisting of an arbitrary ASCII prefix and one final canonical scalar, in both storage forms. The output starts after one prior byte and retains a trailing capacity byte. A final one-byte scalar exercises the overlap. The other widths exercise a scalar crossing byte 16 and the full fallback path.

## Trust and limits

The [rotation profile](../../tools/llvm/loop_normalization.blood) applies the ordinary aggregate-reader optimizer to the complete extracted owner and selected dependencies before loop rotation. This exposes the actual standard-library scanner, checked arithmetic, reservation and slicing in the reviewed functions. [Regression tests](../../tools/llvm/loop_normalization_tests.blood) pin helper selection and preparation. The [counter](../../verification/loops/tds.utf16_units.cfg), [writer](../../verification/loops/tds.push_utf16.cfg) and [budgeted counter](../../verification/loops/tds.text_bytes.cfg) bind direct calls to the previously checked classifier and, for the writer, the widening helper.

The solver checks the extracted regions of the emitted development IR. Joining the regions, interpreting the ABI, the ownership of a returned suffix and regrouping byte contributions into complete UTF-8 scalars remain reviewed arguments. The suffix checks compare the complete contents of the returned range. Exact pointer arithmetic in the owner and agreement between raw and initialized executions rely on the reviewed control flow. The [normal verification assumptions](../../verification/llvm/README.md) apply. The proofs assume valid Blood strings, disjoint live allocations, sufficient capacity and faithful compilation. Allocation growth, copy-on-write, allocator failures and release-only optimizations remain outside these proofs.

[Append tests](../../tds/bytes_writing_tests.blood) cover exact reservations with stale contents, growth from a one-byte prefix, all ASCII residues near vector bounds, split multi-byte scalars and a non-ASCII pair at every legal position around long scan thresholds. Allocation budgets cover the reserved count and write together. The [numeric reference tests](../../tds/bytes_unicode_tests.blood) cover all Unicode scalars.

## Release measurements

Blood 0.0.27 release builds ran on a shared Apple M4 Pro with macOS 26.7.5. The comparison used the previous scalar implementation and the new counter and writer. An independent numeric converter checked every output byte, including the 22-byte header for `tds.encode_batch`. Each timed call checked a length and sampled-byte checksum. These local codec timings exclude SQL Server, transport and fixture generation.

Each cell is the median of 12 process medians, alternating the execution order. Each process discarded the first of seven batches. Each batch ran 4,096 calls below 128 input bytes and otherwise `max(1, floor(524288 / input_bytes))` calls. The reserved path counts units and appends after three existing bytes. The batch path includes allocation and disposal.

| Input | Reserved before | Reserved after | Batch before | Batch after |
| --- | ---: | ---: | ---: | ---: |
| 5 ASCII bytes | 8.8 ns | 10.8 ns | — | — |
| `SELECT 1` | — | — | 25.5 ns | 27.6 ns |
| 15 ASCII bytes | 25.2 ns | 33.3 ns | — | — |
| 16 ASCII bytes | 27.6 ns | 8.2 ns | 34.4 ns | 18.6 ns |
| 17 ASCII bytes | 29.8 ns | 8.8 ns | 35.5 ns | 19.4 ns |
| 128 ASCII bytes | 247.1 ns | 13.5 ns | 205.4 ns | 26.5 ns |
| 4 KiB ASCII | 6.84 µs | 311 ns | 5.74 µs | 400 ns |
| 1 MiB ASCII | 1.815 ms | 69.4 µs | 1.423 ms | 82.2 µs |
| 1 MiB supplementary | 2.233 ms | 1.212 ms | 2.262 ms | 1.182 ms |
| 1,048,567 mixed UTF-8 bytes | 2.408 ms | 1.278 ms | 2.266 ms | 1.155 ms |
| 1 MiB ASCII except final supplementary scalar | 1.871 ms | 1.277 ms | 1.424 ms | 828 µs |

Short scalar calls pay for the additional dispatch. For mixed input most of the gain comes from measuring the text. Counting the mixed fixture took 1.297 ms before and 39.9 µs after. Appending it alone took 1.194 ms before and 1.215 ms after. The fixture repeats ASCII, NUL, Latin, CJK, a supplementary character and a line break.

A separate nine-round comparison used the last two of three batches for exactly 16 MiB of UTF-16 output, without any message header. Reserved counting and writing fell from 15.059 to 0.565 ms for ASCII, 62.044 to 35.195 ms for CJK and 53.206 to 21.853 ms for supplementary text. A request still needs room for its header.

First-call heap counters agreed for all fixtures. The 30 reserved fixtures used zero allocations for counting alone, writing alone and both together. All 19 complete batches used one allocation each with unchanged byte counts, including 64 bytes for `SELECT 1`, 8,222 bytes for 4 KiB of ASCII and 2,097,182 bytes for 1 MiB of ASCII. The timings are descriptive and depend on compiler, hardware and host load.
