# Compiled UTF-16 reply decoder

[Byte readers](symbolic-readers.md) · [Response loops](response-loops.md) · [Compiled loop method](compiled-loops.md)

The [decoder](../../tds/bytes.blood) handles protocol names and [result data](../../tds/codec/data.blood). It validates the byte length before selecting either a compact UTF-8 writer for eligible input or Blood's strict or replacement converter. Six direct contracts and nineteen outlined regions check 34 positive partitions with 29 witnessed counterexamples, including one decrease control for each of the four loops. A separate table instruction contract has one goal and two controls. The padding equivalence law has its own receipt.

## Validation and storage

The [direct wrapper contract](../../verification/llvm/tds.decode_utf16.saw) covers both invalid-text policies and every odd or oversized length through 2⁶³−1. It gives the decoder no initialized source bytes. Odd lengths return Protocol even when oversized. An even length above 16 MiB returns Limit. The checks include active diagnostic length and capacity.

For every admitted byte length the [limit](../../verification/loops/tds.decode_utf16.budget.saw) and [length](../../verification/loops/tds.decode_utf16.length.saw) regions establish `n = length / 2` and `0 ≤ n ≤ 8,388,608`. The length region also proves that the compact path is considered only for more than 23 units. For the standard converter, the [storage decision](../../verification/loops/tds.decode_utf16.capacity.saw) checks the complete compiler-generated 256-byte local copy and selects local storage exactly when `n ≤ 128`. This covers an entire SQL Server identifier. The [initialization step](../../verification/loops/tds.decode_utf16.step.saw) verifies one zeroed 16-bit slot, the continuing branch and the exact decrease in remaining slots at every index 0 through 127.

The [reviewed wrapper](../../verification/loops/tds.decode_utf16.cfg) contains two calls to the standard conversion helper and one each to the eligibility test and compact writer. The [call checker](../../tools/llvm/loop_calls.blood) binds their ordered markers to the emitted symbol after both its direct and inductive checks. Each standard branch passes the original source address, byte length, result pointer and policy with an exact `n`-unit destination. The local branch borrows the array prefix. For larger inputs the wrapper requests `n` zeroed elements of width two. It passes the same address, count and width to one release after the helper returns on either outcome. Local storage reaches neither allocator call. The control comparison fixes these instructions and operands. Successful, exclusive, sufficiently aligned allocation and the allocator and release implementations remain trusted.

## Byte transfer and conversion

The [helper entry](../../verification/loops/tds.decode_utf16_units.begin.saw) checks the initial count, result payload address and first branch. The [local transfer](../../verification/llvm/tds.stage_local_utf16.saw) consumes all units for counts 16 through 128 and none otherwise. Both checks use fresh and initialized destinations. Each full SIMD load copies sixteen little-endian pairs. The final complete window can overlap the last earlier copy. Its source and target offsets agree, so the overwritten data is identical. Its [fill step](../../verification/loops/tds.decode_utf16_units.step.saw) covers all `1 ≤ n ≤ 8,388,608` and `0 ≤ i < n`. The input is an arbitrary array of exactly `2n` bytes with byte alignment. The step transfers the pair at `2i` to slot `i`, keeps the slice descriptor, produces `i + 1` and continues exactly when this index is below `n`. The remaining count decreases by one.

Each of the two standard conversion loops has two step checks. A raw destination has no readable prior bytes. The frame check starts with arbitrary initialized bytes and checks the exact two-byte update while preserving the rest. A universally chosen byte carries the initialized-prefix invariant. Joining these checks relies on the emitted store being independent of prior destination contents. [The helper graph](../../verification/loops/tds.decode_utf16_units.cfg) fixes the zero initial index, backedge, exit and argument wiring.

The [direct helper proof](../../verification/llvm/tds.decode_utf16_units.saw) executes the entire fill and conversion for empty or one through fifteen ASCII units under both policies. The [policy gate](../../verification/loops/tds.decode_utf16_units.mode.saw) selects the [strict](../../verification/loops/tds.decode_utf16_units.strict.saw) or [replacement](../../verification/loops/tds.decode_utf16_units.lossy.saw) region. Each checks three input classes against [independent byte formulas](../../verification/llvm/response.saw).

* Every single code unit and all 2³² ordered pairs of code units. This includes every supplementary scalar, either order of the surrogate classes, NUL and two isolated surrogates.
* All ASCII strings of one through fifteen code units.
* Empty input with an uninitialized local array and zero logical length.

