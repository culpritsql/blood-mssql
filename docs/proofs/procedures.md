# Named procedures and table-valued parameters

## Contract

The pure TDS API encodes one named stored procedure call as an RPC. It accepts a wire procedure name and a list of typed arguments. The procedure name and each parameter name are length-prefixed UTF-16 fields. They never enter a SQL statement or a declaration string. The normal transaction descriptor header and one outstanding request precede the call. The encoder validates the full layout, counts and values before allocating its final payload.

| Argument | Data supplied by the caller | Wire behavior |
| --- | --- | --- |
| `Input` | Name and Value | Ordinary typed input with by-reference and default bits clear |
| `Output` | Named Column and initial Value | By-reference argument. A typed NULL supplies an empty initial value. |
| `Table` | Name, schema, type name, columns and rows | By-value TVP in declaration order, with an empty database name and empty wire column names |

`encode_procedure` returns the unframed bytes together with opaque `ProcedureOutputs`. Only the declarations needed to validate a later response survive in that contract. It owns no input values. After framing, callers should zeroize the payload. The procedure argument limit is 2,100. An input may be positional before any named argument. Outputs must be named. Input tables allow 1 through 1,024 columns, including nullable columns, and may have zero rows. The number of rows and cells is bounded across all input tables. The ordinary 16 MiB request limit still applies.

The response decoder uses the ordinary RPC grammar for rows, messages, state changes, status and completion. Both `decode_procedure` and `ReplyStream.for_procedure` require the declaration contract to accept RETURNVALUE. Each checks the original parameter identity, its physical declaration, data encoding and shape before accepting a value. Out-of-order large values can be returned after smaller values. A successful response must complete the outer procedure and return each expected value once. Outputs are presented in original argument order. The API returns `ProcedureReply` for the driver's session logic and `ProcedureResult` for completed application data. Existing query APIs continue to reject unrequested RETURNVALUE.

A direct ATTENTION acknowledgment can interrupt the output sequence. An ordinary reply that raced cancellation still requires correct completion. A server failure or cancellation withholds output parameters and completed results. A structural failure retains the first complete server diagnostic. The buffered decoder takes one complete message. [Procedure streams](stream-procedures.md) can deliver owned provisional events before the caller learns the final outcome.

## Profile

The relevant [MS-TDS revision 42.0](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/) sections are 2.2.5.5.5 for TVP type and row tokens, 2.2.6.6 for RPC arguments and 2.2.7.18–19 for return status and values. The named-call profile uses default RPC options and no RPC batching, encrypted parameter metadata, UDF return token or default-parameter status. Tables use the ordinary declared column order without sort hints or default-column omission. Table types cannot be nested or passed by reference.

## Declaration and result checks

[The API](../../tds/procedures.blood) uses [one request plan](../../tds/requests/procedure.blood) and [a bounded TVP writer](../../tds/requests/procedure_table.blood). The plan charges every argument to a single byte budget and every table to shared limits of 100,000 rows and 1,000,000 cells. A table must have explicit columns even when empty. The schema may be omitted. Empty schema and type names together request server-side inference. A schema without a type name is rejected. Each metadata pass needs at most one table's column descriptors.

An output has a named, by-reference declaration. The default column descriptor selects the ordinary inferred RPC type. An explicit descriptor can select a bounded length or MAX. A typed NULL initializer requires a nullable declaration. Names compare case-insensitively for ASCII letters. Non-ASCII names must match exactly outside those letters. This rule does not attempt to reproduce database-specific identifier collation.

[RETURNVALUE parsing](../../tds/response/procedure.blood) resolves a zero-based ordinal over every original argument, including positional inputs. It checks the name against that slot and rejects duplicate outputs. The wire order is increasing argument order among ordinary values, then increasing argument order among partially length-prefixed values. [Metadata validation](../../tds/response/procedure_metadata.blood) requires the same logical type, including precision and scale. Text and binary data require compatible encoding and a declared capacity no larger than the requested capacity. An explicit nonzero collation must match. Inferred and zero collations allow a concrete session default. The original declaration controls nullability, as RETURNVALUE flags can be zero. The actual metadata, including alias ID and flags, stays available on the returned column.

## Direct finite checks

Each domain below varies the indicated fields against the other fixed fields of a witness. Counts do not imply a Cartesian product across rows of the table.

