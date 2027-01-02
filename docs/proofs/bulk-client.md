# Bulk copy driver and ownership

[Wire values](bulk-format.md) · [MS-TDS 2.2.5.3](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/e17e54ae-0fac-48b7-b8a8-c267be297923) · [MS-TDS 2.2.6.1 and 4.12](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/)

The [compiled column selection](../../verification/llvm/mssql.use_column.saw) checks every 16-bit flag word independently of the catalog's generated and identity flags and the caller's identity option. Any generated or computed signal wins. Either identity signal requires the opt-in. A control that reverses the computed bit yields a counterexample. Catalog lookup, projection order, and ownership of the resulting column list are separate obligations.

## Public contract

`BulkTarget` carries unquoted database, schema, table and optional column names as separate identifiers. The empty projection selects writable columns in table order. An explicit projection defines the application order exactly. A missing, duplicate or non-writable requested column is a binding error. Computed, rowversion, generated and hidden fields are excluded. Supplying an identity requires `keep_identity`. There is no raw SQL or raw options escape hatch. The connection must have permission to read the selected schema and bulk-insert into the target.

`Conn.bulk_copy` and `Tx.bulk_copy` request one row at a time from a callback, passing the selected columns by immutable borrow. Some supplies an owned row. None ends the message, including an empty load. `bulk_insert` is the convenience entry point for an owned vector of rows. It takes ownership, reverses once and pops rows in their original order without copying the values. A result distinguishes the number of submitted rows from server-reported counts and messages. A SQL trigger, IGNORE_DUP_KEY or NOCOUNT may affect those counts. The caller can own a transaction around the entire operation for atomic publication. In autocommit mode a lost result must never cause an automatic retry.

## Catalog collation tokens

A collation appears unquoted after `COLLATE`. The [catalog reader](../../mssql/bulk/catalog.blood) distinguishes SQL NULL of the expected type, a text name, and a wrong shape. The [compiled shape contract](../../verification/llvm/mssql.catalog_collation.saw) checks all nontext value tags, all typed nulls, invalid initial bytes and excessive lengths. The rejected text cases supply only the first byte. They require no access to the rest of the name. The successful clone is outside this contract.

The [token contract](../../verification/llvm/mssql.valid_collation_name.saw) covers actual calls through four bytes and every overlong external name. The [entry proof](../../verification/loops/mssql.valid_collation_name.entry.saw) checks the first letter and the 1–128 byte limit for both string layouts. The [step](../../verification/loops/mssql.valid_collation_name.step.saw) checks every suffix byte at every remaining index. The [compiled wrapper](../../verification/loops/mssql.valid_collation_name.cfg) starts at one, returns false on code zero, uses the next cursor only on code one and returns true on code two. The remaining length decreases by exactly one on the only backedge. Together these steps give a manual induction over the checked byte rules.

[Catalog tests](../../mssql/bulk/collation_tests.blood) exercise all ASCII bytes at the start and after a letter, typed absence, the maximum length and the first excessive length. These are lexical constraints. Availability of a collation on a particular server remains a server decision.

## Wire contract and review

1. Validate identifiers by UTF-16 length. Quote each component with brackets and double every closing bracket. Reject NUL, empty names, excess components and inconsistent temporary table qualification before sending. Bound projection and hint widths before allocating. Validate every direction and option by construction.
2. Select the zero-row projection and read the matching catalog on the same connection. Bind the object name as data for OBJECT_ID. Handle local temporary tables in tempdb. Match every returned name uniquely, retaining the physical tag, size, flags, collation, precision and scale. Never splice a server-supplied collation into SQL without validating its token. Build and validate the COLMETADATA header before issuing INSERT BULK.
3. Issue a SQL batch with the active transaction descriptor. Only the matching success authorizes bulk data. A successful setup does not release the session to application code. The exclusive owner remains held even between the two messages. Any ambiguity after setup retires the channel.
4. Send packet type 0x07 with no ALL_HEADERS, one COLMETADATA, zero or more ROWs and one DONE. Validate the entire next row before accepting any of its bytes. Bound the total stream, each value, row, count and packet. Keep the final full packet until another byte arrives. Only the final packet has EOM. Packet numbers wrap modulo 256. Time includes catalog lookup, setup, callback and network backpressure. A producer must cooperate with its deadline.
5. The common response decoder owns terminal validation, session changes, server diagnostics and post-flush cancellation. Never send ATTENTION into a partially written message. On a producer error propagate that error, wipe staging buffers and retire the incomplete channel. A caller-owned transaction cannot subsequently commit on that handle. A confirmed terminal failure on a synchronized connection follows ordinary rollback-only rules.

## Verification obligations

The [bulk identifier contract](../../verification/llvm/mssql.check_identifier.saw) checks both limits used by the catalog, 116 and 128 UTF-16 units. It rejects external strings longer than three bytes per permitted unit before reading the backing allocation. In either storage form it checks blank names and embedded NULs for every ASCII string through four bytes, and accepts any one valid multibyte scalar. Longer mixed names and the full UTF-16 count still need an inductive proof.

The packetizer must agree byte for byte with standard framing under every token partition, including zero and exact-packet remainders. Test wraparound, budget limits, producer failure and short writes. Check projection ordering, identity, all options, arbitrary closing brackets, malformed catalog rows and duplicate or unexpected names. Exercise both success and errors with an encrypted peer, verify the descriptor on the first two messages and its absence on the third, and account for every handle. Exercise multi-packet copy, committed and rolled-back rows, empty input, key failure, default and null handling, order hints, Unicode, nondefault VARCHAR collations, large values and incomplete-message retirement against SQL Server. Use an independent SQL session to validate the durable result. Maintain separate evidence for arithmetic, state-machine proofs and direct observations.

## Packet ownership and live rejection checks

The packetizer reserves one allocation per transfer. A full nonfinal packet is a read-only borrow. While it is live, Blood must reject the next append and any attempt to consume the encoder. On the next call after that borrow ends, `advance` truncates to the header and increments the packet number once. A partially filled buffer and an exact final fit retain their number. `finish` transfers the allocation to a linear last packet. The sender must release that packet after the write on every outcome. An aborted writer discards the encoder. Both paths wipe the entire allocation. Reuse must never expose an old payload beyond the initialized length.

Test three distinct server decisions. A failed CHECK in autocommit must leave no earlier row of the message visible. A duplicate key in an explicit transaction must preclude commit of both earlier writes and the partially accepted load. On success with an AFTER INSERT trigger, compare the number submitted with each count actually reported, then check durable data and the trigger side effect independently. Keep the error number and outcome in the public result. A connection is eligible for reuse only after a synchronized nonfatal response and confirmed transaction cleanup.

## Compiled target checks

The same [input cases](../../verification/llvm/bulk_targets.saw) run through
[table name validation](../../verification/llvm/mssql.table_reference.saw),
[address construction](../../verification/llvm/mssql.table_address.saw),
[the metadata API](../../verification/llvm/mssql.Conn.column_metadata.saw)
and [bulk preparation](../../verification/llvm/mssql.prepare_bulk.saw).
All four must reject with the correct configuration diagnostic. The client
callers must also report `Bind` and `NotSent`, with neither server nor cleanup
error. No connection state, clock, service or projection options are readable.

* External names expose two arbitrary prefix bytes and a byte length up to
  the signed address limit. The rejection region starts above 348 bytes for
  a single leading `#` and above 384 bytes otherwise. The remaining bytes
  are unreadable.
* Inline cases cover the empty name, each of the five single ASCII whitespace
  bytes recognized by the text library, and a one-byte NUL.
* Both `#t` and `##t` are checked with a schema, a database or both. A regular
  `t` with a database but no schema is rejected as well.

[Projection](../../verification/llvm/mssql.bulk_projection.saw) admits zero
column and order counts as the one-byte wildcard. For lengths below 2⁴⁸, a
column count above 1,024 preempts any access to the order count. With at most
1,024 columns, an order count above 1,024 must also reject. Neither element
array is readable. Per-owner controls change the error kind, rejection stage
or diagnostic.

### Identifier admission and slot ownership

[The compiled name insertion](../../verification/llvm/mssql.append_identifier.saw)
checks seven cases. With two allocated slots the first insertion and
the append after a different one-byte name preserve the backing pointer
and capacity. The contract checks all 48 bytes of the resulting slots,
including the arbitrary spare slot when only one is used. It checks
the same footprint and the complete diagnostic on a duplicate.
Each occupied slot and the argument range over legal one-byte ASCII
identifiers. The inactive vector has no readable fields on the four
validation failures. These cover lengths from 385 through 2⁶³−1 with
unreadable text, each one-byte blank, a NUL and 129 ASCII letters.