A valid high and low pair encodes one supplementary scalar. An isolated surrogate produces the strict failure marker or one U+FFFD under replacement. Successful nonempty strings are checked word by word, including the inline length marker. The [publication](../../verification/loops/tds.decode_utf16_units.publish.saw) and [failure](../../verification/loops/tds.decode_utf16_units.reject.saw) regions check transfer of three string words or a Protocol diagnostic. The empty string's address and inactive failure bytes are unspecified. Negative controls include changing the first output byte, accepting invalid strict input, dropping the high byte of a transferred unit and reducing the local cutoff by one.

## Compact writer

The [eligibility check](../../verification/llvm/tds.can_pack_utf16.saw) runs the whole guard for all input values of 24 through 32 units. The [guard wrapper](../../verification/loops/tds.can_pack_utf16.cfg) and four region checks cover 24 through 8,388,608 units. The [initial test](../../verification/loops/tds.can_pack_utf16.begin.saw) requires a non-ASCII word among the first sixteen and excludes words above U+07FF. The [window](../../verification/loops/tds.can_pack_utf16.window.saw) starts the last probe at `n − 16`. Every successful [interior step](../../verification/loops/tds.can_pack_utf16.step.saw) extends the checked prefix by sixteen units and reduces the remaining distance by sixteen. At exit, the checked prefix reaches or passes the start of the [final probe](../../verification/loops/tds.can_pack_utf16.tail.saw). Success excludes surrogates and makes both policies equivalent on this path.

The [block proof](../../verification/llvm/tds.pack_utf16_block.saw) quantifies sixteen independent 11-bit words, a four-bit lane index, source and destination positions with `0 ≤ at ≤ start ≤ size − 32`, and all sizes from 32 bytes to 16 MiB. The output position of any chosen word is the scalar sum of the widths of earlier words. Each of its one or two UTF-8 bytes and the total returned count are checked. The destination already contains arbitrary initialized bytes. Every byte outside the 32-byte store must stay unchanged, as must the input and destination descriptor. The proof imposes no content requirement on padding after the compacted prefix inside a store.

The [writer](../../verification/loops/tds.write_narrow_utf16.cfg) checks both passes. The [entry](../../verification/loops/tds.write_narrow_utf16.begin.saw) derives the unit and block counts. After `b` blocks the output length is in `16b…32b`, so a complete 32-byte write at this offset fits whenever the next block exists. The [advance](../../verification/loops/tds.write_narrow_utf16.advance.saw) uses the bound of 16 through 32 returned bytes. It checks the bound after the update, rules out arithmetic overflow and decreases the remaining block count. The [tail](../../verification/loops/tds.write_narrow_utf16.tail.saw) contains fewer than sixteen units. The [scalar step](../../verification/loops/tds.write_narrow_utf16.step.saw) checks any such word, both widths, preservation of every other destination byte and a decrease by one. The [direct writer check](../../verification/llvm/tds.write_narrow_utf16.saw) also exercises 0 through 7 units without a complete block.

The production caller reserves a zeroed byte vector as long as the input, truncates it to the returned count and uses the standard checked conversion into a string. The wrapper binds those operations and their operands. Allocation, truncation, runtime ownership and the implementation of the final UTF-8 check remain trusted. The [independent tests](../../tds/bytes_packing_tests.blood) cover all 65,536 lane masks with guards and unaligned addresses, every scalar suffix width and late fallback for both policies.

## LLVM boundary

The target-specific [packing gate](../../tools/llvm/packed_lanes.blood) accepts the reviewed little-endian AArch64 compress lowering. It derives all 2,048 selector bytes from the 256 possible masks. Every live selector addresses one of the first eight table bytes or uses 128, which returns zero. The gate checks four complete lookup chains and rejects additional consumers of the temporary vectors. The simulator cannot evaluate unused poison lanes in the shuffles. The verified input fills those positions only. The [instruction model](../../verification/instructions/tbl1.saw) checks the lane-wise lookup against every index and table byte. The padding law proves equality of the low eight results for arbitrary, independent high halves. The high eight indices cannot affect these results. This argument assumes the intrinsic has the stated lane semantics and trusts LLVM's handling of unselected poison elements. [Rejection tests](../../tools/llvm/packed_lanes_tests.blood) require the expected target, masks, operand order, uses, operation count and law. Only the target-specific compiled verification uses this recognition pass.

