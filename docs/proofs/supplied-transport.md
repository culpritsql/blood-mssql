# Opening a session on a caller-selected TCP socket

Use the [supplied-socket constructors](../../mssql/connection/supplied.blood) to choose the network path separately from the verified SQL Server identity. A caller can dial an address through its own resolver, proxy tunnel or failover policy. Hand over the connected TCP stream before TLS or TDS begins. The driver always performs its [authenticated TLS handshake](../../mssql/transport/handshake.blood), PRELOGIN and [ordinary or integrated login](opening-extensions.md).

| Authentication | System roots | Only an explicit `tls.TrustStore` |
| --- | --- | --- |
| SQL or access token | `connect_with_stream(config, move socket)` | `connect_with_stream_roots(config, move socket, move roots)` |
| Integrated provider | `connect_integrated_with_stream(config, move socket)` | `connect_integrated_with_stream_roots(config, move socket, move roots)` |

Each constructor consumes a linear `std.os.Fd`. Use a fresh connected TCP socket from the active `std.sys.Net` service. Complete a pending nonblocking connect, remove any previous poll registration and finish any tunnel negotiation first. The descriptor must have no other owner, pending write or unread protocol bytes. A file, listener, datagram socket or already encrypted session is outside the contract. The driver cannot verify the descriptor's provenance or discover the server identity from it.

Blood 0.0.30's `std.sys.Net.connect` returns a blocking socket. A successful `connect_start` or `connect_finish` leaves a nonblocking socket. The driver accepts either initial mode and calls `set_nonblocking(fd, true)` before any TLS read or write. A mode-setting failure aborts before poll registration. Keep the same network, polling and TLS services active through the final consuming close. A successful connection retains one poller.

## Policy and ownership

* Set `config.host` to the logical server for LOGIN7. TLS verifies `certificate_name` when present and otherwise verifies the host. Integrated security receives that verified identity and `config.port`. Use the intended service port even if the TCP tunnel uses a different local port. An explicit instance is still checked during PRELOGIN.
* The caller has already selected the socket. These APIs require no DNS service, perform no TCP race and ignore `multi_subnet_failover`. They reject the SQL Browser discovery sentinel, port zero. Routing responses are surfaced to the caller. No credentials are replayed on another socket.
* The common opening deadline begins when the constructor is entered. It covers configuration validation, trust lookup, TLS, PRELOGIN and authentication. The caller budgets its own earlier dial. Timeouts and task cancellation are cooperative. Driver checks cannot interrupt a host service that has yet to return.
* The driver owns the socket on entry, including every rejection before TLS. A shielded raw close retains a separate failure in `Error.cleanup` unless an earlier release already failed. The [common TLS and login path](../../mssql/connection/connect.blood) takes over both ownership and failure handling once setup succeeds. The TLS provider owns subsequent descriptor release. Errors observable through that provider are limited by its API. A returned connection still requires `close` or `close_checked`.

## Compiled descriptor handoff

The [direct admission proof](../../verification/llvm/mssql.supplied_target.saw) runs the compiled port, authentication, configuration and deadline checks together. The solver checks SQL, token and integrated authentication separately. A coverage law proves that the same list used for execution contains exactly the permitted pairs of authentication tag and constructor flag. Each call receives its own clock sample. The configuration ranges over every positive TCP port, supported packet size, feature flag combination and positive timeout that fits in nanoseconds. Database and credential fields use the [configuration fixture](../../verification/llvm/mssql.validate_config.saw). The physical host and optional certificate name each have four one-digit decimal IPv4 octets.

With cancellation masked and the host sample strictly before the deadline, admission returns the original descriptor and the IPv4 address selected for certificate verification. The calling thread’s state stays unchanged. The [clock check](../../tools/llvm/supplied_clock_origin.blood) follows the successful validator result to the single sample and rules out a successful return through any earlier refusal. The two altered checks change the returned descriptor and reverse the certificate address choice. Each fails on the first constructor. The direct cases end before trust lookup. The failure path and effects of closing the socket are checked separately.

The [supplied_target control check](../../tools/llvm/continuation_supplied.blood) follows the original 32-bit descriptor on every arm. An [all-port check](../../verification/continuation/mssql.supplied_target.port.saw) reads only the 16-bit TCP port. Port zero builds the [discovery rejection](../../verification/continuation/mssql.supplied_target.invalid.saw) without calling endpoint admission. A positive port passes the original configuration, deadline and integrated flag to `prepare_endpoint`.

