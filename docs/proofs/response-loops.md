# Compiled response loops

[Evidence index](index.md) · [Compiled loop method](compiled-loops.md) · [Direct response contracts](symbolic-response.md)

The [direct contracts](symbolic-response.md) check complete calls on stated input classes. The loop proofs cover arbitrary admissible positions inside the repeated work. Across the thirteen loops below, 82 reviewed regions have 105 positive partitions and 95 witnessed controls. The number of iterations follows from the protocol bounds and the decreasing quantity in each case.

## How to read the evidence

The [Blood runner](../../tools/llvm/loop_run.blood) uses the linked LLVM emitted for the package. Standard LLVM passes split loop edges and outline single-entry regions. The owner and every outlined function remain together during the structural audit. After the audit, LLVM removes definitions unreachable from each proof and its runtime roots. The [control check](../../tools/llvm/loop_control.blood) compares the owner, its storage layouts and every outlined signature to the corresponding reviewed `.cfg` file. Those files are expected values. The compiler never receives code from them. Changed calls, arguments, storage, branch directions or backedges require review. The [call check](../../tools/llvm/loop_calls.blood) also checks the exact target and the required earlier evidence when an owner invokes a separately proved routine.

SAW verifies each extracted region with path satisfiability and vacuity checks. No hand-coded function overrides are used. Each region has an altered postcondition which must produce a witnessed counterexample. Every repeated step also has an independent mutation of its decrease claim. A timeout, an unsupported instruction or a failed memory check cannot substitute for a witness. The [registry](../../tools/llvm/loop_proofs.blood) selects [iteration contracts](../../tools/llvm/iterations) that name each change and record the number of positive partitions.

| Source loop and checked control | Regions | Positive partitions | Counterexamples | Decreasing quantity |
| --- | ---: | ---: | ---: | --- |
| [PLP](../../verification/loops/tds.scan_plp.cfg) | 1 | 1 | 2 | Bytes left in the token budget |
| [ORDER](../../verification/loops/tds.accept_order.cfg) | 3 | 3 | 4 | Bytes left in the order list |
| [Packet change](../../verification/loops/tds.read_packet_change.cfg) | 4 | 4 | 5 | Earlier changes left to inspect |
| [Metadata extent](../../verification/loops/tds.metadata_window.cfg) | 7 | 7 | 8 | Columns left to size |
| [Row extent](../../verification/loops/tds.row_window.cfg) | 6 | 6 | 7 | Columns left to size |
| [Column records](../../verification/loops/tds.begin_rows.cfg) | 9 | 10 | 10 | Columns left to decode |
| [Fixed-row replacement](../../verification/loops/tds.replace_fixed_row.cfg) | 6 | 8 | 7 | Columns left to replace |
| [Row values](../../verification/loops/tds.read_row.cfg) | 14 | 30 | 15 | Previous cells left to release, then columns left to read |
| [Buffered reply](../../verification/loops/tds.decode_reply_detailed.cfg) | 9 | 10 | 10 | Unread body bytes |
| [Stream advancement](../../verification/loops/tds.advance_reply.cfg) | 6 | 6 | 7 | Unread queue bytes |
| [Receipt preparation](../../verification/loops/tds.empty_returns.cfg) | 3 | 4 | 4 | Uninitialized ordinals |
| [Receipt compaction](../../verification/loops/tds.finish_procedure.cfg) | 8 | 9 | 9 | Unvisited ordinals |
| [Named procedure reply](../../verification/loops/tds.decode_procedure.cfg) | 6 | 7 | 7 | Unread body bytes |

The induction joining the machine-checked obligations is a reviewed mathematical argument. It assumes well-formed state and disjoint live allocations as specified by each setup, valid ownership and unchanged prefixes and metadata when resuming. Compiler and optimizer correctness, linkage, verifier rendering, LLVM attributes and metadata, SAW, What4 and the solvers remain trusted. The [toolchain notes](../../verification/llvm/README.md) describe this boundary. Only the stated observations and domains follow. In particular these are local termination and refinement arguments, with no fairness assumption about receiving further network bytes.

## Partially length-prefixed values

The PLP wrapper uses the same scan, input and two 40-byte temporary slots on each call. A false result starts the next step. The [step](../../verification/loops/tds.scan_plp.step.saw) starts with uninitialized temporaries. It verifies the decision to stop or repeat, result or error tag, active fields, column, cursor, input frame and invariant. It covers every byte sequence up to 16 MiB plus 32,767 bytes, including fragments shorter than the saved cursor.