The [short conversion profile](../../tools/llvm/utf16_regions.blood) is restricted to `tds.decode_utf16_units`. LLVM's `hotcoldsplit` outlines cold edges before loop rotation. This avoids operand bundles unreadable by SAW 1.6. `name-anon-globals` preserves private function linkage across extraction and linking.

SAW 1.6 evaluates a poison field during construction of a three-word aggregate in Blood's short non-ASCII conversion. In the retained regions only, the runner first verifies a unique definition of `blood$std.utf16.utf16_to_utf8_short_slow$94a1098a4d6cf1ba858ea2387cd6feea`, a direct caller and its original cold `noinline` attribute group. LLVM's stock `forceattrs` pass removes just that function's `noinline` attribute. The usual aggregate-reader passes can then inline the conversion and expose completed fields. The runner links the original outlined owner back with the optimized regions. [Profile tests](../../tools/llvm/utf16_regions_tests.blood) reject an unexpected owner, absent or different helper, absent call, ambiguous definition and missing or different attribute group.

This proof trusts preservation of semantics by those LLVM transformations. There are no SAW function overrides or substitutions of allocator or conversion results. The packing profile models the native table instruction separately as described above. Composition across the pinned control flow remains a reviewed argument. The byte-transfer argument covers every admitted length on its selected branch. The 16–23 unit SIMD ASCII path using `llvm.aarch64.neon.tbl1.v16i8` and the general long-string heap conversion remain outside the symbolic conversion checks. [Native Unicode tests](../../tds/bytes_unicode_tests.blood) exercise all Unicode scalars in longer buffers. [Storage tests](../../tds/bytes_storage_tests.blood) check every placement of a surrogate pair and reversed surrogate classes at widths 127, 128 and 129, cursor behavior after strict rejection and the zero-allocation bound on short ASCII.

## Release measurements

The following earlier measurements describe the standard converter before the compact writer was introduced.

Blood 0.0.27 release builds ran on an Apple M4 Pro with macOS 26.7.5. The comparison used the same inputs and compiler settings before and after replacing per-unit reader calls and vector appends. Each side ran in a separate process with alternating order. Times below are medians of process medians on a shared host. They exclude fixture construction and include result disposal. Allocation counters measure one complete call. They describe total heap allocation traffic, separate from peak residency and stack space.

| Unaligned field | Earlier time | New time | Earlier → new heap allocations |
| --- | ---: | ---: | ---: |
| Empty | 6.35 ns | 6.91 ns | 0 → 0 |
| 23 ASCII units | 22.4 ns | 13.3 ns | 1 → 0 |
| 128 ASCII units | 99.5 ns | 46.1 ns | 2 → 1 |
| 1 MiB ASCII | 236 µs | 47 µs | 2 → 2 |
| 1 MiB mixed text | 798 µs | 607 µs | 3 → 3 |
| 1 MiB ending in an unpaired high surrogate, strict | 252 µs | 47 µs | 2 → 2 |
| 16 MiB ASCII | 3.36 ms | 0.82 ms | 2 → 2 |

The isolated decoder ran 12 process pairs and ten measured batches per process, with two batches for 16 MiB. Empty metadata already returns in `read_utf16` before calling this decoder. At 128 ASCII units heap traffic fell from 400 to 136 bytes. At 1 MiB ASCII it stayed at 1,572,880 bytes.

A separate executable measured `tds.decode_reply` over one NVARCHAR column with a SELECT count. It checked the shape and sampled the text in each row. Each MAX value used one known-length PLP chunk. The mixed pattern contains ASCII, NUL, Å, 東, 🚀 and a newline. A separate correctness check compared complete strings. The 24 process pairs used ten measured batches per process. These are local unframed payloads without network or server timing. The two executables reach different compiler paths and their timings should be compared only within each workload.

| Complete response | Earlier time | New time | Earlier → new heap allocations |
| --- | ---: | ---: | ---: |
| 2,048 rows of 8 ASCII units | 134 µs | 103 µs | 4,111 → 2,062 |
| 512 rows of 128 ASCII units | 210 µs | 53 µs | 1,549 → 1,036 |
| One 1 MiB ASCII MAX cell | 1,271 µs | 63 µs | 10 → 9 |
| One 1 MiB mixed MAX cell | 1,834 µs | 641 µs | 11 → 10 |
