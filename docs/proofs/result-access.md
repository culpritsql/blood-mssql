# Access to a completed result

A [completed reply](../../tds/result.blood) is a value independent of the socket. The [accessors](../../tds/result_access.blood) have no host effects. They do not consume additional tokens. A failed operation produces no such reply. Streaming callbacks can run before a request fails.

## Ownership and selection

[Consumer refusals](../../tests/refusals/ownership.blood) check that views of cells and output parameters cannot outlive a moved owner, and that consuming a row precludes reading the original result. By default, `tds.column_index` and `RowSet.cell` select the first exact label match. Both accept [ASCII-insensitive matching](symbolic-access.md#optional-name-comparison) per lookup. Only ASCII letters fold. The ordinal and spelling remain available, regardless of database collation. A short hand-built row returns `.None` if the chosen column is missing. A SQL NULL remains a typed value. Procedure output names always match exactly.

A consuming selection moves the first item out of a vector that will be discarded. A swap with the last item leaves precisely the other items owned by that vector. A first set containing zero rows still has metadata. No later result may supply the missing row. [Selection tests](../../tds/result_access_tests.blood) exercise zero, one and several rows, including heap-backed text and later sets.

[The compiled generic removal checks](symbolic-access.md#generic-first-item-removal) distinguish the two emitted implementations and check absence against their respective return representations. The same note gives the transfer and cleanup assumptions for nonempty results.

## Counts

Reported statement counts include zero. A missing DONE_COUNT contributes no element. DONEPROC summaries are excluded to avoid counting the same work twice.

The unsigned sum starts at zero and consumes each count by checked addition. All summands are nonnegative, so any prefix overflow proves the exact final sum too large. [The signed adapter](../../mssql.sql/rows.blood) additionally rejects empty lists and unsigned totals above the signed limit. The [induction step](../../verification/smt/adapter.smt2) uses mathematical integers. The [BigInt oracle](../../mssql.sql/count_tests.blood) compares both APIs over 11,111 lists. [Live tests](../../tests/live/results_tests.blood) check statement ordering, reported zero, NOCOUNT and the first result of a multi-result batch.

The [compiled addition step](../../verification/loops/tds.total_affected.step.saw) uses an arbitrary 64-bit total and an index from zero through the end of any permitted slice. Each successful addition advances once. [The direct caller observation](../../verification/llvm/tds.observe_total.saw) checks short lists and overflow. [The signed adapter observation](../../verification/llvm/mssql.sql.observe_count.saw) also checks conversion to a signed count. [L54](../../tests/live/response_limits_tests.blood) retains every explicit zero, checks the sum at 4,096 counts and rejects one more.

The arithmetic and selection arguments rely on checked arithmetic, vector swap and drop semantics, and compiler enforcement of ownership. These dependencies and all-length selection loops remain separate proof obligations.
