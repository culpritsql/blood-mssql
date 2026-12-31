# Value codec proof obligations

These checks cover [D01–D06](../conformance.md) in the supported [MS-TDS 42.0](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/) profile, plus MONEY, SMALLMONEY, SMALLDATETIME and DATETIME. They exercise the [pure value codec](../../tds/codec/) and [checked byte readers](../../tds/bytes.blood). The input starts at a field boundary in an assembled message. [Row decoding](server-wire.md) separately covers NBCROW omission, column order and publication of replies.

## Exact state exploration

Blood's `verify` library exhausts the abstract graph, checks invariants and deadlocks, and proves eventual arrival at a terminal state. Terminal states admit an idle self-loop. The finite input bounds force progress without a fairness assumption. Conformance checks enabled and refused actions. Output refinement preserves concrete snapshots and checks effects on incoming edges even when several edges reach the same state.

| Model | Abstract states / edges / depth | Concrete states / edges / depth | Obligations |
| --- | ---: | ---: | --- |
| [Scalar](../../tds/codec/scalar_model_tests.blood) | 29 / 5,000 / 3 | 85 / 5,056 / 2 | From metadata, select a fixed or nullable type, then supply a zero-filled value, NULL, invalid length or truncation. All declaration and length octets for six nullable tags, eleven fixed tags, bare JSON, truncated VECTOR and every unsupported tag. Check type, width, value, cursor and error class. |
| [Short fields](../../tds/codec/short_model_tests.blood) | 704 / 1,753 / 3 | 723 / 1,772 / 2 | From an empty cursor, choose a pair of adjacent fields. The first is complete. The second may end at any byte. Continue only on first-field success. Compare typed output, precise failure stage and cumulative reader position. |
| [Partially length-prefixed values](../../tds/codec/plp_model_tests.blood) | 87 / 529 / 4 | 87 / 529 / 3 | From a total or its cut, admit chunks and a terminator. All partitions through four received bytes, lengths 0–4, truncated inputs and selected extremes including the 16 MiB limit, NULL and unknown totals. Compare retained bytes, consumed bytes and completion or rejection. |

The short-field alphabet has 15 witnesses including empty, typed NULL, binary, rowversion, three text encodings, invalid lengths and malformed text. Their 70 possible second-field prefixes give 1,050 starts. The 10 legal first witnesses permit 700 second reads, of which 100 finish both fields. The buffer is reconstructed from the chosen pair on restore. The next read seeks to the cursor returned by the real decoder. A first error blocks further reads in this harness.

The models assert reachability of outcomes and reject deliberate changes to NULL handling, empty binary, the PLP sum check and the final cursor. Metadata, scalar magnitude and text content beyond each finite alphabet have separate checks below.

## Direct finite checks

Counts describe executions over the stated input axes. Different rows can revisit the same input. A sweep of each byte position holds its neighbors fixed. It does not enumerate the product of all positions.

