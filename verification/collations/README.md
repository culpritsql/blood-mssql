# Reproducing the Windows code page tables

The [Blood generator](main.blood) is a standalone, standard-library-only package. The driver uses its checked-in constants directly, without a build step, network access or runtime conversion service.

## Pinned sources

Save these 19 Microsoft mapping files from the Unicode Consortium's archive in a local directory outside the repository. Keep the filenames, original line endings and raw bytes. Copy the checked-in [Unicode License v3](LICENSE-UNICODE.txt) to the same directory under its existing name. The generator verifies each file against the SHA-256 digest in [sources.blood](sources.blood) before parsing it.

| Archive directory | Files |
| --- | --- |
| [Windows mappings](https://www.unicode.org/Public/MAPPINGS/VENDORS/MICSFT/WINDOWS/) | CP874.TXT, CP932.TXT, CP936.TXT, CP949.TXT, CP950.TXT, CP1250.TXT, CP1251.TXT, CP1253.TXT, CP1254.TXT, CP1255.TXT, CP1256.TXT, CP1257.TXT, CP1258.TXT |
| [OEM mappings](https://www.unicode.org/Public/MAPPINGS/VENDORS/MICSFT/PC/) | CP437.TXT, CP850.TXT |
| [Windows mapping format](https://www.unicode.org/Public/MAPPINGS/VENDORS/MICSFT/WindowsBestFit/readme.txt) | [bestfit932.txt](https://www.unicode.org/Public/MAPPINGS/VENDORS/MICSFT/WindowsBestFit/bestfit932.txt), [bestfit936.txt](https://www.unicode.org/Public/MAPPINGS/VENDORS/MICSFT/WindowsBestFit/bestfit936.txt), [bestfit949.txt](https://www.unicode.org/Public/MAPPINGS/VENDORS/MICSFT/WindowsBestFit/bestfit949.txt), [bestfit950.txt](https://www.unicode.org/Public/MAPPINGS/VENDORS/MICSFT/WindowsBestFit/bestfit950.txt) |
| [Unicode license](https://www.unicode.org/license.txt) | LICENSE-UNICODE.txt, also retained in [the generated TDS source](../../tds/codec/code_pages.blood) |

Blood's standard library already implements the [Windows-1252 index](https://encoding.spec.whatwg.org/index-windows-1252.txt) used by the driver. The generator uses `std.text.windows_1252_char` from the pinned Blood toolchain for the reverse index. This preserves the decoder’s five C1 control mappings.

## Offline commands

With Blood 0.0.30, run these commands from `verification/collations`. Replace `/path/to/inputs` with the directory above.

```text
blood test --frozen --engine native
blood test --frozen --engine vm
blood run --frozen --release -- --check /path/to/inputs ../../tds/codec
```

To regenerate, direct `--write` to an existing empty directory, inspect the five outputs and compare them with the current files.

```text
blood run --frozen --release -- --write /path/to/inputs /path/to/output
```

Generation verifies and converts every input before writing. A missing input, changed digest, malformed mapping or stale output under `--check` gives a nonzero exit. The output files are written independently, so a filesystem error during `--write` can leave a partial output directory.

## Mapping policy

The [parser](records.blood) processes numeric fields in ASCII. Comments in the Windows files can use the local code page. The two OEM files end with a DOS EOF marker. The [mapping checks](mapping.blood) require ASCII identity, preserve NUL, reject duplicate definitions and check the shape of the lead-byte ranges.

* Each generated single-byte table stores the 128 high byte positions of its CP file. The decoder rejects an undefined high byte by default. [Optional replacement](../../docs/proofs/codepage-replacement.md) leaves the tables and the writer unchanged.
* [Single-byte output](reverse.blood) groups Unicode scalars into 64-position blocks. Each page begins with a 256-byte directory followed by one 64-byte row for each nonempty block. A directory byte is the row's starting offset divided by 64. A zero directory entry or zero leaf byte means there is no non-ASCII spelling. ASCII, including NUL, is handled directly. The generator rejects ASCII aliases, duplicate non-ASCII scalars and any defined mapping outside the directory. All twelve relations are one-to-one on their defined high bytes. A duplicate cannot silently change the preferred spelling.
* For each double-byte page, `MBTABLE` and `DBCSTABLE` provide the Windows decoding relation, including defined private-use extensions. Every defined position in the corresponding CP file must agree. The two-byte key places the first byte in the high octet. Single-byte keys are 0–255.
* The reverse index retains a `WCTABLE` pair only when decoding its code reproduces the Unicode scalar exactly. Every decoded scalar must have a retained spelling. This admits Windows' canonical spelling of aliases and rules out best-fit substitutions.

| Page | Singles | Pairs | Canonical spellings | Extra spellings on input | Best-fit entries omitted |
| --- | ---: | ---: | ---: | ---: | ---: |
| 932 | 196 | 9,609 | 9,402 | 403 | 84 |
| 936 | 130 | 23,940 | 24,070 | 0 | 412 |
| 949 | 130 | 17,236 | 17,366 | 0 | 394 |
| 950 | 130 | 19,720 | 19,840 | 10 | 481 |

[Rendering](render.blood) uses one immutable row per high byte in each direction. Empty rows contain no mappings. Other rows contain 256 four-digit hexadecimal words in low-byte order. Word zero denotes an undefined nonzero key. ASCII is handled directly, so U+0000 remains distinct. This representation uses a bounded number of lookups without reconstructing a mapping or allocating a table per value.

From the repository root, `blood test tds/codec/double_byte_domains_tests.blood --engine native --frozen` checks all one- and two-byte inputs and all BMP positions. Its independently captured fingerprints serialize the two uncompressed mappings in key order as 65,536 little-endian 16-bit words each, with zero at missing positions. The [symbolic proof](../llvm/tds.page_entry.saw) separately checks the compiled lookup for both possible row sizes, every low byte and arbitrary contents. See [the extended profile](../../docs/proofs/extended-types.md) for wire behavior and limits.