[The comparison profile](../../tools/llvm/string_lookup.blood)
uses the same [checked block isolation](../../tools/llvm/lookup_comparison.blood)
as result lookups. It runs before inlining because the optimizer
duplicates the comparison. The check binds the exact string equality
routine and its byte operands, preserves the original definitions
and globals, and checks both call sites in the optimized caller.
The retained helper declaration has no implementation in the proof
module. Reaching it fails symbolic execution. As a boundary control,
comparing two identical 17-byte inline names reached that declaration
and failed. The registered negative check instead requires a concrete
counterexample to leaving the old first slot untouched.

This proof excludes vector growth, longer comparisons, and general
text cloning or release. The diagnostic checks cover the indicated
invalid names without requiring an initialized vector.

### Escaping closing brackets

The [direct quoting proof](../../verification/llvm/mssql.bracket.saw)
checks every one- and two-byte sequence in both the inline and borrowed
layouts, including all positions of a closing bracket. It also checks
each supplementary UTF-8 scalar repeated around two adjacent closing
brackets in both layouts. An inline name with one arbitrary non-closing
byte followed by ten closing brackets fills all 23 output bytes.
The postcondition checks the full returned descriptor, including length
and zero padding. Arbitrary inline input padding cannot affect the result.
Controls corrupt an escaped delimiter or exchange two data bytes.

LLVM retains an allocation branch inside the compiled one-byte replacement
routine. The [storage check](../../tools/llvm/identifier_storage.blood)
validates its unique grant, result fields, size bounds and non-null
operand. It translates that last LLVM operand bundle into an explicit
non-null assumption on the same address, requiring an exact inverse.
The allocator declaration remains unresolved, so these checks cannot
reach it. They cover inline output only. Identifier validity belongs
to the caller. Larger inputs, heap results and arbitrary escape counts
remain open.

### Building the projected query

The [compiled projection writer](../../verification/llvm/mssql.projected_query.saw)
receives a projection and a separate bracketed table field. Those fields
are already rendered by the caller. For the following pairs of byte lengths
the proof quantifies over every payload bit. It checks every output byte
against `SELECT TOP (0) `, the projection, ` FROM ` and the table field, in
that order. The other fields in the 72-byte address are unreadable.

| Projection | Table | First heap allocation |
| ---: | ---: | --- |
| 1 | 3 | Append the table |
| 1 | 34 | Append the table |
| 4 | 24 | Append the second SQL literal |
| 8 | 23 | Append the second SQL literal |
| 10 | 3 | Append the projection |
| 23 | 12 | Append the projection |
| 24 | 11 | Append the projection |

Short inputs occupy inline descriptors with arbitrary padding. Longer
inputs use separate read-only storage. Each execution starts on one
non-migrating thread with an initialized, empty, disabled buffer cache,
zero charges and an allocation limit of one. The runtime's thread-local
slots are distinct from the SQL inputs. The proof follows the compiled
allocator to a successful fresh `malloc` and uses SAW's allocation model.
It checks the returned pointer, length and capacity, a single 64-byte
charge, the unchanged thread block and limit, and the zero guard after
56 usable bytes. Two negative checks reverse the table bytes or claim
55 usable bytes.

SAW tracks the allocation address as a pointer even inside a 64-bit
integer. The [address check](../../tools/llvm/string_address.blood)
expands one `llvm.uadd.with.overflow.i64` invocation in the named growth
helper into modular addition and unsigned comparison. It reconstructs
the original pair. Both original field reads, both branches and the
overflow trap remain in the module. The only discarded LLVM use-order
directives belong to the two operands whose use counts changed. The
checks validate the permutations, require reversible edits and reject
unexpected outputs from LLVM assembly. The five retained string builders
also pass the [complete-field checks](../../tools/llvm/string_returns.blood)
before symbolic execution.

The required `mssql.projected_address` law compares the result and carry
against an independent 65-bit sum for all pairs of 64-bit words. Given a
nonzero allocation whose last byte fits the address space, it also proves
that every offset below 64 stays within that allocation without wrapping.
It checks the seven choices above fit the 25–56 byte class on the first
growth and at completion. The expansion relies on defined operands and a
flat 64-bit address space. The inputs have no undefined descriptor words
on the selected path. In the successful allocation model the data pointer
is fresh and its block does not wrap.

These checks do not prove identifier quoting, server acceptance, allocation
failure, caching, or a later release by the caller. They do not cover a
second growth. For example, a three-byte projection first reaches 24 bytes
with ` FROM ` and needs a second allocation for a nonempty table.

### Adding the metadata query

The [compiled metadata owner](../../verification/continuation/mssql.metadata_query.cfg)
calls the named projection writer with the original table and projection.
The seven length pairs above are a prerequisite. Longer or differently
sized projected text is an input to the remaining checks. The contracts
cover twelve regions and seventeen positive LLVM goals.

* In-place additions of 57, 75 and 31 bytes compare the end offset at
  65 bits for every length and capacity word. On a positive signed
  capacity the original `nuw` addition requires a nonwrapping unsigned
  sum. This follows for valid lengths bounded by that capacity. For
  nonpositive tags no sum is required and the end slot stays untouched.
* Each literal region receives its exact writable slice. It proves all
  bytes, including `WHERE object_id=OBJECT_ID(@P1)`. The predicate uses
  a parameter marker. The formatter receives the catalog at offset 48
  from the table address and a temporary initialized with `FROM `.
  The fallback calls must reference the same three complete constants
  at the same byte lengths.
* The suffix reader selects the inline address and five length bits or
  the external address and full count. This checks even the reserved
  inline lengths without reading any payload. A usable destination
  requires a non-null pointer, a positive signed capacity and room for
  the exact widened sum. For every nonempty fitting suffix the
  [append](../../verification/continuation/mssql.metadata_query.append.saw)
  checks the updated length and the full symbolic allocation, including
  unchanged bytes. Cases cover a distinct readable source and a source
  starting at the same base as the destination.
* The final merge selects the original, in-place or returned descriptor.
  Only a positive signed suffix tag leads to a drop. The publication
  check preserves the data word, length and capacity, including the
  pointer case and raw inline bits.

[Split checks](../../tools/llvm/continuation_metadata_cut.blood) rename
exactly three incoming edges at each of two descriptor joins. The
original operands, every other predecessor and the reverse mapping
must agree. LLVM verifies both modules and simplifying the new edges
must regenerate the original body. The original owner retains the
inbounds addresses and separate-storage assumption.
[Independent linkage checks](../../tools/llvm/continuation_metadata_control.blood)
tie each base, offset, updated length, destination and returned word to
its producer. Each region has an altered postcondition that must fail
with a counterexample.

The memory checks assume valid readable and writable extents,
nonoverlapping temporary descriptors and data, and the declared
alignment and ownership of each runtime result. The formatter, string
growth and drop implementations stay external. A same-base append
models memory movement only and grants no right to drop an aliased
allocation. Arbitrary interior overlap, allocation failure, and a
complete end-to-end rendering for arbitrary inputs remain open.

### Rendering complete metadata queries

A separate [direct proof](../../verification/llvm/mssql.metadata_query.saw)
executes the compiled projection, catalog formatter, growth runtime and
temporary string disposal together. The projection and rendered table
bytes are symbolic at the five lengths below. Catalog padding is arbitrary.
The separate RPC value in the table address remains unreadable.

| Projection | Table | Catalog | Returned bytes |
| ---: | ---: | --- | ---: |
| 498 | 3 | `sys.columns` | 701 |
| 520 | 23 | `sys.columns` | 743 |
| 544 | 24 | `sys.columns` | 768 |
| 520 | 4 | `tempdb.sys.columns` | 731 |
| 537 | 24 | `tempdb.sys.columns` | 768 |

Each result must match both SQL statements byte for byte, including the
`OBJECT_ID(@P1)` predicate. The proof checks a returned 768-byte capacity,
zero guard, two allocations charging 840 bytes in total, the unchanged
limit, disabled cache and inert root. The charge includes the 56-byte
temporary capacity and two eight-byte guards. Negative controls change
the parameter marker and reduce the charge by eight.

The temporary `FROM ` fragment fits inline before the 31-byte predicate.
[One isolated call](../../tools/llvm/binding_calls.blood) checks that the
in-place heap append is unreachable. The compiled growth path runs.
The [release checks](../../tools/llvm/metadata_address.blood) bind the
disposal call to the temporary pointer and capacity under the positive
tag. They replace the base-alignment tests in the two string disposal routines with aligned
eight-byte loads at a multiple of eight. Passing the original zero test
also requires an initialized zero guard. Both trap edges stay intact.
The `mssql.metadata_address` law covers the address sum, alignment,
the empty slab comparison and the listed length bounds.

The checks assume fresh successful allocations and a single thread.
Allocation accounting alone does not establish leak freedom. Arbitrary
lengths, additional growth, failure and later disposal by the caller
remain outside this direct proof.

### Rendering a single-declaration insert

