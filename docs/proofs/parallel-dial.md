# Parallel TCP selection

[MultiSubnetFailover](connection-strings.md) selects the [parallel dialer](../../mssql/transport/parallel.blood) at [endpoint opening](../../mssql/connection/connect.blood). The default remains [serial dialing](../../mssql/transport/dial.blood). Both use the caller's monotonic opening deadline and certificate identity. The policy follows [SqlClient's TCP guidance](https://learn.microsoft.com/en-us/sql/connect/ado-net/sql/sqlclient-support-high-availability-disaster-recovery) for parallel address attempts and the 64-address limit. An instance name can be sent for PRELOGIN verification on an explicit port. Combining parallel dialing with [SQL Browser discovery](browser.md) fails during configuration. There is no database mirroring, automatic command replay or retry after TCP selection.

## Ownership and deadlines

* Resolve once and retain the first occurrence of each socket address in resolver order. A literal skips DNS. The 65th distinct address fails at `.Resolve` before poller or socket creation. This bounds concurrent dial resources. The resolver can still return a larger address list.
* Start nonblocking connects without waiting between addresses. An immediate success ends launch. Each pending socket moves into a linear vector before registration on a shared poller. Its zero-based index stays fixed while the poller can produce events.
* Writable, hangup or error readiness allows one completion attempt for a pending index. Claiming the index first prevents a duplicate notification from reading a socket error twice. A failed completion deregisters the socket and leaves it owned by the vector. A successful completion takes one descriptor from the vector and ends event processing. If several succeed, the first observed success is selected.
* Each wait asks for at most 50 ms and at most the remaining budget. Interruptions consume the same deadline. The caller checks cancellation and expiry between launches, after waits, before completion and on both sides of releasing resources for a selected socket. The clock check treats equality with the deadline as expiry.
* Close the poller, then every remaining descriptor. If selection failed, retain the primary cause and [each cleanup failure](release-failures.md) in order. If cleanup failed after selection, report that failure and close the selected descriptor too. All dial failures report `.NotSent`. Only a successful handoff can enter TLS. Losing addresses receive no credentials or commands.

## Symbolic result

The [SAW contract](../../verification/llvm/mssql.claim_attempt.saw) checks the compiled `claim_attempt` function over every 64-bit pending mask and 64-bit token, every combination of four canonical event booleans and all 32 trailing padding bits. Its initial memory contains disjoint valid writable mask and read-only event objects. The expected result enumerates the 64 possible indices independently of the implementation's variable shift.

The result must be true exactly when the token names a pending index and the event has a writable, hangup or error flag. That bit must then be cleared. Every other bit stays unchanged. All rejected events preserve the entire mask. Excluding index 63 from the expected set produces a counterexample with token 63 and the high bit initially set.

This proves a single transition under the [LLVM verification assumptions](../../verification/llvm/README.md). The [transport checks](transport.md) also cover compiled registration, waiting, selection, completion and release steps. They assume coherent service returns. Poller behavior, eventual progress and the invariant connecting every live bit to a registered socket across arbitrary event histories remain outside these proofs.

## Native evidence

Twelve tests supply simulated DNS, network, poller and virtual monotonic time. The cancellation cases use native task synchronization. The constructor case uses the Blood TLS implementation and the [encrypted opening peer](opening.md).

| Checks | Observations |
| --- | --- |
| [Timing and rejection](../../mssql/fault/parallel_tests.blood) | Twelve delay pairs combine a refused IPv6 address and reachable IPv4 address. Duplicated events cannot turn refusal into success. Separate traces cover DNS and launch errors, asynchronous refusal, interrupted polls and the common timeout. |
| [Address population](../../mssql/fault/parallel_addresses_tests.blood) | All 64 sockets must exist before waiting. A duplicate consumes no slot. The last unique address can win despite out-of-range events. A 65th unique address fails. When two peers connect simultaneously only one receives application data. |
| [Cleanup](../../mssql/fault/parallel_cleanup_tests.blood) | Poller open, first and last registration, wait, deregistration, poller release and socket release faults preserve error order and release counts. A socket ready at the deadline or one reaching it during poller closure is revoked. |
| [Cancellation](../../mssql/fault/parallel_cancel_tests.blood) | A sibling cancels during the second registration, immediate success, readiness, successful completion, poller release or losing socket release. Each trace requires two distinct socket closes, one queue close and no handoff. Wall time bounds only the synchronization guard. |
| [Constructor](../../mssql/fault/parallel_open_tests.blood) | One pending IPv6 attempt loses to synchronous IPv4 success. The public constructor authenticates, the first encrypted query returns the expected row, and the connection closes. Release counters observe two client sockets and two pollers including TLS. |

Seven temporary source controls each triggered a native assertion failure. They forced serial selection, truncated the address list, ignored the remaining wait budget, kept a claimed bit set, overwrote the first cleanup failure, dropped poller close failures or skipped the final checkpoint. These were separate from the shared mutation inventory.

These traces assume the Blood service contracts. A failed connect start releases its own resources. A failed completion leaves the descriptor open. Close consumes the handle even if it reports an error. Cancellation is cooperative. A blocking resolver, a delayed service call or scheduler latency can exceed the requested deadline before control returns. The tests cover selected schedules and exclude operating-system event delivery, arbitrary thread interleavings, real failover and SQL Server availability.

Use Blood 0.0.30 with a private compiler store in `DIAL_DB`. The network and opening replay files add seven checks to the focused run.

```text
blood test mssql/fault/parallel*_tests.blood mssql/fault/network_tests.blood mssql/fault/open_replay_tests.blood --engine native --guard --db "$DIAL_DB" --frozen
blood lint mssql/transport/parallel.blood mssql/connection/connect.blood mssql/fault/parallel*_tests.blood --db "$DIAL_DB" --frozen
```

## Two reachable loopback listeners

The [native dual-stack test](../../mssql/peer/dual_stack_tests.blood) calls `connect_with_roots` with `MultiSubnetFailover=Yes` and `Encrypt=Strict`. The [fixture](../../mssql/peer/cluster_tests.blood) holds `127.0.0.1` and `::1` on one ephemeral port. The resolver supplies both address orders for `db.example.test`. The host kernel handles both TCP connections, readiness and completion. Either family can win on each call.

Closing a pending socket can abort a connection before the server can accept it. To exercise two **established** connections, the fixture delays the first kernel poll until both listeners have accepted. Waiting for the signal uses the caller's poll budget and honors cancellation. The test passes through the actual readiness events in kernel order.

The server identifies the selected family from queued bytes without consuming the TLS ClientHello. Before replying, it reads up to one byte from the other socket. That read must return EOF with no data. The server retries a read that would block. A reset or any received byte fails the test. The [client trace](../../mssql/fault/candidate_trace_tests.blood) independently checks the selected descriptor against the server observation. It requires two dial registrations, one completion check, release of the dial poller and loser before TLS registration, and one close per client socket and poller.

* Each address order must complete one verified handshake, negotiate `tds/8.0`, exchange PRELOGIN and LOGIN7 with the original logical host, and return 42 from the first encrypted batch. The client checks shutdown and the server waits for the TLS stream to end.
* Two further calls present a trusted certificate for a different name and a correctly named certificate with a different trust root. Each must fail during the handshake, before TDS or any retry. The losing socket still has to deliver a clean EOF.

The [redirect test](endpoint-choice.md#following-an-approved-destination) holds two such listener pairs open on different ports. Only the caller can start a new race for the approved destination. The client must reject the original certificate for the new host and reject the replica certificate under the old trust anchor. A fresh login with the replica's name, trust anchor and SQL credentials must then return the expected row.

A disposable driver copy sent a single byte to the losing socket before closing it. The guarded run failed at the peer's unexpected-data assertion. This sensitivity check is separate from the registered mutation suite.

The host must support both loopback families and return two pending nonblocking connects. The [simulated constructor](../../mssql/fault/parallel_open_tests.blood) covers immediate success, which legitimately ends launch early. Connecting has a three-second budget and the query has two seconds. Each server worker uses one eight-second limit for its nonblocking waits and joins before the next call. Exact deadline and cancellation interleavings use the simulated tests above.

This exercises the host TCP stack with a scripted TLS and TDS peer. It leaves external DNS, independent subnets, SQL Server authentication and availability-group failover to separate environment tests.

```sh
BLOOD_NO_VERDICT_CACHE=1 blood test mssql/peer/dual_stack_tests.blood mssql/peer/redirect_tests.blood --engine native --guard --db "$DIAL_DB" --frozen
```

## One refused address and a live SQL Server

L46 holds a connected TCP pair open throughout the dial. Its client port has an owner and no listener. A fixture resolver returns two spellings of the same IPv6 address followed by the local SQL Server address. The network layer maps only the first logical target to the held client port and passes both dial attempts to the kernel. A refusal may occur immediately or during poll. The second target is the unmodified SQL Server listener. Record every acquired descriptor and each close, check that only the winning descriptor remains after login and verify that it is also closed after the query. Never send a credential on the first connection. This is a real loopback TCP failure and real encrypted SQL login with a controlled resolver and port mapping. It does not establish failover between availability-group replicas.
