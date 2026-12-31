# Ordered SQL batches

[Client](../../mssql/connection/batch.blood) · [Wire decoder](../../tds/response/stream/batch.blood) · [Scope and recovery](stream-client.md)

Preserving wire order lets callers relate rows, messages, errors and counts to the exact statement that emitted them. A finished list of rows cannot recover this ordering.

## Ownership and behavior

`Conn.simple_batch` sends one trusted SQL batch. `Tx.simple_batch` keeps the same transaction pin until the response and all cleanup complete. Each event transfers ownership to a visitor. A visitor can wait, continue, stop delivery and drain, or cancel. Throwing a user error retires the unfinished connection. There is one channel owner and one cursor. The cursor supplies only complete, parsed events. Typed streams and raw streams retain their own projections of the same parser.

`tds.BatchEvent` keeps metadata, rows, information, errors, return status and completions in wire order. Each completion includes its kind, status bits, command, optional row count and whether it closes a result set. A zero count is distinct from a missing count. The client exposes the server's individual completions, including procedure summaries, separately from its aggregate count list. Consumers must avoid adding a procedure summary twice.

Events are provisional until completion. A recoverable error can precede later rows. Return the original server error only after checking the complete response. Malformed input or a broken channel takes precedence over a provisional success. Cancellation reuses the ordinary attention and deadline rules. Once drain begins, suppress further callbacks and keep validating input.

## Evidence and open work

* [Wire tests](../../tds/response/stream/batch_tests.blood) exercise split delivery, interruption, limits and sticky refusal. [Encrypted peers](../../mssql/fault/batch_tests.blood) exercise late results, reentry, drain, cancellation and visitor failure.
* [L73](../../tests/live/ordered_batch_tests.blood) checks twelve events individually for PRINT, SELECT, RAISERROR, a second PRINT and a final SELECT, then requires the first server failure and another read on the same connection. L74 checks a zero-row deletion, COUNT and COUNT_BIG within the transaction scope.
* The [more](../../verification/llvm/tds.BatchDone.more.saw) and [failed](../../verification/llvm/tds.BatchDone.failed.saw) contracts range over every 16-bit status. They must be combined with the parser's completion checks. The complete event sequence, arbitrary fragment boundaries, callback schedules, resource failures and delivery of the terminal result remain separate obligations.
