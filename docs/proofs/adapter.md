# Adapter proof obligations

These checks exercise the [stock adapter](../../mssql.sql/) in [A01 and A02](../conformance.md). They begin with a SQL string and portable arguments, driver results or driver failures. Wire-level validity belongs to the [codec](values.md) and [response](server-wire.md) checks. The [adapter contract](../adapter.md) separates stock Blood 0.0.30 from the optional provider that requires a genuine SQL Server dialect.

## Exact state exploration

Blood `verify` explores each finite graph and checks enabled and refused actions against the implementation. Output refinement compares transition results before states with equivalent snapshots merge. Counts give states, edges and maximum depth.

| Model | Abstract | Concrete | Observations |
| --- | ---: | ---: | --- |
| [Lexical context](../../mssql.sql/lexer_model_tests.blood) | 9 / 120 / 3 | 14 / 125 / 3 | Sixteen fragment classes and block comment depth through two. Check scanner transitions and the exact SQL rewrite or rejection in representative enclosing queries. |
| [Slot identity](../../mssql.sql/slot_model_tests.blood) | 7 / 13 / 4 | 8 / 14 / 3 | Two arguments with sequential and indexed markers. Check acceptance, completion and the emitted argument position, including repeated references. |
| [Parameter copies](../../mssql.sql/budget_model_tests.blood) | 27 / 148 / 4 | 27 / 148 / 3 | Up to three arguments over twelve input classes. Start with four bytes. Compare the remaining allowance, typed value and rejection after each call to `parameter`. |

The copy model tracks bytes spent independently of the remaining budget. Its inputs include a signed minimum, UTF-8 witnesses of one, three and four bytes, binary of two and five bytes, untyped NULL, a foreign extension and infinity. Success and rejection are reachable after spending the last byte. The harness stops on rejection or after three attempts. Only an idle self-loop is then possible. The liveness check proves eventual arrival at this terminal condition. Deliberate changes to quoted markers, slot identity and budget sharing must each yield a counterexample.

The [arithmetic obligations](../../verification/smt/adapter.smt2) separately quantify over all stated integer ranges for the affected count accumulator, copy allowance, marker indices and comment nesting. These are mathematical models. The executable checks below exercise the actual conversion code.

## Compiled input and output contracts

[Marker scanning](../../verification/llvm/mssql.sql.read_marker.saw) starts at an arbitrary question mark within the SQL text limit. It compares both neighbors and the canonical decimal form against a separate four-digit specification. [Slot assignment](../../verification/llvm/mssql.sql.observe_claim.saw) checks the selected ordinal, style, rejection and preservation of other entries on a symbolic bitmap up to 2,098 slots. The [compiled contracts](symbolic-adapter.md) check both the direct call and an independent compiled caller.

Additional [registered checks](../../tools/llvm/targets/adapter.blood) cover lexer decisions, terminal states, missing parameters, length rejection, error classification and affected totals. A wrapper is recorded separately from a direct proof. A successful individual token does not establish a correct rewrite for every SQL statement or prove the upstream dialect.

## Direct finite checks

