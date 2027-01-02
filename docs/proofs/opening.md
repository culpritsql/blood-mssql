# Opening a usable session

The [native replay](../../mssql/fault/open_replay_tests.blood) exercises the [public constructors](../../mssql/connection/connect.blood) for [O01–O05](../conformance.md). It starts before name resolution and follows ownership through TLS, PRELOGIN, LOGIN7 and the first SQL batch. The [encrypted peer](../../mssql/fault/open_peer_tests.blood) advances when the client polls. It moves the server state out of its mutex before network calls and puts it back before the wait returns. No connection is copied or initialized as already authenticated.

## Single-listener schedules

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

### Controls and limits

Seven one-at-a-time changes to disposable source copies each produced an assertion failure. They skipped the final PRELOGIN idle check, skipped the final deadline check, accepted a closed login, renewed the deadline at LOGIN7, sent a graceful shutdown on failed login, replaced the negotiated database or put the database name in the application slot. These were manual sensitivity checks outside the shared mutation inventory.

This is finite replay. It assumes correct TLS, runtime, clock and simulated network services. It cannot cover arbitrary packet partitions, host root stores, all cancellation schedules, future socket data or SQL Server execution. [Wire checks](client-wire.md), [handshake faults](../../mssql/fault/handshake_tests.blood) and [post-login exchanges](exchanges.md) cover adjacent obligations.

## Reopening after a listener change

The [failover replay](../../mssql/fault/failover_tests.blood) keeps an IPv4 listener and an IPv6 listener on the same simulated port. It parses one ADO.NET configuration with `MultiSubnetFailover=Yes` and strict encryption. The application makes five explicit calls to `connect_with_roots` for the same DNS name. Both TCP connections complete before selection in every call. The test orders their real readiness events and checks which listener received traffic.

| Caller decision | First DNS result | Selected listener | Required outcome |
| --- | --- | --- | --- |
| Open with the original trust store | IPv4 | IPv4 | Verify the logical host, negotiate a session and read 42. |
| Keep the old trust store after the endpoint changes | IPv6 | IPv6 | Reject the replacement certificate before TDS. |
| Trust a certificate for a different host | IPv6 | IPv6 | Reject the name mismatch before TDS. |
| Cancel after TCP completion | IPv6 | IPv6 | Close both sockets before starting TLS. |
| Open with fresh trust when the old address is first again | IPv4 | IPv6 | Verify the same logical host on the replacement and read 42. |

The [service trace](../../mssql/fault/candidate_trace_tests.blood) requires one DNS lookup per call, one connection completion check, and one close for each acquired socket and poller. The race poller closes before either socket. Only the chosen socket can be registered for TLS, after the losing socket has closed. The other listener observes EOF without receiving any bytes. Neither listener receives data after cancellation. A rejected identity cannot finish the server handshake or cause a retry.

DNS and TCP consume 2 ms and 3 ms of the same 100 ms budget. The handshake rejects an invalid identity at 30 ms. Successful sessions check the original LOGIN7 host and open one nanosecond before the deadline. The first encrypted query uses its own request budget. Both listeners survive the sequence, and final disposal leaves zero simulated sockets and pollers.

The [native dual-stack test](parallel-dial.md#two-reachable-loopback-listeners) shares the two-listener fixture, LOGIN7 checks and release trace. It leaves TCP readiness to the kernel and observes the selected address from the server side. Actual DNS propagation, independent subnets and a SQL Server availability group remain separate environment checks.

## Replay commands

Use Blood 0.0.30 from the workspace root with `OPEN_DB` pointing to a private compiler store.

```text
blood test mssql/fault/open*_tests.blood mssql/fault/failover_tests.blood mssql/fault/routing_tests.blood --engine native --guard --tag fault --db "$OPEN_DB" --frozen
blood lint mssql/fault/open*_tests.blood mssql/fault/failover_tests.blood mssql/fault/routing_tests.blood mssql/fault/candidate_trace_tests.blood --db "$OPEN_DB" --frozen
```
