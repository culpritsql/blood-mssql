# Public calls over encrypted connections

The [caller model](../../mssql/fault/exchange_model_tests.blood) specifies the state visible between calls to `Conn.simple_query`, `query`, `exec`, `begin`, `commit` and `rollback`. The [replay](../../mssql/fault/exchange_replay_tests.blood) runs those methods through the shipping request encoder, driver, TLS stream, simulated sockets and reply decoder. Each measured edge starts from a fresh pair. It ends with a further use attempt on that same connection and consuming teardown of both owners.

## What is exhaustive

There are six reachable boundaries. Idle has no transaction. Active and rollback-only each carry either descriptor A (`0x0807060504030201`) or B (`0x8807060504030201`). These differ only at bit 63. Retired is a terminal protocol state whose linear handle still needs disposal.

All 35 attempts are offered in each state. Refused calls are explicit self-loops with an observable `NotSent` error and an empty request transcript. The verifier therefore evaluates a nested BEGIN, a commit on a rollback-only transaction and calls on a retired connection alongside permitted operations.

| Attempts | Count | Peer and caller scenarios |
| --- | ---: | --- |
| [Statement cases](../../mssql/fault/composition_tests.blood) | 12 | Local invalid input, batch and RPC rows, unexpected rows from exec, recoverable error, error after data, fatal error, unsupported tag, truncated row, timeout with acknowledgment, racing batch and absent acknowledgment |
| Additional statements | 8 | Successful exec count, cancellation before submission, task cancellation after RPC flush, valid and stale-status racing RPCs, late acknowledgment, late batch completion and clean TLS closure after a batch |
| BEGIN | 5 | Descriptor A or B, missing descriptor, deadline during decoding or clean TLS closure |
| COMMIT and ROLLBACK | 10 | Each receives a matching descriptor, the opposite descriptor, silence, a late completion or clean closure following completion |

Blood `verify` reports **6 states and 210 edges** at exploration depth 3. The [measured state and output checks](../../mssql/fault/exchange_probe_tests.blood) apply `try_conform` and `try_refine_out`. The latter reports 6 states and 210 edges at depth 2. Each table entry counts calls from the row to the column.

| From | Idle | Active A | Active B | Rollback-only A | Rollback-only B | Retired |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Idle | 23 | 1 | 1 | 0 | 0 | 10 |
| Active A | 4 | 11 | 0 | 7 | 0 | 13 |
| Active B | 4 | 0 | 11 | 0 | 7 | 13 |
| Rollback-only A | 2 | 0 | 0 | 30 | 0 | 3 |
| Rollback-only B | 2 | 0 | 0 | 0 | 30 | 3 |
| Retired | 0 | 0 | 0 | 0 | 0 | 35 |

The replay counts 89 submitted requests and 121 local rejections. Of the latter, 80 are transaction refusals, 35 encounter a retired handle and six are local input errors or cancellations. The submitted requests produce 26 successes, 19 errors with a known completed outcome and 44 errors with an unknown outcome. The peer observes 21 ATTENTION packets. Nine interrupted calls report a cleanup failure.

## How an edge is measured

1. The [pair fixture](../../mssql/fault/pair_tests.blood) performs an in-memory TLS handshake over deterministic simulated sockets. The fixture supplies the initial post-login Ready state. Each [representative history](../../mssql/fault/exchange_edges_tests.blood) is empty for idle, a real BEGIN for active, BEGIN followed by a recoverable error for rollback-only, or an unsupported reply token for retired. Each prefix call must itself match its expected state, result and request bytes.
2. The [delivery gate](../../mssql/fault/schedule_tests.blood) makes a scripted response readable only after the matching client write. Unexpected writes are forwarded and remain visible at the peer. Silent windows and [expiry during decoding](../../mssql/fault/deadline_tests.blood) use controlled clock advances. [Task cancellation](../../mssql/fault/racing_rpc_tests.blood) uses a barrier at RPC flush. The check compares elapsed virtual time, including the independent recovery budget.
3. The [oracle](../../mssql/fault/exchange_oracle_tests.blood) supplies complete fixed packet bytes, including ALL_HEADERS, descriptor, parameter declaration, value and any ATTENTION. Ordinary cases use decrypted peer input. Ten [clean-close cases](../../mssql/fault/exchange_close_tests.blood) consume the peer TLS stream when preparing its close notification. Those retain the client plaintext at TLS sealing and require exact equality between the emitted ciphertext and the bytes received on the peer socket.
4. The comparison includes whole row results, counts, typed error category, stage, outcome, secondary cleanup category and all fields of the first server diagnostic. It excludes free-form driver error strings. Public transaction status must agree with the stored descriptor. An open connection must have one registered owner and no unread or pending data.
5. A distinct sentinel query exercises every reusable successor. A rollback-only successor first refuses a statement and COMMIT, then accepts the matching ROLLBACK before the sentinel. Every retired successor must refuse another statement without sending anything. These are additional calls beyond the 210 graph edges.
6. After the pair's temporary listener closes, the fixture records the actual close operations. Each edge releases one poller and closes the client and peer socket descriptors exactly once in order. It also checks the resource counts at the call boundary, after consuming the driver handle and after releasing the peer.

## Progress, controls and limits

Under weak fairness of a successful rollback attempt, every pin eventually reaches idle or retired in the model. A model that silently ignores a successful rollback must violate this property. The assumption matters because a caller can deliberately leave a transaction open. It provides no guarantee about real server or scheduler progress.

Seven separate controls change one measured observation at a time. They invent reuse after a lost commit, substitute the other descriptor, emit a request after refusal, change an update count, retain a poller, drop a cleanup failure or drop the first server error. The verifier must identify state drift or an output mismatch as appropriate.

The snapshots contain observations and a cursor only. Each source state has one representative prefix. This establishes every edge for those histories and fixtures. It does not show that arbitrary histories reaching the same projection have identical hidden TLS, driver or server state. The SQL, data type, descriptor and segmentation witnesses are finite. A scripted peer does not evaluate SQL. Login, arbitrary scheduling and real SQL Server behavior remain separate [client obligations](client.md).

Run the following from the workspace root with Blood 0.0.28. The VM runs the pure graph. The `fault` test uses native TLS and task scopes.

```text
blood test mssql/fault/exchange_*tests.blood --engine native --dev --frozen
blood test mssql/fault/exchange_*tests.blood --engine native --guard --frozen
blood test mssql/fault/exchange_model_tests.blood --engine vm --frozen
blood lint mssql/fault/exchange_*tests.blood --frozen
```
