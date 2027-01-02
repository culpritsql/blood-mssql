# Compiled reply and procedure decisions

The [symbolic runner](../../verification/llvm/README.md) applies 38 postcondition checks to 19 emitted functions. Each specification also requires concrete counterexamples to one or more altered expectations. The contracts use the existing LLVM 21 optimizer pipelines, SAW 1.6 and Z3, with What4 for symbolic byte arrays. Driver callees execute their compiled bodies. The storage exchange has a separate compiler barrier assumption. The checks concern the extracted, optimized Blood 0.0.30 definitions with the measured 64-bit little-endian layout. Enum tags, field offsets, alignment, vector-length bounds and read-only or writable memory are part of these specifications.

## Incremental state

| Emitted function | Universal domain and checked observations |
| --- | --- |
| [ReplyStream.push](../../verification/llvm/tds.ReplyStream.push.saw) | The full cursor and admission domain below, with or without a previous server diagnostic. Check compaction, queue length and cursor, received bytes, queue identity and capacity, saved parser state, set count, the opaque procedure handle, the retained diagnostic and both Limit tags on refusal. Also check the queued data and repeat failures separately. |
| [ReplyStream.interrupt](../../verification/llvm/tds.ReplyStream.interrupt.saw) | For a healthy non-login stream, only the cancellation kind may change. For an already stopped stream, all 472 bytes are preserved and the call returns the complete prior failure and optional diagnostic. |
| [token_end](../../verification/llvm/tds.token_end.saw) | Every pair of 64-bit unsigned integers. An independent 65-bit sum determines the exact endpoint or Limit, including overflowing machine sums. |
| [token_window](../../verification/llvm/tds.token_window.saw) | After dispatch to RETURNSTATUS, a DONE-family token or a length-prefixed token, every visible length from zero through 16,809,983 and arbitrary bytes. Checks exact 5-byte, 13-byte and little-endian length-prefixed boundaries, incomplete input, the LOGINACK refusal and unchanged scanner state. Two further checks cover exact and bounded row admission, including a short fixed-width row, the NBCROW bitmap and quota failures. |
| [scan_plp_total](../../verification/llvm/tds.scan_plp_total.saw) | An inactive scanner at any offset through 16 MiB, the same arbitrary input domain and any column index. Checks pending prefixes, NULL, unknown and known totals, required overhead, the next offset, initial reservation and preservation on failure. |
| [scan_plp_chunk](../../verification/llvm/tds.scan_plp_chunk.saw) | An active scanner with any total and reserved byte count no greater than the offset. Checks all four-byte lengths and partial headers, exact or unknown termination, capacity before count checks, Pending, More, Complete, Protocol and Limit, unchanged column index and the updated or preserved cursor and reservation. |

The [shared diagnostic rules](../../verification/llvm/response.saw)
let the message, server name, procedure name and wire cause independently
use static descriptors or 0–23 inline bytes. All active and inactive
inline bytes vary. Static string words remain opaque. These checks do
not traverse or authenticate static data, clone heap allocations or
release borrowed strings.

The stream occupies 472 bytes. The pointer-sized procedure handle at
offset 440 stays opaque. No contract infers a valid pointee from its bits.

Let Q be 16 MiB plus 32,767. The admission check uses an exclusive 2Q
queue with any valid head, at most Q unread bytes, any received count
through 1 GiB and any disjoint incoming length below 2⁶³. It requires no
known byte values. An admitted push compacts when the nonzero head is at
least the unread count. The new physical length is then at most Q.
Otherwise the head is below Q and adding it to the new unread count
requires fewer than 2Q bytes.

The content check observes an arbitrary byte of an initialized queue
with any positive usable span up to its allocated size, below 2⁶³.
The old and new lengths must fit this span. The incoming bytes are
arbitrary and read-only. Compaction copies the old unread suffix to the
front. An admitted append writes exactly the new bytes after the retained
range. Every other physical byte keeps its previous value, including
the entire span on rejection. No case assumes an alignment beyond one
byte for either buffer.

For a failed stream, any signed-size input may be unreadable. The prior
error wins even if a fresh push would exceed a limit. The proofs exclude
growth, shared backing, runtime allocation and heap-backed diagnostics. The [fragment tests and scanner induction](stream-decoder.md) cover complementary observations.

## Drained reply storage

The [ReplyStream.exchange_buffer proof](../../verification/llvm/tds.ReplyStream.exchange_buffer.saw)
covers both outcomes of the [handoff](../../tds/transfer/input_buffer.blood)
for all four pairs of null and allocated storage. Each buffer is the
null descriptor from `Bytes.new` or owns a distinct private allocation
of positive capacity below 2⁶³. Lengths fit their buffers and the
compiler's 48-bit range. Neither cursor can exceed its queue length.

Exchange requires a drained stream with no recorded failure, a drained
packet queue with no pinned packet size, an empty payload and both
capacities at most 32,767. A separate law compares that decision with
unread counts and the high bits of the two capacities. Refusal preserves
all 472 stream bytes and 64 reader bytes with no access to the backing
bytes. Admission swaps the exact pointers and capacities, leaves both
lengths and the stream head at zero and preserves every other field,
including the received count and procedure handle.

