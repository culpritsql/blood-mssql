# Named instance resolution

The driver implements the single-instance unicast exchange in Microsoft's [SQL Server Resolution Protocol, MC-SQLR revision 20.0](https://learn.microsoft.com/en-us/openspecs/windows_protocols/mc-sqlr/1ea6e25f-bff9-4364-ba21-5dc449a601b7). [SQL Browser](https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/sql-server-browser-service-database-engine-and-ssas) can supply the TCP port of a configured named instance. An explicit port avoids the UDP dependency and keeps the instance name inside the verified TLS session.

| Input | Connection behavior |
| --- | --- |
| Host alone | TCP 1433 |
| Host and positive port | Use the supplied port, including 1433 |
| Named instance and positive port | Use the supplied port and include the instance in PRELOGIN |
| Named instance without a port in a [connection string](connection-strings.md) | Resolve its TCP port with SQL Browser before TLS |
| [Typed Config](../../mssql/config.blood) with `port: mssql.DISCOVER_INSTANCE_PORT` | Require a valid named instance and use SQL Browser |
| Explicit zero in text or discovery with [MultiSubnetFailover](parallel-dial.md) | Reject during configuration |

Typed configuration retains its existing default of 1433. The named constant reserves zero for explicit programmatic discovery. [Microsoft JDBC](https://learn.microsoft.com/en-us/sql/connect/jdbc/building-the-connection-url) likewise prioritizes a supplied port. This driver also keeps the instance name for PRELOGIN on the direct path.

## Address selection and trust

The [resolver](../../mssql/browser/resolve.blood) uses one DNS result for the configured host, or the supplied IP literal. It removes duplicate socket addresses and preserves order. All candidates must pass address validation before the first datagram. IPv4 accepts first octets 1 through 223. IPv6 excludes the unspecified address and multicast, and applies the IPv4 rule to mapped destinations. Native datagram sockets retain their default disabled broadcast setting. Filtering subnet-directed broadcasts also depends on the network service and operating system, because an address alone carries no subnet mask.

The [exchange](../../mssql/browser/exchange.blood) uses a fresh nonblocking UDP socket with an ephemeral local port and one poller per attempted address. It sends a [single-instance request](https://learn.microsoft.com/en-us/openspecs/windows_protocols/mc-sqlr/c97b04b5-d80f-4d3e-9195-83bbfe246639) to [UDP 1434](https://learn.microsoft.com/en-us/openspecs/windows_protocols/mc-sqlr/f5d99036-b1b6-4b84-90a1-933aafac5a1c). There is no enumeration, broadcast, multicast or administrator request. The datagram reveals the instance name in plaintext. It contains no credentials, TDS login or user commands.

The driver ignores responses from other endpoints. A matching source address and port filter unrelated traffic but cannot authenticate a datagram. A forged matching reply could influence the TCP port. The driver uses that port only with the exact queried address. It ignores the returned server name, performs no second DNS lookup and keeps the configured TLS identity. The [opening result](../../mssql/connection/connect.blood) carries the actual TCP port to the [integrated provider](../../mssql/connection/integrated.blood). Only a verified TLS connection can proceed to PRELOGIN or authentication. A trust or login failure ends the attempt.

The [response timer](https://learn.microsoft.com/en-us/openspecs/windows_protocols/mc-sqlr/eb2f6036-e02b-4df5-9c04-e7bd64ecba15) starts after a complete send and expires after one second or at the original opening deadline, whichever comes first. Poll waits are capped at 50 ms. Interruptions and foreign replies never restart the budget. Cancellation is cooperative. Blocking DNS or a delayed host call can delay its observation.

Silence, an unreachable address, an unsupported address family, refusal, or a valid reply without TCP can advance to the next address. The [server selects ports by family](https://learn.microsoft.com/en-us/openspecs/windows_protocols/mc-sqlr/4eea5b65-a848-4deb-99ca-280ebd4e3dc8), so even a TCP refusal requires a fresh lookup at the next address. A malformed matching reply is terminal, following the [Native Client behavior](https://learn.microsoft.com/en-us/openspecs/windows_protocols/mc-sqlr/f2640a2d-3beb-464b-a443-f635842ebc3e). Discovery never falls back to TCP 1433. Both the poller and UDP socket must close successfully before dialing or trying another address. Errors preserve the primary cause and both reported cleanup failures at `.Resolve`. TCP failures report `.Dial`. Neither stage sends a user command.

## Wire checks

The [request and reply codec](../../mssql/browser/protocol.blood) uses [little-endian fields and case-insensitive strings](https://learn.microsoft.com/en-us/openspecs/windows_protocols/mc-sqlr/def8dec4-5c2b-4bfd-9531-655de3f74954). A request consists of byte 4, a portable instance name and a NUL. The driver limits names to 16 ASCII characters within the 32-byte protocol limit. Response keys and the matching instance compare by ASCII case folding. Ignored server names and metadata remain opaque bytes in the server's code page.

A [response](https://learn.microsoft.com/en-us/openspecs/windows_protocols/mc-sqlr/2e1560c9-5097-4023-9f5e-72b9ff1ec3b1) requires byte 5 and a two-byte size equal to the exact data length, up to 1,024 data bytes. The entire datagram must contain one double-semicolon-terminated record. Ordered fields identify server, instance, clustering and version. Empty fields, control bytes and DEL fail. Version allows digits and dots in at most 16 bytes.

[Transport blocks](../../mssql/browser/transports.blood) may appear in any order and at most once per protocol. TCP needs a positive decimal port through 65,535. The parser bounds [protocol parameters](https://learn.microsoft.com/en-us/openspecs/windows_protocols/mc-sqlr/e1cd15ea-429e-4004-8d6d-61a0aaea6de7) to 255 bytes and VIA information to 128 bytes. It consumes the compound Banyan VINES fields by position. Unknown protocols are refused. No non-TCP transport is used and no pipe name, device or service is looked up.

## Parser ownership and cost

The [single-instance grammar](https://learn.microsoft.com/en-us/openspecs/windows_protocols/mc-sqlr/2e1560c9-5097-4023-9f5e-72b9ff1ec3b1) admits seven transport types in any order. The [parser](../../mssql/browser/protocol.blood) borrows the entire reply. It checks control bytes once before it reads any field. A field borrows through its first semicolon and advances the supplied offset only for a length of 1 through 255. An earlier field may succeed before a later one fails. A failed record never authorizes TCP.

[Transport dispatch](../../mssql/browser/transports.blood) owns one local bit mask. It rejects a repeated tag even if the spelling changes case or another block intervenes. The server name and field storage stay inside the parser. Only the TCP port crosses into connection setup. [Release measurements](../performance.md#sql-browser-reply-parsing) cover four packet shapes including rejection.

## Named connection admission

The [compiled opening contract](../../verification/llvm/mssql.open_named_socket.saw)
rejects every invalid name in the [request grammar](../../verification/llvm/browser.saw).
It covers inline and external text, every deadline, the complete diagnostic,
the `Configure` stage, the `NotSent` outcome and both absent optional errors.
The host descriptor remains unreadable, so even parsing the target too early
would fail this proof. The [driver test](../../mssql/fault/browser_tests.blood)
exercises the same precedence at an expired deadline. Valid names continue
to address resolution outside this admission check.

## Named instance retries and TCP handoff

The [named socket graph](../../verification/continuation/mssql.open_named_socket.cfg)
checks all 50 blocks around the request, resolver, Browser exchange and TCP
effects. For a live list of fewer than 2⁴⁸ entries, each
[address step](../../verification/continuation/mssql.open_named_socket.address.saw)
advances the cursor once. Every [exchange](../../verification/continuation/mssql.open_named_socket.view.saw)
borrows the original request and receives the same absolute deadline.
The [reply](../../verification/continuation/mssql.open_named_socket.reply.saw)
yields either an error or the port for that address. The
[peer contract](../../verification/continuation/mssql.open_named_socket.peer.saw)
keeps the active IPv4 or IPv6 bytes and the IPv6 scope for all 16-bit ports.
The [connect handoff](../../verification/continuation/mssql.open_named_socket.connect.saw)
passes that peer and a present timeout. The
[result](../../verification/continuation/mssql.open_named_socket.publish.saw)
publishes the accepted TCP descriptor with that same port.

A [cleanup failure](../../verification/continuation/mssql.open_named_socket.cleanup.saw)
ends the search. A retryable Browser error or TCP refusal replaces the
previous diagnostic after its drop. If the budget expires at exhaustion,
the [last stage](../../verification/continuation/mssql.open_named_socket.final.saw)
survives. Each terminal path after resolution checks both allocations for
release. Lookup failure owns just the request. The graph checks the
capacity, base and stride at all 13 conditional releases. The
[native cases](../../mssql/fault/browser_budget_tests.blood) reverse
the order of refused TCP and unavailable Browser endpoints to check
both final stages and resource counts.

These 33 region contracts rely on valid owner layouts, the checked
callee contracts within their individual domains and the runtime behavior
of allocation, release, diagnostic destruction and TCP connect.
They do not prove a remote Browser's authenticity or eventual progress.

## Browser target selection

The [target control graph](../../verification/continuation/mssql.browser_targets.cfg)
checks the opening deadline before resolving the original host on
UDP port 1434. The [cursor proof](../../verification/continuation/mssql.browser_targets.cursor.saw)
covers every 64-bit index and length. For a live list of fewer than
2⁴⁸ entries, a [step](../../verification/continuation/mssql.browser_targets.address.saw)
copies all 32 bytes of an in-range address and advances once.
The [IP projection](../../verification/continuation/mssql.browser_targets.ip.saw)
reads only the active IPv4 or IPv6 bytes before the unicast decision.
The set receives a separate copy of the complete socket address.
A duplicate advances the input cursor without extending the result.

The [append proof](../../verification/continuation/mssql.browser_targets.commit.saw)
checks each possible byte of the selected storage after a successful
reservation. Only the next 32-byte slot changes. The count advances
once without a parallel connection limit. If any address fails
admission, the caller discards the partial list before returning
`NoAddress`. Both exits dispose of the set and release the resolver's
storage by capacity. This contract assumes DNS, set membership,
destruction and allocation follow their runtime specifications.
The [native tests](../../mssql/fault/browser_tests.blood) exercise
duplicate IPv4 and IPv6 records, more than 64 unique addresses and
a forbidden address after the last admitted target.

## Poller creation failure

The [direct watch contract](../../verification/llvm/mssql.watch_socket.saw)
follows an arbitrary borrowed 32-bit descriptor through the live poll
provider on ARM64 Darwin. It checks the provider's [original call
edges](../../tools/llvm/darwin_poll_origin.blood) and the [optimized
retry loop](../../tools/llvm/darwin_poll_sites.blood). The thread may
mask interrupts or have an empty cancellation scope. Both error
translation sites retain their checked task-slot reads. The proof
checks that the 512 runtime bytes stay unchanged.

The [host model](../../tools/llvm/darwin_poll_model.blood) returns
`-1` from each zero-argument `kqueue()` call. Each failure permits one
`__error()` lookup on the same thread. A trace checks call order,
attempt count and the last observed errno. The model supplies zero
through eight leading `EINTR` results. A positive signed 32-bit errno
other than `EINTR` can follow any such prefix. After eight retries the
final error may also be another interrupt. The compiled adapter
decides when to stop.

Three checks cover I/O classification, timeout and exhaustion on the
ninth interruption. Each requires a handshake error without a server
diagnostic or cleanup error. The failed open acquires no poller, so
registration and release stay unreachable. Controls alter the expected
number of attempts and the error detail. The model functions each have
an independent check and altered observation in `host-models.tsv`.
This source counts once under `with_modeled_poll_failure`. Kernel
behavior and successful poller creation remain outside the contract.

## Poll registration

The [watch handoff](../../verification/continuation/mssql.watch_socket.cfg)
checks that a poller opens before the descriptor is registered.
[The initialization proof](../../verification/continuation/mssql.watch_socket.ready.saw)
tracks the full poller, its embedded pointers, an empty event queue
and the readable and writable interest bits. Registration borrows the
original descriptor under token 1. A failure to open leaves no poller
for the caller to close. A registration failure moves the complete
watch into `handshake_failure` with no earlier cleanup. The
[transfer proof](../../verification/continuation/mssql.watch_socket.cleanup.saw)
checks the outgoing watch image and all 320 bytes of the cleared
temporary. Success moves the watch to the caller. The provider
operations and their platform implementations remain assumptions.

The [direct setup proof](../../verification/llvm/mssql.browser_watch.saw)
covers a borrowed negative descriptor for IPv4 and IPv6 with cancellation
masked. The live provider rejects it before changing the socket mode.
The caller retains the descriptor and task state, and receives a
resolution-stage `Other(9)` error with the empty static message and
no cleanup failure. This defensive path makes no OS call.

[Browser setup](../../verification/continuation/mssql.browser_watch.cfg)
derives a wildcard address from the selected family and binds port
zero on the same nonblocking descriptor. The
[wildcard proof](../../verification/continuation/mssql.browser_watch.wildcard.saw)
reads the compiler's IPv4 and IPv6 constants. Poll registration starts
only after a successful bind. The [status proof](../../verification/continuation/mssql.browser_watch.acquired.saw)
checks both result tags and preserves the full payload in the caller's
slot. On failure, the [stage change](../../verification/continuation/mssql.browser_watch.rejected.saw)
from handshake to resolution preserves the primary diagnostic, outcome
and cleanup details in place. The simulated bind check covers both families.

## One browser exchange

The [query control graph](../../verification/continuation/mssql.query_browser.cfg)
uses a single peer to select the UDP family, bind the socket and send
the request. A failed socket acquisition returns the classified I/O
error without a close. A failed bind or registration bypasses both
datagrams. The [watch proof](../../verification/continuation/mssql.query_browser.watch.saw)
separates the primary error and optional cleanup report before socket
release. This path assumes a local setup error without a SQL Server
diagnostic and an initially empty cleanup slot. SAW checks that the
inactive diagnostic destructors cannot run on these inputs.

Both datagrams borrow the same descriptor, watch, peer and absolute
deadline. Only a successful send admits receive. A reply can provide
any [candidate port](../../verification/continuation/mssql.query_browser.port.saw).
The parser determines which ports are valid. Every exchange with a
registered watch [transfers it once](../../verification/continuation/mssql.query_browser.retire.saw)
and clears its 320-byte temporary. The primary result and the
[poll release report](../../verification/continuation/mssql.query_browser.cleanup.saw)
reach socket close separately. The proofs cover arbitrary payload bytes
and separate fixtures with live pointers. They rely on the provider
and each called operation to return values matching its declared
contract. They do not establish OS behavior or eventual network progress.

## Socket acquisition failure

The [direct browser query](../../verification/llvm/mssql.query_browser.saw)
checks what happens when the first UDP socket request fails. It runs the
compiled family selector, live provider, POSIX adapter and error
classification for both IPv4 and IPv6. The endpoint bytes outside its
family tag and the deadline are arbitrary. The instance and request
storage are unreadable. The request length fits in a signed 64-bit
integer. The calling thread either masks interrupts or has an empty
cancellation scope. Its 512 runtime bytes and the endpoint stay intact.

On ARM64 Darwin the [socket model](../../tools/llvm/darwin_socket_model.blood)
assumes one `socket(domain, type, protocol)` returns `-1` and one
`__error()` gives access to a positive signed 32-bit errno other than
`EINTR`. The [original call edges](../../tools/llvm/darwin_socket_origin.blood)
and [both optimized loops](../../tools/llvm/darwin_socket_sites.blood)
must match before the runner binds these declarations. A private trace
records the call order, the address family (2 or 30), datagram type 2,
protocol 0 and errno. An extra or reordered call poisons the trace.
Each primitive has an independent check and altered observation in
`host-models.tsv`.

Four direct checks cover timeout and all other included errors for
each family. The caller returns an inner error, with `Timeout` for errno
60 or the classified I/O detail and an empty message. No descriptor
passes to setup, send, receive or close. Controls change the expected
socket type and error detail. This source counts once under
`with_modeled_socket_failure`. Kernel behavior, interrupted retries,
successful creation and network progress remain outside this contract.

## Datagram deadline and retry policy

The [send contract](../../verification/llvm/mssql.send_browser_request.saw)
checks every 64-bit deadline at equality and after expiry. It covers every
representable request size and a null pointer for the empty request.
The descriptor, poller, destination and payload are unreadable. The
first checkpoint must return `Timeout` before using any of them. The
Darwin ARM64 proof assumes masked cancellation and one arbitrary monotonic
clock sample. A ghost bit rejects a missing or repeated read even though
the retry loop can return to this checkpoint.

A [separate send proof](../../verification/continuation/mssql.send_browser_request.cfg)
checks the continuation after each deadline check, datagram send and retry.
[Every returned byte count](../../verification/continuation/mssql.send_browser_request.transfer.saw)
must exactly match the request length for success. Short and excessive
counts produce `NoProgress`. A send failure moves its diagnostic to the
retry owner with writable interest. Every successful retry goes back
through the original deadline. The [driver test](../../mssql/fault/browser_budget_tests.blood)
expires the budget at entry, after interruption and after backpressure.
The network service and the number of retries remain external.

The [compiled retry contract](../../verification/llvm/mssql.retry_datagram.saw)
checks all 12 I/O kinds other than `WouldBlock` on a thread with an
[empty task scope or masked interrupts](transport-schedule.md#cancellation-and-io-error-routing).
It covers every signed error code. Only `Other(EINTR)` returns to the
datagram loop. A timeout becomes `Timeout` and every other failure keeps
the full diagnostic and its original pointer. The poller, descriptor and
runtime bytes are unchanged. The two paths that drop a diagnostic admit
inline or static text. The [driver test](../../mssql/fault/browser_retry_tests.blood)
uses an allocated message and checks that only `WouldBlock` enters
the wait path, changes interest and observes an expired deadline.
The [compiled decision regions](../../verification/continuation/mssql.retry_datagram.cfg)
also cover `WouldBlock`. The [interruption test](../../verification/continuation/mssql.retry_datagram.interrupted.saw)
reads a code only for `Other`. The [blocking test](../../verification/continuation/mssql.retry_datagram.blocking.saw)
uses just the kind. Both leave the diagnostic unreadable. The wrapper
drops the error once before retrying or borrowing the socket for
`wait_ready`. It forwards the same watch, descriptor value, interest and
deadline. Every other error moves to `io_failure`. Both continuations
must pass first. The destructor implementation, poll service and
arbitrary concurrent cancellation remain external.

## Receiving a browser reply

The [direct receive proof](../../verification/llvm/mssql.receive_browser_reply.saw)
takes two nondecreasing samples from the external ARM64 Darwin clock.
The connection deadline can come first, coincide with the one-second
timer or follow it. The timer may also saturate. At or past the earlier
deadline the first checkpoint returns `Timeout` with cancellation masked.
The descriptor, poller, address and instance remain unread.

Between the two samples the driver requests 1,027 bytes on an uncached
thread with an empty slab. An [independent allocator check](../../verification/llvm/channels.saw)
verifies 1,536 writable bytes followed by a zero guard. The owner check
requires exactly one 1,544-byte charge, restores the task and slab state,
and [checks release by the same capacity](../../tools/llvm/browser_reply.blood).
Neither receive nor retry executes in these five cases.

The [receive handoff](../../verification/continuation/mssql.receive_browser_reply.cfg)
samples one start time. Its [timer contract](../../verification/continuation/mssql.receive_browser_reply.timer.saw)
checks every pair of 64-bit times against a 65-bit sum. The response
deadline is the earlier of the opening deadline and one second after
the send, with saturation at the largest timestamp. Every read,
post-read check and readable retry uses that same deadline.

The [packet transfer](../../verification/continuation/mssql.receive_browser_reply.datagram.saw)
moves either the complete datagram metadata or the I/O error. Scalar
promotion preserves the shared return slot as an aggregate so the
pointer to an allocated error message stays intact. The
[peer contract](../../verification/continuation/mssql.receive_browser_reply.peer.saw)
quantifies both families, independent addresses, ports and scopes.
It ignores padding. Other senders restart the deadline check. Only
an exact source with matching byte counts reaches the parser.

The [reservation proof](../../verification/continuation/mssql.receive_browser_reply.reserve.saw)
tracks the returned address word, length and capacity into the driver's
buffer. Each read [clears only the length](../../verification/continuation/mssql.receive_browser_reply.clear.saw).
The [count comparison](../../verification/continuation/mssql.receive_browser_reply.count.saw)
covers every 64-bit reported size and every buffer length below 2⁴⁸,
the range on the compiled length load. The [view proof](../../verification/continuation/mssql.receive_browser_reply.view.saw)
assumes valid backing storage for a nonempty payload. The parser borrows
the current bytes and original instance name before release.

Five exits have a separate capacity check. These cover expiry before
a read, expiry after a read, a failed retry, a length mismatch and a
parser return. Each [release branch](../../tools/llvm/continuation_browser_receive_release.blood)
skips zero capacity. Otherwise it frees the original base once with
the exact capacity and a one-byte stride. The allocation, receive and
free operations, arbitrary retry progress and full parser semantics
still require separate evidence.

## Release diagnostics

The [compiled discovery error contract](../../verification/llvm/mssql.discovery_failure.saw)
checks every error tag for the exchange and the release. A failed
exchange stays primary. If a valid port arrived, a release failure
becomes the sole error and prevents publication. Two further checks
track distinct pointers to unreadable diagnostic text through both
outcomes. The [driver test](../../mssql/browser/exchange_tests.blood)
uses long messages to exercise allocated storage. The contract starts
after a failed release and covers its error construction.

The [direct browser close](../../verification/llvm/mssql.close_browser.saw)
follows the same release through the live network wrapper under the
[one-call Darwin close model](supplied-transport.md#direct-socket-close-with-a-modeled-host).
All eight combinations of exchange, poller and socket outcomes preserve
the earliest error and the order of later diagnostics. Independent
checks follow allocated text pointers or whole diagnostic words. With
three errors, the two cleanup causes move to a fresh four-slot vector
with a trailing zero guard. This costs one 200-byte charge on the
uncached thread. The other paths charge nothing. A clean release also
forwards all 56 bytes of an arbitrary well-tagged reply.

The [browser close handoff](../../verification/continuation/mssql.close_browser.cfg)
pins one socket close on the original descriptor. Its
[release contract](../../verification/continuation/mssql.close_browser.release.saw)
checks all four combinations of poll and socket outcomes, including
independently allocated diagnostics. Only a clean release forwards the
original port or exchange error unchanged. With both releases failing,
the poll error is reported first. The socket fault goes to
`record_release` at the same error's cleanup field. The checked
[ownership cases](../../mssql/fault/browser_cleanup_tests.blood)
exercise that path with an earlier exchange failure, verify the cause
order and check the remaining handle count. These proofs assume that
the close operation returns. Its implementation and allocation failure
when retaining multiple diagnostics remain outside this handoff.

## Compiled parser contracts

* The [request constructor](../../verification/llvm/mssql.browser_request.saw) rejects every nonportable instance name in each of the two supported string layouts. The contract observes the configuration tag and complete 37-byte diagnostic. The [classifier](../../verification/llvm/mssql.portable_instance.saw) checks valid names separately. Successful request allocation and construction still need their own argument.
* The [keyed reader](../../verification/llvm/mssql.browser_value.saw) checks all four identity keys with an inline expected key. For each, the input ranges over a 15-byte array with a logical length of 0 through 15 and the cursor starts at zero. The check covers ASCII case, malformed keys, the value pointer and extent, and exactly how far a failed second field advances the cursor.
* The [transport parser](../../verification/llvm/mssql.browser_transports.saw) accepts a single TCP block in all eight case combinations for each five-digit spelling of 1 through 65,535. It rejects 00000 and 65536 through 99999. An end cursor with no block returns the missing-address error. The [VIA check](../../verification/llvm/mssql.check_via.saw) uses an independent byte automaton for lengths 0 through 8 and checks refusal above 123. The [Banyan VINES check](../../verification/llvm/mssql.skip_banyan_vines.saw) counts the four fields after the first item, tracking the committed offset even for malformed inputs of 0 through 10 bytes from offset zero.
* The [protocol classifier](../../verification/llvm/mssql.browser_protocol.saw) identifies the seven spellings. For each valid discriminant the [tag contract](../../verification/llvm/mssql.EnumTag_for_BrowserProtocol.saw) checks its numeric identity. [Mask insertion](../../verification/llvm/mssql.BrowserProtocols.insert.saw) checks every 64-bit initial word against an independent table of seven distinct bits. Insertion succeeds exactly when the selected bit was clear. All other bits are preserved.
* [Text validation](../../verification/llvm/mssql.browser_text.saw) checks arbitrary inputs of length 0 through 127 against the byte rule `b >= 32 && b != 127`. [Field extraction](../../verification/llvm/mssql.browser_field.saw) checks the first delimiter, returned pointer and length, cursor update and failure tags for lengths 0 through 128 with initial offset zero. The field checks include the emitted 16-byte and 32-byte searches, including overlaps between the initial blocks and the final right-aligned load. For every representable slice length, a cursor at or beyond the end must fail without reading the data or changing the cursor.
* The [identity contract](../../verification/llvm/mssql.browser_identity.saw) includes a 60-byte record with fixed field boundaries and arbitrary non-separator bytes in the values. The checks cover case folding, the first failing field, exact cursor positions and all three-byte clustered values. Two mixed-case, non-clustered records check version lengths 16 and 17 with one arbitrary non-separator character. The identity parser uses [checked pairwise sums](vector-instructions.md) in the delimiter search. These records exercise vector reads without proving every length or field layout.
* The [vector instruction contracts](vector-instructions.md) cover each compiled byte addition and table lookup in the control-byte scan. Five partitions check lengths 0–15, 16–31, 32–63, 64–95 and 96–127. Each allocation ends at the exact slice boundary. The last two partitions include a complete pair of 32-byte blocks and exercise overlapping tail reads. Longer scans can revisit the loop. [Field tests](../../mssql/browser/field_tests.blood) substitute every byte at 12 offsets, including vector boundaries. They also check 1,025 field lengths with and without a terminator, the largest unsigned cursor and each of the 896 transport insertions into the 128 possible subsets.

## Vector scans and parser progress

[Seven arithmetic checks](../../verification/smt/browser.smt2) supplement the compiled contracts. The model was checked against the [pinned byte kernels](https://github.com/anomalyco/blood/blob/v0.0.30/std/bytes/ops.blood). Its inputs range over a prefix and an unread suffix totaling at most 1,024 bytes.

* For every byte, the two nibble tables intersect exactly for C0 or DEL. In a pair of 32-lane blocks, a hit in either half survives the combined test.
* Each complete step stays inside the record and decreases the unread suffix. A right-aligned load covers the final 1 through 31 bytes. After shifting past previously read lanes, every remaining bit still refers to the same byte. For a nonzero lane mask, a binary search for the first set bit agrees with isolating the lowest bit.
* Given the first separator or the end sentinel, a successful field consumes 1 through 255 bytes and its separator. Failure preserves the cursor. Every admitted protocol consumes one distinct bit. There can be no eighth successful insertion. A malformed final block cannot publish an earlier TCP port.

The model assumes the vector operations map bytes to mask bits in order. It also assumes the parser hands it the right delimiter, protocol and block validity. It checks the resulting decisions and arithmetic. It does not execute vector instructions or establish the correspondence of the entire parser.

## Evidence

* The [envelope contract](../../verification/llvm/mssql.browser_envelope.saw) covers every representable slice length from zero through 2⁶³ − 1 and every three-byte header. It checks the response tag, length equality and size limit. Empty data can have a valid envelope and still fail record parsing.
* The [malformed response constructor](../../verification/llvm/mssql.invalid_browser_reply.saw) returns the invalid-I/O discriminator, the static storage word, length and all 27 message bytes. The [IPv4 helper](../../verification/llvm/mssql.unicast_v4.saw) selects exactly first octets 1 through 223 over the entire 32-bit input space.
* The [address contract](../../verification/llvm/mssql.browser_unicast.saw) covers every IPv4 and IPv6 value under both canonical type tags with arbitrary padding. Its oracle compares numeric ranges, including the IPv4-mapped prefix.
* The [port contract](../../verification/llvm/mssql.browser_tcp_port.saw) checks all byte strings of lengths zero through five within a readable five-byte allocation. It compares exact results and invalid I/O tags against positional decimal arithmetic. This includes every shortest valid decimal spelling. Longer leading-zero fields have finite test coverage.
* The three negative postconditions produced concrete counterexamples at the exact 1,024-byte data limit, mapped IPv4 multicast `::ffff:224.0.0.1` and port 65,535. The [LLVM proof boundary](../../verification/llvm/README.md) applies to each. These contracts do not establish the entire parser, network state machine or runtime.
* [Port tests](../../mssql/browser/port_tests.blood) exercise all 65,535 valid ports and all 1,280 single-byte substitutions in `65535`. [Protocol tests](../../mssql/browser/protocol_tests.blood) exercise every truncation of one valid record, rotated protocol orders, duplicate blocks, field bounds and mixed case.
* [Simulated datagrams](../../mssql/fault/browser_tests.blood), [deadlines](../../mssql/fault/browser_budget_tests.blood) and [ownership faults](../../mssql/fault/browser_cleanup_tests.blood) exercise both address families, false sources, unavailable endpoints, interrupted and blocked I/O, cancellation and simultaneous release failures. The [encrypted peer](../../mssql/fault/browser_open_tests.blood) checks discovery and an explicit port through integrated login and the first query. Its DNS alias, advertised server name and verified identity differ. The provider checks the selected port and original deadline.

The shared [mutation suite](../../tools/proofs/browser_mutants.blood) caught all eleven changes to the request terminator, instance check, control-byte classes, field limit and cursor, tag retention and collisions, duplicate acceptance, timeout and primary error preservation.

Nine earlier manual changes also failed their targeted tests. Six failed assertions after changing the discovery default, request terminator, instance comparison, duplicate check, response deadline or socket release handling. Removing either part of the source comparison caused unexpected connection errors. Passing the unresolved port to the integrated provider caused the scripted peer to report an incomplete exchange. These manual controls are separate from the shared mutation inventory.

[Live case L34](../../tests/live/browser_tests.blood) takes the validated port from a controlled loopback UDP responder through TLS and named PRELOGIN to a real SQL Server. It checks the unicast request, database, login, session identity and clean session state. The responder runs on an ephemeral port. The test maps that port to 1434 at the network interface. A Microsoft SQL Browser service, an availability group and a platform credential provider each require separate qualification.

Use Blood 0.0.30 with a private compiler store in `BROWSER_DB`.

```text
blood test mssql/browser mssql/configuration --engine vm --db "$BROWSER_DB" --frozen
blood test mssql/browser mssql/configuration mssql/fault/browser*_tests.blood --engine native --guard --db "$BROWSER_DB" --frozen
```
