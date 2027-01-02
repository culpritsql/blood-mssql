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

Six [direct close cases](../../mssql/fault/scope_close_tests.blood) bring the total to 31 runs. They call `close_checked()` on a live handle inside an already cancelled scope. A clean shutdown succeeds. Four single faults retain the cause from a poller close, TLS notification write, TCP half-close or socket close. The combined case checks all three failures in [release order](release-failures.md). Each case requires cancellation to remain set on return and every handle to be gone.

## Interrupted procedures

The [procedure replay](../../mssql/fault/procedure_scope_tests.blood) adds 20 encrypted exchanges through `Conn.tx`. Both `Tx.call` and `Tx.stream_call` face a deadline or task cancellation just after the RPC write. A fifth case stops the visitor at EndSet with EOM already received. Only this case delivers the metadata, row and EndSet. It completes the drain locally. The other four send exactly one ATTENTION and accept at most one racing procedure reply before the acknowledgment.

Each reply supplies one of two declared outputs, then two ERROR tokens. The first message, server name and procedure name each exceed the inline string capacity. All fields of the first diagnostic must survive later errors, another connection use attempt and final disposal. The four endings below apply to every interruption.

| Ending | Caller observation |
| --- | --- |
| Recovery and rollback succeed | No cleanup or rollback error. The same connection runs a new batch. |
| Malformed acknowledgment or malformed local completion | Unknown outcome and a wire error in `Error.cleanup`. No rollback is sent. |
| Rollback reports two errors | `scoped_rollback_error()` retains the first rollback message and a Server cause. |
| Rollback reports an error then an unknown token | The rollback diagnostic survives alongside the wire failure. |

An accepted local completion reports Completed even when rollback later fails. Every retirement reports the injected poller and socket failures in order through `close_checked()`. Each case checks the descriptor on every request, the exact close count of all three handles and both diagnostics after disposal. The [source mutations](../../tools/proofs/procedure_mutants.blood) replace the racing diagnostic and erase the saved rollback message separately.

## Sensitivity and limits

In isolated source copies, the scoped test failed its assertions for each of four changes. The changes overwrote the first server diagnostic on a later malformed reply, dropped the rollback diagnostic, forgot the stored shutdown failure, or used the request budget for rollback. The unchanged native baseline passed. These were manual sensitivity checks, separate from the automated mutation inventory.

These are finite fault schedules with one parameterized statement, one named procedure with a table argument and two outputs, and one ciphertext cut at each selected short write. The [transport checks](transport.md) and [call graph](exchanges.md) cover other boundaries. No claim extends to arbitrary task interleavings, SQL execution or transaction durability on a real server.

Run the scope tests from the workspace root with Blood 0.0.30.

```text
blood test mssql/fault/scope*_tests.blood mssql/fault/procedure_scope_tests.blood --engine native --dev --frozen
blood test mssql/fault/scope*_tests.blood mssql/fault/procedure_scope_tests.blood --engine native --guard --frozen
blood lint mssql/fault/scope*_tests.blood mssql/fault/procedure_scope_tests.blood --frozen
```

## Compiled connection pin checks

The [scope implementation](../../mssql/connection/tx_scope.blood) lends a connection to one active command at a time. Its 1,000-byte pin holds an optional 976-byte connection and two mutex words. The [pin contracts](../../verification/llvm/pins.saw) start with a free, unpoisoned mutex. The empty case leaves the inactive payload and tag padding uninitialized.

[Three owner representations](../../verification/llvm/exchanges.saw) cross each successful take and claim, and both forms of return. One compares all 122 arbitrary initialized words. One tracks a borrowed message in a retained rollback diagnostic. The third preserves the incoming queue, partial payload and receive buffer as three independent allocations with symbolic lengths and capacities. Their contents remain unreadable.

The [pin constructor](../../verification/llvm/mssql.pin_connection.saw) moves the original connection and leaves the parent retired with both original timeouts. Its [typed case](../../verification/llvm/statement_scopes.saw) carries all six pointers together, including the rollback message and the two session strings. The three release paths below reclaim both this image with a non-retired phase and a retired image whose absent channel payload is unreadable. The parent starts retired with no live resources. The runtime mode remains unchanged. Arbitrary initialized words are checked separately.

| Compiled operation | Checked result |
| --- | --- |
| [take_pinned](../../verification/llvm/mssql.take_pinned.saw) | A present connection moves intact. An empty pin returns absence. Both leave the pin empty. |
| [take_transaction](../../verification/llvm/mssql.take_transaction.saw), [claim_statement](../../verification/llvm/mssql.claim_statement.saw) | The available transaction returns its owner. A statement returns the owner and a borrow of the same pin. Empty slots give the owner-specific rejection. |
| [claim_command](../../verification/llvm/mssql.claim_command.saw) | All three issuer tags with both slot states. A successful claim returns the original pin address and all connection words, and empties the pin. The four words of prepared-statement metadata stay unchanged. |
| [return_pinned](../../verification/llvm/mssql.return_pinned.saw) | An empty slot accepts every incoming owner. A second set of checks displaces a spent owner with no channel, locally droppable strings and optional rollback and shutdown diagnostics. This profile excludes grouped cleanup vectors. |
| [commit_pinned](../../verification/llvm/mssql.commit_pinned.saw) | A busy transaction rejects before COMMIT or a service access. |
| [restore_transaction](../../verification/llvm/mssql.restore_transaction.saw) | A settled or retired owner returns intact. No automatic ROLLBACK or service call is needed in these cases. |
| [end_session](../../verification/llvm/mssql.end_session.saw) | The [pooled wrapper](../../mssql/connection/pooled_session.blood) restores the pinned owner over a retired parent with no resources, or preserves the parent if empty. It uses the same restoration check as [release_pin](../../verification/llvm/mssql.release_pin.saw). |