| Domain | Checked behavior |
| --- | --- |
| [28 typed witnesses](../../tds/requests/procedure_types_tests.blood) | Each appears in one ordinary parameter, one output initializer and one TVP cell. An independent byte layout checks the entire request. The four variant examples cover an integer, Windows-1252 VARCHAR with an embedded zero, empty VARCHAR and typed NULL. |
| [28 × 28 declarations and returned values](../../tds/response/procedure_fields_tests.blood) | Exactly 52 matches. Eighteen types have one witness, text and binary each have three, and variant has four. An output may change its variant base while retaining the outer SQL type. |
| [Every u16 ordinal and flags word](../../tds/response/procedure_fields_tests.blood) | Two separate sweeps. One ordinal matches a particular named output after a positional input and another output. The flags check admits 48 words, classifies 32,768 encrypted words as unsupported and rejects the remaining 32,720. |
| [Short names, status, UserType and rowversion](../../tds/response/procedure_fields_tests.blood) | Every byte at each of the two length and status offsets, all user types 0 through 256 and three high alias IDs on an INT, plus every 7–9 byte declaration and data length pairing for binary rowversion. |
| [Name and argument limits](../../tds/requests/procedure_limits_tests.blood) | Procedure names of 2–524 UTF-16 units and parameter names of 3–129 units end with a supplementary code point. Separate fixtures exercise shorter names, ambiguous bindings and 2,100 versus 2,101 arguments. |
| [TVP shape and allocation](../../tds/requests/procedure_limits_tests.blood) | Widths 0–1,025 × two remaining row budgets × three remaining cell margins for one additional row. Of 6,156 attempts, 2,048 succeed. The zero-width lower margin saturates to zero. A native-only case measures the final allocation at 16 MiB and checks refusal one byte above it. |
| [Fragmented output](../../tds/response/procedure_peer_tests.blood) | Every one of 542 cuts, including both endpoints of a 541-byte packet pair. A PLP chunk length crosses packets. The next coalesced message is an independent ATTENTION acknowledgment. The same bytes must produce ordered results ordinarily and no data during cancellation. |

[Additional fixtures](../../tds/response/procedure_tests.blood) reject every proper prefix of a mixed result and a trailing byte. [Diagnostic checks](../../tds/response/procedure_fields_tests.blood) require the first server error to survive every truncated prefix of an integer output and a duplicate after that error. Existing batch, login and ordinary RPC decoders acquire no permission to accept unsolicited outputs.

## Output ordinals

The [planner](../../tds/requests/procedure.blood) keeps an empty declaration vector until the first output. It reserves one slot per original argument, fills earlier positions with `None` and stores each output at its original ordinal. An empty call and a call containing only inputs or tables keep zero slots. The [receipt vector](../../tds/response/procedure.blood) has the same length. Its empty case retains a valid procedure status and refuses RETURNVALUE as soon as the complete ordinal is available. Truncation still takes precedence. With a populated map, an out-of-range ordinal and an input reported as an output remain separate errors.

