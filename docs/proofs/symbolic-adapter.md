# Compiled SQL adapter contracts

[Direct checks](../../tools/llvm/targets/adapter.blood) exercise the production functions on Blood 0.0.30. The [return checker](compiled-returns.md) validates any complete aggregate construction before the simulator evaluates it. These checks cover active fields. On a success that carries no value, the inactive error words can take any value.

## Slots, guards and total counts

* [Slot selection](../../verification/llvm/mssql.sql.claim_slot.saw) ranges over 0 through 2,098 slots, every indexed request, the implicit next slot, all three current styles and every marked count through the length. It checks the ordinal or Usage error and the resulting style, count and full bitmap including spare capacity. A selected byte must be Boolean. Other bytes are arbitrary. A separate null-storage case has zero length. No consistency between the marked count and the bitmap is assumed.
* [The completeness check](../../verification/llvm/mssql.sql.require_all_slots.saw) gets only a 48-bit vector length and an arbitrary 64-bit reference count. [End of input](../../verification/llvm/mssql.sql.finish_lexing.saw) gets only the four lexer modes and an arbitrary opening offset. It distinguishes a line comment from an unterminated quote or block comment and checks the exact syntax offset.
* [Rewrite admission](../../verification/llvm/mssql.sql.rewrite.saw) proves a Usage error for every count above 2,098 or string longer than 25,165,824 bytes. Only the length-bearing header fields are available, even when both limits fail. Successful rewriting remains a separate obligation.
* [Server classification](../../verification/llvm/mssql.sql.server_code.saw) and [the general mapping](../../verification/llvm/mssql.sql.map_error.saw) use [one independent oracle](../../verification/llvm/adapter.saw) with all recognized error kinds, stages, outcomes and diagnostic-presence values. The number, severity and remaining storage vary independently.
* [Affected rows](../../verification/llvm/mssql.sql.affected.saw) compares one through four arbitrary counts with an exact 66-bit sum and rejects an empty slice. Another goal admits any addressable slice of two or more counts whose first pair overflows unsigned addition, with all later elements unreadable. The [addition step](../../verification/loops/tds.total_affected.step.saw) covers arbitrary intermediate totals and positions. The direct adapter check does not unroll an unlimited list.

## Error display

[The formatter](../../verification/llvm/mssql.sql.Show_for_Error.saw) starts with three arbitrary prefix bytes and a 96-byte backing array. The logical capacity ranges from exact fit through 96. A symbolic index checks every byte of the resulting allocation including the prefix and spare tail. The pointer, capacity, final length and unit return must also agree. Only the discriminants, numeric detail and fields needed for each spelling are available. Reading SQL text or diagnostic prose would touch uninitialized memory.

The no-driver case covers all eleven codes without a numeric field. Each of those codes also has a check for a driver without a server diagnostic over all thirteen stages and three outcomes. A separate law requires exactly one completed check per eligible code. With a server diagnostic the inputs use Receive and Completed, each of the seven server numbers singled out by the classification code, zero and 4,294,967,295. Local syntax offsets cover 0, 12 and 25,165,823. Local migration versions cover −1 and 0. Other numeric inputs and combinations, inline output and growth remain outside the display checks.

## Statement and value boundaries

[Binding](../../verification/llvm/mssql.sql.bind.saw) carries the same two early limits through the adapter error. Either violation must produce Usage with no driver cause. The slice count fits signed-addressable storage at 48 bytes per argument. No argument body is available, and a separate case supplies an empty null slice.

For a null, zero-length argument slice the binder also runs the compiled rewrite. Both inline and static external SQL strings cover all 18,433 valid UTF-8 statements of zero, one or two bytes. A closed partition proof counts the actual completed selectors once per admitted storage layout, length and leading bytes. It checks UTF-8 admission independently with bit masks.