The transaction rejection carries the exact static text `transaction is busy` at stage `Transaction`. Both other issuers report `StatementBusy` at stage `Bind`. Both forms report `NotSent`, no server diagnostic and no cleanup failure.

The mutex operations reuse the [pool checks](pool.md) for a single calling thread with lock tracking disabled. They check both lock words and restoration of the runtime and identity slots, including an arbitrary initial interrupt mask. Parent restoration instead consumes the quiescent mutex and preserves the runtime mode. The [registered controls](../../tools/llvm/targets/pins.blood) change result tags, diagnostic kinds, pin presence or the choice of parent owner.

These checks observe transferred word values, selected buffer and message pointers, and the identity of the returned borrow. Pointee validity inside the opaque connection, heap reclamation, contended locks, scheduling and callback effects remain outside these contracts.

### Busy transactions, statements and pooled sessions

The [direct refusal checks](../../tools/llvm/targets/pins.blood) apply the empty-slot case to the emitted wrappers. They require the correct issuer-specific error, preserve the two mutex words and both runtime slots, and leave the connection absent. Borrowed arguments, service tables and closure records have no readable contents. Attempting to inspect them or dispatch through an unresolved routine fails verification.

| Issuer | Methods |
| --- | --- |
| [Prepared](../../mssql/connection/prepared.blood) | [query](../../verification/llvm/mssql.Prepared.query.saw), [exec](../../verification/llvm/mssql.Prepared.exec.saw) |
| [PooledSession](../../mssql/connection/pooled_session.blood) | `simple_query`, `query`, `exec`, `tx`, `prepare` |
| [Tx](../../mssql/connection/tx_scope.blood) | `simple_query`, `query`, `exec`, `call`, `prepare`, `rollback_to`, `save`, `ping`, `check_idle`, `update`, `column_metadata`, `bulk_insert` |