| Check | Domain and independent expectation |
| --- | --- |
| [Declarations](../../tds/codec/type_info_tests.blood) · D01 | All 65,536 declaration words for six short string or binary tags, including MAX. Every DATE length, every scale octet on each of three modern time tags and all payload lengths at each legal scale. Decimal metadata uses the bit length of the largest coefficient from `std.bigint`. |
| [Short values](../../tds/codec/short_tests.blood) · D01, D03 | All 327,680 combinations of a length word and five encodings at capacity eight. A rowversion requires exactly eight non-null bytes. For every binary width 0–8,000, check exact fit, excess and, when nonempty, a one-byte truncation. Compare RPC bytes for all 8,001 binary and 4,001 NVARCHAR short lengths. |
| [Integer, currency and UUID](../../tds/codec/permutation_tests.blood) · D02, D05 | All BIT and TINYINT octets and all 65,536 SMALLINT values. INT and BIGINT vary each octet through 256 values on one background. UUID, MONEY and SMALLMONEY vary each octet over zero and distinct-byte backgrounds, giving 8,192, 4,096 and 2,048 checks. Explicit byte maps cover the two MONEY words and [Microsoft GUID field order](https://learn.microsoft.com/en-us/dotnet/api/system.guid.tobytearray?view=net-10.0). |
| [IEEE 754](../../tds/codec/scalar_frame_tests.blood) · D02 | Both signs, every exponent and four fractions at each width, 18,432 patterns. Compare exact bits for finite values including negative zero. Reject infinity and NaN in fixed and nullable row forms and on parameter writes. |
| [Decimal metadata](../../tds/codec/type_info_tests.blood) and [limits](../../tds/codec/decimal_tests.blood) · D05 | Each of DECIMAL and NUMERIC sees all 65,536 precision/scale pairs and every capacity octet at each legal precision. All 779 legal pairs test both signs of the largest valid coefficient, the exclusive power-of-ten bound and a typed NULL. |
| [Decimal payloads](../../tds/codec/decimal_width_tests.blood) · D05 | All length octets on 188 compatible tag, precision and capacity triples at scale zero, 48,128 probes. All sign octets with coefficients 0 and 1 on 380 legal width combinations, 194,560 probes. Each of 16 magnitude octets varies over a zero background at both signs and 38 precisions, 311,296 probes against independent decimal digit counts. |

A SQL Server response can advertise a 17-byte DECIMAL capacity even for precision one. The payload still has a sign and a whole number of 32-bit limbs within the limit for its precision. The codec rejects a negative DECIMAL zero, NaNs and infinities. REAL and FLOAT preserve either sign of IEEE zero. The [byte fixtures](../../tds/codec/fixture_tests.blood) independently check type declarations, typed NULLs, absolute boundaries and truncation.

### Text and MAX data

* [Unicode](../../tds/bytes_unicode_tests.blood) generates numeric [UTF-16LE](https://www.rfc-editor.org/rfc/rfc2781#section-2) and [UTF-8](https://www.rfc-editor.org/rfc/rfc3629#section-3) encodings. Blocks of 1,024 cover all 63,488 BMP scalars and all 1,048,576 surrogate pairs. Compare decoded UTF-8 bytes, code-unit counts, encoded UTF-16LE bytes and the cursor. Every isolated surrogate fails. For two-unit strings all 65,536 high-byte pairs are checked with fixed low bytes, of which 61,520 are valid.
* [UTF-8 grammar](../../tds/codec/utf8_tests.blood) checks all one- and two-byte strings, all lead and second-byte pairs from lead 0xE0 through 0xFF with representative continuations and a one-byte cut, and every possible third and fourth byte after valid prefixes. These 88,832 probes use [RFC 3629 section 4](https://www.rfc-editor.org/rfc/rfc3629#section-4).
* [Collation](../../tds/codec/collation_tests.blood) tests all 20-bit locale IDs with sort zero and the UTF-8 bit clear or set. Separately, every 12-bit flag and version pattern crosses all sort IDs for locales 1033 and 1081. This covers 4,194,304 decisions. All 256 Western bytes are checked individually and together against the [Windows-1252 index](https://encoding.spec.whatwg.org/index-windows-1252.txt). The [extended checks](extended-types.md) cover the other eleven single-byte pages, all four double-byte pages and the compiled selection rule.
* [PLP text and binary](../../tds/codec/plp_text_tests.blood) checks every byte partition with exact and unknown totals. All strings of up to four units from NUL, euro, high and low surrogate witnesses give 69,906 reads. Each byte of one UTF-8 witness at each width 1–4 varies through 256 values, giving 75,264 reads across UTF-8, Windows-1252 and binary. The following marker must remain unread on success and malformed text. [Ownership checks](../../tds/codec/owned_values_tests.blood) clear the input after reading.

### Calendars and clocks

| Check | Domain and independent expectation |
| --- | --- |
| [Calendar](../../tds/codec/calendar_tests.blood) · D06 | `std.time` computes the civil bounds. All 16,777,216 three-byte DATE ordinals exercise the reader and validity check, with writes for all legal dates. SMALLDATETIME visits all day and minute words separately. DATETIME exercises every legal signed day at tick zero, its validator at every tick of a 300 Hz day plus the next midnight, and 393,216 high- or low-word substitutions at the three field boundaries. |
| [Clock](../../tds/codec/clock_tests.blood) · D06 | Decimal powers and the last ordinal of a day determine scale and width. Across eight scales, exercise 11,111,111 representable fractions within the first second, 11,111,103 nonzero precision remainders at noon, and 691,208 DATETIME2 whole seconds including 24:00. |
| [Offsets](../../tds/codec/offset_tests.blood) · D06 | All 65,536 signed offset words at each scale on one interior day. All 1,681 legal offsets at each scale on both calendar edges, with UTC endpoints, the nonzero-offset local midnight and its adjacent units, plus the first invalid UTC day. These 524,288 and 147,880 checks compare full parameter writes and row reads against absolute tick arithmetic for [SQL Server UTC and local date limits](https://learn.microsoft.com/en-us/sql/t-sql/data-types/datetimeoffset-transact-sql?view=sql-server-ver17). |

## TIME fields

The [word fixtures](../../tds/codec/time_word_tests.blood) reuse the independent scale and width calculations from the [exhaustive clock tests](../../tds/codec/clock_tests.blood). Each scale receives zero, the last legal ordinal, the next midnight, the largest word and both sides of each interior byte carry. These 80 words check exact consumption and the adjacent byte. For the 64 legal words, 396 append cases vary the spare capacity from zero to one byte more than required. The fixture starts unaligned with three existing bytes. Reading and appending into sufficient capacity have zero-allocation checks.

All 32 proper prefixes of the eight legal fields and 1,488 invalid-scale cases check rejection before any cursor movement. The invalid scales each receive zero through five available bytes. A complete out-of-day field advances by its declared width. The [compiled contracts](symbolic-values.md#cursor-and-payload) quantify the underlying byte values.

### Local timing

Blood 0.0.27 release builds ran on a shared Apple M4 Pro with macOS 26.7.5. Each comparison alternated execution order over 12 process pairs. Each process discarded the first of seven batches. Cells show nanoseconds per field before and after the change, using the median of the process medians across the scales of each width. The first field holds the last ordinal before midnight. For zero-based positions `i ≥ 1`, the ordinal is `((i − 1) × 986203115687) mod (86400 × 10^scale)`. The direct reader and writer processed 131,072 fields per batch with a three-byte prefix and reserved output. A separate correctness pass compared the complete output with octets derived by dividing by powers of 256.

| Width | One read | One write | Read in a run of 256 | Write in a run of 256 |
| --- | ---: | ---: | ---: | ---: |
| 3 bytes | 4.60 → 2.75 | 7.24 → 4.12 | 2.10 → 0.97 | 1.17 → 1.20 |
| 4 bytes | 4.73 → 2.93 | 7.19 → 3.86 | 1.85 → 1.19 | 1.42 → 0.64 |
| 5 bytes | 4.97 → 3.04 | 8.98 → 4.14 | 2.12 → 1.18 | 1.72 → 0.78 |

A separate executable used only the public reply and RPC APIs. Each batch processed 16,384 fields. The reply had one TIME column and a SELECT count. The RPC encoded `select @P1` with one or 256 bound values. The checks compared every decoded field and every encoded argument. These timings include allocation and disposal and exclude networking and SQL execution.

| Width | One-row reply | One-argument RPC | Reply with 256 rows | RPC with 256 arguments |
| --- | ---: | ---: | ---: | ---: |
| 3 bytes | 142.24 → 141.02 | 176.63 → 180.49 | 35.11 → 34.60 | 45.87 → 44.47 |
| 4 bytes | 142.66 → 140.55 | 181.48 → 175.83 | 35.64 → 34.75 | 46.40 → 46.13 |
| 5 bytes | 142.77 → 140.93 | 179.37 → 176.04 | 35.40 → 34.58 | 46.24 → 46.06 |

The three-byte run of writes was slightly slower. One-argument RPC varied with the executable. In the direct probe, which also timed 2,048 fields per batch through the public APIs, it rose from 148–156 ns to 159–163 ns. Total median process CPU for the dedicated public API workloads was nearly flat at 377 → 378 ms. The direct gains do not establish an end-to-end speedup.

First-call allocation counts and reported heap bytes were unchanged for every scale and workload. Reads and reserved writes used no heap allocations. Replies used 6 allocations for one row and 267 for 256 rows. RPC requests used 2 and 3. A separate growth check varied the prefix from 0 through 17 and the requested spare capacity from 0 through 6. All 1,008 combinations matched the previous prefix, bytes, final capacity and heap counters.

The unmodified ThreadSanitizer tests ran as four alternating pairs of the compiled test processes. Median user plus system CPU dropped from 10.813 to 8.512 seconds for the 11,111,111 fractions and 2.357 to 2.257 seconds for the 691,208 DATETIME2 seconds. Median elapsed times were 14.094 → 11.151 and 3.463 → 3.067 seconds respectively. Host load affects these measurements.

## Materialization and memory

The [limits](../../tds/limits.blood) apply to an individual response. A body can contain up to 16 MiB across all packets, 256 sets, 4,096 columns per set, 100,000 rows, 1,000,000 cells, 4,096 statement counts and 256 diagnostics. The [row decoder](../../tds/response/rows.blood) charges the entire row width even for omitted NULLs. A compressed row saves wire bytes while retaining its full logical size. A [PLP total](../../tds/codec/data.blood) cannot reserve memory on its own. Only complete chunks grow the accumulator.

Each character from a supported Windows or OEM page consumes one or two input bytes and produces at most three UTF-8 bytes. Each UTF-16 code unit also contributes at most three UTF-8 bytes. Binary and valid UTF-8 preserve their byte counts. Consequently variable text and binary payloads together have a conservative 48 MiB logical bound per 16 MiB message. The bound excludes row and column records, separately owned variant bases and metadata boxes, temporary buffers, capacity slack, the caller's other values and TLS. The adapter's [run_batch](../../mssql.sql/lib.blood) retains successive replies, so memory for a batch depends on its operations.

### Local measurements

A standalone, temporary Blood consumer linked the unmodified codec, constructed synthetic unframed bodies, called `decode_reply_detailed`, zeroized the input and checked returned content or the failure class. One process per row ran on macOS 26.7.5 build 25G450, arm64, Blood 0.0.27 compiler `fcb6d629`, release build. The last column is the total maximum resident set size in bytes reported by macOS `/usr/bin/time -l`, including the fixture buffer. The same executable reporting type sizes alone used 1,703,936 bytes. On this target `Value` occupied 32 bytes, `Column` 56, `RowSet` 64 and `Vec<Value>` 24, before separately allocated storage.

| Synthetic response | Wire bytes | Observed outcome | Peak RSS bytes |
| --- | ---: | --- | ---: |
| PLP hint for 16 MiB with no chunk data | 31 | Protocol error | 1,720,320 |
| One VARCHAR(MAX) of Windows-1252 byte 0x80 | 16,777,216 | 50,331,504 UTF-8 bytes | 85,704,704 |
| One VARCHAR(MAX) of Windows-1251 byte 0x88 | 16,777,216 | 50,331,504 UTF-8 bytes | 85,721,088 |
| One NVARCHAR(MAX) of U+0800 | 16,777,216 | 25,165,752 UTF-8 bytes | 102,547,456 |
| One VARBINARY(MAX) | 16,777,216 | 16,777,173 binary bytes | 35,356,672 |
| Unknown total with one-byte binary chunks | 16,777,214 | 3,355,435 binary bytes | 25,247,744 |
| 100,000 rows of ten 14-byte Western strings | 16,100,166 | 42,000,000 UTF-8 bytes | 140,820,480 |
| Same row body in cancellation mode | 16,100,166 | No retained rows | 18,563,072 |
| 100,000 rows of ten sql_variant values | 7,100,136 | 1,000,000 owned TINYINT bases | 109,133,824 |
| 256 sets with 4,096 UDT columns and empty names | 15,732,736 | 1,048,576 owned metadata boxes | 200,261,632 |
| 256 sets, 1,045,056 columns, 1,000,000 cells, compressed NULLs and one Western MAX field | 16,777,216 | 24,862,212 UTF-8 bytes | 151,093,248 |
| 256 INFO diagnostics filled with U+0800 | 16,777,215 | 25,159,275 UTF-8 bytes | 48,316,416 |

After adding the four double-byte pages, the same consumer on the same platform used 1,753,088 bytes on its type-size probe. A 16 MiB VARCHAR(MAX) response of repeated CP932 byte 0xB6 or CP936 byte 0x80 produced 50,331,504 verified UTF-8 bytes. The two processes peaked at 85,753,856 and 85,770,240 bytes respectively. Replacing only the last CP932 byte with an incomplete 0x81 lead produced a protocol error and a 35,389,440-byte peak.

Late invalid UTF-8 and UTF-16, an excessive final cell length and a missing PLP terminator produced protocol errors. A late server ERROR followed by truncated DONE or an excess row preserved the server number on the structural failure. In a separate process, 128 successive decodes of the 256-set mixed body reached 304,381,952 bytes peak RSS. The macOS `leaks` tool found zero leaked bytes at exit after four such decodes. These observations depend on the allocator, build and workload. They give no process memory ceiling and exclude the network path and application conversions.

## Reproduce and interpret

From the repository root, run `blood test tds/bytes_tests.blood tds/bytes_unicode_tests.blood tds/codec --engine native --frozen`. Repeat with `--guard` or with `--engine vm --skip-tag large` in place of the native engine. The VM selection excludes the largest finite sweeps and the scalar and short-field model tests.

From `tools`, run `blood run --frozen -- proofs` for the [cursor](../../verification/smt/cursor.smt2), [wire](../../verification/smt/wire.smt2), [decimal](../../verification/smt/decimal.smt2) and [time](../../verification/smt/time.smt2) arithmetic obligations among the solver suites. Run `blood run --frozen -- mutations` for [production value edits](../../tools/proofs/value_mutants.blood) and [other source edits](../../tools/proofs/specimens.blood). Each mutation requires a passing baseline and failure at its selected assertion in an isolated copy.

The solver checks written formulas. The Blood probes link those decisions to implementation behavior over the declared domains. The evidence leaves arbitrary-length messages, all joint byte combinations, compiler and standard library internals, and interoperability across server builds outside the formal claim. Seeded [properties](../../tds/codec/property_tests.blood) and live SQL Server runs provide separate observations.