The [compiled insert writer](../../verification/llvm/mssql.insert_bulk.saw)
receives a rendered table name, a one-element declaration vector, an
empty order list and four disabled clause flags. The materialized columns,
other address fields and unused options remain unreadable. For each
table/declaration length pair in bytes, every input byte is symbolic.

| Table | Declaration | First allocation |
| ---: | ---: | --- |
| 3 | 8 | Declaration |
| 4 | 7 | Declaration |
| 8 | 10 | Declaration |
| 9 | 23 | Declaration |
| 23 | 12 | Table |
| 24 | 11 | Table |
| 34 | 7 | Table |

The success result must own exactly the bytes of `INSERT BULK `, the
table, ` (`, the declaration and `)` in sequence. The proof checks the
returned length and 56-byte capacity, the zero guard, a single 64-byte
charge and the same disabled cache, limit and thread state as the
projection writer. The `mssql.insert_address` law checks the same address
addition and excludes intermediate 24-byte strings that would require
another allocation. Negative controls reverse the declaration bytes and
reduce the returned capacity by one.

The [binding checks](../../tools/llvm/binding_table.blood) isolate five
clause insertions and one optional suffix append. The four constant
clauses include their complete conditional retain edges. The dynamic
order clause transfers its descriptor directly. Each isolated call has
no implementation and must be unreachable. The other storage hints
stay with their original owners until LLVM consumes them. This proof
does not cover multiple declarations, enabled clauses, later disposal,
server acceptance or allocation failure.

### Rejecting a missing order key

The [compiled order writer](../../verification/llvm/mssql.order_sql.saw)
receives one order key and one projected column. The four combinations
of inline names (1–23 bytes) and borrowed names (24–384 bytes) cover every
pair of distinct lengths. A fifth case checks equal lengths from 1 to 16
with a differing byte at any position within the name. The input bytes
and inline padding are otherwise arbitrary. Neither the order direction
nor the other column fields are readable.

The required error is the configuration variant with the complete static
message `order key outside bulk projection`. Both scratch vectors use
the compiled allocator and disposal paths on the same thread. The proof
checks two 32-byte allocations, each for a 24-byte descriptor and an
8-byte guard. It requires a limit of two, an unchanged disabled cache,
an inert root and an empty buffer sentinel. The two controls change
the message and substitute a 136-byte charge for the actual 64 bytes.

The [reservation check](../../tools/llvm/order_storage.blood) pins
the two requested counts and 24-byte stride, keeps both capacity bounds
and checks the non-null hints on the original returned pointers. The
name vector must use a fresh allocation base and a private stack
descriptor. The check compares those two bases for inequality.
Only the longer byte comparison is isolated in the equality routine.
Both resulting calls are checked in the hint loop and must be unreachable.
The allocation checks reuse the vector arithmetic identities and aligned
release guard. The order storage law also proves that the five length
cases partition their stated range. Equal lengths above 16, successful
rendering, multiple keys and leak freedom remain outside these checks.

### Catalog rejection paths

The [catalog reader](../../verification/llvm/mssql.read_catalog.saw)
checks both ways to reject the dimensions of a result set. A column
count other than seven needs no row count. At seven columns, zero
rows and every count above 1,024 reject. No elements are readable.
The eight [projection checks](../../verification/llvm/mssql.project_table.saw)
repeat these failures after the first result set, and cover wrong
set count, nonempty metadata, excess projected width and a mismatched
explicit width. [Planning](../../verification/llvm/mssql.plan_bulk.saw)
must propagate the same eight results without inspecting the table
address. Vector counts range from zero through 2⁴⁸ − 1. Both null
and allocated empty candidate views are included.

Twelve [single-row checks](../../verification/llvm/mssql.record_column.saw)
require the precise error kind and diagnostic text, including its
descriptor. They cover non-seven slice lengths that fit in a 64-bit
address space, a null empty view, non-text name tags, an external
name above 384 bytes, and an inline NUL. For the valid name `x` and
an empty catalog, every wrong value tag at each of the five scalar
positions must report the first invalid field. The compiler can
read the map's empty-entry count, but cannot update the map or
inspect an uninitialized later field. The last two checks reject
collations of the wrong type, including every wrong typed NULL,
and a string containing only a semicolon.

Six [declaration checks](../../verification/llvm/mssql.project_column.saw)
exercise the negotiated type, missing name, unsupported flags,
reserved updateability, user type and unexpected CLR flag decisions
in order. The checks cover every nominal SQL tag, both negotiation
bits, both representations of the name length, all 16 flag bits and
every 32-bit user type subject to the preceding decisions. The driver
must preserve the exact nested wire diagnostic. The projection and
catalog entry are unreadable and cannot be mutated.

These checks start with decoded descriptors. Successful insertion,
nonempty map lookup and completion of an accepted projection remain
outside this proof.

### Boundaries of the table proofs

For rejected names the [binding reader](../../tools/llvm/binding_reader.blood)
preserves each validation branch and the compiler's stack string calls.
The [call checks](../../tools/llvm/binding_stacks.blood) verify five qualified
name appends plus the catalog suffix where needed. For column declarations
they bind the space before the type and the collation suffix. Each call
must have its exact source site, destination, input, length and ABI.
The compiler helpers have declarations only, so entering one fails the
proof. For the projection vector, the [write check](../../tools/llvm/binding_writes.blood)
binds the quote, the slot and the complete 24-byte transfer. Stock LLVM
consumes the storage hint there and the quote remains unresolved.

The successful metadata and bulk SQL checks execute the string helpers.
SAW cannot load the remaining `separate_storage` bundles. Stock LLVM
outlines the five conditional descriptor writes in the bulk builder
before inlining. After inlining, the [literal checks](../../tools/llvm/binding_calls.blood)
pin the guard and complete in-place copy for the optional closing
parenthesis or the catalog predicate. LLVM outlines that single branch
and keeps the slow path. At each step, the extracted original-symbol
and global closure must match the isolated module. The headers retain
the same attribute definitions through renumbering. Reaching an
outlined declaration fails verification.

The evidence stops at these early exits. Formatting valid qualified names,
building nonempty projections and receiving catalog metadata remain outside
the compiled checks here.

## Building an ORDER clause

The [checked caller](../../verification/continuation/mssql.order_sql.cfg)
retains both loops, the allocation checks and the failure return.
LLVM inlines the compiler's string retain operation. Internalization
keeps the original named owner and global dead-code elimination removes
the unused helper bodies. The [extraction check](../../tools/llvm/continuation_order_cut.blood)
rejects a remaining retain or empty-vector constructor. Seven straight-line
cuts must reverse exactly and yield identical LLVM modules after the same
control-flow simplification. The caller retains the allocation, nonnull and
string-storage checks. LLVM can discard a vector storage assumption when
outlining a write that no longer reads its header. The
[slot checks](../../tools/llvm/continuation_builder_slot.blood) therefore
bind each original assumption to the selected base and its own header
before extraction. They also check the 24-byte stride and the destination.
The SAW contracts grant separate header and data allocations.

The [region checks](../../tools/llvm/continuation_orders.blood) cover the following inputs.

* For any index below a positive column count below `2^57`, read the
  24-byte name at stride 56. Check all three words and the retain decision
  for every tag. A separate first-column case carries a real pointer
  with the remainder of the column unreadable.
* Check vector room at every length below `2^48` and every capacity
  word, including the null empty owner. The capacity checks return the
  actual length and capacity field addresses. A true result denotes spare
  room for names and a need for growth for staged parts. Both paths grow
  only when the count reaches or exceeds capacity. Parts start empty at
  the supplied address and capacity. Given a separate writable grant with
  capacity below `2^58` and a free slot, each append increments the length once.
  The new length is below `2^48`. The output comparison covers every
  allocated byte, including the old prefix and unused suffix. The first
  slot is also checked with an uninitialized destination and a typed pointer.
* For every in-range hint below `2^58` entries, the caller passes the
  original name to membership lookup. A miss drops parts and names
  and returns the configuration diagnostic. A hit passes the same name
  to `bracket`. Given its returned descriptor, both legal discriminants
  select the exact `ASC` or `DESC` spelling at stride 32.
* Check signed ownership and unsigned spare room on both single-byte
  writes. On the in-place branch, a space or closing parenthesis changes
  only the selected byte and the length. The prefix is `ORDER(`. The
  success path transfers the complete descriptor and writes the success
  tag, with separate raw-word and pointer cases.

The [edge checks](../../tools/llvm/continuation_order_control.blood) distinguish
the two loop bounds, lookup result, drop guards and terminal destinations.
The [runtime checks](../../tools/llvm/continuation_order_runtime.blood) bind
the called symbols, signatures and site counts. Membership, quoting,
formatting, joining, successful allocation, string cloning and destruction
are returning effects. Their implementations, failure to obtain memory and
the assembled bytes across all those calls remain outside these claims.
In particular these checks do not establish database collation semantics
or acceptance of an order hint by a server.