The [compiled header check](../../verification/llvm/tds.read_return_header.saw) covers every complete 16-bit ordinal at any admissible reader offset through 16 MiB when the declaration vector is empty. Only its zero length is initialized. Receipt state and other declaration fields are unreadable. It checks the diagnostic and exactly two bytes of progress with an arbitrary suffix. The [planner contracts](client-wire.md#argument-plans-and-output-slots) and [ordinal induction](reply-induction.md) cover the corresponding request decisions.

The [mask test](../../tds/requests/procedure_storage_tests.blood) checks all 16 output subsets of four arguments, including an intervening table. The [maximum-arity test](../../tds/requests/procedure_limits_tests.blood) distinguishes 2,100 inputs from one final output after 2,099 inputs. The [status test](../../tds/response/procedure_tests.blood) covers zero, one and two arguments and both ordinary and cancellation decoding for malformed tokens. Three isolated source changes failed their intended assertions when input-only calls created slots, the earlier prefix was cut in half, or the empty-map diagnostic was replaced by the range error.

## Exact output lifecycle

[The model](../../tds/response/procedure_model_tests.blood) fixes four outputs in argument order A, B, C, D. A and C are large binary outputs, B and D are integers. Its independent bit-mask rule allows exactly the subsequences of B, D, A, C following RETURNSTATUS. The production implementation instead tracks the last accepted ordinal and whether a large value has appeared. [The refinement](../../tds/response/procedure_refinement_tests.blood) replays each saved byte prefix into the production token reader and compares every terminal result with the public decoder. The harness keeps the previous prefix when a proposed append fails. A failed decoder itself is never resumed.

For each of ordinary RPC and cancellation, the exact graph has 18 states and 136 legal edges. There is one initial state, sixteen subsets following status, and one closed state. The 136 edges include sixteen accepted prefix extensions, 119 completion probes and one closed-state self-loop. Each of the seventeen open states sees the same seven endings.

* A normal DONEPROC requires the complete output sequence.
* A server ERROR and DONEPROC suppress all outputs and retain the diagnostic.
* A direct DONE_ATTN can interrupt an incomplete sequence only during cancellation.
* A missing DONE or an extra byte after DONE cannot publish.
* An inner DONEPROC followed by a complete outer result cannot consume an earlier output as an outer value.
* A malformed output after ERROR preserves the first diagnostic.

The refinement also checks refusals over the discovered action alphabet, including 69 illegal prefix extensions. Graph exhaustion and conformance are mandatory. Deliberately retaining wire order, publishing status during cancellation, or losing the first diagnostic must each trigger an output mismatch. These are test-side observation faults.

## Encrypted public API checks

[The simulated peer](../../mssql/fault/procedure_tests.blood) uses 59 independently constructed encrypted pairs. One exercises a local refusal, a pinned TVP call through Tx.call, commit and reuse, then verifies owned data after connection release. Six distinguish wrong slot, wrong type, missing output, malformed data after a diagnostic, recoverable server rejection and timeout after a complete response. Fifty-two combine thirteen acknowledgment and race scenarios with idle or active transactions and task cancellation or deadline expiry. The peer validates decrypted argument bytes and transaction headers. Recovered active transactions must roll back before reuse. Broken cleanup must retire the channel and preserve the original error. Every pair ends with a handle-count check.

[Interruption cleanup](../../mssql/connection/attention.blood) allows the original declaration contract only while awaiting the first reply. An immediate acknowledgment can end a partially returned procedure, but a repeated ordinal or an output before status still fails. A separate acknowledgment after a raced reply cannot deliver any RETURNVALUE, even one whose name, ordinal and type match the earlier call. The peer checks this with and without a new status and after an incomplete set of outputs accompanied by ERROR. The latter case keeps the original server diagnostic and records the invalid acknowledgment separately.

## SQL Server observations

The [L19 and L20 live cases](../../tests/live/procedure_tests.blood) passed against SQL Server 2025 using the [fixture procedures and table type](../../tests/sql/setup.sql). L19 ran `dbo.adjust_fixture` inside a scoped transaction. The first result row preserved input 40 and original by-reference value 2. The completed call returned status 17, ordinal 1 for `@amount` with value 42, and ordinal 2 for `@label` with value `Unicode 😀`. These ordinals include the preceding input slot. A subsequent missing procedure produced a server error on a reusable session.

L20 passed both an empty `dbo.sample_rows` and two rows through the READONLY `@items` argument. The server returned status 31 and no output parameters in each case. The fixture orders by its integer column. It returned `λ😀` with key 1 and a typed SQL NULL with key 2, reversing the input key order. Both live cases checked connection cleanliness and the original session ID. These observations cover those declarations on this server.

Run the pure cases with `blood test tds/requests/procedure*_tests.blood tds/response/procedure*_tests.blood --engine native --guard --frozen` and repeat with `--engine vm --skip-tag large --frozen`. The peer uses `blood test mssql/fault/procedure_tests.blood --engine native --guard --frozen`.

These checks rely on the Blood compiler, runtime, verify library, simulated network, TLS implementation and the independently chosen protocol fixtures. The finite model covers one four-parameter ordering problem. The field sweeps do not exhaust arbitrary combinations of declarations, message bytes, transport schedules, SQL Server versions or server-side effects. [Compiled contracts](symbolic-streams.md) check individual procedure decisions. Whole-procedure composition remains open.

## Nested procedure test design

The fixture makes three boundaries independently visible. A table parameter sent in reverse order spans several request packets. An inner procedure reads the row count, returns a result set and changes two local output values. The outer procedure publishes a second set, then changes both outputs again and uses a different status. Parameter names determine binding. The declared output positions, the request order and the inner status must be distinguishable.

| Case | Action | Independent expectation |
| --- | --- | --- |
| L64 | Buffer a named call with a 257-row table containing NULL, empty text and supplementary scalars | Both result sets preserve their metadata and values. The summary distinguishes NULL from empty, counts UTF-16 bytes and includes the inner status. Only the outer status and the final values reach the caller. |
| L65 | Stop delivery on the first row and drain | No later provisional event reaches the visitor. The final status and output records match the buffered call. The same session must work again. |
| L66 | Write inside a scoped transaction, drain after the inner row, then raise a late server error | The call fails with the original diagnostic. No success value is published. A different session observes no write and the original session is back at its idle boundary. |
| L67 | Declare a small table variable and execute the same fixture in a SQL batch | A third result set exposes the two output variables and outer status in SQL. This permits a separate client to check the values without using the driver's procedure decoder. |

The tests use disposable data under a restricted application login. The [observer](../../tests/sql/readback.sql) also checks the final durable key set. Passing cases establish these schedules on the qualified host. Other token histories still require the [procedure grammar and interruption proofs](stream-procedures.md).
