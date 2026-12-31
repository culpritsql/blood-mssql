# Opening a session on a caller-selected TCP socket

Use the [supplied-socket constructors](../../mssql/connection/supplied.blood) to choose the network path separately from the verified SQL Server identity. A caller can dial an address through its own resolver, proxy tunnel or failover policy. Hand over the connected TCP stream before TLS or TDS begins. The driver always performs its [authenticated TLS handshake](../../mssql/transport/handshake.blood), PRELOGIN and [ordinary or integrated login](opening-extensions.md).

| Authentication | System roots | Only an explicit `tls.TrustStore` |
| --- | --- | --- |
| SQL or access token | `connect_with_stream(config, move socket)` | `connect_with_stream_roots(config, move socket, move roots)` |
| Integrated provider | `connect_integrated_with_stream(config, move socket)` | `connect_integrated_with_stream_roots(config, move socket, move roots)` |

Each constructor consumes a linear `std.os.Fd`. Use a fresh connected TCP socket from the active `std.sys.Net` service. Complete a pending nonblocking connect, remove any previous poll registration and finish any tunnel negotiation first. The descriptor must have no other owner, pending write or unread protocol bytes. A file, listener, datagram socket or already encrypted session is outside the contract. The driver cannot verify the descriptor's provenance or discover the server identity from it.

Blood 0.0.28's `std.sys.Net.connect` returns a blocking socket. A successful `connect_start` or `connect_finish` leaves a nonblocking socket. The driver accepts either initial mode and calls `set_nonblocking(fd, true)` before any TLS read or write. A mode-setting failure aborts before poll registration. Keep the same network, polling and TLS services active through the final consuming close. A successful connection retains one poller.

## Policy and ownership

* Set `config.host` to the logical server for LOGIN7. TLS verifies `certificate_name` when present and otherwise verifies the host. Integrated security receives that verified identity and `config.port`. Use the intended service port even if the TCP tunnel uses a different local port. An explicit instance is still checked during PRELOGIN.
* The caller has already selected the socket. These APIs require no DNS service, perform no TCP race and ignore `multi_subnet_failover`. They reject the SQL Browser discovery sentinel, port zero. Routing responses are surfaced to the caller. No credentials are replayed on another socket.
* The common opening deadline begins when the constructor is entered. It covers configuration validation, trust lookup, TLS, PRELOGIN and authentication. The caller budgets its own earlier dial. Timeouts and task cancellation are cooperative. Driver checks cannot interrupt a host service that has yet to return.
* The driver owns the socket on entry, including every rejection before TLS. A shielded raw close retains a separate failure in `Error.cleanup` unless an earlier release already failed. The [common TLS and login path](../../mssql/connection/connect.blood) takes over both ownership and failure handling once setup succeeds. The TLS provider owns subsequent descriptor release. Errors observable through that provider are limited by its API. A returned connection still requires `close` or `close_checked`.

## Checked cases

Six native tests exercise 23 distinct handoffs.

| Tests | Attempts | Observations |
| --- | ---: | --- |
| [Early refusal](../../mssql/fault/supplied_refusal_tests.blood) | 9 | Bad configuration, discovery mode, both provider mismatches, trust read failure, empty anchors, mode-setting refusal, expiry during trust loading and prior cancellation. Every trace injects a second error after raw close and checks the original cause, the cleanup cause, zero wire bytes, zero provider starts, no poller, one close of the transferred descriptor and no leaks. |
| [Simulated encrypted peer](../../mssql/fault/supplied_open_tests.blood) | 7 | Blocking and nonblocking input, a failed PRELOGIN, incomplete LOGIN7 reply, denial, last-check expiry and cancellation while a complete login is readable. Both dialing entry points are disabled after handoff. The peer rejects blocking TLS I/O. Successful traces check the original fd, negotiated state, first query and graceful shutdown. Every trace counts one client socket and poller release. |
| [Loopback encrypted peer](../../mssql/peer/supplied_security_tests.blood) | 7 | The logical hostname, actual TCP endpoint and verification name differ. Reject an incorrect certificate name and a CA outside the explicit store even when system trust would accept the chain. Check the integrated service identity, port, challenge, release on success or failure, access-token support and first query. The server closes after its last response, so shutdown timing is checked separately in the simulated peer. |

Six independent temporary source changes each failed a targeted native assertion. They left cancellation unmasked during socket release, permitted discovery, skipped the empty-store check, restarted the opening deadline, forced blocking mode or substituted port 1433 for the configured service port. These controls are separate from the shared mutation inventory.

These are finite traces over Blood TLS and fresh synthetic identities. They assume the Blood network and poll contracts. They do not establish TLS correctness, coverage of arbitrary service implementations, concurrent socket use or interoperability with a live proxy or SQL Server.

```text
blood test mssql/fault/supplied*_tests.blood mssql/peer/supplied_security_tests.blood --engine native --guard --db "$SOCKET_DB" --frozen
blood lint mssql --db "$SOCKET_DB" --frozen
```