## Building the INSERT BULK statement

The [compiled statement builder](../../verification/continuation/mssql.insert_bulk.cfg)
has a mandatory dependency on the ORDER owner above. The proof checks
34 regions with 55 positive goals and one witnessed wrong postcondition
per region. The [14 splits](../../tools/llvm/continuation_clause_cut.blood)
preserve every storage assumption and effect. LLVM verifies the modules
and checks that simplifying the original and split paths yields the same
body. Before outlining, each of the five vector writes must pass the same
storage checks as ORDER. The original grow and drop calls stay in the
reviewed caller.

The [columns region](../../verification/continuation/mssql.insert_bulk.columns.saw)
selects the declaration vector at offset 24 in the projection. Both joins
borrow one immutable `, ` descriptor. The caller checks its two uses,
zero ownership word, exact length and NUL-terminated bytes. The
[joined result](../../verification/continuation/mssql.insert_bulk.joined.saw)
moves all three words into the temporary used by the formatter. Separate
cases cover arbitrary inline bits and a pointer with allocation identity.

The prefix is `INSERT BULK `, followed by the table SQL, ` (`, the
joined declarations and `)`. Moving the 24-byte
statement into its owner also creates an empty clause vector. For both
truth values of each option below, its reader has access only to the
indicated byte of the 32-byte options object. Other option fields are
uninitialized. The independent [branch and storage checks](../../tools/llvm/continuation_clause_slots.blood)
require every true edge to append the corresponding literal once and
every false edge to pass directly to the next decision.

| Byte | Clause | Verified zero-based insertion slots |
| ---: | --- | --- |
| 24 | `CHECK_CONSTRAINTS` | 0 |
| 25 | `TABLOCK` | 0, 1 |
| 26 | `KEEP_NULLS` | 0, 1, 2 |
| 27 | `FIRE_TRIGGERS` | 0, 1, 2, 3 |

The separate `keep_identity` option controls column selection. It
does not add an SQL clause. The literal checks expose exactly the live
prefix and one writable descriptor. For every capacity word above the
selected slot they preserve the arbitrary prior words, check all literal
bytes and the static tag, and increment the count once.

The [ORDER handoff](../../tools/llvm/continuation_clause_order.blood)
requires the original hint and column slices with the compiler's empty
slice sentinel. A nonzero hint count calls the ORDER owner exactly once.
A failed result transfers all 48 payload bytes, with a second check on
the active configuration tag and message pointer. The vector is released
and only an owned statement is dropped. A success transfers a raw or
pointer-bearing text descriptor into staging. All capacity decisions check
counts below 2⁴⁸, arbitrary capacity words and the null empty case. For
ORDER insertion the shared byte model checks every offset with count below
2⁴⁸−1 and strictly below capacity, and capacity below 2⁵⁸. A separate
typed check establishes pointer identity in the first slot.

A nonempty clause list adds ` WITH (`, the second comma-separated join
and `)`. The [owner checks](../../tools/llvm/continuation_clause_control.blood)
pin both joins, formatting calls, literal extents and addresses, and
cleanup on the empty, nonempty and failed paths. Success transfers the
complete final descriptor with status zero. The same suffix and append
contracts as the metadata query cover distinct and same-base byte copies.

The proof assumes well-formed incoming descriptors and slices, a grant
with space for the next element after growth, and the compiler's
separate-storage and arithmetic preconditions. For valid signed capacities
the in-place additions cannot wrap. External joins, formatting, growth
and drops retain responsibility for their contracts. These checks cover
the compiled decisions and writes between those calls. They do not prove
arbitrary runtime allocator behavior or server acceptance of the SQL.

Five [arithmetic obligations](../../verification/smt/bulk.smt2) connect
the individual slots. `clause_flags` checks both directions of the
four-bit encoding independently of `keep_identity`. `clause_prefix`
starts with vacant slots. At each option, an arbitrary observed slot
keeps its existing clause or receives the new literal at the number of
enabled predecessors. This proves unique membership and original order
for every one of the 16 flag combinations. `clause_extent` bounds each
24-byte write in up to five live slots, assuming growth supplies a
preserved prefix and spare space below the same 2⁵⁸ capacity limit.

For every hint count below 2⁴⁸ and either ORDER outcome, `clause_order`
checks the optional last slot and the condition for emitting `WITH`.
`clause_release` counts one vector drop on each exit, with an owned
statement released on rejection or transferred on success. These are
independent arithmetic models of the [checked branches and storage
edges](../../tools/llvm/continuation_clause_slots.blood). They rely on
the external operations honoring the ownership contracts above. Each
obligation admits an input and rejects a separate altered rule,
including the missing error-arm drop.

## Admission and release in the compiled client

The [projection contract](../../verification/llvm/tds.BulkLayout.new.saw) supplies no readable column data. It checks the empty projection and every count above 4,096 that fits a 64-bit signed allocation of 56-byte columns. The [row contract](../../verification/llvm/tds.BulkLayout.row.saw) exposes only the layout's field count and no readable values. Every mismatched width fails with a value error. The layout has between one and 4,096 fields. The driver applies its own 1,024-column limit. The driver also uses a [reusable row encoder](bulk-format.md#row-storage-and-lifetime).

The [encoder constructor](../../verification/composition/tds.BulkLayout.encoder.cfg)
keeps the fields borrowed. The [projection](../../verification/composition/tds.BulkLayout.encoder.projection.saw)
reads only the field pointer and length. Every width from 1 through 4,096
requests exactly that many plan slots. The empty branch selects the empty
sentinel and requests nothing, both for a null pointer and for a retained
one-slot buffer. These last two cases exercise representation boundaries
outside valid bulk layouts.

The [reservation checker](../../tools/llvm/composition_plans.blood)
pins the layout, temporary lifetimes, empty bypass, allocation site and
56-byte plan stride. The active branch passes the granted capacity
and pointer to [installation](../../verification/composition/tds.BulkLayout.encoder.install.saw).
The proof assumes a fresh, aligned grant with capacity between the requested
count and the signed address limit divided by 56. The result keeps the
exact field view, has zero initialized plans and holds no output bytes.
No field or plan contents are available. Each region rejects an altered
count and [separate tests](../../tools/llvm/composition_plans_tests.blood)
change the handoff itself. Allocation, runtime failure and the continued
lifetime of the borrowed layout remain assumptions.

The [wrong-width contract](../../verification/llvm/tds.BulkEncoder.row.saw)
and [clear contract](../../verification/llvm/tds.BulkEncoder.clear.saw)
start with zero initialized bytes. They allow every plan count through
the projection width and both fresh and retained allocations. They check
that no plans survive and the byte capacity and contents are unchanged.
The [planner](../../verification/llvm/tds.plan_bulk_row.saw) rejects a
NULL in the first required field without reading later fields or values.

The [emitter](../../verification/llvm/tds.push_bulk_row.saw) receives
one binary column and a plan. The six successful domains cross short
and MAX storage with NULL, empty and nonempty values, up to 16,777,199
payload bytes in the MAX case. It checks the complete ROW, any PLP
markers and terminator, the published length and every untouched byte.
An inconsistent plan for an empty MAX column must fail after emitting
the true length. [Rollback tests](../../tds/requests/bulk_encoder_tests.blood)
exercise the public wrapper on partial output and final-column failure.

The [capacity calculation](../../verification/composition/tds.reserve_bulk_row.capacity.saw)
checks every 64-bit request against an empty or retained allocation.
The [growth path](../../verification/composition/tds.reserve_bulk_row.cfg)
must release old storage before requesting the new size. The
[release contract](../../verification/composition/tds.BulkEncoder.release.transfer.saw)
checks the exact buffer transfer into cleanup. It checks retained
storage twice, once for preservation of arbitrary contents and once
with no payload reads or writes available. The checker inspects the
[compiled caller](../../verification/composition/tds.BulkEncoder.release.cfg)
for the conditional plan release, byte wipe and sized free calls.
SAW 1.6 cannot execute the inline assembly barrier in the volatile wipe.
The checks leave physical erasure, allocator behavior, general multi-column
composition and arbitrary producer behavior open. The
[fault tests](../../mssql/fault/bulk_encoder_tests.blood) exercise budget
rejection, transport failure and a row spanning two packets.

The [packet constructor](../../tds/framing/bulk.blood) has three checks.

1. The [direct contract](../../verification/llvm/tds.BulkPackets.new.saw) covers every invalid 16-bit packet size. Neither the allocator nor the header writer is available to this execution.
2. The [admission region](../../verification/composition/tds.BulkPackets.new.admit.saw) checks all 65,536 sizes. It returns code 1 and requests exactly the supplied size for 512 through 32,767. Every other size returns code 2 with a value error. The [reviewed caller](../../verification/composition/tds.BulkPackets.new.cfg) tests the return code before using the requested size. LLVM may reload the temporary on the error edge, where the value has no consumer. The compiler's zero-length allocation bypass disappears after propagating the region's result range.
3. Given a fresh successful reservation, the [completion region](../../verification/composition/tds.BulkPackets.new.finish.saw) publishes the returned pointer and capacity with eight initialized bytes. The packet number is one and no packet is outstanding. The first check starts with uninitialized memory and requires the exact nonfinal bulk header. The second checks an arbitrary byte after the header against its prior contents. Neither check allows access to any capacity beyond the requested extent.

