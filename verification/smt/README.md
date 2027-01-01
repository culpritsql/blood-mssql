# Supplementary arithmetic proofs

With Blood 0.0.28 and Z3 on `PATH`, run `blood run --frozen -- proofs` from the [tools directory](../../tools). The checks were exercised with Z3 5.4.1. Each SMT-LIB file also runs independently, for example with `z3 -smt2 verification/smt/packet.smt2` at the repository root. The [Blood verifier](../../tools/proofs/solver.blood) compares all answers with the expected verdicts. The shipping packages have no solver dependency.

**Scope.** These are hand-written mathematical lemmas about the formulas, limits and layouts in the linked Blood files. There is no automatic translation from Blood. The proofs do not establish correspondence to compiled code, compiler correctness or end-to-end protocol correctness. Changes to implementation guards, widths or [policy constants](../../tds/limits.blood) require reviewing the corresponding formulas and rerunning the linked Blood tests. See the [verification strategy](../../docs/verification.md) for executable models, wire fixtures, peer tests and live evidence.

## Reading the results

A label names one obligation, which may be a conjunction of related invariants. Each label has two or three checks in order.

1. `sat` establishes a nonempty domain under the assumptions in scope.
2. `unsat` rules out a counterexample to the property for every input in that domain. Free variables range over mathematical integers with explicit bounds, or fixed-size bit vectors.
3. For entries marked `+` in the runner manifest, `sat` supplies evidence that a specific incorrect variant admits a counterexample under the same assumptions. These mutants change a mathematical guard or expression in the file. They do not modify the driver.

The runner requires an exact ordered transcript, including labels. It rejects missing or extra suites, solver errors, warnings, `unknown`, timeouts, missing results, vacuous guards and surviving mutants. Z3 has a 15 s wall clock budget per query and a 90 s limit per file. The process watchdog remains at 120 s. The first unexpected line is identified without echoing arbitrary diagnostics. To inspect a failing counterexample locally, insert `(get-model)` immediately after its satisfiable query and run that file directly.

## Coverage

The [manifest](../../tools/proofs/solver.blood) lists every property and negative control. The proof runner checks this table against that manifest before starting Z3. Read the per-suite `z3-*.txt` transcripts alongside the executable evidence and assumptions.