Any fresh cursor through 16 MiB is admitted. An active cursor reserves four bytes for the terminator and lies at least eight bytes beyond the accumulated payload. The total is unknown or at most 16 MiB less the eight-byte total, a four-byte nonempty chunk length and a four-byte terminator. Received bytes cannot exceed a known total. A new accepted header establishes these conditions. Resumption requires them. Zero total still requires a terminator. A backedge spends at least five bytes of token budget, so their number is bounded by the initial remaining budget divided by five.

## ORDER and packet-size changes

[ORDER](../../verification/loops/tds.accept_order.step.saw) admits metadata phase only, a width of 1 through 4,096 and a nonempty even subrange through 65,535 bytes. One arbitrary aligned key in the consumed prefix witnesses that all accepted keys are at most the width. The empty prefix establishes this condition initially. Each accepted key, including zero for an unprojected sort key, costs exactly two bytes. A key larger than the width is consumed and causes protocol failure without advancing the phase. Reaching the end changes the phase once to ordered. A truncation exit is unreachable from the invariant.

The [packet-change step](../../verification/loops/tds.read_packet_change.step.saw) uses the saved vector length, from zero through 256 prior changes. A watched index with one of seven legal tags establishes that the traversed prefix contains no packet size. Encountering the first prior packet-size tag stops with protocol failure before consuming candidate bytes. A continuing step removes one index from the remaining count. The [candidate proof](../../verification/loops/tds.read_packet_change.candidate.saw) covers missing, empty and truncated current names after a clean scan. Successful allocation and decoding of a nonempty name lie outside this argument.

## Incremental extents

Both extent loops accept widths from 1 through 4,096 and fragments up to 16 MiB plus 32,767 bytes. A known extent may lie beyond the available fragment. The outer decoder must wait for the remaining bytes before consuming a token. The rank for both loops counts unmeasured columns. A backedge advances by exactly one column.

For metadata, the count gate distinguishes a missing definition from a count above the limit. A fresh scan starts at byte three. The saved position is at least three plus eight times the measured column count, and never exceeds 16 MiB. The [flags gate](../../verification/loops/tds.metadata_window.flags.saw) waits for a visible type byte. It checks every flag word and gives malformed flags precedence over unsupported extensions. The [type extent](../../verification/llvm/tds.type_window.saw) has a separate checked contract for every supported prefix class. A pending result initializes its size slot to zero and a known extent is positive. This matters because the compiled continuation reads the slot before branching on presence. The [step](../../verification/loops/tds.metadata_window.step.saw) accepts this interface for every possible positive 64-bit size. It checks the byte budget including the name, preserves the lower bound on position and never advances for a pending prefix. A separate failure gate checks propagation of the diagnostic fields.

The [token dispatcher](../../verification/llvm/tds.token_window.saw) checks the row quota before using a cached projection. An uncompressed fixed-width ROW has an exact endpoint. A bounded projection also permits direct decoding when the fragment covers the full upper bound, including the bitmap for NBCROW. The reader reports the actual length. On failure, a [framing check](../../verification/llvm/tds.window_failure.saw) gives structural errors precedence over invalid values.

A partial scan always resumes from its saved cursor. When no cached bound applies, a fresh scan starts after the one-byte tag and, for NBCROW, the ceiling of width divided by eight. The [bitmap gate](../../verification/loops/tds.row_window.bitmap.saw) checks the selected byte lies within these first 513 bytes for any valid index. The [dispatch check](../../verification/loops/tds.row_window.dispatch.saw) covers every visible bitmap bit, both nullability states, 27 logical tags, 22 formats and all 32-bit declared widths at an arbitrary in-range index. It distinguishes pending input, forbidden or accepted omitted NULL, ordinary field measurement and PLP. An active PLP state must be for that same non-omitted column and satisfy the PLP invariant. The PLP proof must pass first. The [acceptance gate](../../verification/loops/tds.row_window.accept.saw) preserves the diagnostic on error. Only complete measurements and legal omissions can reach the [next-column step](../../verification/loops/tds.row_window.step.saw). A bitmap omission may spend no bytes, so the strict column decrease is essential.

The row extent proof first normalizes the caller with `scan_value` and `uses_plp`. It links the separately optimized `value_window` implementation and leaves that call intact when outlining the row loop. The [reviewed wrapper](../../verification/loops/tds.row_window.cfg) fixes the six region boundaries. Simulation still executes the linked length parser when the dispatch region reaches that call.

## Reusing an exact row