* Success preserves every active SQL byte. It returns either the zero-length literal with a readable terminator, or an inline value with its exact length marker. The returned parameter vector must contain three zero words.
* NUL takes precedence over lexical handling. An unquoted marker without a parameter gives Usage. An unfinished quote, bracket or block comment gives Syntax at the opening offset. This includes a possible opening at byte one.
* From three bytes through the input limit, the checks cover every suffix after a leading NUL or question mark. The expected error is Usage for both, even if an explicit marker number would itself be invalid.

The [string builder checks](../../tools/llvm/string_returns.blood) use LLVM's expanded inlining budget for binding. The placement helper must have a single inlined exit in the byte appender and no surviving standalone reference. The other three builders retain six complete descriptor constructions and one forwarded result. Each seed is checked against the [aggregate rules](compiled-returns.md). The binder proof leaves the placement instructions intact. It excludes other longer statements, nonempty argument conversion inside the binder, heap growth and execution.

[Appending SQL](../../verification/llvm/mssql.sql.append_sql.saw) assumes an existing output at or below 25,165,824 bytes. Any part exceeding its remaining allowance must leave the entire destination header intact. For a disjoint allocation with room the check compares the old prefix, appended data, spare tail and output header. External source lengths and offsets vary across the full adapter allowance with arbitrary positive capacity through the signed address limit. All inline lengths through 23 bytes use a 48-byte destination with every fitting offset and direct readback of all 48 bytes. Reallocating growth is outside these checks.

[Parameter conversion](../../verification/llvm/mssql.sql.parameter.saw) uses all seven portable tags and the full 64-bit budget. The [WordReader profile](../../tools/llvm/extract.blood) runs LLVM early common subexpression elimination after the first scalar replacement pass. This recovers the original bit pattern before InstCombine can lower an exponent check to floating-point absolute value. No float operation is overridden. Every finite binary64 pattern must return unchanged, including signed zeros and subnormals. Nonfinite reals, untyped nulls and dialect extensions must return Usage. Integers and Booleans map exactly.

For text and bytes the refusal cases cover insufficient allowance and the separate 16,777,216-byte binary maximum. Successful copies cover inline text, static text or binary descriptors and the empty-buffer branch for a positive binary capacity. The postcondition checks each descriptor and exact deduction. Every scalar and failed call preserves the budget. The [input copy tests](../../mssql.sql/parameter_tests.blood) exercise additional owned copies that require the allocator.

[Result conversion](../../verification/llvm/mssql.sql.sql_value.saw) covers typed nulls, Booleans, all four integer widths, SQL FLOAT, all five mapped text tags and the three byte sources BINARY, IMAGE and CLR UDT. The descriptor moves preserve all three words given to the conversion, including arbitrary lengths and capacities for UDT payloads. Independent controls remove SMALLINT sign extension and clear the capacity only for CLR values. Unsupported scalar tags 10 through 19 and static vector descriptors with zero capacity must return Decode. The direct proof excludes REAL widening, boxed variants and destructor scheduling for owning buffers.

The [UDT move observation](../../verification/llvm/mssql.sql.observe_udt.saw) calls the same conversion through a [verification wrapper](../../verification/llvm/reachable.blood) with a 32-byte writable allocation. For any length from zero through 32 and arbitrary initialized bytes, the returned byte vector must own the same pointer with unchanged length and capacity. The check compares all 32 bytes, including any spare tail. A control reverses the expected bytes for a full buffer. This observation covers the transfer only. Allocation and eventual disposal are outside its scope.

The [parameter copy observation](../../verification/llvm/mssql.sql.observe_parameter_bytes.saw) starts from that byte descriptor for every nonempty length through 32 and every sufficient 64-bit allowance. The caller retains the original descriptor and all 32 bytes. The emitted vector clone must allocate a fresh buffer, copy the active bytes, deduct the exact length and return a binary value. Lengths 1 through 24 receive capacity 24. Lengths 25 through 32 receive capacity 56. Both classes have a zero guard word beyond the usable bytes. Two controls omit the deduction or change a copied byte.

