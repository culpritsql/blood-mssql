# Code-page replacement in incoming values

[TextDecoding.code_page](../../tds/text_decoding.blood) defaults to `.Reject`. With `.Replace`, a malformed sequence in supported row or output text produces U+FFFD. This loses the original bytes. Unknown collations, broken framing and oversized fields still fail. UTF-16 has a separate policy. This page covers the twelve single-byte and four double-byte encodings. It excludes UTF-8, XML, metadata and protocol strings. Outbound code-page conversion always requires an exact mapping.

## Boundaries

The [single-byte decoder](../../tds/codec/character.blood) replaces one undefined high byte at a time. ASCII includes NUL. The [double-byte decoder](../../tds/codec/double_byte.blood) checks a single-byte mapping first. A defined pair consumes both bytes. For an unmatched lead the decoder emits one replacement and advances by the following rule.

| Next byte | Action | Example input in CP932 | Result |
| --- | --- | --- | --- |
| Missing | End the field | `81` | `�` |
| ASCII, including DEL | Retry as the next character | `81 22` | `�"` |
| Non-ASCII | Consume the trail with its lead | `85 93 93 FA` | `�日` |

Preserving ASCII protects the meaning of delimiters after damaged text. Retrying every non-ASCII trail could absorb a valid character from the suffix. This rule applies only on a missing pair. A valid pair with an ASCII trail still consumes both bytes. The field is reassembled before conversion, so PLP chunk boundaries have no effect.

Both decoding policies use the [Microsoft tables](../../verification/collations/README.md). For example, `FF` alone in CP936 is U+F8F5, and `81 30 81 30` recovers to `�0�0`. GB18030 four-byte extensions are outside CP936. No BOM detection or encoding switch occurs.

## Executable evidence

The [single-byte check](../../tds/codec/codepage_replacement_tests.blood) enumerates 3,072 positions. All 2,967 accepted positions keep their values. Exactly 105 unassigned high bytes become U+FFFD. Whole-page concatenation checks the sizing and emission passes together. A 16,777,217-byte input exercises both size limits under both policies.

The [double-byte checks](../../tds/codec/codepage_replacement_domains_tests.blood) cover 1,024 one-byte and 262,144 two-byte inputs. They compare strict successes, measure recovered UTF-8 sizes and inspect the first cursor on failed pairs. The last column also counts a valid single followed by a dangling lead.

| Page | Lone leads | Retried ASCII | Consumed non-ASCII | Strict failures on two bytes |
| --- | ---: | ---: | ---: | ---: |
| 932 | 60 | 4,387 | 1,364 | 17,511 |
| 936 | 126 | 8,190 | 126 | 24,696 |
| 949 | 126 | 12,522 | 2,498 | 31,400 |
| 950 | 126 | 8,190 | 4,346 | 28,916 |

Each expected digest was computed separately from the pinned `MBTABLE` and `DBCSTABLE` inputs. To reproduce it, visit the two-byte integers 0 through 65,535 in order, high byte first. For a defined first single, append its scalar and then the second single or U+FFFD if missing. Otherwise append the defined pair, or U+FFFD followed only by an ASCII trail. Prefix each resulting UTF-8 string by its byte count in one byte. Hash the concatenation with SHA-256. These fingerprints detect differences across the full corpus subject to the digest comparison. They complement literal checks for delimiters, private-use characters and intact suffixes.

## Proof scope

The [compiled scalar contract](../../verification/llvm/tds.codepage_scalar.saw) quantifies over all 256 bytes, both policies and the 20 internal encoding tags. Expected high-byte values use the independent [CPython fixtures](../../tds/codec/code_pages_tests.blood) and the [CP1252 index](../../tds/codec/collation_tests.blood). The [compiled recovery contract](../../verification/llvm/tds.malformed_double_byte.saw) covers every byte array up to 16 MiB and every legal cursor after the lead. It checks the resulting cursor and either Protocol or U+FFFD. Changing the expected scalar to a question mark or treating DEL as non-ASCII produced SAW counterexamples.

[Five Z3 lemmas](../../verification/smt/replacement.smt2) establish step progress, ASCII retry, preservation of strict results and the two sizing invariants for arbitrary valid BMP tables. Each guard and changed rule has a witness. In the double-byte loop, after consuming `i` bytes, the charged prefix occupies at most `3i` UTF-8 bytes. The single-byte loop starts with the input length and adds the excess for each mapped high byte. With a 16 MiB input cap both reservations are bounded by 50,331,648 bytes. The model assumes high single-byte assignments are non-ASCII and excludes surrogate mappings. The executable tables and independent fixtures check those premises. This evidence leaves the composition of the two loops, allocator behavior, and application interpretation of replaced text outside the compiled proofs.