The [compiled guard](../../verification/loops/tds.replace_fixed_row.cfg) compares the metadata layout and retained length before borrowing storage. The [direct checks](../../verification/llvm/tds.replace_fixed_row.saw) give it no access to message bytes, cells or wire entries on a mismatch or an empty projection. The [borrow](../../verification/loops/tds.replace_fixed_row.borrow.saw) keeps the descriptor and contents of a nonempty owned row, and returns the original base. An empty view uses the runtime sentinel.

The [step](../../verification/loops/tds.replace_fixed_row.step.saw) executes the emitted scalar reader with a valid fixed descriptor. At any column of a row with up to 4,096 fields, BIT, integer and money reads check the entire storage including spare capacity. REAL, FLOAT, SMALLDATETIME and DATETIME check the first slot and every active result bit. Each prior slot under replacement holds a scalar without nested ownership or a NULL. The input may start anywhere in a message up to 16 MiB. The checks include invalid values, truncated fields and the partial cursor advance of a legacy timestamp.

Only a successful field can take the [backedge](../../verification/loops/tds.replace_fixed_row.more.saw), with one fewer column left. A failed field keeps its prior slot, and the [failure exit](../../verification/loops/tds.replace_fixed_row.failure.saw) forwards every diagnostic word. The caller still owns the partial row. The [direct BIT rejection](../../verification/llvm/tds.replace_fixed_row.saw) additionally preserves a nested buffer. Successful replacement of an owned nested allocation and copy-on-write storage remain outside these checks.

## Reading metadata

The [count reader](../../verification/loops/tds.begin_rows.prefix.saw) consumes both bytes of the little-endian width or neither. Prior placement and quota gates preserve the relevant diagnostic fields. The [budget gate](../../verification/loops/tds.begin_rows.budget.saw) admits counts from one through 4,096 only if at least eight bytes per column remain. The wrapper fixes the calls to reserve wire and result-column storage, in that order. The induction then assumes both allocations exist, cover the width and start with empty vectors. It does not prove allocator behavior.

The [record step](../../verification/loops/tds.begin_rows.step.saw) uses the compiled column reader at any index with equal wire and column lengths and at least eight bytes per remaining column. The twelve fixed-size type tags, including DATE, can vary independently across records. All user-type and flag values are admitted. The incoming profile can select any of the three JSON settings and either VECTOR permission. A reached name must be empty or truncated. Rejection checks the error class, cursor and unchanged vector lengths. Success advances by exactly eight bytes and increments both lengths while preserving each base pointer, capacity and the metadata phase. Thus the remaining byte bound is preserved and the column rank decreases by one. The [direct column proof](../../verification/llvm/tds.read_column.saw) separately checks individual fields in the first appended column, including native metadata. The inductive claim covers the cursor and vector descriptors. It leaves the stored payload bytes outside its scope.