For a positive stream capacity the [site checks](../../tools/llvm/exchange_barrier.blood)
retain the compiled volatile zero fill before head reset and exchange.
After optimization they replace only the empty assembly barrier with
the [observer](../../tools/llvm/wipe_barrier.blood). The assumption is
that the barrier observes the address in order and preserves application
memory. The observer must see zero at an arbitrary byte of the allocation
exactly once, even when the used length is zero. A zero capacity or
refusal produces no event. Two further checks initialize the whole
allocation and eight trailing guard bytes, then require zero throughout
the allocation and an unchanged guard.
The two altered expectations replace capacity with used length and
leave spare bytes uncleared.

The [transfer tests](../../tds/transfer/input_buffer_tests.blood)
exercise partial tokens, packet continuations and reuse by another reply.
The local proof assumes private ownership and valid descriptors. It does
not establish caller sequencing, shared or borrowed storage behavior,
or erasure in the final machine code.

To reproduce from `tools`, run
`blood run --frozen -- symbolic --target aarch64-apple-darwin --jobs 1 --subject tds.ReplyStream.exchange_buffer`.
The [source controls](../../tools/proofs/input_storage_mutants.blood)
run with `blood run --frozen -- mutations --jobs 1 --source tds/transfer/input_buffer.blood`.

## Row and metadata guards

| Emitted function | Universal domain and checked observations |
| --- | --- |
| [require_metadata](../../verification/llvm/tds.require_metadata.saw) | Every reply kind, decoder phase, row phase and unsigned 64-bit set count. Checks placement, the 256-set quota and error priority. A separate caller check rejects every token after final DONE. |
| [check_column_count](../../verification/llvm/tds.check_column_count.saw) | All unsigned 64-bit counts. Positive widths through 4,096 are admitted. Zero and the 65,535 sentinel are Protocol. Other excess widths are Limit. |
| [check_column_flags](../../verification/llvm/tds.check_column_flags.saw) | All 16-bit words. Checks reserved fields, updateability, extension refusal and their precedence, including the ignored padding bit. |
| [check_row_budget](../../verification/llvm/tds.check_row_budget.saw) | Every row phase, every vector length below 2⁴⁸ and all four independent unsigned 64-bit row and cell counters and limits. Compares wide row and cell demand, including carry, with the appropriate limits and checks the exact static diagnostic, including byte length and storage flag. Missing metadata takes precedence over exhausted rows, then exhausted cells. |
| [omitted_column](../../verification/llvm/tds.omitted_column.saw) | Every admitted width, every index below it and every fully present NBCROW bitmap at an arbitrary byte offset in the visible buffer. Compares the selected bit against the reversed octet in column order. |

## Named RPC decisions

| Emitted function | Universal domain and checked observations |
| --- | --- |
| [charge_procedure](../../verification/llvm/tds.charge_procedure.saw) | Every previous byte charge through 16 MiB and every unsigned 64-bit additional length. A 65-bit sum checks exact acceptance, the updated budget and total preservation on refusal. Arbitrary row and cell counters stay unchanged. |
| [charge_table_shape](../../verification/llvm/tds.charge_table_shape.saw) | Two partitions cover every pair of 48-bit vector lengths. Empty width returns Value and preserves all counters. For positive width the old row and cell counts lie within the declared limits. Checks width, remaining row and whole-row cell capacity, exact updates and unchanged budget on refusal. |
| [require_return_phase](../../verification/llvm/tds.require_return_phase.saw) | All four reply phases. A RETURNVALUE requires Returned. The other phases return Protocol. Only the phase byte in the read-only decoder is initialized. |
| [check_outer_outputs](../../verification/llvm/tds.check_outer_outputs.saw) | Every reply phase × every unsigned 64-bit count, including unreachable counts. After a non-output token a positive count requires Returned or Final. Other cases with a positive count return Protocol. Only phase and count are initialized in the read-only inputs. |
| [check_return_order](../../verification/llvm/tds.check_return_order.saw) | Either no prior output and a clear large-value bit, or every prior slot and either large-value bit. For every incoming 16-bit slot and size class, checks strict lexicographic increase of the 17-bit class-and-slot key. A separate caller check rejects repeats and resolves the declared slot. |
| [check_output_flags](../../verification/llvm/tds.check_output_flags.saw) | Every 16-bit word. Checks acceptance, reserved updateability and priority for encrypted metadata. |
| [check_output_type](../../verification/llvm/tds.check_output_type.saw) | All pairs of 27 logical tags, arbitrary two-byte logical payloads, physical tags and 32-bit widths, and both presence tags with arbitrary five-byte collations. Checks active precision, scale and VECTOR dimension fields, text and binary capacity, encoding and explicit collation. The unused format and fixed-CLR bytes are zero. This concerns compatibility after TYPE_INFO decoding. |

For a TVP of positive width w, a current cell count c and height h, the checked capacity condition is h ≤ floor((1,000,000 − c) / w). Therefore adding h × w preserves the cell bound. The admitted width is at most 1,024 and height at most 100,000, keeping the product representable. Zero budget satisfies the initial row, cell and byte invariants. The compiled update checks preserve them for any finite sequence of these operations.

The [procedure evidence](procedures.md) separately covers ordered output sequences, encrypted public calls and two live fixtures. [Incremental checks](stream-procedures.md) include a disjoint inner and outer output sequence which would otherwise satisfy a single declaration. The two placement postconditions reject weakened expectations with phase InProcedure and with phase Batch and count one, respectively. The compiled checks do not prove the full parser loop, every input history, type-specific codecs, allocation behavior, ownership of heap objects or SQL Server execution. Their trust boundary includes the manually supplied layouts, compiler, optimizer, SAW simulator, solver and runner.