* On success the [returned pair](../../verification/continuation/mssql.supplied_target.ready.saw) contains the same descriptor and all 32 bytes of the server identity. An allocated DNS name retains its pointer, length and capacity. This path does not close the descriptor.
* On refusal the [complete diagnostic](../../verification/continuation/mssql.supplied_target.failed.saw) reaches the same close path as the port-zero error. The caller passes the original descriptor exactly once to `close_failed_socket`. The [compiled return](../../verification/continuation/mssql.supplied_target.returned.saw) publishes the 208-byte diagnostic from the mutable slot **after** close. The active-field check retains both the configuration message and the new cleanup detail pointer.

The required [raw close check](../../tools/llvm/continuation_socket.blood) verifies a single call to the live network close with the original descriptor. The defer shield covers both outcomes and restores the incoming nesting depth. The [compiled outcome](../../verification/continuation/mssql.close_failed_socket.outcome.saw) bypasses cleanup recording on success. A failure moves all 32 bytes of the I/O error, including the detail pointer, under the I/O tag. The caller passes only the cleanup field of the primary error to [record_release](../../verification/llvm/mssql.record_release.saw). Its separate contracts cover retention and growth of the cause list.

The [socket preparation return](../../verification/continuation/mssql.prepare_socket.returned.saw) covers the same post-close copy for a failed handshake with two distinct I/O details. These continuations quantify over endpoint admission and the network close result. The [independent admission check](../../verification/llvm/mssql.prepare_endpoint.saw) covers a mismatched authentication mechanism. The proof does not establish that the descriptor denotes a connected socket or that the operating system closes it.

## Direct socket close with a modeled host

The [direct contract](../../verification/llvm/mssql.close_failed_socket.saw) follows the compiled driver through `Net.Live.close`, `std.os.close`, I/O error classification and cleanup recording. It starts with a nonnegative signed descriptor, one uncached calling thread and a budget of one allocation. The driver consumes the descriptor once. Success preserves all 208 bytes of the primary error. Failure preserves the primary diagnosis and stores the reported code under `IoKind.Other` with the empty static message. A previous single cause moves ahead of the close failure into four slots, charging 200 bytes including the guard. The checks include allocated diagnostic strings and arbitrary words outside the modified field.

The [host model](../../tools/llvm/darwin_close_model.blood) applies only to ARM64 Darwin. The macOS SDK's `close(2)` manual and `usr/include/unistd.h` give the one-argument C interface. The admitted outcomes are zero on success or minus one with `EINTR` (4), `EIO` (5) or `EBADF` (9). `usr/include/sys/errno.h` defines these values and maps `errno` to `*__error()`. The successful outcome leaves the errno value arbitrary. The model assumes a returning call, stable thread storage until the read and no other effects on caller memory.

The runner checks the target layout, both declarations, descriptor guard and error-read branch. It defines only the two C declarations and one isolated trace array, then checks the exact LLVM round trip. [Independent SAW checks](../../tools/llvm/host_witnesses.blood) verify both model functions for all initial trace values. They check the observed descriptor, supplied result, errno slot address and contents, and call sequence. A repeated or out-of-order call leaves the trace in a rejected state. The driver's final trace therefore requires one `close` and exactly one `__error` read on failure, including `EINTR`. Controls change the observed descriptor and errno. The model makes no claim that the descriptor denotes a connected socket, that the kernel releases it, or that a blocked operation will return.

The direct socket proof, [handshake reporting](../../verification/llvm/mssql.ReportHandshakeClose.saw), [trust lookup refusal](../../verification/llvm/mssql.open_supplied.saw), [browser release](../../verification/llvm/mssql.close_browser.saw), [transport release](../../verification/llvm/mssql.release_transport.saw), [channel release](../../verification/llvm/mssql.release_channel.saw), [discard](../../verification/llvm/mssql.discard_channel.saw), [failed opening](../../verification/llvm/mssql.close_opening.saw), [ordinary login refusal](../../verification/llvm/mssql.establish.saw) and [public stream close](../../verification/llvm/mssql.QueryStream.close_checked.saw) contribute to `with_modeled_close`. Each isolated module checks both model functions and records its own evidence in `host-models.tsv`. Those checks do not count as driver proofs. The separate continuations retain their independent checks over both host outcomes. A direct prerequisite without host assumptions cannot use these modeled results.

## Trust selection on an owned socket

When the system trust lookup has already failed, [open_supplied](../../verification/llvm/mssql.open_supplied.saw) closes the supplied descriptor once under the same Darwin model. The IP cases expose only the address family. Inline and static DNS names also expose their capacity field. The configuration and host services remain unreadable. The [caller checks](../../tools/llvm/supplied_close.blood) follow the 208-byte diagnostic through the cancellation shield and into the result.

Three further cases supply an allocated DNS name. Its capacity is an eight-byte multiple from 24 up to, but excluding, 2⁴⁸ bytes. The [runtime checks](../../tools/llvm/metadata_address.blood) follow the exact data address and capacity into the generated string release on an uncached worker with an empty slab. The length stays unreadable. The runtime root and all 512 thread bytes remain unchanged on close success, on close failure and on a second cleanup failure.