| Suite | Proofs | Guards | Mutants | Subject | Supporting checks |
| --- | ---: | ---: | ---: | --- | --- |
| [Cursor](cursor.smt2) | 5 | 5 | 4 | [Span and UTF-16 reads](../../tds/bytes.blood), [text prescan](../../tds/codec/parameter.blood), [bounded token cursor](../../tds/response/decoder.blood), [metadata minimum](../../tds/response/rows.blood) | [Bytes](../../tds/bytes_tests.blood), [invalid tokens](../../tds/response/invalid_tests.blood) |
| [Return aggregates](aggregate.smt2) | 2 | 2 | 2 | Complete private chains overwrite every member before observation | [Compiled returns](../../docs/proofs/compiled-returns.md) |
| [Pool](pool.smt2) | 10 | 10 | 10 | Admission, capacity, publication, disposal and progress while draining the pool | [Pool ownership](../../docs/proofs/pool.md) |
| [Notification request](notifications.smt2) | 8 | 8 | 8 | UTF-16 byte lengths, timeout admission, first packet, message capacity and continuation boundaries | [Notification requests](../../docs/proofs/notifications.md) |
| [Notification read](receipt.smt2) | 6 | 6 | 6 | Result shape, conversation settlement, commit outcome, provisional message transfer, cleanup and shared deadline | [Notification reads](../../docs/proofs/notifications.md) |
| [Deferred release](shield.smt2) | 3 | 3 | 3 | Saturating shield entry, saved depth restoration and nested exits for all 64-bit control words | [Owned queries](../../docs/proofs/owned-stream.md) |
| [Pull streams](pull.smt2) | 11 | 11 | 11 | Inductive owner counts, sticky read failures, request deadlines, result delivery, interruption, release and preservation of independent failure details | [Owned queries](../../docs/proofs/owned-stream.md) |
| [Session traces](session.smt2) | 23 | 23 | 22 | Opening, command admission, descriptors, recovery, cleanup and completion | [Evidence and limitations](../../docs/proofs/session-decisions.md) |
| [Idle inspection](health.smt2) | 4 | 4 | 4 | TLS and packet boundaries, write admission, release and ping shape | [Evidence and limitations](../../docs/proofs/liveness.md) |
| [Reset](reset.smt2) | 7 | 7 | 7 | Admission, first packet, acknowledgement budget, completion, environment and owner release | [Reset barrier](../../docs/proofs/reset.md) |
| [Receive induction](receive.smt2) | 10 | 10 | 9 | Partitioning, ownership, consumed prefixes and preserved suffixes for complete or fragmented packets | [Evidence and limitations](../../docs/proofs/symbolic-framing.md) |
| [Partially length-prefixed values](plp.smt2) | 8 | 8 | 8 | Cursors, committed chunks, split headers, output length and terminator | [Evidence and limitations](../../docs/proofs/plp.md) |
| [Reply transitions](reply.smt2) | 17 | 17 | 15 | Token placement, DONE flags, diagnostics and projection onto stream events | [Evidence and limitations](../../docs/proofs/reply-induction.md) |
| [Reply allocation](reply_data.smt2) | 8 | 8 | 7 | Result and row counters, quota checks, order and cell budgets | [Evidence and limitations](../../docs/proofs/reply-induction.md) |
| [Fixed rows](fixed_rows.smt2) | 5 | 5 | 5 | [Projection size and completion](../../tds/response/rows.blood), [ROW and NBCROW selection and fragment bounds](../../tds/response/stream/window.blood) | [Split payloads and mixed projections](../../tds/response/stream/fixed_rows_tests.blood) |
| [Procedure returns](returns.smt2) | 9 | 9 | 9 | Lazy slot activation, receipt, storage, output position, publication and total | [Evidence and limitations](../../docs/proofs/procedures.md) |
| [Large values](lob.smt2) | 7 | 7 | 7 | Length markers, name chains, bounded cursors and CLR widths | [Evidence and limitations](../../docs/proofs/lob.md) |
| [Replacement decoding](replacement.smt2) | 5 | 5 | 5 | Forward progress, malformed trails, prior contents and expansion bounds | [Evidence and limitations](../../docs/proofs/codepage-replacement.md) |
| [Named-instance replies](browser.smt2) | 7 | 7 | 7 | Control masks, overlapping loads, first matching lane, cursor progress, protocol uniqueness and port publication | [Scope](../../docs/proofs/browser.md#vector-scans-and-parser-progress) |
| [Endpoint selection](endpoint.smt2) | 13 | 13 | 13 | Deduplication, browser response timing, descriptor handoff and completion | [Evidence and limitations](../../docs/proofs/endpoint-choice.md) |
| [Procedure bindings](bindings.smt2) | 4 | 4 | 3 | Slot selection, prefix advance and output reservations | [Request proofs](../../docs/proofs/client-wire.md) |
| [Request budgets](request.smt2) | 9 | 9 | 8 | Declaration, RPC, procedure and table charges | [Request proofs](../../docs/proofs/client-wire.md) |
| [Prepared statements](prepared.smt2) | 9 | 9 | 9 | Handle, pin, scope, execution and cleanup | [Lifecycle](../../docs/proofs/prepared.md) |
| [Dynamic updates](update.smt2) | 7 | 7 | 7 | Identifier quoting, parameter order, predicate placement and budgets | [Update builder](../../docs/proofs/updates.md) |
| [Offset arithmetic](clock_offset.smt2) | 2 | 2 | 2 | Signed minute interpretation, displacement and both calendar boundaries | [Scalar readers](../../docs/proofs/symbolic-values.md) |
| [Queue writes](queue.smt2) | 6 | 6 | 6 | Append, compaction, overlap and access to the prior queue suffix | [Evidence and limitations](../../docs/proofs/symbolic-framing.md) |
| [Packet](packet.smt2) | 10 | 10 | 8 | [Framing and reader](../../tds/framing/packet.blood) count, contiguous partition, EOM, exact allocation, sequence wrap, queue compaction and consumption | [Fixtures](../../tds/framing/packet_tests.blood), [reader model](../../tds/framing/packet_model_tests.blood) |
| [Lengths](lengths.smt2) | 8 | 8 | 5 | [NBCROW bitmap and row budgets](../../tds/response/rows.blood), [PLP markers, chunks and terminator](../../tds/codec/data.blood), [SQLBatch](../../tds/requests/request.blood), [text and binary RPC lengths](../../tds/codec/parameter.blood) | [ROW and NBCROW input partitions](../../tds/response/fields/bitmap_tests.blood), [row limits](../../tds/response/boundary_tests.blood), [data](../../tds/codec/data_tests.blood), [PLP model](../../tds/codec/plp_model_tests.blood), [requests](../../tds/requests/request_tests.blood) |
| [Login](login.smt2) | 11 | 11 | 11 | [LOGIN7](../../tds/opening/login.blood) fixed writes, field offsets, UTF-8 and UTF-16 scalar widths, compact string lengths, feature masks, unit counts and allocation. [PRELOGIN](../../tds/opening/login_prelogin.blood) table, interval overlap, token bound and exact coverage | [Login layouts and malformed input](../../tds/opening/login_tests.blood) |
| [Wire](wire.smt2) | 4 | 4 | 4 | [Scalar](../../tds/codec/scalar.blood) and [time](../../tds/codec/time.blood) byte order at 16, 24, 32, 40 and 64 bits, MONEY word order, GUID field positions and both inverses, and UTF-16 name lengths | [Independent bytes](../../tds/codec/fixture_tests.blood), [properties](../../tds/codec/property_tests.blood) |
| [Decimal](decimal.smt2) | 4 | 4 | 4 | [DECIMAL](../../tds/codec/decimal.blood) power recurrence, minimal width, strict two-limb comparison, zero sign and lossless narrowing | [All precision and scale pairs](../../tds/codec/decimal_tests.blood) |
| [Calendar](calendar.smt2) | 2 | 2 | 2 | [SMALLDATETIME and DATETIME](../../tds/codec/scalar.blood) field order, signed day recovery and clock isolation for every raw word | [Calendar fixtures](../../tds/codec/calendar_tests.blood), [compiled proofs](../../docs/proofs/symbolic-values.md) |
| [Time](time.smt2) | 6 | 6 | 5 | [Modern temporal types](../../tds/codec/time.blood) scale, width, division, exact tick recovery and offset boundaries. [Legacy ranges](../../tds/codec/scalar.blood) | [Temporal fixtures](../../tds/codec/time_tests.blood), [fractional block encoding](../../tds/codec/clock_tests.blood), [properties](../../tds/codec/property_tests.blood) |
| [Deadline](deadline.smt2) | 6 | 6 | 4 | [Connection string seconds](../../mssql/configuration/parse.blood), [Validation, saturation, expiration, cancellation priority, timespec](../../mssql/deadline.blood) and [poll interval](../../mssql/transport/watch.blood) | [Deadline boundaries](../../mssql/config_tests.blood), [interrupted waits](../../mssql/fault/watch_tests.blood) |
| [Sender](transfer.smt2) | 5 | 5 | 4 | [Sender](../../mssql/connection/channel.blood), [TLS writes](../../mssql/transport/transport.blood) | [Short writes](../../mssql/fault/flow_tests.blood), [protocol and arithmetic scope](../../docs/proofs/transport.md) |
| [Identity](identity.smt2) | 6 | 6 | 6 | [Transaction rules](../../mssql/session/transactions.blood), [scope IDs](../../upstream/provider/provider_state.blood) | [Session decisions](../../mssql/session/decisions_tests.blood), [provider refinement](../../upstream/provider/provider_refinement_tests.blood) |
| [Retries](retry.smt2) | 4 | 4 | 4 | Deadline consumption and bounded transfer opportunities under stated assumptions | [Evidence and limitations](../../docs/proofs/transport-schedule.md) |
| [Ownership](ownership.smt2) | 14 | 14 | 13 | Descriptor, poller, registration, shutdown and failure transitions | [Evidence and limitations](../../docs/proofs/opening-ownership.md) |
| [Release reports](release.smt2) | 3 | 3 | 3 | Preserve the ordered cause sequence, primary failure and identity of the affected TLS socket | [Scope](../../docs/proofs/release-failures.md) |
| [Concurrent dials](parallel.smt2) | 5 | 5 | 5 | Attempt registration, selection, release and transfer to the winner | [Evidence and limitations](../../docs/proofs/parallel-dial.md) |
| [Bulk framing](bulk.smt2) | 22 | 22 | 21 | SQL builder slots, clause order, charge conservation, packet numbering, row order, stops, ownership and progress | [Evidence and limitations](../../docs/proofs/bulk-client.md) |
| [Adapter iteration](adapter-iteration.smt2) | 5 | 5 | 5 | Cursor, capacity and byte preservation across row decoding | [Iteration proof](../../docs/proofs/symbolic-adapter.md) |
| [REAL conversion](adapter-widen.smt2) | 3 | 3 | 3 | Exact widening of finite binary32 values to binary64 | [Value conversion](../../docs/proofs/symbolic-adapter.md) |
| [Adapter](adapter.smt2) | 4 | 4 | 3 | [Affected count](../../mssql.sql/rows.blood), [statement and slots](../../mssql.sql/binding.blood), [parameter budget](../../mssql.sql/parameters.blood), [comment depth](../../mssql.sql/lexer.blood) | [Rows](../../mssql.sql/rows_tests.blood), [binding](../../mssql.sql/binding_tests.blood), [slot model](../../mssql.sql/slot_model_tests.blood) |
| **Total** | 327 | 327 | 307 | 44 suites | 961 solver queries |

## Assumptions and composition

- Reader positions start within the input. The cursor model uses the checked `remaining` and `take` semantics of `std.bytes.Reader`. UTF-8 length classes assume valid Unicode scalars. Malformed surrogate handling belongs to the byte fixtures.
- Integer proofs use exact arithmetic. Bounds establish when the corresponding fixed-width operations fit. The packet proof ranges over every negotiated size from 512 to 32,767 and every payload through 16 MiB. The maximum is 33,289 packets and 17,043,528 framed bytes. Queue and payload bounds describe logical byte counts. Allocator behavior remains outside the model.
- Loop steps assume the stated valid prefix. The empty prefix starts with zero bytes, rows, cells, depth or affected count. Each successful extension preserves the relevant bound. PLP models one arbitrary chunk and the zero terminator separately. Slot arithmetic assumes the reference count equals the number of marked slots. The Blood slot model exercises marking and reuse.
- LOGIN7 treats field contents as opaque and uses two bytes per UTF-16 unit. PRELOGIN coverage orders disjoint nonempty ranges by position, then pads missing ranges with empty intervals at the end. Authentication and transport behavior are outside these layout checks.
- Bit-vector formulas assume width-preserving casts, the stated byte packing, logical shifts and rotations. They concern raw bits, including float representations. The DECIMAL lemmas assume exact `u64.mul_wide` semantics, prove the split product equals 10 raised to each precision from 1 through 38 and establish that the exclusive bound fits the chosen magnitude width. For any smaller coefficient the narrowing lemma then guarantees exact reconstruction.
- Calendar arithmetic uses the proleptic Gregorian calendar. Modern precision ranges from 0 through 7. The local offset proof covers every tick of a UTC day and every permitted offset from −840 to +840 minutes. Deadline arithmetic assumes a monotonic unsigned nanosecond clock. The poll bound applies to the requested wait and gives no guarantee about OS scheduling.