The [copy profile](../../tools/llvm/parameter_copy.blood) uses one non-migrating thread with the buffer cache disabled and budgets of one copy and one allocation. It checks the original allocator and the completed three-word return. The [thread binding](../../tools/llvm/thread_storage.blood) checks 17 runtime address sites, six each for heap allocations and charged bytes, three for the heap limit, two for the copy count and one for the copy limit. The postcondition requires one copy and one allocation charged for the capacity plus eight guard bytes, with both limits and the thread block unchanged. This check excludes exhausted budgets, allocation failure and later disposal.

The [REAL widening lemma](../../verification/smt/adapter-widen.smt2) independently compares IEEE binary32 to binary64 conversion with a field-level model for every finite bit pattern and every rounding mode. It preserves both signed zeros, rebases each normal exponent and normalizes each nonzero subnormal by its highest set bit. Each case checks a satisfiable guard, excludes disagreement, then demonstrates a counterexample after changing the zero sign or exponent bias. This is a mathematical result about widening. It leaves the compiler instruction and the result of the REAL arm of the adapter outside the direct LLVM contract.

[Record width](../../verification/llvm/mssql.sql.record.saw) and [set count](../../verification/llvm/mssql.sql.single_set.saw) check mismatched widths and zero or multiple sets over all 48-bit vector lengths, with arbitrary 64-bit expected width. These rejection paths use static vectors with no backing bytes supplied. The checks include the compiled destructor decisions at capacity zero. The [calling-thread profile](../../tools/llvm/thread_storage.blood) binds all four runtime address queries in the record function to one stable thread. Its matching zero-width check requires the returned empty vector header to contain three zero words. All 512 bytes of the thread record are arbitrary at entry and must be restored on return, including a saturated unwind depth. The simulation assumes a single thread without migration. Successful nonempty row construction, set extraction and heap retirement remain outside this check. See the [executable shape checks](../../mssql.sql/shape_tests.blood) for those caller paths.

## Decimal runs and SQL variable names

The direct checks cover inline strings through 23 bytes and external strings through the signed address limit. Bytes are arbitrary, so an input need not be well-formed UTF-8. [The digit scanner](../../verification/llvm/mssql.sql.end_of_digits.saw) starts at any unsigned offset, including one past the end or farther away. [The shadow check](../../verification/llvm/mssql.sql.may_shadow_parameter.saw) accepts offsets from zero through the string length, the range used by the lexer. It treats non-ASCII bytes after the candidate marker or after P, p or decimal digits conservatively. It distinguishes an exact generated variable from a longer ASCII variable. The direct simulations bound only the inspected decimal run to five digits. This includes every accepted parameter ordinal, one additional digit and an arbitrary following suffix. They place no bound on leading bytes or irrelevant decimal runs.

The [standalone loop](../../verification/loops/mssql.sql.end_of_digits.cfg) and [the copy in the caller](../../verification/loops/mssql.sql.may_shadow_parameter.cfg) use separate compiled checks with a [shared transition specification](../../verification/llvm/adapter.saw). These checks have no five-digit limit. For any position, the read returns one of three codes. Zero means an in-bounds ASCII digit, one means an in-bounds non-digit and two means the position is at or beyond the length. Only zero takes the increment edge. The observed successor equals the old cursor plus one and stays within the string. The unsigned difference between length and cursor falls by exactly one. Starting inside the string, the cursor therefore reaches the first non-digit or the end in at most the initial remaining length increments.

The caller's [entry](../../verification/loops/mssql.sql.may_shadow_parameter.entry.saw) proves the early result or a valid start two bytes after the marker, and returns both header field addresses used by the scanner. Its [exit](../../verification/loops/mssql.sql.may_shadow_parameter.exit.saw) handles all ordered start and stop offsets with a non-digit or the end at the stop. This premise follows from the read result and the cursor bound. The exit proof does not need the bytes before the stop. These are separate LLVM region proofs joined by a review of the exact control graphs, including the live arguments, branch results and cursor feedback. The runner compares those graphs on every extraction. Simulations of the complete calls retain the five-digit limit.

## Public call boundaries