The returned trust error retains its nested I/O message pointer. Close success keeps any earlier cleanup error. A failed close appends the reported error after the previous cause, charging exactly one 200-byte allocation when both are present. Separate word-level checks preserve every byte outside the cleanup option. The tests with prior cleanup also exercise the caller with a diagnostic richer than the current system lookup produces.

The same [direct proof](../../verification/llvm/mssql.open_supplied.saw) also covers a successful lookup with no anchors. The runner [links the compiled validator](../../tools/llvm/supplied_store.blood) after optimizing the caller, so the two result variants can leave inactive fields unreadable. The validator returns the complete static message `no trusted certificates` at the trust stage. A modeled close failure adds its own cleanup error and preserves the message.

A store with zero anchors can still own reserved space and a populated denial list. The [release checks](../../tools/llvm/trust_storage.blood) follow each allocation independently. They use 144 bytes per reserved anchor and 32 per denial, with no reads of the stored bytes. The cases with both buffers and an allocated DNS name exercise both close outcomes without charging the allocator. These checks cover an uncached worker and an empty slab. Destruction of a live anchor and establishment of the secure channel remain outside this path.

The [compiled trust match](../../verification/continuation/mssql.open_supplied.trust.saw) separates a one-byte result tag from 215 bytes of storage. The active payload starts seven bytes into that storage. An error moves the complete 208-byte diagnostic, including the case with an allocated detail inside a nested TLS error. A successful lookup moves [all 120 bytes](../../verification/continuation/mssql.open_supplied.store.saw) to the validator, including independent anchor and digest vectors and their policy.

The [empty-store error](../../verification/continuation/mssql.open_supplied.failure.saw) moves to the refusal path before the unaccepted trust store is dropped. A valid store moves to TLS. The [port check](../../verification/continuation/mssql.open_supplied.port.saw) covers every positive configured port with all other configuration fields unreadable.

The wrapper checks the lookup tag, the result of `require_roots` and both
DNS-only name drops. A rejected store reaches its destructor once. Each
failure closes the original descriptor. The [returned error](../../verification/continuation/mssql.open_supplied.returned.saw)
retains both a nested trust lookup error and an independent close error when present. Success hands the descriptor, configured port, name, accepted
store and deadline to `secure_endpoint`. The checks require prior proofs for
both continuations and the root validator. They check destructor calls and
ownership transfer without assuming the implementation of host trust lookup
or proving allocator reclamation.

## Public stream constructors

The two login methods and both sources of roots give four compiled callers.
Each requires the existing `after_ms` clock handoff. The checked wrapper
loads the connect budget once and sends the resulting deadline unchanged
through target selection, opening and the matching login helper.

The [standard](../../verification/llvm/mssql.connect_with_stream.saw)
and [integrated](../../verification/llvm/mssql.connect_integrated_with_stream.saw)
direct checks run each system-root constructor through two early refusals.
An omitted TCP port leaves the authentication field unreadable. A nonzero
port and an incompatible authentication tag leave the rest of the login
data unreadable. Both cases take one external clock sample and close the
moved nonnegative descriptor exactly once under the Darwin model above.
Each checks successful close and reported failure, the exact Configure
diagnostic, the optional cleanup cause and the unchanged thread and heap
counters. The proofs use the joint assumption and stop before root lookup.

