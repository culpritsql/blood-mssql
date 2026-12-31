# Opening a usable session

The [native replay](../../mssql/fault/open_replay_tests.blood) exercises the [public constructors](../../mssql/connection/connect.blood) for [O01–O05](../conformance.md). It starts before name resolution and follows ownership through TLS, PRELOGIN, LOGIN7 and the first SQL batch. The [encrypted peer](../../mssql/fault/open_peer_tests.blood) advances when the client polls. It moves the server state out of its mutex before network calls and puts it back before the wait returns. No connection is copied or initialized as already authenticated.

## Tested schedules

Three tests make **13 independent attempts** with fresh simulated sockets, DNS, virtual time, a synthetic certificate and the Blood TLS implementation. Eleven call `connect_with_roots` with system trust unavailable. Two call `connect` with an in-memory system root.

| Observation | Attempts | What the caller or peer must see |
| --- | ---: | --- |
| Successful handoff | 2 | Both trust paths yield one idle channel, one nonblocking registration for its TLS stream, no pending traffic and the negotiated settings. |
| PRELOGIN | 3 | Silence times out. MARS and a premature LOGINACK fail before credentials are sent. The early reply is already in the socket while the first receive stops exactly after the PRELOGIN record. |
| Incomplete login | 1 | The last byte of the announced reply is withheld. The caller times out at the original deadline. |
| Server denial | 2 | Both trust paths retain diagnostic 2627. The system-root attempt exposes an injected poller close failure in `Error.cleanup` alongside the original denial. |
| Unusable session | 3 | A transaction change during login, another buffered application record after LOGINACK and DONE, or an accompanying clean TLS closure prevents transfer. |
| Expiry or cancellation | 2 | After a complete reply arrives, the last deadline check can still reject the login. A separate task also cancels a wait with a successful reply already readable. |

The peer checks the selected `tds/8.0` protocol, all PRELOGIN bytes and the LOGIN7 length, user, application, server and database slots. The application contains a supplementary Unicode character. The server changes the database from `s` to `d`, sets the language and collation and negotiates 512-byte packets. The first request must use two packets, the expected SQL text and a zero transaction descriptor. The caller must receive the row containing 42 and close successfully.

DNS takes 5 ms, the handshake adds 25 ms and PRELOGIN adds 30 ms. Successful login finishes one nanosecond before the 100 ms deadline. The expiry case enables one-nanosecond clock steps when the login ciphertext is received. On success the query takes another 20 ms, crossing the opening deadline within its own 41 ms budget. The cancellation test uses a [synchronized poll interruption](../../mssql/lifetime/replay_tests.blood). Its wall-clock guard bounds a failed rendezvous only.

Every refusal checks the stage, error category and `NotSent` outcome for user commands. The peer checks for extra traffic after its last expected packet. Before fixture disposal, [release counters](../../mssql/fault/exchange_close_tests.blood) must show exactly one socket close and one poller close. Only the listener and server socket remain open. After disposal no simulated sockets or pollers remain.

## Controls and limits

Seven one-at-a-time changes to disposable source copies each produced an assertion failure. They skipped the final PRELOGIN idle check, skipped the final deadline check, accepted a closed login, renewed the deadline at LOGIN7, sent a graceful shutdown on failed login, replaced the negotiated database or put the database name in the application slot. These were manual sensitivity checks outside the shared mutation inventory.

This is finite replay. It assumes correct TLS, runtime, clock and simulated network services. It cannot cover arbitrary packet partitions, host root stores, all cancellation schedules, future socket data or SQL Server execution. [Wire checks](client-wire.md), [handshake faults](../../mssql/fault/handshake_tests.blood) and [post-login exchanges](exchanges.md) cover adjacent obligations.

Use Blood 0.0.28 from the workspace root with `OPEN_DB` pointing to a private compiler store.

```text
blood test mssql/fault/open*_tests.blood --engine native --guard --db "$OPEN_DB" --frozen
blood lint mssql/fault/open*_tests.blood --db "$OPEN_DB" --frozen
```