[Query](../../verification/llvm/mssql.sql.query.saw), [execution](../../verification/llvm/mssql.sql.exec.saw), [typed query](../../verification/llvm/mssql.sql.query_as.saw) and [dispatch](../../verification/llvm/mssql.sql.run.saw) check the same oversized requests as binding. Whenever SQL text exceeds 25,165,824 bytes or the parameter count exceeds 2,098, the adapter must return Usage with no driver cause. Counts fit the same signed-addressable bound as in the binding contract. The dispatch contract includes all three operation kinds. The typed call uses the [two-field AdapterRecord specialization](../../verification/llvm/reachable.blood). The checks supply an aligned connection and service slot without initializing either. Any read of those slots would be a verification failure.

[Batch execution](../../verification/llvm/mssql.sql.run_batch.saw) also covers a null or non-null empty operation slice. The returned vector must have a null address, zero length and zero capacity. For a nonempty slice the proof ranges over every operation count that fits signed-addressable storage at 64 bytes per operation. Only the first descriptor is initialized. Its kind and header bytes are symbolic, its parameter count fits the 48-bit vector length and the first statement violates at least one of the two limits. The same Usage error is required before any later operation is read. There is no claim here about later failures after an earlier statement took effect.

The [binding profile](../../tools/llvm/binding_reader.blood) exists because SAW 1.6 cannot load the LLVM operand bundle on the nonempty bound-parameter or returned-count paths. It checks the [original slice guards](../../tools/llvm/binding_abi.blood), including range metadata, alignments, storage assumptions, branch destinations and join operands. Stock LLVM outlines each recognized nonempty edge. The simulator receives external declarations for those edges with no overrides. A reached call aborts verification. The tool compares two independent selections of the retained module, one removing exactly the outlined functions and one selecting every original definition and global. They must agree byte for byte except for the module path. It checks the original definition headers, the final entry ABI and the call and declaration of each isolated edge. The checked scope excludes successfully binding, sending statements, processing database responses and executing arbitrary row decoders.

## Typed row conversion

