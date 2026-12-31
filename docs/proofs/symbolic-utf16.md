# Compiled UTF-16 reply decoder

[Byte readers](symbolic-readers.md) · [Response loops](response-loops.md) · [Compiled loop method](compiled-loops.md)

The [decoder](../../tds/bytes.blood) handles protocol names and [result data](../../tds/codec/data.blood). It validates the byte length, selects temporary storage and fills a native 16-bit slice before calling Blood's strict or replacement converter. Two direct contracts and eleven outlined regions check 20 positive partitions. The 15 witnessed counterexamples include a separate decrease control for each loop.

## Validation and storage

The [direct wrapper contract](../../verification/llvm/tds.decode_utf16.saw) covers both invalid-text policies and every odd or oversized length through 2⁶³−1. It gives the decoder no initialized source bytes. Odd lengths return Protocol even when oversized. An even length above 16 MiB returns Limit. The checks include active diagnostic length and capacity.

For every admitted byte length the [limit](../../verification/loops/tds.decode_utf16.budget.saw) and [length](../../verification/loops/tds.decode_utf16.length.saw) regions establish `n = length / 2` and `0 ≤ n ≤ 8,388,608`. The [storage decision](../../verification/loops/tds.decode_utf16.capacity.saw) checks the complete compiler-generated 256-byte local copy and selects local storage exactly when `n ≤ 128`. This covers an entire SQL Server identifier. The [initialization step](../../verification/loops/tds.decode_utf16.step.saw) verifies one zeroed 16-bit slot, the continuing branch and the exact decrease in remaining slots at every index 0 through 127.

The [reviewed wrapper](../../verification/loops/tds.decode_utf16.cfg) contains two direct calls to the same helper. The [call checker](../../tools/llvm/loop_calls.blood) binds their ordered markers to the emitted symbol after both its direct and inductive checks. Each branch passes the original source address, byte length, result pointer and policy with an exact `n`-unit destination. The local branch borrows the array prefix. For larger inputs the wrapper requests `n` zeroed elements of width two. It passes the same address, count and width to one release after the helper returns on either outcome. Local storage reaches neither allocator call. The control comparison fixes these instructions and operands. Successful, exclusive, sufficiently aligned allocation and the allocator and release implementations remain trusted.

## Byte transfer and conversion

The [helper entry](../../verification/loops/tds.decode_utf16_units.begin.saw) checks the initial count, result payload address and empty branch. Its [fill step](../../verification/loops/tds.decode_utf16_units.step.saw) covers all `1 ≤ n ≤ 8,388,608` and `0 ≤ i < n`. The input is an arbitrary array of exactly `2n` bytes with byte alignment. The step transfers the pair at `2i` to slot `i`, keeps the slice descriptor, produces `i + 1` and continues exactly when this index is below `n`. The remaining count decreases by one.

Each loop has two step checks. A raw destination has no readable prior bytes. The frame check starts with arbitrary initialized bytes and checks the exact two-byte update while preserving the rest. A universally chosen byte carries the initialized-prefix invariant. Joining these checks relies on the emitted store being independent of prior destination contents. [The helper graph](../../verification/loops/tds.decode_utf16_units.cfg) fixes the zero initial index, backedge, exit and argument wiring.

The [direct helper proof](../../verification/llvm/tds.decode_utf16_units.saw) executes the entire fill and conversion for empty or one through fifteen ASCII units under both policies. The [policy gate](../../verification/loops/tds.decode_utf16_units.mode.saw) selects the [strict](../../verification/loops/tds.decode_utf16_units.strict.saw) or [replacement](../../verification/loops/tds.decode_utf16_units.lossy.saw) region. Each checks three input classes against [independent byte formulas](../../verification/llvm/response.saw).

* Every single code unit and all 2³² ordered pairs of code units. This includes every supplementary scalar, either order of the surrogate classes, NUL and two isolated surrogates.
* All ASCII strings of one through fifteen code units.
* Empty input with an uninitialized local array and zero logical length.

A valid high and low pair encodes one supplementary scalar. An isolated surrogate produces the strict failure marker or one U+FFFD under replacement. Successful nonempty strings are checked word by word, including the inline length marker. The [publication](../../verification/loops/tds.decode_utf16_units.publish.saw) and [failure](../../verification/loops/tds.decode_utf16_units.reject.saw) regions check transfer of three string words or a Protocol diagnostic. The empty string's address and inactive failure bytes are unspecified. Negative controls include changing the first output byte, accepting invalid strict input, dropping the high byte of a transferred unit and reducing the local cutoff by one.

## LLVM boundary

The [short conversion profile](../../tools/llvm/utf16_regions.blood) is restricted to `tds.decode_utf16_units`. LLVM's `hotcoldsplit` outlines cold edges before loop rotation. This avoids operand bundles unreadable by SAW 1.6. `name-anon-globals` preserves private function linkage across extraction and linking.

SAW 1.6 evaluates a poison field during construction of a three-word aggregate in Blood's short non-ASCII conversion. In the retained regions only, the runner first verifies a unique definition of `blood$std.utf16.utf16_to_utf8_short_slow$94a1098a4d6cf1ba858ea2387cd6feea`, a direct caller and its original cold `noinline` attribute group. LLVM's stock `forceattrs` pass removes just that function's `noinline` attribute. The usual aggregate-reader passes can then inline the conversion and expose completed fields. The runner links the original outlined owner back with the optimized regions. [Profile tests](../../tools/llvm/utf16_regions_tests.blood) reject an unexpected owner, absent or different helper, absent call, ambiguous definition and missing or different attribute group.

This proof trusts preservation of semantics by those LLVM transformations. There are no SAW function overrides or substitutions of allocator or conversion results. Composition across the pinned control flow remains a reviewed argument. The byte-transfer argument covers every admitted length. The 16–23 unit SIMD ASCII path using `llvm.aarch64.neon.tbl1.v16i8` and the general long-string heap conversion remain outside the symbolic conversion checks. [Native Unicode tests](../../tds/bytes_unicode_tests.blood) exercise all Unicode scalars in longer buffers. [Storage tests](../../tds/bytes_storage_tests.blood) check every placement of a surrogate pair and reversed surrogate classes at widths 127, 128 and 129, cursor behavior after strict rejection and the zero-allocation bound on short ASCII.

## Release measurements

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