The [release](../../verification/composition/tds.BulkPacket.release.cfg) and [discard](../../verification/composition/tds.BulkPackets.discard.cfg) callers use the [same transfer contract](../../verification/llvm/framing.saw). For packet sizes 512 through 32,767, the initialized length ranges from eight bytes to the packet size. The allocation may have any capacity from the packet size through the signed 64-bit maximum. Release receives the descriptor by value. Discard reads it from the packetizer. Both checks require the original data pointer, initialized length and capacity in the cleanup slot. Arbitrary packetizer state, including the issued flag, cannot alter the transfer. No payload byte is available to the proof.

The [control checker](../../tools/llvm/composition_cleanup.blood) verifies the slot passed to the wipe, the conditional sized release and the final return. For discard it also checks the lifetime of the 24-byte descriptor. A [reversible split](../../tools/llvm/discard_cut.blood) separates the final capacity store from the inlined wipe call. [ABI checks](../../tools/llvm/composition_runtime.blood) pin both callees. The runtime still owns allocation, physical erasure and deallocation. These proofs establish the handoff under successful allocation and normal runtime returns. They do not prove resource availability, physical zeroization or that every higher-level error and cancellation reaches one of these callers.

## The connection owner

The [direct bulk-copy check](../../verification/llvm/mssql.Conn.bulk_copy.saw)
takes one [Darwin clock sample](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption)
and admits all 64-bit request timeouts. This is the only readable field
of the connection. For oversized names, the checked empty and whitespace
cases, a single NUL, qualified temporary tables and a database without a
schema, it follows the actual planner into table validation. Each returns
the exact static configuration message at `Bind` with outcome `NotSent`
and no optional diagnostics. Controls change the stage and outcome.
The connection cannot be modified. The producer, options and services
provide no readable fields. The [binding checks](../../tools/llvm/binding_table.blood)
keep the same six unresolved appends as the planner, so executing any of
them would fail. Valid names and successful planning are outside this
direct contract.

The [compiled caller](../../verification/continuation/mssql.Conn.bulk_copy.cfg)
has thirteen checked regions. On each call the driver computes one
request deadline. The caller binds that value to catalog planning,
statement preparation and row production. Entering and finishing bulk
mode each receive the original request and the connection's separate
cleanup timeout. The [caller checks](../../tools/llvm/continuation_bulk_copy_control.blood)
match these operands, guards and successors as well as the full reviewed
caller, declarations and metadata.

* [Statement transfer](../../verification/continuation/mssql.Conn.bulk_copy.statement.saw)
  checks all 96 bytes of the admitted plan and separately tracks the
  header, type and column addresses. It covers inline lengths zero to
  23, external lengths below 2⁴⁸, and both null and retained external
  empty storage. A nonempty string has a leading byte outside the UTF-8
  continuation range. No later external data is readable. This checks
  the returned length, inline flag and both candidates for the selected
  address. The caller builds a batch from that selection.
* [Checkout](../../verification/continuation/mssql.Conn.bulk_copy.checkout.saw)
  checks the request move and both channel copies for each option tag.
  Taking the option clears the presence byte and preserves the rest
  of the connection outside that slot. The vacant padding and payload
  are unspecified. The absent case also runs without an initialized
  channel payload and returns a local
  Closed error at Send with NotSent. [Extraction](../../verification/continuation/mssql.Conn.bulk_copy.channel.saw)
  checks the entire 536-byte channel and a separate address projection
  including the TLS receive and transmit buffers, ALPN, message queue,
  payload and scratch. It never grants access to the data they refer to.
* [Cleanup](../../tools/llvm/continuation_bulk_copy_cleanup.blood)
  checks the six post-preparation exits. Only the five with a channel
  release one. Each release consumes the original channel before the
  request wipe and destruction. The checker follows each shield through
  save, saturating increment and restoration on the same thread.
  The three row statuses keep producer failure distinct from a driver
  error and reserve final submission for row exhaustion.
* The [success move](../../verification/continuation/mssql.Conn.bulk_copy.result.saw)
  and [publication](../../verification/continuation/mssql.Conn.bulk_copy.publish.saw)
  preserve the query result, return status and submitted count across
  release. Error moves check all 208 bytes. Separate pointer grants cover
  the server text descriptors and each direct or nested pairing of
  primary and cleanup details.

The caller evidence combines SAW checks on extracted blocks with an
exact control-flow check on the intervening owner instructions.
Those instructions include copies beside drop calls, call arguments,
branch destinations and publication order. Deadline computation, setup, the row
loop, final submission and exchange release have their own required
continuations. The checks assume valid result tags, returns from
external calls and disjoint live allocations. A successful planner
and request constructor must deliver their specified owners.
No conclusion here establishes arbitrary catalog semantics, producer
termination, remote execution, the recursive behavior of destructors
or physical erasure by the runtime wipe.

## Materialized rows

The compiler emits two definitions for `Conn.bulk_insert`. The runner
requires the [row producer](../../verification/llvm/mssql.Conn.bulk_insert.next.saw)
and the [entry owner](../../verification/continuation/mssql.Conn.bulk_insert.cfg)
under one source name. It selects the same dependencies from either
alias. The [binding check](../../tools/llvm/materialized_binding.blood)
inspects the forwarding thunk in the linked module. Its only call must
pass the original column view, flag and captured owner to that producer.

The eight producer checks use both a null empty column view and an
unreadable column allocation, with arbitrary flag. For private row
storage of capacity `0 < c < 2^48` and length `0 ≤ n ≤ c`, the backing
bytes are read-only and only the first `24n` bytes are initialized.

* At zero rows, the result is two zero words and the all-ones exhaustion
  tag. The owner is unchanged. Separate checks with no readable row
  storage cover null and retained empty vectors.
* Otherwise, the result is the three words at offset `24(n − 1)`.
  Capacity and backing address survive and the new length is `n − 1`.
  A two-row case with an unreadable first row checks that a real
  allocation address survives in the second row. Wrong exhaustion
  and first-in-place-of-last claims must produce counterexamples.

Three [reversible splits](../../tools/llvm/materialized_cut.blood)
expose the initial transfer and both return paths. The four [row
transfers](../../verification/continuation/mssql.Conn.bulk_insert.rows.saw)
cover arbitrary words, an allocated address with arbitrary counts,
private storage for all legal lengths within a positive capacity below
2^48 and a null empty vector. The callee must capture the same address,
length and capacity without reading the rows. Replacing the length with
capacity must yield a counterexample.

Seven more checks cover all 88 bytes of the success payload
including a separate projection of its three owned vectors, and all
208 bytes of the driver failure including separate nested error address
checks. The [caller](../../tools/llvm/materialized_control.blood) must
reverse the captured owner once, call `Conn.bulk_copy` with the checked
thunk, drop that same owner on each returning path, then publish the
correct tag. Each region has its own rejected postcondition.

The reversal and destructor calls are checked at their actual sites.
Their internal implementations, recursive deallocation, shared
copy-on-write storage and arbitrary callback behavior are outside these
checks. Interpreting a returned descriptor as a row requires a legal
inner vector capacity distinct from the exhaustion and failure tags.

### Materialized rows in a transaction

Run `blood run --frozen -- symbolic --jobs 1 --subject mssql.Tx.bulk_insert`
in `tools`. This [caller](../../tools/llvm/continuation_insert_pin.blood)
requires both materialized entry and producer evidence. The checked
[control flow](../../tools/llvm/continuation_insert_pin_edges.blood)
binds the connection call to the entry symbol and its full ABI.

[Capture](../../verification/continuation/mssql.Tx.bulk_insert.rows.saw)
and [submission](../../verification/continuation/mssql.Tx.bulk_insert.submission.saw)
use all four descriptor cases above. The busy path calls the row
destructor once and publishes the local error without issuing the
insert. The successful claim clears the local descriptor and sends
the original rows, target, options and services to the claimed
connection. Both returning paths restore the current connection to
the borrowed pin under the cancellation shield. They publish all 88
bytes of the success payload or all 208 bytes of the error, with
separate checks for their owned pointers. Each of the ten regions
must reject a changed postcondition.

The [direct refusal](../../verification/llvm/mssql.Tx.bulk_insert.saw)
executes the busy claim and the real destructor together. No target,
options or service fields are readable. The transaction pin stays
empty and unlocked, the cancellation mask survives, and the result
is the local transaction-busy diagnostic at Transaction with NotSent.

