# Cancellation and rollback in a transaction scope

The [scope tests](../../mssql/fault/scope_outcomes_tests.blood) follow a failure through the public `Conn.tx` callback, the [pinned owner](../../mssql/connection/tx_scope.blood), recovery, a further use attempt and final disposal. The caller has four separate observations.

| Observation | Contract |
| --- | --- |
| [Callback result](../../mssql/connection/tx.blood) | Preserve the application error or the driver error, including its stage, execution outcome and first server diagnostic. |
| [`Error.cleanup`](../../mssql/connection/attention.blood) | Preserve the cause of failed ATTENTION recovery. A cancellation with successful recovery still reports cancellation. |
| [`Conn.scoped_rollback_error()`](../../mssql/connection/conn.blood) | Return an owned copy of a failed automatic rollback. The caller can inspect it again after a refused operation and retain the copy after consuming the connection. An explicit rollback returns its error directly. |
| [`Conn.close_checked()`](../../mssql/connection/conn.blood) | Consume the handle once and report a transport shutdown failure even if retirement already released the channel. |

## Measured cases

The [fault fixture](../../mssql/fault/scope_faults_tests.blood) pairs each row below with a normal poller and with a poller that closes its resources and reports an error during the scope. It removes the injection before the final consuming close. Each run starts with a fresh [encrypted pair](../../mssql/fault/pair_tests.blood) and a post-login session. A real BEGIN establishes the descriptor. The [delivery gate](../../mssql/fault/schedule_tests.blood) releases a response only after a complete client write.

| Trigger or recovery event | Primary result | ATTENTION failure | Automatic rollback |
| --- | --- | --- | --- |
| Cancellation after a five-byte RPC prefix | Cancelled during send | No ATTENTION | No rollback |
| Short ATTENTION write | Cancelled during receive | Broken pipe | No rollback |
| Diagnostic 1205 then truncated DONE in the racing reply | Cancelled with 1205 | Protocol error | No rollback |
| Racing error 2627 then diagnostic 1205 and truncated DONE | Cancelled with 2627 | Protocol error | No rollback |
| Racing error 2627 without acknowledgment | Cancelled with 2627 | Timeout | No rollback |
| Racing error 2627 and valid acknowledgment | Cancelled with 2627 | None | Successful |
| Short rollback write after acknowledgment | Cancelled with 2627 | None | Broken pipe during send |
| Silent rollback after acknowledgment | Cancelled with 2627 | None | Timeout during receive |
| Rejected rollback after acknowledgment | Cancelled with 2627 | None | Server error 1205 |
| Server rejects the original RPC | Completed with server error 2627 | No ATTENTION | Server error 1205 |
| Application abort | Original application error | No ATTENTION | Server error 1205 |
| Cleanup budget expires before binding rollback | Original application error | No ATTENTION | Timeout before submission |

The 24 scoped runs include 18 cancellations with unknown execution outcome, eight failed ATTENTION recoveries and twelve failed automatic rollbacks. The two successful rollbacks permit a distinct sentinel query. The other 22 connections retire and must refuse a further statement without writing. Eleven retain the injected poller failure. The [release counters](../../mssql/fault/exchange_close_tests.blood) observe one poller close and exactly one close of each socket in client then peer order for every scope. A separate 25th run checks explicit rollback with server error 1205 and a failed poller close.

The cancellation worker and the socket use a barrier at the RPC write. The worker must signal cancellation before the write returns. The test uses virtual time for driver deadlines and a bounded host wait to detect a stalled worker. The peer validates complete requests, descriptor, RPC argument, ATTENTION placement and the exact size of any remaining ciphertext prefix. Each of the six short-write cases ends with TLS truncation. No partial record may yield another command.

Three [direct close cases](../../mssql/fault/scope_close_tests.blood) bring the total to 28 runs. They call `close_checked()` on a live handle inside an already cancelled scope. A clean shutdown succeeds. A denied poller close or a broken pipe while writing the TLS notification must retain the actual I/O cause. Each case checks that cancellation remains set on return and every handle is gone. Before the direct release ran under a cancellation shield, both failures surfaced as `Cancelled`.

## Sensitivity and limits

In isolated source copies, the scoped test failed its assertions for each of four changes. The changes overwrote the first server diagnostic on a later malformed reply, dropped the rollback diagnostic, forgot the stored shutdown failure, or used the request budget for rollback. The unchanged native baseline passed. These were manual sensitivity checks, separate from the automated mutation inventory.

This is a finite collection of fault schedules. It exercises one RPC shape and one ciphertext cut at each selected write. The [transport checks](transport.md) and [call graph](exchanges.md) cover other boundaries. No claim extends to arbitrary task interleavings, SQL execution or transaction durability on a real server.

Run all three tests from the workspace root with Blood 0.0.28.

```text
blood test mssql/fault/scope*_tests.blood --engine native --dev --frozen
blood test mssql/fault/scope*_tests.blood --engine native --guard --frozen
blood lint mssql/fault/scope*_tests.blood --frozen
```
