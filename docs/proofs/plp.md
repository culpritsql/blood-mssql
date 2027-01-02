# Partially length-prefixed values

[MS-TDS 42.0 §2.2.5.2.3](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/) frames a value with an eight-byte little-endian total and a sequence of four-byte little-endian chunk counts and bodies. The total `2⁶⁴ − 1` is NULL and ends the field immediately. The next lower value means unknown length. Every non-NULL value ends with a zero count. Lengths count bytes, so a chunk boundary may divide a character.

The [reader](../../tds/codec/data.blood) can borrow a complete single piece. For a fragmented field, it either appends each validated piece or [measures the complete field before copying its pieces](symbolic-data.md#plp-loop-and-cleanup). It decodes characters once, after the terminator. The [scanner](../../tds/response/stream/plp.blood) can reserve the future end of a chunk before the body arrives. The [declared value writer](../../tds/codec/declared_value.blood) chooses either total mode and emits at most one nonempty chunk.

## Compiled contracts

These 26 SAW goals run the emitted functions under the [LLVM proof procedure](../../verification/llvm/README.md). Each of the seven functions has one altered postcondition that must yield a counterexample. Counts refer to symbolic goals, independent of domain size.

| Contract | Goals | Scope | Wrong expectation |
| --- | ---: | --- | --- |
| [start_plp](../../verification/llvm/tds.start_plp.saw) | 1 | Every total and truncation. Consume eight bytes or none. Check error class, absence or the exact empty stream, including null storage and zero allocation capacity. | Move the unknown marker down by one. |
| [read_plp_piece](../../verification/llvm/tds.read_plp_piece.saw) | 2 | Independent 64-bit total, capacity and received count. Compare a widened sum against message, total and capacity bounds. Observe result, error class, exact cursor, accepted length and every byte of nonempty spans. | Leave the cursor before a successfully read body. |
| [read_plp_chunk](../../verification/llvm/tds.read_plp_chunk.saw) | 3 | Fresh vector or private storage, split at the 16-byte copy threshold. Compare the entire destination, owner, total, capacity, logical length, cursor and outcome. Stops and errors preserve the stream. | Copy bytes starting at the count. |
| [plan_cell](../../verification/llvm/tds.plan_cell.saw) | 3 | All 27 × 27 typed NULL pairs, both type parameter bytes, 22 formats and every 32-bit width. Also binary lengths through 2⁶³ − 1 for 20 data encodings, UTF-8 heap lengths through 2⁶³ − 1 and inline lengths 0–23. Check type and width refusal, early text limit, PLP charge and absence of variant data. | Charge eight bytes for an empty value. |
| [push_value_length](../../verification/llvm/tds.push_value_length.saw) | 1 | Text and binary MAX, XML, UDT and JSON, every data encoding and either total mode. Check the header and optional count for every payload length through 16 MiB. NULL requires length zero. | Emit the NULL marker for unknown length. |
| [push_cell](../../verification/llvm/tds.push_cell.saw) | 11 | Complete binary and UTF-8 frames, inline text, empty binary and text, five PLP NULL types at MAX width, and every preflight charge exceeding the remaining budget. Four additional goals check bulk JSON over NVARCHAR(MAX). A [partition law](../../verification/llvm/readers.saw) checks all UTF-8 widths in both inline and external storage. Widths one through three share a symbolic byte. Width four is separate. | Copy the payload one byte early. |
| [finish_value](../../verification/llvm/tds.finish_value.saw) | 1 | All 27 logical types, all 32-bit widths and both NULL states. Only a non-NULL PLP field appends four zero bytes. | Use a nonzero terminator. |

RPC arguments, TVP cells and bulk rows share this termination rule. The separate [parameter contracts](symbolic-parameters.md) check the planned byte counts and distinguish an empty value from a typed NULL.

The [reader setup](../../verification/llvm/readers.saw) ranges over all initialized input arrays with `0 ≤ position ≤ length ≤ 16 MiB`. A truncated chunk count advances zero bytes. A complete count advances four even if the body is short or excessive. Only a successful nonempty chunk advances by its body length. For `read_plp_chunk`, a fresh vector has zero room. Otherwise `used ≤ room ≤ 32 MiB` and the entire writable allocation starts with arbitrary initialized bytes. Every successful append must fit its existing storage. The postcondition binds the complete allocation and compares at a universally quantified byte offset chosen before execution. Every offset below capacity must match the old prefix, copied body or unchanged spare suffix. Empty storage has no readable offset. The separate span contract reads back the complete symbolic payload from the returned pointer. SAW represents bytes beyond that comparison prefix with zero padding. The [legacy LOB contract](lob.md) uses the same mechanism.

The output contracts assume disjoint, initialized, private storage with `used ≤ room ≤ 16 MiB` and enough space for each successful operation. They preserve the pointer and capacity, arbitrary prefix and unused suffix. Complete frames use a matching plan, independently checked in the covered cases. Nonempty owned inputs have capacity equal to length, from 1 through 16,777,200 bytes. Empty inputs use null pointers. For inline UTF-8 lengths 1–23 the destination is 40 bytes with one preexisting byte. The byte-copy cases accept arbitrary bytes, including impossible string representations. The [bulk JSON](native-types.md) cases use a single Unicode scalar of each UTF-8 width in both string layouts. They check UTF-16LE conversion and unknown-total framing independently of document syntax. The refusal case initializes only the plan's charge and checks a 65-bit sum, a Limit result and unchanged destination. Header checks on private UDT representations confer no public support for binding a UDT.

`read_plp_chunk` uses LLVM's hot/cold split to outline growth paths. The guard that excludes growth on a successful append is explicit in the contract. That contract, the payload check in `read_plp_piece` and `push_cell` use What4 evaluation and Z3 for path satisfiability. No function overrides replace the executed logic. These checks depend on the pinned Blood layout, LLVM transforms, SAW's symbolic memory implementation and solver correctness.

## Composition and truncation

[Eight SMT obligations](../../verification/smt/plp.smt2) use integer arithmetic and arrays. Each checks a satisfiable domain, an unsatisfiable negated claim and a satisfiable counterexample to a changed rule. The connection from these equations to the compiled contracts and executable refinements is reviewed manually.

For an active stream after `k` nonempty chunks with `b` payload bytes, the next count starts at `base + 8 + 4k + b`. The invariant requires `0 ≤ k ≤ b ≤ capacity ≤ 16 MiB`, no excess over the declared total, and room for a final count. Zero chunks and zero payload coincide. A bounded known total must fit the column capacity.

* `open` and `commit` establish the invariant and preserve it on each admitted positive count. The remaining wire budget strictly decreases. `pending` covers an incomplete reserved body, including every later prefix short of its end. These use the [total](../../verification/llvm/tds.scan_plp_total.saw) and [chunk](../../verification/llvm/tds.scan_plp_chunk.saw) scanner decisions. A scanner reservation alone cannot validate a narrower UDT column.
* `append` proves the content step at an arbitrary destination index. Given agreement with the logical prefix and an exact next chunk, each byte is either preserved or copied from its corresponding payload position. `finish` proves the final offset and bounds. At base zero a 16 MiB field can fit at most 3,355,440 one-byte chunks or 16,777,200 bytes in one chunk.
* `split` maps any byte of any one- through four-byte character window across any two-chunk split and back, skipping the count. It covers odd UTF-16 boundaries and splits inside surrogate pairs. Character validity is a separate obligation in the [value tests](values.md).
* `writer` proves the NULL, empty and nonempty charges of 8, 12 and `16 + b` bytes. `cuts` proves the greatest complete boundary consumed on every prefix of a valid emitted field, including prefixes extending beyond the terminator.

This establishes the step equations under the stated assumptions. Full execution of the unbounded allocating loop, allocator behavior, every text converter and the entire call chain together are outside the compiled proof.

## Executable evidence

[Chunk tests](../../tds/codec/plp_chunk_tests.blood) cover 4,410 counter combinations including integer extremes and exact error precedence. Another 3,084 cases append 1–257 bytes after six prefix sizes with and without reserved space, then force a cumulative capacity failure and check the next unread byte. All 256 tails of `F0 9F 98 xx` run with both full and spare buffers. Both paths preserve valid bytes and report the same Protocol error on malformed UTF-8.

[Composition tests](../../tds/codec/plp_composition_tests.blood) compare 82 frames against independent little-endian fixtures. They read 3,100 truncated inputs, 82 complete inputs and 82 with a trailing sentinel. All 114 two-chunk splits of the selected UTF-8, UTF-16, CP1252, CP932, CP936, CP949, CP950 and XML texts check reassembly in both modes. A full-size case tests exact 16 MiB admission, one extra prefix byte and one extra payload byte. The [finite state model](../../tds/codec/plp_model_tests.blood) separately checks 87 states and 529 transitions.

In isolated source mutation trials eight passing witnesses each became an assertion failure. Changes omitted the prior capacity charge, accepted an early stop, lost the first copied byte, repaired malformed UTF-8 on either storage path, confused NULL with unknown in the reader or writer, or decremented the emitted count.

## Ownership and measurements

`finish_plp_utf8` transfers ownership into a string only if the byte vector is full. Otherwise it validates and copies to avoid retaining a potentially large unused suffix. No allocation is requested from a length hint. Binary and UDT retain the existing vector representation.

The following local comparison used Blood 0.0.27 `fcb6d629` release on arm64 macOS 26.7.5 `25G450`. Before denotes the original reader that always copied UTF-8. After includes the inlined piece reader and guarded transfer. Each synthetic, unframed reply ran through `tds.decode_reply_detailed` in a separate process. Maximum resident bytes include the input and process overhead, measured by `/usr/bin/time -l`.

| Reply | Wire bytes | Before | After |
| --- | ---: | ---: | ---: |
| No payload baseline | 0 | 1,753,088 | 1,736,704 |
| Known total of 16 MiB with missing body | 31 | 1,802,240 | 1,802,240 |
| One UTF-8 chunk of 16,777,168 ASCII bytes | 16,777,216 | 52,232,192 | 35,405,824 |
| One binary chunk, known total | 16,777,216 | 35,422,208 | 35,405,824 |
| One binary chunk, unknown total | 16,777,216 | 35,422,208 | 35,422,208 |
| 3,355,435 one-byte binary chunks, known total | 16,777,214 | 25,296,896 | 25,280,512 |
| Same chunks, unknown total | 16,777,214 | 25,296,896 | 25,329,664 |
| 900,000 one-byte binary fields, known totals | 15,390,116 | 99,090,432 | 100,728,832 |
| Same fields, unknown totals | 15,390,116 | 99,090,432 | 99,106,816 |

For both total modes one 7,000,000-byte UTF-8 chunk retained 7,000,000 bytes after conversion, down from 8,388,608. Appending one more byte retained 8,388,608 in both versions. Unconditionally taking the fragmented allocation would have retained 14,000,000. The separate binary fields retained 21,600,000 bytes in total in both versions. The single heavily fragmented field retained 4,194,304.

For the 3,355,435-chunk case, median decode time across three processes with nine runs each changed from 9,332 to 9,185 µs with known totals and from 9,634 to 8,938 µs with unknown totals. Timings on this shared host varied substantially, especially across many separate fields. These measurements are examples, with no universal performance or resident-memory bound.

The probe zeroed its input before checking owned results. macOS `leaks` reported zero leaked bytes in separate five-iteration probes for a missing body, missing terminator, late invalid UTF-8 and late invalid UTF-16. Temporary field storage is released without a guarantee of query-byte erasure. No network or live server was involved.