The [extent update](../../verification/loops/tds.begin_rows.extent.saw) starts from one byte for the ROW tag. Each [column](../../verification/llvm/tds.column_extent.saw) contributes its fixed width, a full one-byte length and 255 bytes, or two length bytes plus the declared short width. A variable field changes exact sizing to an upper bound. An unsupported descriptor or a sum above 16 MiB disables prediction for the rest of the set. The guard checks the remaining budget before addition. The [row inductions](reply-induction.md#fixed-size-rows) cover both exact and bounded layouts.

## Reading rows

The [row wrapper](../../verification/loops/tds.read_row.cfg) calls the fixed reader only for an uncompressed, retained row. The [binding](../../tools/llvm/iterations/rows.blood) requires the exact declaration, distinct mutable borrows of the cursor and destination, the direct contract and the completed fixed-row loop proof. The wrapper fixes the guard, argument order, result tag check and cleanup edges. A [successful call](../../verification/loops/tds.read_row.fixed.saw) that handled the row sets only the success byte. If the helper declines, the result destination stays unchanged and ordinary decoding resumes. An [error](../../verification/loops/tds.read_row.diagnostic.saw) passes both addresses and both size words to row cleanup.

The [bitmap reader](../../verification/loops/tds.read_row.bitmap.saw) examines all widths from 1 through 4,096 and arbitrary reader positions in inputs up to 16 MiB. A complete bitmap advances by exactly its required size. A truncated bitmap consumes nothing. The plain ROW path keeps the initial bookmark and skips that read.

The [normalizer](../../tools/llvm/loop_normalization.blood) separates the compiled width reader, scalar constructor and in-place scalar reader while outlining the row step. This avoids passing inactive fields of a temporary value between iterations. It links the exact definitions back before running LLVM jump threading, global value numbering, control flow simplification and dead code elimination on the linked module. The same sequence follows the aggregate reader passes for [scalar validation](../../verification/llvm/tds.checked_scalar.saw) and [value decoding](../../verification/llvm/tds.read_value.saw). Inlining can otherwise leave reads of inactive payload bytes in a temporary error result. The full row wrapper is still checked against its [reviewed instructions](../../verification/loops/tds.read_row.cfg). This relies on LLVM preserving the behavior of defined programs. SAW checks the resulting IR with memory safety obligations enabled.

For checked DECIMAL, each legal precision still checks both coefficient limbs, sign, precision and scale whenever decoding succeeds. The separate malformed partition requires a protocol error and exact cursor progress. Its inactive success payload has no defined fields to inspect. This follows the same [split used for clocks](../../verification/llvm/scalars.saw).

The pending descriptor occupies 96 bytes. Its first 40 bytes hold the
[exclusive row or text owner](symbolic-data.md#one-text-allocation-per-pending-set).
The column and wire vectors begin at byte 40 and byte 64. After accepting
the bitmap, the [reuse region](../../verification/loops/tds.read_row.reuse.saw)
borrows both views, choosing the runtime empty slice when a length is zero.
The column step reads these views while the replacement reader can mutate
only the separate storage field and the current cell.

The caller owns one mutable row descriptor. A full retained row of the same width can [reuse](../../verification/loops/tds.read_row.reuse.saw) its cells. Only other retained rows need the [capacity check](../../verification/loops/tds.read_row.capacity.saw), which decides when to grow without changing the existing vector. A [reset](../../verification/loops/tds.read_row.reset.saw) with no live elements skips element disposal. A shared descriptor detaches before any write. The [release step](../../verification/loops/tds.read_row.release.saw) checks progress and the final length reset for a scalar with no nested allocation. Disposal of prior nested values and its interaction with the allocator remain outside this step. [Slot tests](../../tds/response/stream/slot_tests.blood) exercise shared and nested values separately.

The [column step](../../verification/loops/tds.read_row.step.saw) covers any mixture of fixed and length-prefixed BIT, TINYINT, SMALLINT, INT, BIGINT, REAL, FLOAT, SMALLMONEY, MONEY, SMALLDATETIME and DATETIME. Both text-policy fields are arbitrary legal selectors. The cursor is past the initial bitmap and within the input. The prefix of accepted columns determines the loop index. The suppressed row starts with an empty vector. A retained step has room for the entire row. The length equals the current index when appending, or the full width when replacing a prior row. The step checks the return branch, cursor, tag, typed NULL and each numeric payload, including the swapped money words. The floating-point checks compare the complete payload bits. Each legacy timestamp consumes its first component if that component fits, even when the second is truncated. It advances the index by one and leaves the original bytes intact. Missing or malformed lengths, truncation, invalid BIT, nonfinite floating-point values, invalid dates or times, a NULL in a required column and transmitted NULL in NBCROW are checked for both descriptor shapes. The saved successor is initialized even on failure, but only the success branch can use it to continue.

The step also checks omitted NBCROW cells for all 27 logical types. The first three bytes of the NULL payload must preserve the type tag and its two argument bytes. The one-byte length form includes missing prefixes and explicit NULLs for every nullable scalar family. A set bitmap bit consumes no field bytes. An explicit NULL in NBCROW or any NULL in a non-nullable column fails.

The literal empty descriptor with a null base is checked separately for omitted cells and one-byte NULL prefixes. The staged scalar and typed NULL checks quantify over both empty and retained descriptors. A fresh 64-bit capacity produces the empty descriptor at zero and the retained descriptor at every capacity at least as large as the row width. The postcondition checks both membership rules. The storage pointer ranges freely, including the null base of an empty vector. The step preserves the descriptor on success and failure for these scalar types. The compiled error path copies a full word around a one-byte tag. The proof checks that tag for arbitrary initial bits in the word.

Two additional checks cover the direct write to a complete prior row. Both require the old cell to be NULL or a scalar without nested ownership. For BIT, integer and money values the step checks the complete allocation at any column, including unaffected bytes in the selected cell and all its neighbors. For floating-point and legacy timestamp values it checks the first cell's tag and all active payload bits. The compiler can write undefined padding when moving these structured values. A failed read or staged NULL must preserve the initialized old cell. Both checks also require the same reader progress and column rank as staged decoding.

Six more [column checks](../../verification/loops/tds.read_row.step.saw) start
with one complete prior BINARY, ROWVERSION or IMAGE cell. They use the
[direct reader's framing model](../../verification/llvm/incoming.saw).
An omitted field or an explicit SQL NULL must pass the column nullability
and bitmap rules. A required NULL, an explicit NULL in NBCROW and malformed
payloads take the error edge with the old cell intact. Complete nonempty
bodies in sufficient private storage take the direct successor. The checks
cover short and bulk moves, compare an arbitrary byte of the allocation
and require the original address and capacity. The [stream tests](../../tds/response/stream/image_reuse_tests.blood)
exercise retained aliases and contradictory NULL representations.

The [append check](../../verification/loops/tds.read_row.append.saw) proves the 32-byte slot copy and the unchanged storage before and after the slot at any valid index of a pre-reserved vector. This byte-level theorem assumes initialized source and destination arrays. A separate safety check requires no initialized slot bytes and proves the pointer and capacity stay fixed and the length advances once. For an external string or vector in the first slot, pointer identity, both storage words and the tag transfer even with unknown padding after the tag. Suppression leaves the empty descriptor unchanged for every variant without an owning field. For a full row, the [replacement check](../../verification/loops/tds.read_row.replace.saw) writes one slot and preserves the descriptor and neighboring cells. It covers an old NULL or a scalar with no nested allocation. The [finish gate](../../verification/loops/tds.read_row.finish.saw) sets the success tag without reading the caller’s row.

The [failure gate](../../verification/loops/tds.read_row.failure.saw) propagates all four diagnostic words and clears the destination. It covers both an empty row and shared storage with 1 through 4,096 live cells. The shared case checks that the original bytes are unchanged. The direct caller contracts below cover selected owned rows and pending disposal. General allocation and reclamation of arbitrary nested values remain open.

## Committing one decoded row

Both [typed](../../tds/response/rows.blood) and [ordered](../../tds/response/stream/batch.blood) consumers call `consume_row` after checking their [budget](../../verification/llvm/tds.check_row_budget.saw). This acyclic handoff has two regions, three positive partitions and two counterexamples, counted separately from the loops. The [binding](../../tools/llvm/composition_result_control.blood) requires the exact [wrapper](../../verification/composition/tds.consume_row.cfg), the real `read_row` declaration, its direct proof and the completed loop proof. It checks which pending set and decoding options are read, which flags and cursor are forwarded and which result tag selects each arm. The wrapper must lend the non-aliasing, mutable 24-byte row descriptor only to `read_row`. Neither arm can access it after the call.

A separate [direct contract](../../verification/llvm/tds.consume_row.saw)
executes the reader inside the caller. Three goals cover every prefix
and start position in a message of at most 16 MiB for a fixed INT and
an INTN of width four. Both nullability flags, the two row encodings,
all bitmap bits, the INTN prefix and the payload bytes vary independently.
These calls validate rows with retention disabled. Success leaves the initially
empty vector empty, advances the row phase and adds exactly one row and
two cells. Failure in the first or the second column resets the row to
the null, zero-length and zero-capacity descriptor and leaves the entire
decoder unchanged, even after consuming the first value. Each case
checks the precise reader position. The control charges one cell on
success.

A fourth goal covers every incomplete NBC bitmap for all widths from
one to 4,096 and both retention settings. It supplies no readable
bitmap bytes and no backing columns. The error must be a protocol
failure, with the original reader and decoder unchanged. These direct
checks cover caller storage as LLVM words. They do not authenticate
unrelated pointers.

A fifth goal retains every valid row from that two-column domain. It
runs the allocator with an [uncached thread](../../verification/llvm/reservations.saw),
no earlier heap charges and a budget of one allocation. It binds the
borrowed descriptor to a fresh two-slot allocation, checks the length and
capacity, both active INT or typed NULL payloads, the zero guard word
and the 72-byte charge. Both successful paths check the same reader
position and decoder state. A second control changes the retained INT
tag while leaving the test for the row and cell counts intact.

Three more goals enable retention during rejection. The first two
reuse all malformed inputs in the first and second columns and start
with an empty, inactive disposal queue. The scheduler calls the
disposer in the same execution. The thread must finish idle with the
same empty worklist and an unchanged runtime root. Only a short NBC
bitmap can reject before the 72-byte reserve. The allocation counters
are cumulative charges, so they survive a release.

The eighth goal starts with an active disposer and an empty pending
queue. Every malformed second column must enqueue exactly one owner
of the successfully read first cell. It checks the allocated pointer,
length one, capacity two, guard word, active payload or typed NULL
and the address of the real Value-vector disposal function. The
scheduler is observed before it drains this new entry. This separate
initial state checks that an owner reaches the queue even though an
immediate release leaves the queue empty. It does not assert that a
particular application enters the decoder recursively.

A ninth goal repeats the retained success case with a [previous row](../../verification/llvm/reservations.saw) of one or two arbitrary INT values in a two-slot allocation. Both input lengths must yield the correct two fields at the supplied address with an intact guard word and zero new worker charges. Four further goals exercise suppression, replacement and rejection with caller-owned storage.

* Suppression sets the previous length of one or two to zero while retaining the same allocation. The check covers the guard and zero new charges. It makes no claim about bytes outside the new length.
* A previous row of one INT with capacity one must reach the active disposer with the original pointer, payload and guard. The caller receives a fresh two-slot allocation with both validated fields and the expected 72-byte charge.
* An incomplete NBC bitmap at any tested width and either retention setting must transfer the occupied two-slot allocation to the disposer unchanged. The caller receives an empty descriptor. No column data needs to be read.
* Every rejection in the second column of an occupied two-field row must enqueue the original two-slot allocation with the newly decoded first field, the previous second INT, and its guard intact. This includes all truncated INTN payloads. The caller keeps no partial row and incurs no additional allocation.

Three additional goals exercise uncompressed, retained rows of two fixed INTs. A previous length of one declines replacement and reuses the allocation through the ordinary column loop. A length of two permits replacement. Successful calls preserve the address and guard, check both values and advance the counters. Truncation in either field clears the destination and enqueues the original allocation once. Failure in the first field keeps both old values. Failure in the second keeps the new first value and the old second value. Both failures preserve the decoder and check the exact cursor.

These checks assume the layout established by [column metadata](../../verification/loops/tds.begin_rows.extent.saw). The fixed pair has exact layout. For an uncompressed retained mixed INT and INTN row, the layout is dynamic or bounded. Compressed and suppressed rows bypass the replacement helper, so the mixed-row fixture leaves their layout word unconstrained.

The [reader profile](../../tools/llvm/allocated_reader.blood) names
both internal allocator functions and checks their full argument lists.
The existing [return check](../../tools/llvm/return_shape.blood) allows
a defined seed only when every lane is replaced before any observation.
The same [thread check](../../tools/llvm/thread_storage.blood) pins
the optimized address uses and the initialized globals. The argument
assumes a non-migrating thread and successful host allocation under
SAW's memory model. The drop profile also pins two uses of the busy
flag, length and inline storage, one use of the capacity and one of the
head. LLVM promotes the stack temporaries and simplifies the branches
without speculative block execution. The [growth law](../../verification/llvm/growth.saw)
is a mandatory prerequisite for the [empty slab comparison](../../tools/llvm/vector_growth.blood).
A [checked aligned load](../../tools/llvm/release_alignment.blood)
at the trailing guard also requires the guard to equal zero. The
proofs exclude cache reuse, nonempty pending work at entry, worklist
spill, wider rows, nested cell allocations and host memory reclamation.

The [success arm](../../verification/composition/tds.consume_row.commit.saw) starts from any width 1 through 4,096 and any live set phase. The row and cell counters must have room for one more row and its width. The reader supplies a success tag. This one check applies to all retention and capacity choices since the arm has no row argument. The only decoder changes are one additional row, the full width in additional cells and the phase `Rows`. The control charges one cell regardless of width.

The [failure arm](../../verification/composition/tds.consume_row.failed.saw) receives only the input status and result destination. It forwards the error tag and all 32 payload bytes, with a second partition checking external string pointer identity. The control alters the first error word. These local claims assume the reader handed back a valid result. They leave allocation, reclamation and the cursor's progress inside the reader to separate arguments.

## Buffered replies

The [initialization gate](../../verification/loops/tds.decode_reply_detailed.init.saw) starts from the zeroed decoder in the wrapper. It checks all five kinds, both text-policy selectors, all six incoming profiles and every legal slice length through the signed 64-bit maximum. At most 16 MiB enters the [reader](../../verification/loops/tds.decode_reply_detailed.entry.saw). The [loop guard](../../verification/loops/tds.decode_reply_detailed.more.saw) tests the saved cursor against the logical length.

The [token step](../../verification/loops/tds.decode_reply_detailed.step.saw) starts without pending rows or populated vectors. Its first partition includes every DONE variant, all flag words and command bytes, RETURNSTATUS, unsupported tags and arbitrary bytes after a final completion. It excludes a valid statement-count append, which the stream check below covers with capacity. The contract handles cancellation acknowledgments, the SQLBatch trigger rule, missing outer RPC status, nested completions and truncation. The second partition checks ERROR, malformed INFO and LOGINACK for every outer length. A reached product name or diagnostic text field must be empty. It covers the diagnostic quota, invalid severities, partial records and extra bytes.

The invariant relates state flags, the latest status and the first diagnostic. Fatal implies failure. Attention implies a final interrupted reply. A returned phase carries a status. In this history class the diagnostic tally is nonzero exactly when an error was recorded. A successful step preserves the invariant, advances the cursor strictly without passing the end and leaves the input unchanged. The check observes the first server number, line, state and severity and empty text lengths and capacities. Inactive fields and empty string pointers are unobserved. Rejection can change private state before exit. Only success takes the backedge.

The [finish gate](../../verification/loops/tds.decode_reply_detailed.finish.saw) needs a final completion and, for a successful login, a LOGINACK. It suppresses status on failure or cancellation. The [publication](../../verification/loops/tds.decode_reply_detailed.publish.saw) and [failure](../../verification/loops/tds.decode_reply_detailed.failure.saw) regions check transfer of the observations and clearing the source. Separate [token](../../verification/loops/tds.decode_reply_detailed.rejected.saw) and [finalization](../../verification/loops/tds.decode_reply_detailed.incomplete.saw) error edges carry the cause and message descriptor. This proof excludes successful INFO allocation, nonempty text decoding, row and environment dispatch and specialized login extensions.

## Stream advancement

The compiled loop checks row tags before calling the non-row control handler. To outline the handler's branches in their caller, the [preparation check](../../tools/llvm/reply_regions.blood) isolates those two compiled definitions, checks the exact handler signature and call operands and asks LLVM to inline the handler. It compares every byte of the resulting module against the original with only the handler's inlining attribute changed. Only LLVM's output enters the inliner. The helper bodies then rejoin the owner, and jump threading separates pending, consumed and published exits.

The [dispatch region](../../verification/loops/tds.advance_reply.dispatch.saw) starts at an arbitrary nonempty queue suffix in an ordinary batch, RPC or interrupted counterpart, without named outputs or pending metadata. The raw and discard flags and the six incoming profiles vary independently. This region covers the typed and raw driver. The ordered SQLBatch path has [separate direct checks](symbolic-response.md#incremental-decoding). The total received is at most 1 GiB and the unread suffix at most 16 MiB plus 32,767 bytes. It covers all completions and statuses, unknown tags, an unexpected LOGINACK, incomplete sized tokens and all data after the terminal completion. The stream waits on an incomplete prefix without advancing its head. An error stops before commit. An accepted completion or status supplies exactly thirteen or five bytes respectively and no event. The region preserves all five words of the prior event slot without following any stored address.

The count vector may already hold zero through 4,096 counts. A write requires capacity. The check observes the exact eight bytes appended in wire order and preserves all other bytes. A DONEPROC summary never writes a second count. A valid new statement count at quota fails after the flag checks and any required error updates. These private state writes do not authorize result publication.

The [reviewed owner](../../verification/loops/tds.advance_reply.cfg) sends RETURNVALUE and ordinary tokens to the same loop latch. The [output step](../../verification/loops/tds.advance_reply.step.saw) admits any positive measured size bounded by 16 MiB and the unread count. It advances the head once, resets the active scan fields and preserves every other stream word. The [latch](../../verification/loops/tds.advance_reply.more.saw) reloads the cursor and queue length to decide whether to continue. The procedure state has already been restored on entry. Assembly of named outputs is outside this step.

On the ordinary path an accepted token now advances before publication. Dispatch checks both the cursor and the remaining-byte decrease for the supported completion and status inputs. The [publication contract](../../verification/llvm/tds.take_event.saw) separately checks that the decision needs no progress fields and preserves arbitrary initialized ones. An absent event can reach the [next iteration](../../verification/loops/tds.advance_reply.more.saw). The [empty exit](../../verification/loops/tds.advance_reply.empty.saw) returns false.

The transfer checks admit preclassified payloads. A [visible event](../../verification/loops/tds.advance_reply.moveevent.saw) replaces a vacant slot, EndSet or zero-capacity vector. All forty initialized bytes of the incoming option transfer intact. A [delivered row](../../verification/loops/tds.advance_reply.moverow.saw) starts after [storage selection](../../verification/llvm/tds.row_storage.saw) has vacated the caller’s slot. It writes both tags and the original three-word descriptor without reading a cell. Both regions return true and preserve the source bytes. The checks do not establish deep payload ownership, queue growth or complete row decoding. The [diagnostic regression](../../tds/response/stream/procedure_model_tests.blood) checks that unread input takes precedence over a simultaneous outer-output error and that both failures preserve the cursor and partial-value scan.

## Procedure receipts

An empty call or one with no declared outputs needs zero slots. If any output is declared, even an input has a slot at its original ordinal. The [empty-map entry](../../verification/llvm/tds.empty_returns.saw) initializes the empty descriptor without allocating. For one through 2,100 slots the reviewed wrapper requests exactly 104 bytes per slot, starting the loop at ordinal zero after successful allocation. The [fill step](../../verification/loops/tds.empty_returns.step.saw) checks two representations. With a tag-only None template and uninitialized storage, the step can execute safely and advances by one. With arbitrary initialized inactive bytes, it also copies exactly one 104-byte record and preserves every other byte. An arbitrary watched index witnesses that all tags in the initialized prefix remain absent. The [descriptor](../../verification/loops/tds.empty_returns.publish.saw) and [receipt reset](../../verification/loops/tds.empty_returns.reset.saw) checks establish the count, capacity, empty receipt history, clear large-value flag and exact incoming profile. The [stream constructor](../../verification/composition/tds.ReplyStream.for_procedure.initialize.saw) checks the same profile in both decoder and receipt state after a successful box allocation.

On a successful non-attention path the [comparison](../../verification/loops/tds.finish_procedure.receipts.saw) demands equal received and expected output counts. The [finalization gate](../../verification/loops/tds.finish_procedure.finish.saw) saves the publication decision before resetting the reply. The [initial vector](../../verification/loops/tds.finish_procedure.init.saw) is empty. A suppressed result skips the scan. The [bound](../../verification/loops/tds.finish_procedure.bound.saw) is the slot count, including input slots.

The [compaction step](../../verification/loops/tds.finish_procedure.step.saw) starts at any in-range ordinal in an exclusively owned array with valid tags and at most one emitted output per visited ordinal. It clears the current tag, preserves all other source bytes, increments the ordinal and chooses among skipping an absent slot, growing the vector and appending immediately. An occupied slot transfers its entire 96-byte payload. Given enough space, the [append](../../verification/loops/tds.finish_procedure.append.saw) writes precisely that many bytes at the next output position and advances the length once. Hence the source prefix stays cleared, outputs retain ordinal order and the [latch](../../verification/loops/tds.finish_procedure.more.saw) can repeat at most the original slot count. The [publication proof](../../verification/loops/tds.finish_procedure.publish.saw) checks transfer of the reply and the compacted descriptor, including a null pointer for an empty vector.

The full byte-copy claims use initialized byte storage. They do not establish initialization of inactive bytes, valid pointer provenance within payloads, uniqueness of external references or behavior of allocation and destruction. The composition assumes that growth succeeds with sufficient exclusive capacity and preserves the earlier output prefix. The checked branch to growth makes that dependency explicit.

## Named procedure replies

The [procedure wrapper](../../verification/loops/tds.decode_procedure.cfg) calls the checked receipt initializer and finalizer with the original output contract. The registry requires both direct and loop evidence for both exact callees before checking this wrapper. The [budget gate](../../verification/loops/tds.decode_procedure.budget.saw) applies the 16 MiB ceiling at every legal slice length. The reader starts at zero.

The [procedure step](../../verification/loops/tds.decode_procedure.step.saw) covers RPC and interrupted RPC at any valid reader position, with zero through 2,100 slots and arbitrary previous received counts up to the number of declared outputs. The ordinary partition covers all DONE variants, status, unknown tags and post-final bytes without pending rows. It checks ordered statement counts with spare capacity on append, including the 4,096-count ceiling. When prior receipts exist, a nested completion with MORE cannot keep them. The private phase may advance before this check rejects. No rejection takes the [backedge](../../verification/loops/tds.decode_procedure.more.saw).

The RETURNVALUE partition covers every ordinal, absent declarations and already occupied slots. Its selected declaration uses a valid short inline name. A newly reached wire name must be missing, empty or truncated. The reader consumes exactly the admitted prefix and retains all prior receipt bytes and bookkeeping. Together with the ordinary partition, every successful step advances the input, preserves the bounds and keeps existing receipts confined to returned or final phases. This excludes complete nonempty names, successful RETURNVALUE acquisition, sized tokens and row data before the final phase. The [typed receipt check](../../verification/llvm/tds.complete_return.saw) separately covers a previously authorized INT output.

The [publication region](../../verification/loops/tds.decode_procedure.publish.saw) transfers the finalized reply and exact output descriptor. The [error transfer](../../verification/loops/tds.decode_procedure.incomplete.saw) and [failure region](../../verification/loops/tds.decode_procedure.failure.saw) retain the cause and diagnostic. The checks use initialized reply or diagnostic bytes and empty ownership-bearing vectors in the decoder being dropped. The reviewed wrapper pins the calls to destroy previously owned data on error. Their runtime behavior lies outside the argument.