| Check | Domain and independent expectation |
| --- | --- |
| [Input copies](../../mssql.sql/parameter_tests.blood) | All 257 lengths through 256 bytes against all 257 allowances for UTF-8 and binary give 132,098 probes. Check the exact remaining allowance and preserved contents on success, and no charge on refusal. Also check the shared 24 MiB boundary after marker expansion, one byte over and the separate 16 MiB binary ceiling. |
| [Unsupported inputs](../../mssql.sql/parameter_tests.blood) | Four stock dialects, both binary flags, four tag positions and 256 octet substitutions yield 8,192 rejected extensions. Each of five unsupported witnesses at each of four argument positions must reject the entire statement without a driver cause. |
| [Result shape](../../mssql.sql/shape_tests.blood) | All set counts from zero through 256. At each width from one through 4,096 compare all ordinal values and reject both adjacent widths in range. Check 3,412 name lists formed from `Id`, `id`, `label` and `unused` through length five, including padding the five-name lists to 16 and 17 on either side of the resolver threshold. At maximum width test opposite ends and a late duplicate. |
| [Wire to typed rows](../../mssql.sql/row_wire_tests.blood) | A two-column response crosses ROW and NBCROW, all four NULL masks, empty or nonempty Unicode text and nine BIGINT values at signed 32-bit and 64-bit boundaries. All 144 checks first compare the portable values, then require the correct typed value or a `Decode` error for a missing or out-of-range required integer. |
| [Late projection failure](../../mssql.sql/row_wire_tests.blood) | Four rows in all 16 combinations of ROW and NBCROW. Replace each of the last three identifiers with NULL or either adjacent value outside the signed 32-bit range. All 144 batches must fail with `Decode` after an owned first label. Repair that one portable cell and require all four records in order, preserving NULL, empty and owned labels after the source records are released. |
| [Serialized CLR results](../../mssql.sql/row_wire_tests.blood) | Decode one column across five rows. Check a split payload with a known total, a payload of unknown length, an empty payload, an explicit NULL and an omitted NBCROW field. Verify that a derived optional byte vector survives clearing the source records. |
| [Rebinding serialized bytes](../../mssql.sql/parameter_tests.blood) | Check lengths 0, 1, 22, 892, 8,000, 8,001 and 16,385. An allowance one byte short stays unchanged. Exact fits consume the allowance. Mutating either nonempty vector leaves the other intact. |
| [Logical values](../../mssql.sql/value_tests.blood) | All 2,823 logical type declarations admit NULL. They cover 22 unparameterized types, 779 decimal precision and scale pairs, 24 scaled time types and 1,998 VECTOR dimensions. Each of the 2,808 declarations without an exact portable representation rejects a non-null witness after a valid first row. |
| [Integers](../../mssql.sql/value_tests.blood) | Every TINYINT and SMALLINT. Independently vary each 16-bit word of INT over 65,536 values. Exercise every BIGINT singleton bit and its complement in both directions. |
| [Floating point](../../mssql.sql/value_tests.blood) | Both signs, every finite REAL exponent and four fractions yield 2,040 checks against an integer bit construction for binary64. Both signs, every FLOAT exponent and four fractions give 16,384 argument patterns. Reject eight nonfinite inputs and compare all 16,376 finite outputs bit for bit through a typed `f64` field, including signed zeros. |
| [Affected counts](../../mssql.sql/count_tests.blood) | All 11,111 lists of length zero through four over ten boundary witnesses use an arbitrary-precision sum as oracle. Independently vary four 16-bit words through 262,144 probes with signed-limit complements. Place the signed maximum at every one of 4,096 ordinals, alone and with one extra count. |
| [Server errors](../../mssql.sql/mapping_tests.blood) | All 65,536 low words and every nonzero high word over low word 2627. Cross 13 stages, three outcomes, eight representative numbers and all 256 severity bytes for 79,872 precedence decisions. Also exercise all 39 stage and outcome pairs with no diagnostic. |
| [Other errors](../../mssql.sql/mapping_tests.blood) | Twenty-two non-server witnesses across 13 stages, three outcomes, present or absent diagnostic and present or absent cleanup cause yield 3,432 cases. Compare the portable code, retained rich cause and exact display text. |

Each count describes the specified axes. Varying one word or mantissa at a time leaves other bits fixed. Message numbers outside the sampled subsets, arbitrary combinations of text and numeric payloads, and application-defined row conversions remain outside the exhaustive domains.

## Typed conversion boundary

[L11](../../tests/live/adapter_tests.blood) compares `hierarchyid`, `geometry` and `geography` results to SQL Server's explicit `varbinary` conversions on the same row. The server rejects a malformed geometry with error 6522. On that same session the adapter binds the three valid payloads as bytes and SQL reconstructs the original types. Check the returned bytes, hierarchy path, spatial reference IDs and point coordinates. The case also checks a nullable UDT and requires `Decode` for a binary value projected into a text field.

The adapter preserves SQL FLOAT(53) in `sql.Val.Real`. Use an `f64` destination to preserve the full range and precision. The caller chooses the [row decoder](https://github.com/anomalyco/blood/blob/v0.0.30/pkg/sql/row.blood). Blood 0.0.30's [`FromVal` implementation for `f32`](https://github.com/anomalyco/blood/blob/v0.0.30/pkg/sql/value.blood#L191-L196) narrows with `to_f32()`. That can round a finite value or turn a very large finite value into infinity. Exact decimal, currency, UUID and temporal values remain available through the native driver.

## Limits and mutation evidence

The 24 MiB bound counts rewritten SQL, UTF-8 text and binary bytes retained during binding. The RPC encoder applies its own 16 MiB cap to the complete RPC body, including parameter declarations, the transaction descriptor and UTF-16LE data. Passing the first check leaves the second check necessary.

The [isolated mutation runner](../../tools/proofs/mutations.blood) exercises six [adapter edits](../../tools/proofs/adapter_mutants.blood). They undercharge text, empty a UDT payload, accept short rows, publish a partially decoded batch, reject the exact signed maximum and misclassify severity 20. Each case requires the original implementation to pass and the edited one to fail by the nominated assertion in the same test. A compiler failure, timeout or unrelated assertion invalidates the run.

From the repository root, `blood test mssql.sql --engine native --frozen` includes the full finite sweeps. Use `--engine vm --skip-tag large` for the VM subset. From `tools`, run `blood run --frozen -- proofs` for the arithmetic obligations and `blood run --frozen -- mutations` for the production edits.