For system roots, seven regions per caller check the descriptor and name,
[the saved identity](../../verification/continuation/mssql.connect_with_stream.name.saw)
across root lookup, early rejection, both trust outcomes and the opening result. Both trust outcomes reach `open_supplied` so that the
socket still has an owner when lookup fails. Both require the compiled
`system_roots` handoff. Its two regions and four checks move a complete
120-byte store or wrap a 40-byte TLS error as a Trust-stage failure.
Separate ownership cases preserve both trust vectors and the original I/O
detail pointer. These handoffs begin at the returned TLS result. The
[direct lookup check](#unavailable-darwin-trust-frameworks) separately
executes the TLS package on one Darwin failure path.

The [standard](../../verification/llvm/mssql.connect_with_stream_roots.saw)
and [integrated](../../verification/llvm/mssql.connect_integrated_with_stream_roots.saw)
explicit-root constructors repeat the four direct refusal cases with an
empty store, a single anchor, and a pair of anchors plus a populated denial
vector. Each DER buffer has its own pointer, symbolic length and guarded
capacity. The runner checks the diagnostic copy before destruction, the
anchor loop over the live count and each release against its own capacity.
The direct cases retain the same joint assumption, preserve an inactive
runtime root and perform no trust lookup or authentication.

For explicit roots, five regions per caller check the descriptor and name,
[the accepted trust store](../../verification/continuation/mssql.connect_with_stream_roots.anchors.saw),
early refusal and the opening result. The success case moves all 120 bytes
and keeps both vector identities. On [early failure](../../verification/continuation/mssql.connect_with_stream_roots.early.saw)
the caller copies the diagnostic before dropping the unused store and
publishes the error tag after that destructor. No system lookup is admitted.

The [standard](../../verification/continuation/mssql.connect_with_stream.channel.saw)
and [integrated](../../verification/continuation/mssql.connect_integrated_with_stream_roots.channel.saw)
cases each check the complete 544-byte opened endpoint. A second case tracks
the queue and scratch allocations, the port and the federated-authentication
flag. The login helper receives that endpoint and the original deadline.
Across the four callers, 48 checks cover 24 regions, each paired with a
changed descriptor, payload or result tag. The host clock, destructor and
TLS effects retain their existing boundaries.

## Unavailable Darwin trust frameworks

The [direct contract](../../verification/llvm/mssql.system_roots.saw)
starts at the compiled `mssql.system_roots` entry. It executes
`tls.TrustStore.system`, the live Darwin root provider, the runtime mutex
and both calls to `dlopen`. The [loader model](../../tools/llvm/darwin_loader_model.blood)
assumes both calls return null without changing application memory.
Loader-private state such as `dlerror` is outside the model. The probe
copies the bytes of each path into a private trace. It never keeps a
pointer to caller storage. The separate [model check](../../verification/llvm/handshake.saw)
uses symbolic paths, modes, mutex words and previous events. A third
call invalidates the trace. An altered nonzero return must fail.

On one stationary Darwin ARM64 thread, the runtime lock starts free with
no owner. The unwind depth is zero and lock tracking is disabled. The
lock word occupies four bytes at offset 432 and the owner word starts at
440. All other runtime and thread bytes, including the space between the
two words and the defer mask, can vary. The contract checks these effects.

* The Security and CoreFoundation framework paths arrive in that order,
  including both terminating zero bytes. Both calls pass flags 5.
* Each call observes lock state 1 and this thread's identity in the
  owner slot. Returning from the lookup restores the entire shared and
  thread-local runtime images, including both mutex words.
* The returned error reports the Trust stage and preserves the TLS I/O
  cause, code 78 and static `macos keychain` message. The diagnostic and
  cleanup slots are empty. Expecting an unlocked event or code 79 fails.

The direct source contributes once under `with_modeled_loader_failure`.
Neither call obtains a handle. The case needs no `dlclose` and cannot
reach the unmodeled `dlsym`. It makes no statement about preexisting
handles, successful loading, partial acquisition, certificate enumeration,
contention, thread migration or the operating system itself.

### Ownership of the native provider

Blood's [Darwin provider](https://github.com/anomalyco/blood/blob/c28f09053cb2fdabfd3bd6ee6aa8222ad3614309/std/sys/darwin_tls_roots.blood#L119-L144)
opens both frameworks on every lookup. It deliberately keeps successful
loads for process-wide CoreFoundation state. [Apple documents](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man3/dlopen.3.html)
that reopening an image can return the same handle with another reference.
Repeated calls can therefore retain references. That does not establish
how much memory stays resident.

If just one open succeeds, the other failure still leaves one reference.
If a required symbol is missing, both opens have already succeeded.
These cases can produce the same [unavailable result](https://github.com/anomalyco/blood/blob/c28f09053cb2fdabfd3bd6ee6aa8222ad3614309/std/sys/darwin_tls_roots.blood#L266-L276)
as two null returns. **Code 78 alone cannot establish that no handle was
acquired.** The proof observes each call directly.

Blood 0.0.30 exposes no public cleanup hook for these private handles.
[Pool.open](../../mssql/pool/pool.blood) resolves system trust once per
pool and [reuses that snapshot](../../mssql/pool/admission.blood). The
initial lookup still uses the provider. To avoid opening either framework,
supply independently managed anchors to `connect_with_roots` or
`Pool.open_with_roots`, or supply a `std.sys.TlsRoots` implementation
that does not delegate to `Live`. A PEM bundle alone does not include
the operating system's explicit distrust decisions. Applications supplying
a [DER root source](https://github.com/anomalyco/blood/blob/c28f09053cb2fdabfd3bd6ee6aa8222ad3614309/pkg/tls/trust.blood#L317-L329)
can also supply the denied certificates and CA-only policy.

On Linux the [live roots service](https://github.com/anomalyco/blood/blob/c28f09053cb2fdabfd3bd6ee6aa8222ad3614309/std/sys/tls_roots.blood#L203-L228)
reads POSIX CA files and directories. A missing bundle exercises filesystem
error handling. It cannot witness either Darwin loader call.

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