The [composition](../../tools/llvm/composition_typed.blood) checks [`typed_rows`](../../mssql.sql/rows.blood) instantiated for [`AdapterRecord`](../../verification/llvm/reachable.blood), with `id: i64` and `label: Option<str>`. Seven conditional regions have 15 LLVM obligations and seven registered negative controls. Two additional checks and controls exercise the complete allocator and column creator called at the first grant. These checks cover separate functions. The [whole call](#checking-a-complete-typed-batch) now also has bounded direct coverage.

The checker confirms the original caller, its 48-byte read-only input and the actual constructor, decoder and insertion calls. The derived constructor runs even for an empty result. Its vector request uses a null address, highest requested index one, zero previous capacity and 24 bytes per element. The emitted allocator check requires at least two elements and a non-null data pointer. The initializer can appear only once in the caller and has exactly nine stores.

The [second module](../../tools/llvm/record_creator.blood) selects the concrete creator by its original symbol in the same linked release. The [allocator check](../../verification/composition/mssql.sql.typed_rows.grant.saw) starts at the five-argument growth routine with the exact request and site. The [creator check](../../verification/composition/mssql.sql.typed_rows.creator.saw) independently executes the no-argument function and its allocator. The module uses the same [uncached thread](../../verification/llvm/reservations.saw), [address check](../../tools/llvm/reservation_site.blood) and [complete aggregate checks](../../tools/llvm/return_shape.blood) as the other uncached writers. It checks both the pair returned by the slow growth path and the creator’s three-word return. The allocator runs without the creator’s non-null or size assumptions. Neither check supplies a replacement implementation.

This scope starts one initialized, non-migrating thread with the buffer cache disabled, zero prior charges and a budget of one allocation. Each check requires a fresh allocation with at least 104 bytes, one 104-byte charge, a zero guard at offset 96 and capacity four. The creator must return that same address and length two. The pointer in each descriptor must reference the expected zero-terminated literal. The two unused slots have no content requirement. These results depend on the modeled successful host allocation and the checked thread layout. Cache hits, allocation failure, budget exhaustion and concurrent runtime changes remain open.

The [shared splitter](../../tools/llvm/slot_cut.blood) inserts unconditional edges after this allocator check and [before the record insertion](../../tools/llvm/composition_typed_cut.blood). The second boundary separates the 32-byte stack move from the copy into arbitrary reserved storage. Each edge has an exact textual inverse. LLVM 21 verifies both modules and simplification must give identical canonical modules apart from the module path.

* [Column initialization](../../verification/composition/mssql.sql.typed_rows.columns.saw) assumes a successful grant of private, writable, eight-byte-aligned storage. Only 48 initially uninitialized bytes are accessible, even if the allocator reports more capacity. SAW checks the two strings in order, including both trailing zeroes, their byte lengths and their zero ownership words. The vector header must use the supplied raw address, length two and the exact granted capacity. The simulation quantifies the nonzero integer address separately from the pointer. The [caller check](../../tools/llvm/composition_typed_control.blood) binds both to the same returned value.
* [The input slice](../../verification/composition/mssql.sql.typed_rows.source.saw) covers all positive 48-bit column counts. The empty cases use both null and allocated storage and require the runtime empty sentinel. The input supplies only the pointer and count, with no row data available. The caller passes the two ordered slices to the resolver and releases the names on either returned status.
* [The loop guard](../../verification/composition/mssql.sql.typed_rows.next.saw) tests an arbitrary 64-bit cursor against any 48-bit row count. The live edge selects all 24 bytes of that row descriptor, advances by one without wrapping and strictly decreases the number of unvisited rows. The exit leaves both outputs intact with an unreadable source pointer.
* [The derived decoder](../../verification/composition/mssql.sql.typed_rows.map.saw) reads two little-endian 32-bit ordinals from a map and checks both positions against a row of 48-byte cells. Both logical lengths range over 48 bits. Missing ordinals, out-of-range positions and every wrong active tag must report `Decode`. Success covers every integer bit pattern and either a null label or all inline lengths through 23 bytes, at arbitrary mapped positions. Two-cell rows also exercise both physical orders with an external label through 23 bytes. For nonempty text the first byte must be a scalar boundary. This checks byte copying and option layout without proving UTF-8 validity.
* [The temporary move](../../verification/composition/mssql.sql.typed_rows.payload.saw) reads only the 32-byte success payload at offset eight. [Insertion](../../verification/composition/mssql.sql.typed_rows.insert.saw) appends all 32 bytes and increments the length. It preserves the pointer, capacity, every earlier record and every spare byte. The granted capacity is positive and below 2⁵⁸. The prior length is below both capacity and 2⁴⁸ − 1.
* [Publication](../../verification/composition/mssql.sql.typed_rows.publish.saw) checks all three words of any completed vector header. A second check preserves pointer identity for eight-byte-aligned storage with a positive capacity below 2⁵⁸ records of 32 bytes and a 48-bit length within that capacity. The [return check](../../tools/llvm/composition_typed_result.blood) follows success and both error payloads to their actual aggregate fields.

The [reviewed owner](../../verification/composition/mssql.sql.typed_rows.cfg) retains one backedge. An [independent check](../../tools/llvm/composition_typed_loop.blood) follows the initial zero, actual row count, live descriptor, decoded value and insertion. Only insertion returns the advanced cursor to the guard. On exit, the reloads introduced by LLVM block extraction have no consumers on that edge. A decoder error releases the partial record vector before forwarding the failure. Both paths release the positions buffer exactly when owned, using its original address, capacity and four-byte element width.

The insertion check also observes an arbitrary byte of an arbitrary reserved slot after the actual append. Its reference collection has no assumed contents. For a slot in the enlarged prefix, agreement of the prior prefix or new row with that collection implies agreement after the store. Every byte beyond the enlarged prefix keeps its prior value. The whole-array check remains independent of that implication.

The [induction check](../../verification/smt/adapter-iteration.smt2) links these contracts over every 48-bit row count and every sufficient reservation below 2⁵⁸ slots. It starts with length and cursor zero. Each live iteration selects one in-bounds descriptor. On successful mapping it appends exactly the decoded record at that cursor. Cursor and length stay equal, the remaining count strictly decreases, and the reservation outside the prefix retains its original contents. At the end, every byte in the returned prefix agrees with the reference collection and its length equals the input count. A mapping failure exits before the append. The SMT step uses the byte update proved in the insertion region and the checked backedge. Each named clause includes a satisfiable domain and a separately refuted change to the result.

The argument assumes disjoint valid storage, an immutable input, the name resolver’s contract and a reservation of an empty vector with room for all rows. It leaves allocation of the ordinal and output buffers, release and name resolution bodies, longer text, arbitrary-width rows with external text and other record specializations open. The wrapper and rank checks establish the connections between the obligations. SAW checks each region independently.

## Checking a complete typed batch

The unit of observation is the emitted `typed_rows<AdapterRecord>` call.
The adapter borrows the input. The call owns the requested names,
resolved ordinals and any output storage until it returns. A mapping
failure must discard partial records. A successful call must preserve
logical row order, including when the two input columns are reversed.

The [region checks](#typed-row-conversion) prove a wider range of
individual operations. The [full call](../../verification/llvm/mssql.sql.typed_rows.saw)
adds concrete paths through the column creator, SQL package resolver,
derived decoder, vector growth and release in the same execution.
It retains each original loop. Outlining the loop can introduce reads
of inactive exit slots and obstruct checking the complete call.

1. Exercise missing and duplicate names before touching any row.
   Resolve a reversed pair with no rows. Require two allocations and
   136 charged bytes including the guard words.
2. Check an arbitrary 64-bit identifier with a null label or any inline
   length through 23 bytes. Check every other identifier tag. A single
   row uses three allocations and 200 charged bytes.
3. Return two arbitrary identifiers in logical order through reversed
   physical columns. Reject every wrong active label tag in the second
   row after the first succeeded. Both paths charge 208 bytes. Require
   the complete successful output, its length, capacity and zero guard.
4. Refute exchanged identifiers and an incorrect publication length.
   Require a separate arithmetic law for address tests. A disabled
   alignment check, unreviewed assumption or observable partial return
   would invalidate this proof.

The proof starts with an initialized, uncached thread, a zeroed runtime
root and a budget of three successful grants. The thread cannot migrate.
The two names point to separate immutable strings. In the duplicate case
both slots point to the same `id`. Nonempty inline text begins at a scalar
boundary. All other bytes can vary independently. This tests copying and
field placement. It does not establish UTF-8 validity.

[Storage checks](../../tools/llvm/row_storage.blood) recognize the fresh
column vector and the stack slot that owns its header before expressing
their separation as distinct addresses. Three other pointer hints become
explicit checks against null. Only complete private aggregate construction
can hide an uninitialized seed. The proof rejects other operand bundles.

The [comparison check](../../tools/llvm/row_comparison.blood) preserves
the four name comparisons and each test against zero. The only reachable
widths are two and five, the byte lengths of `id` and `label`. A dispatcher
forwards both original addresses to the original `memcmp` at each fixed
width. LLVM expands these constant comparisons into loads. The normal
call graph check still rejects any remaining comparator. A third width
would reach a declaration with no implementation and fail simulation.

The memory model uses abstract addresses. To check the runtime alignment
test, [the verifier](../../tools/llvm/release_alignment.blood) first
matches the original mask, conditional branch and trap. It then requires
an aligned eight-byte read of zero at a multiple of eight from that base.
A separate law proves that adding this offset preserves exactly the three
low address bits for all 64-bit inputs. The original failure edge remains.
LLVM reassembles the module and checks the full text, including relative
use order, before simulation.

The allocation counters track cumulative grants. They do not measure
live bytes after cleanup. The call exercises the compiled releases on
these paths. A proof that every allocation is freed exactly once, the
indexed resolver for large column lists, general user-defined row types,
arbitrarily many records, long text, concurrent runtime changes and
failed allocation remain open.