* A zero-capacity vector carries an arbitrary address word. No release
  queue is initialized.
* A retained empty vector has capacity from 1 through 2⁴³−1 in 24-byte
  units. With an idle disposer, the queue must still be empty after
  immediate release.
* During an active drain, the row count can be any value up to the same
  capacity. Exactly one inline record must hold the original address,
  count, capacity and row disposal callback. Every byte of the backing
  allocation and its trailing guard must survive.
* With an idle disposer, one row holding a scalar and two rows holding
  one and two scalars exercise the nested drain. Only live scalar tags
  0–7 or 10–19 and the guards are initialized in each value allocation.
  The worklist must end empty. Its vacated slots retain the exact
  allocation, length, capacity and value disposer in insertion order.
* A row can instead hold a byte vector (Binary, Image or Udt), a heap
  string (Text, Xml, LegacyText, NText or Json), or one of each. The
  nested drain uses independent allocations. Each capacity is a positive
  multiple of eight below 2⁴⁸ bytes. Byte lengths range from zero to
  capacity. Heap strings use at least 24 bytes. These are storage
  checks and place no constraints on encoding or SQL validity.

A separate [callback check](../../tools/llvm/insert_release.blood)
follows both generated disposal loops from index zero to the live count.
Each step drops exactly the current element before advancing by one.
After the loop, each returning callback must pass the original storage
pointer and reserved capacity to the sized releaser exactly once,
using 24 bytes per row or 32 per value. Tests reject a changed starting
index, stride, count, address, destructor, loop edge or release site.

The [value destructor](../../tools/llvm/insert_cells.blood) must dispatch
on the stored tag and load capacity from offset 24. A byte vector
skips release at zero capacity. A string skips it on a nonpositive
signed capacity. Every other case in these eight arms must use the
pointer from offset eight and the same capacity exactly once. The
checks reject a swapped tag, changed field, wrong releaser or second
call. Boxed variants and float vectors remain outside this domain.

The [release profile](../../tools/llvm/allocated_reader.blood) uses one
non-migrating thread, uncached private storage, an empty slab and an
initially empty worklist. Its controls substitute a different error kind
or an empty queue for the deferred record. These checks leave shared
storage, spill to the heap and eventual execution of queued work open.

### Bulk copy in a transaction

Run `blood run --frozen -- symbolic --jobs 1 --subject mssql.Tx.bulk_copy`
in `tools`. The [transaction entry](../../verification/continuation/mssql.Tx.bulk_copy.cfg)
requires the direct [busy refusal](../../verification/llvm/mssql.Tx.bulk_copy.entry.saw),
the [producer adapter](../../verification/llvm/mssql.Tx.bulk_copy.visit.saw)
and the checked `Conn.bulk_copy` caller. The callback takes the original
column slice and returns a three-word descriptor. Its capture, the
target, options and services must reach the claimed connection in order.

The [response](../../verification/continuation/mssql.Tx.bulk_copy.response.saw)
separates producer failure, driver failure and [success](../../verification/continuation/mssql.Tx.bulk_copy.success.saw).
All three returning paths restore the current connection to its borrowed
pin before publishing their distinct result. The success checks preserve
the submitted count, status and all three result vectors. Driver failures
preserve the complete diagnostic, including owned fields. The ten regions
reject changed transfers or tags. The producer's behavior is limited to
the compiled adapter and its fixture. Arbitrary user code, cancellation
inside the callback and remote effects remain separate obligations.

### Row order and disposal

The four insert obligations in [bulk.smt2](../../verification/smt/bulk.smt2)
connect these observations to the [row loop](../../verification/continuation/mssql.write_bulk_rows.cfg).
They assume reversal maps slot `k` to original ordinal `n − 1 − k`,
leaves private storage for a nonempty vector, and respects the
producer's capacity bound. The slot identity works even with duplicate
row values.

At every live checkpoint, the submitted count plus the remaining
length equals the original count. The next pop selects the submitted
ordinal, keeps all 24 bytes inside the initialized prefix, and reduces
the length before charging or sending the row. A live backedge
restores the count invariant. Addressability of the inner vector in
32-byte cells excludes both reserved capacity words. A static row
with capacity zero remains an ordinary row.

For every original slot, exactly one applies. It was submitted
earlier, it moves to the current row cleanup, it stays with the
backedge, or it belongs to residual-vector cleanup. This uses the
observed release calls as ownership transfers, with terminating
destructors assumed. The proof covers stopping at a checkpoint and
stopping after a pop, including failure before charging. Controls
exercise the reversed order, an offset one past the end, capacity
zero mistaken for exhaustion, and a missing row drop on interruption.

## Entering bulk mode

The [request sender](../../verification/llvm/mssql.send_request.saw)
and [bulk setup](../../verification/llvm/mssql.enter_bulk.saw) run the
first checkpoint directly under the
[Darwin clock assumption](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption).
For every deadline at or before the sample, with cancellation masked,
each reports `Timeout` at `Send` with outcome `NotSent` and neither
optional diagnostic. Only the deadline at byte 80 of the request needs
initialization. The channel, session and services remain inaccessible
and the calling thread's mask is unchanged. The setup case admits every
64-bit cleanup budget.

The [dispatch check](../../tools/llvm/request_clock_origin.blood)
requires the original channel, session, request and services through the
setup call. It binds the first deadline load to the mandatory call of
`time_left` and checks both uses of that compiled helper. The transcript
requires one host sample. Successful admission and the later checkpoint
fall outside these expiry cases. Controls replace the outcome with
`Unknown` and the cause with `Cancelled`.

The [setup path](../../verification/continuation/mssql.enter_bulk.cfg)
uses a SQL batch before sending a bulk token. Its
[control checks](../../tools/llvm/continuation_bulk_setup_control.blood)
require completed proofs for the original request sender and response
receiver. The call operands bind one channel, session, immutable request,
cleanup budget and service context to the setup exchange.

1. A send failure returns the same 208-byte diagnostic and bypasses
   receive. An unsuccessful receive reaches the
   [disposition proof](../../verification/continuation/mssql.enter_bulk.diagnosis.saw).
   Across the 20 error-kind tags, three outcomes and every admitted input
   phase and pin, exactly `Server` with `Completed` preserves that session.
   All other combinations retire it. The comparison uses the compiled
   equality functions and the destructor for the literal `Server` value.
   The proof tracks every error word through two temporaries, then
   separately checks all four pairings of direct and nested primary and
   cleanup pointers alongside the three server text addresses.
2. On receipt, the [copy proof](../../verification/continuation/mssql.enter_bulk.copy.saw)
   checks all 104 bytes and each of the four owned vector addresses.
   The inlined vector test loads the 48-bit-bounded result-set count from
   byte eight of the moved reply, compares it with zero and drops that
   reply once. The wrapper checks the exact load, comparison, branch
   targets and [compiler destructor](../../tools/llvm/continuation_bulk_setup.blood)
   name, argument, call count and declaration. The destructor is a
   returning boundary. Its internal allocator and recursive disposal
   of populated result sets remain outside this check.
3. Only a zero count and a [Ready session](../../verification/continuation/mssql.enter_bulk.phase.saw)
   permit the `Start` event. Any other reply shape retires the session
   with an [unknown receive outcome](../../verification/continuation/mssql.enter_bulk.shape.saw).
   The postcondition checks the exact static diagnostic, including its
   terminal zero. A [failed start](../../verification/continuation/mssql.enter_bulk.start.saw)
   retires and preserves the cause as an unknown send outcome. Only a
   successful transition publishes readiness for bulk data.

The [tests](../../tools/llvm/continuation_bulk_setup_tests.blood)
alter branch targets, the count comparison, the cleanup budget and the
owner and occurrence of the drop. Each compiled region also rejects a
wrong result. All checks assume valid status tags, disjoint owned
allocations and returning effects. Acceptance by a live peer is a
separate obligation.

## Staging bulk tokens

The [client token writer](../../verification/llvm/mssql.write_bulk_token.saw)
uses the actual [packet append](../../verification/llvm/tds.BulkPackets.push.saw).
For every size from 512 to 32,767, a nonempty token fitting the remaining
space must stay in the packet, including exact fit. The input may start in
a partially filled packet or after an emitted packet awaiting rotation.
The proof checks every backing byte, the buffer identity and length, and
the packet number including wraparound. Empty input leaves even the packet
owner unread. Neither path has a readable channel or service table.
A one-byte undercount gives a counterexample. These cases stop before a
token would require a network send.

The [token loop](../../verification/continuation/mssql.write_bulk_token.cfg)
also has three separate region proofs. The loop test covers every pair of
64-bit cursors. For a live suffix, the
[append region](../../verification/continuation/mssql.write_bulk_token.append.saw)
takes a readable input of length `n`, disjoint from the packet and control
slots, with `offset < n ≤ 2^63 − 1`. It uses the same packet domain as the
direct append. The capacity equals the packet size. The initialized length
lies between eight bytes and capacity, and a pending rotation requires a
full packet. The byte image, padding and packet number are arbitrary.

