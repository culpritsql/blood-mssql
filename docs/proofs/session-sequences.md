# One session across multiple commands

[Session sequence L53](../../tests/live/session_sequence_tests.blood) · [Nested procedures L64–L67](../../tests/live/nested_calls_tests.blood) · [Live suite](../verification.md#4-real-sql-server-end-to-end)

## Session state and error recovery

L53 runs the following operations on a single encrypted SQL Server connection. Each expected value comes from the SQL or the fixture. The session identifier and transaction state are checked again after the sequence.

| Operation | Expected observation |
| --- | --- |
| Server identity | Major version 17, database `blood_lab`, login `blood_app`, no active transaction |
| Bound parameters | Minimum signed bigint, a repeated Unicode string with a supplementary scalar and a combining accent, 16,501 cycling bytes, UUID, typed NULL and −0.25 |
| Three SELECT statements | Empty first set with column `a`, two ordered integers, then one SQL NULL |
| Temporal values | Leap day, final 100 ns tick of the day and an offset of +330 minutes crossing midnight in UTC |
| Insert, update and delete in a serializable transaction | Affected-row counts of `[2, 1, 0]` |
| Save, insert, undo the insert and commit | Sum 3, depth 1 and committable before commit. Sum 3 and depth 0 afterward. |
| Server exception followed by another query | Server error 51052, then 99 on the same connection |
| Bulk insert and ordered readback | Three inserted rows and five rows in total. The new rows distinguish Unicode, NULL and empty text. |

## Nested procedure outputs

L67 declares three table rows in reverse order, including a NULL, an empty text value and a supplementary character. It calls the [nested fixture](../../tests/sql/setup.sql) with named output arguments and selects those outputs alongside the outer status.

The expected inner row is `[3, 2]`. The summary is `[17, 5, 2, 8, 6]` and the final row is `[1005, "Unicode 😀 outer", 64]`. A subsequent query checks session reuse. L64–L66 separately exercise native table-valued RPC, early drain and rollback after a late server error.

These are checks of concrete server behavior. Composition with every possible packet boundary, scheduling decision and transport failure remains an [open proof obligation](roadmap.md).