The [argument checks](../../verification/llvm/pins.saw) give each slice a symbolic count with a non-overflowing extent at its compiled stride. They also cover the null pointer with count zero. The strides are 32 bytes per value, 128 per procedure parameter and three per prepared type. The nested transaction check covers all six isolation levels. [Bulk insertion](bulk-client.md#materialized-rows-in-a-transaction) checks both a zero-capacity vector with an arbitrary first word and privately allocated row storage. Its [refusal contract](../../verification/llvm/mssql.Tx.bulk_insert.saw) follows the worklist through deferred disposal and immediate drains, including rows that own text and binary buffers. The returning regions for issued commands and callbacks have separate checks.

The prepared entry points preserve all four statement words, including the complete signature vector descriptor. The [release check](../../verification/llvm/mssql.release_statement.saw) covers both an empty pin and a retired owner in a quiescent pin. The signature can be [empty or privately allocated](prepared.md#releasing-a-statement). A present owner must replace the retired parent exactly. Otherwise the parent remains intact. Both paths must report success before reaching the clock or an UNPREPARE operation. Server-side release of an active statement requires separate evidence.

### Returning the owner after a binding failure

[Tx.update](../../verification/llvm/mssql.Tx.update.saw) also starts with an occupied pin. It claims the connection and calls [Conn.update](../../verification/llvm/mssql.Conn.update.saw) with only the clause tag initialized. Missing assignments, a missing predicate and an earlier builder failure all return the exact 48-byte configuration message at Bind with outcome NotSent. The SQL string, values and host services remain unreadable.

[Tx.column_metadata](../../verification/llvm/mssql.Tx.column_metadata.saw) follows the same claim and return for [five target rejections](../../verification/llvm/bulk_targets.saw). They cover overlong names, empty or blank names, embedded NUL, qualified temporary tables and a database without a schema. Each case checks its own message bytes and descriptor. The six [reviewed table writes](../../tools/llvm/binding_table.blood) remain opaque. Reaching one fails the check.

Each check executes the real pin return. Separate images cover all 122 arbitrary connection words, a rollback message and the three channel buffers. A fourth image carries all three buffers, the rollback message and distinct database and language strings together. The six backing allocations remain unreadable. The caller must restore the occupied slot, mutex and thread state. Changing the stage or leaving the slot empty must produce a counterexample.

Run both pairs from the tools directory.

```sh
blood run --frozen -- symbolic --jobs 1 --subject mssql.Conn.update --subject mssql.Tx.update \
  --subject mssql.Conn.column_metadata --subject mssql.Tx.column_metadata
```

### Returning commands on a borrowed connection

Each wrapper below has eight [returning regions](../../tools/llvm/continuation_borrowed.blood), 21 checks and eight altered postconditions. Each depends on its direct busy guard, the claim and return contracts and the matching connection continuation.

| Borrower | SQL batch | Parameterized query | Update counts |
| --- | --- | --- | --- |
| Pooled session | [simple_query](../../verification/continuation/mssql.PooledSession.simple_query.cfg) | [query](../../verification/continuation/mssql.PooledSession.query.cfg) | [exec](../../verification/continuation/mssql.PooledSession.exec.cfg) |
| Transaction | [simple_query](../../verification/continuation/mssql.Tx.simple_query.cfg) | [query](../../verification/continuation/mssql.Tx.query.cfg) | [exec](../../verification/continuation/mssql.Tx.exec.cfg) |

The [procedure caller](../../verification/continuation/mssql.Tx.call.cfg) also checks the named procedure and the parameter slice. Its 104-byte result includes the three query vectors, the return status and the independently allocated output parameters. The backing values are unreadable.

The claim must carry the original pin pointer and the issuer tag for that borrower. Failure bypasses SQL and restoration. On success, the wrapper clears the transfer slot and invokes the registered connection method with the claimed owner and the original arguments. The [edge checks](../../tools/llvm/continuation_borrowed_edges.blood) require exactly one return to the pin from that claim, under a cancellation shield, before either outcome reaches the caller.

Each SQL call may change the connection. The [transfer checks](../../verification/llvm/exchanges.saw) start both return paths with a fresh current image. They cover all 122 words, a retained rollback message and the three channel buffers separately. Query results, count vectors and diagnostics retain their arbitrary words and, in separate checks, their allocation identities. Inactive slots and backing storage are unreadable. The SQL result and post-call connection are assumed at the returning boundary. These checks do not model server behavior or concurrent pin access.

Run from the tools directory.

```sh
blood run --frozen -- symbolic --jobs 1 \
  --subject mssql.PooledSession.simple_query --subject mssql.PooledSession.query --subject mssql.PooledSession.exec \
  --subject mssql.Tx.simple_query --subject mssql.Tx.query --subject mssql.Tx.exec --subject mssql.Tx.call
```

### Streaming and bulk callbacks

Seven methods each emit two definitions under the same source name. The [visitor inventory](../../tools/llvm/targets/visitors.blood) names both exact symbols. The `entry` contracts check the same busy refusal as above, including the absent slice and every representable count for `Tx.stream_call` and `Prepared.stream`. The `visit` contracts execute the compiled callback adapter with a specific function pointer and a null fixture environment.

The [reachability program](../../verification/llvm/reachable.blood) supplies the following visitors. Each row gives the entire identity suffix of the actual retained `qfnthunk_` function.

| Method | Fixture routine | Visitor identity | Expected result |
| --- | --- | --- | --- |
| `PooledSession.stream` | `exercise_borrow` | `f9429277dfc29ecef2c7d2a52bf5876c` | Drain |
| `Prepared.stream` | `exercise_transaction` | `1353fe73fec80e3ebd0e3e75b8246d34` | Drain |
| `Tx.stream` | `exercise_transaction` | `044e18a5cc988116ad76af73a8514ee4` | Drain |
| `Tx.stream_call` | `exercise_transaction` | `f76c7e584811a0602369f881320a2e57` | Drain |
| `Tx.simple_batch` | `exercise_transaction` | `0f72116c72013d291dda58dd41ea69dc` | Drain |
| `Tx.stream_raw` | `exercise_transaction` | `82639f40697e9829c3a826ca67ef1888` | Drain |
| `Tx.bulk_copy` | `exercise_transaction` | `dd141e73efc53307443d925a466243cc` | None |

The [shared checks](../../verification/llvm/pins.saw) quantify over both values of the hidden call flag. They cover all three reply event tags and all six batch event tags. Metadata and row vectors have zero length and capacity. Message, server name and procedure fields in diagnostics must be locally droppable. The raw visitor consumes a zero-length, zero-capacity vector. The bulk producer accepts an empty null slice and arbitrary non-overflowing 56-byte column extents. It checks all three return words, including the distinction between absent data and a callback failure.

A constant answer alone cannot establish that the call happened. Before optimization the tool checks the original [forwarding signatures and bodies](../../tools/llvm/visitor_abi.blood), [private closure slots](../../tools/llvm/visitor_capture.blood) and [indirect call operands](../../tools/llvm/visitor_dispatch.blood). The prepared wrapper must pass the captured visitor to `stream_request` in typed mode. The normal packet profile exports only the extra verified fixture thunk when a typed visitor binding requests it. No function is replaced. The bulk adapter uses the existing checked assembly of a three-word return. The controls change Drain to Continue and the bulk absence sentinel to the error sentinel.

These are two local checks per method. Execution of an admitted operation through a live connection, arbitrary callback bodies, scheduling, persistence of callback state and heap-backed input disposal remain outside their scope.