Four cases cover rotation or reuse and send or retain. Each checks the
interior slice, every backing byte, the returned pointer and length,
the advanced cursor, the branch code and the untouched caller result.
A send is necessary precisely when the suffix exceeds the available
space. Retaining consumes the entire nonempty suffix. Only a full held
packet can cause a send without consuming input. Its successful send
leaves a pending rotation with positive capacity on the next append.
The [bulk arithmetic](../../verification/smt/bulk.smt2) proves this
decrease for admitted messages. The
[edge check](../../tools/llvm/continuation_bulk_token.blood) follows
the actual loop backedge and forwards the same channel, borrowed packet,
deadline and services to [the send path](transport-schedule.md#plaintext-windows-and-send-retries).
Send failure returns the original error without another append.

### Bulk writer deadlines

With cancellation masked on one thread, the compiled
[packet sender](../../verification/llvm/mssql.send_bulk_packet.saw) and
[row writer](../../verification/llvm/mssql.write_bulk_row.saw) return
`Timeout` whenever the sampled nanosecond count reaches or exceeds the
deadline. The [clock check](../../tools/llvm/bulk_clock_origin.blood)
requires the original slice bound and a mandatory Darwin clock read.
The sole assumed callee returns one arbitrary 64-bit sample and writes
nothing. Packet lengths cover the signed allocation range. Row counts
cover that range divided by the 32-byte value stride. No payload, channel,
service table, encoder, packetizer or budget storage needs to be readable
or writable on this branch. The runtime mask stays intact.

Before expiry, each wrong-width row with one to 4,096 projected fields
runs the encoder's reset and returns a wire value error with the exact
column-count message. Both fresh and retained idle storage keep their
addresses and capacities. The plan length becomes zero, every retained
byte survives, and no cell, budget or channel access is needed. Controls
change the packet result, replace its timeout with cancellation, report
a timeout on the wrong-width row and require a spurious planned cell. Live network writes remain outside these checks.

### Encoded row lifetime

The [row owner](../../verification/continuation/mssql.write_bulk_row.cfg)
checks the deadline before encoding and charges the returned byte count
and original cell count before the first send. Eight region proofs cover
checkpoint failure, slice publication, wire rejection, saving and
restoring the two possible failures across cleanup, and normal completion.
Each error move checks all 48 bytes and also checks allocation identity
separately at the two pointer positions for socket and wire diagnostics.
The [control checks](../../tools/llvm/continuation_bulk_row.blood)
require one clear of the same encoder under a cancellation shield on
each exit after successful encoding. The shield restores the original
depth while preserving the runtime's current high word.

These proofs bind actual calls and cover their returned continuations.
They assume ABI-valid results, the ordinary borrow rules and synchronous
return on the same thread. The independent direct checks of
[encoding](../../verification/llvm/tds.BulkEncoder.row.saw) and
[clear](../../verification/llvm/tds.BulkEncoder.clear.saw) cover wrong
width and empty storage respectively. They do not establish every
successful cell conversion, callback behavior, or network progress. Controls alter the
cursor boundary, accepted byte count, error payload and publication
flags. [Wrapper tests](../../tools/llvm/continuation_bulk_tests.blood)
also redirect the charge, send, cleanup and restore edges.

### Producing rows and transferring the final packet

The [direct writer check](../../verification/llvm/mssql.write_bulk_rows.saw)
covers every 16-bit packet size outside 512 through 32767 and every deadline.
It follows the compiled packet constructor to the original wire value
diagnostic, including its static text and descriptor. Bulk setup has already
run, so the caller reports an unknown send outcome with no optional server
or cleanup diagnostic. The plan, callback, service table and channel need
no readable fields and receive no writes. Controls change the outcome to
a local rejection and the nested wire tag to a different error. Valid sizes
and the negotiated size invariant at the caller are separate obligations.

The [producer loop](../../verification/continuation/mssql.write_bulk_rows.cfg)
has 17 compiled regions with 50 positive checks and 17 witnessed changes
to their conclusions. The [caller checks](../../tools/llvm/continuation_bulk_rows_control.blood)
connect them at the actual calls and branches.

* Packet allocation precedes the header. The byte budget starts at the
  header length plus the 13 bytes of the eventual DONE token. Both
  header calls use the same immutable layout. The direct header proof
  bounds its length below 2⁴⁸, so this initial sum fits in 64 bits.
  The caller also checks the three stores that reconstruct the token.
* Every callback follows a checkpoint with the original deadline.
  The [runtime check](../../tools/llvm/continuation_bulk_rows_runtime.blood)
  requires exactly one indirect call site. It checks the closure entry,
  environment, arguments, calling convention and return shape. At this
  specialization, an all-ones capacity minus one indicates producer
  failure. This returns tag 2 without issuing DONE. The
  [option projection](../../verification/continuation/mssql.write_bulk_rows.option.saw)
  and [destructor test](../../verification/continuation/mssql.write_bulk_rows.exhausted.saw)
  recognize only the all-ones word as exhaustion. The projection preserves
  the three words, including a separate pointer-identity check. The
  second test receives that same capacity word with no intervening write.
* A present row stays live through the row writer. The two
  [slice projections](../../verification/llvm/bulk_writes.saw) check
  every 48-bit count with separately allocated data, plus a null-backed
  empty vector. Nonempty slices preserve the original pointer and empty
  slices select the runtime sentinel. No element data are readable in
  either proof. Both outcomes drop the same original row. Only success
  returns to the checkpoint. The [charge proof](../../verification/llvm/mssql.charge_row.saw)
  requires one additional submitted row on every such backedge. Starting
  at zero, at most ten million backedges can occur if calls return.
* The [cleanup checks](../../tools/llvm/continuation_bulk_rows_cleanup.blood)
  distinguish all six exits after packet creation. Header rejection
  discards the packet. After encoder creation each failure releases
  the encoder and then discards the packet. Each operation has its own
  cancellation shield and exact owner transfer. An error is saved before
  release and restored from the same slot afterward. The checks cover
  all 208 bytes and separately the three server text pointers and four
  direct or nested primary and cleanup pointer combinations. Only
  successful exhaustion transfers the finished packet together with
  the submitted count, releasing the encoder before publication.

The [proof plan](../../tools/llvm/region_plan.blood) requires the packet
reservation, packet discard, encoder release and plan reservation with
their exact storage boundaries. It also requires both token and row
writer continuations. The checks inherit those proofs' allocation,
memory and service assumptions. They assume an ABI-valid returning
producer with a valid environment, a well-formed owned row on success,
and correct external handling of any producer error. The word projections
use defined descriptor bits or the typed pointer variant. They do not
prove the callback body, recursive vector destruction, host cancellation
delivery, physical erasure or termination of an external call. The
[negative tests](../../tools/llvm/continuation_bulk_rows_tests.blood)
also reject swapped sentinels, a skipped checkpoint, repeated or
misbound callbacks and incorrect transfer or release sites.

### Row loop rank and stop conditions

The supplementary [row induction](../../verification/smt/bulk.smt2)
uses the exit order checked by the
[compiled caller](../../verification/continuation/mssql.write_bulk_rows.cfg).
It relates the actual capacity tests to an independent distance from
2⁶⁴ for every possible 64-bit word. Only distance one emits DONE.
Distance two returns the producer error. Larger distances select the
row branch without claiming that every such word represents a legal
vector. The callback is unreachable after a failed checkpoint.

The inductive state is any active iteration with a submitted count
between zero and ten million. Encoding, available space, writer and
DONE outcomes are independent inputs. The
[compiled charge](../../verification/llvm/mssql.charge_row.saw)
bounds row, cell and byte totals. The separate rank argument needs
only its row condition, so it admits either value of the remaining
quota check. Every backedge lowers the remaining row count by one.
A failed send after a charge can neither loop nor publish a tail.

For each exit, the equations count packet, encoder and present-row
acquisition independently of the exit's discard, release, transfer
and retention sites. They check conservation up to the next iteration
or return. The three altered rules admit a DONE after producer failure,
skip the final increment and leak the encoder on cancellation. These
are mathematical checks of the transition rules. They assume the
listed operations return and leave actual destruction and callbacks
outside the arithmetic argument.

### Sending the final packet

The [finish path](../../verification/continuation/mssql.finish_bulk.cfg)
detaches a single packet and its submitted-row count. The
[unpack proof](../../verification/continuation/mssql.finish_bulk.unpack.saw)
tracks the data pointer, length, capacity and submitted count. All three
numeric fields span 64 bits. The proof also checks that the scratch
descriptor is empty. The [caller check](../../tools/llvm/continuation_bulk_tail_control.blood)
passes this descriptor's view, channel and request deadline to the
packet sender. Both send outcomes transfer the same 24-byte descriptor
by value to the release function before advancing or failing.
The selected proof graph requires the earlier live
[packet release](../../verification/composition/tds.BulkPacket.release.storage.cfg)
and the verified send and response continuations. Test cases remove,
duplicate, reorder and substitute unrelated evidence in the
[proof schedule](../../tools/llvm/continuation_bulk_tail_tests.blood).

A valid final packet owns at least the eight-byte header. Its release
executes a volatile wipe followed by an inline assembly barrier with
a memory clobber. SAW 1.6 reports `ValAsm` at that barrier, including
after a failed send. The [wipe](../../verification/composition/tds.BulkPacket.release.wipe.saw)
and [disposal](../../verification/composition/tds.BulkPacket.release.dispose.saw)
checks run separately. These continuation checks retain the barrier in
the compiled caller. An additional [direct timeout check](#expiry-before-the-final-packet-send)
uses an explicit model at that instruction.

Send failure saves the six-word cause at byte seven of a 55-byte
temporary. The wrapper binds the whole transfer across release. The
[hold](../../verification/continuation/mssql.finish_bulk.hold.saw)
and [recover](../../verification/continuation/mssql.finish_bulk.recover.saw)
proofs check every error byte and also retain ownership at each of the
two diagnostic-pointer offsets. Only a successful send admits the
`Flushed` transition. A failed send or transition becomes
[unknown at the send stage](../../verification/continuation/mssql.finish_bulk.uncertain.saw)
with the original cause and absent optional server and cleanup details.

The [success case](../../verification/continuation/mssql.finish_bulk.publish.saw)
assumes an allocation-free procedure output vector with length and
capacity zero. A bulk statement expects no output parameters. The
proof follows the actual destructor on this path and checks all ten
result words, the submitted count, three distinct result vector pointers
and a cleared temporary. The
[failure case](../../verification/continuation/mssql.finish_bulk.failed.saw)
forwards all 208 bytes. Separate pointer checks cover the three server
text descriptors and both causes with either direct or nested details.

Each region rejects an altered value, including replacing an unknown
outcome by a definite local rejection. The wrapper checks cover the
returning calls, their order and the actual value transfers. The scope
assumes a valid packet and valid returned statuses, disjoint owned
allocations and the stated send, release and response boundaries.
The producer, remote execution and deallocation of a populated
procedure output vector remain outside these checks.

#### Expiry before the final packet send

The [direct contract](../../verification/llvm/mssql.finish_bulk.saw)
covers both a full allocation and a packet with spare capacity. The
visible length ranges from 8 through 32,767. The capacity `C` is at
least the visible length and at least 512, with `C < 2^48`. The packet
owns `C` arbitrary bytes and the allocator's eight zero guard bytes.
The uncached runtime has an empty root slab and masked interrupts.
The caller's runtime state must remain unchanged.

On Darwin ARM64 the [clock assumption](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption)
supplies one arbitrary sample. At or beyond the request deadline,
the first checkpoint fails. The check grants no readable channel,
session or service data and only the request deadline. It requires a
timeout at `Send` with outcome `Unknown` and absent optional server
and cleanup details.

The [site checker](../../tools/llvm/wipe_sites.blood) requires a
volatile zero fill of `C` bytes, the original empty assembly with a
memory clobber on that pointer, then the sized release of the same
pointer and capacity with unit stride. Only after optimization does the
[proof adapter](../../tools/llvm/wipe_barrier.blood) replace the barrier
in the verification copy. It assumes the barrier observes that address
in program order and preserves application memory. The adapter also
observes each possible call to `free` in the real sized deallocator.
Reversing the instrumentation must recover the entire original LLVM
text byte for byte.

At any index below `C`, the observed byte must be zero both at the
barrier and immediately before `free`. The trace requires these two
events in order, exactly once, on the original allocation. An invalid
transition cannot recover. A [separate check](../../verification/llvm/framing.saw)
verifies the observer on arbitrary contents and prior phases in the same
module. Controls change the announced capacity, the failure outcome and
the expected byte in the spare region. Only the joint clock and barrier
label qualifies this direct result. The host allocator, physical erasure
and machine instruction ordering remain outside the proof.

### Clearing a reusable encoder

The row writer also requires the
[compiled nonempty clear](../../verification/continuation/tds.BulkEncoder.clear.cfg).
For every physical capacity from 1 through 2^48 − 1 and every
`0 < used ≤ capacity` the
[wipe region](../../verification/continuation/tds.BulkEncoder.clear.wipe.saw)
checks each initialized byte becomes zero and the rest of the allocation
plus eight guard bytes retain their original contents. The returned barrier
operand is the exact original data pointer. A separate typed 64-byte
check uses length 29 and capacity 56 and rejects the claim that
clearing also overwrites the next three spare bytes.

The [storage cut](../../tools/llvm/storage_retained.blood) preserves the
volatile write and empty compiler barrier. The extra unconditional
branch between them must reverse exactly. LLVM must also emit identical
canonical modules after rejoining. A pointer load carries a non-null
condition. The runner checks its operand and metadata, and the proof
supplies a distinct live allocation for this pointer.

Every owned nonempty row takes the direct wipe edge. A third check
supplies a nonempty borrowed descriptor with zero capacity. The
decision must return the original pointer and select copy-on-write
without accessing any payload byte. The caller retains the separate
copy, fill and barrier for that path. The copy itself, allocation
and subsequent writes on borrowed storage remain outside this proof.

The [caller check](../../tools/llvm/continuation_clear.blood) requires the
current logical length for the wipe, the returned pointer at the barrier
and the original length address for the [reset](../../verification/continuation/tds.BulkEncoder.clear.reset.saw).
Both empty and nonempty owned rows clear the [plan count](../../verification/continuation/tds.BulkEncoder.clear.plans.saw).
The two reset proofs take arbitrary 64-bit lengths and capacities,
preserve all three typed addresses and all other descriptor fields,
and reject a length of one. No cell or row payload is needed by these
resets. The barrier stays in the checked owner and is outside the
symbolic execution regions. This establishes effects on the modeled
allocation, with disjoint borrowed and owned storage. It makes no
claim about registers, deallocated copies, or hardware erasure.

## Bulk release and byte clearing

The [packet](../../verification/llvm/tds.BulkPacket.release.saw),
[packetizer](../../verification/llvm/tds.BulkPackets.discard.saw) and
[encoder](../../verification/llvm/tds.BulkEncoder.release.saw) also run
directly with empty owned storage. Packet release takes a value, and the other two arguments are read-only. Inactive
fields outside the owned descriptors stay uninitialized. The empty
path must return normally without calling the host deallocator.

For each nonempty byte buffer, the [region checks](../../tools/llvm/storage.blood)
retain the compiler barrier in the actual caller. SAW checks the
release arguments and volatile fill separately. The [splitter](../../tools/llvm/storage_cut.blood)
adds unconditional branches, requires an exact inverse and compares the
original and split modules after LLVM simplifies control flow and
renumbers local names. The checked wrappers for
[release](../../verification/composition/tds.BulkPacket.release.storage.cfg),
[discard](../../verification/composition/tds.BulkPackets.discard.storage.cfg)
and [encoder cleanup](../../verification/composition/tds.BulkEncoder.release.storage.cfg)
bind both region signatures and every intervening instruction.
The [operand checks](../../tools/llvm/storage_control.blood) follow distinct
slots for the capacity and address passed to each consumer. They
require the encoder to release any plan allocation first, using
a 56-byte stride.

For every capacity `C` with `1 ≤ C < 2^48`, the
[release argument proof](../../verification/composition/tds.BulkEncoder.release.dispose.saw)
allows an initialized length from zero through `C`. It requires the
correct pointer and capacity without reading any payload bytes.
Packet owners must return the same address for the barrier and
deallocator and select the active branch. The encoder must also
preserve the plan capacity. Changing `C` by one must fail.

The [pre-barrier proof](../../verification/composition/tds.BulkPacket.release.wipe.saw)
executes the real volatile fill. One symbolic check grants exactly
`C` arbitrary bytes. A second adds eight arbitrary bytes at the end.
Both require zeros throughout `[0,C)`, including all spare capacity.
The second also requires the original bytes in `[C,C+8)`.
A concrete readback uses capacity 56 and eight guard bytes.
Counterexamples reject clearing only 32 bytes, writing a nonzero
byte and clearing one byte of the guard.

The barrier remains the original empty inline assembly with the
memory clobber and the same pointer passed to the volatile fill.
These independent release checks keep the barrier between the
two verified regions. The checked wrapper must subsequently free
the same address with capacity `C` and a byte stride of one.

Joining the two observations depends on the empty compiler barrier
preserving the descriptor and on normal runtime returns. The proofs
do not establish the allocator’s implementation, physical erasure,
machine instruction ordering, or cleanup for callers that never
reach a release operation.
