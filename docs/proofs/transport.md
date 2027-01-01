# Packet delivery and transaction identity

The [frame builder](../../tds/framing/packet.blood) emits full intermediate packets followed by one final packet. The [sender](../../mssql/connection/channel.blood) has a second obligation. One TLS write must stop at a TDS packet boundary even when the peer is slow or the packet spans several TLS records. An earlier client coalesced packets, and SQL Server closed the connection during live tests. The byte stream alone cannot distinguish this failure.

## Sender induction

The [arithmetic model](../../verification/smt/transfer.smt2) uses mathematical integers bounded by the unsigned 64-bit range. The input is a valid framed request with a fixed packet size. The transport caps an offer to one 16,384-byte record. At the top of a step the accepted prefix is `sent`. The current packet occupies the half-open interval from a ghost offset `start` up to `end`. The first step has an empty interval at zero. Advancing to the next packet is legal only at the previous end. The last packet may be short.

Check the initial state, the offered interval, positive progress, a blocked write, and the terminal flush. The accepted bytes always form the next contiguous prefix. A blocked or flush-only step advances no plaintext. When all bytes have been accepted there may still be pending ciphertext. Successful return needs the entire prefix and no pending write. An error after a partial write ends this reasoning by retirement. This proof assumes the [TLS stream](../../mssql/transport/transport.blood) reports accepted lengths truthfully. Progress requires advancing time and host calls that return.

Exercise the corresponding code with the [simulated encrypted pair](../../mssql/fault/flow_tests.blood). The peer checks plaintext record boundaries and reassembles the entire request independently. The [lifetime tests](../../mssql/lifetime) separately try backpressure, interruptions, stalls, failures and cleanup. The algebra establishes bounds and byte accounting, while the implementation tests cover specific schedules.

## Constructor admission

[connect_with_roots](../../verification/llvm/mssql.connect_with_roots.saw) and [connect_integrated_with_roots](../../verification/llvm/mssql.connect_integrated_with_roots.saw) use an empty supplied trust store. The system-root entry points [connect](../../verification/llvm/mssql.connect.saw) and [connect_integrated](../../verification/llvm/mssql.connect_integrated.saw) cover the same refusals before system trust lookup. The [clock check](../../tools/llvm/constructor_clock_origin.blood) follows the connect timeout through saturating conversion and addition to the constructor’s authentication gate. A mismatched mechanism fails with only the timeout and mechanism tag readable. With a matching mechanism, the constructors share the [configuration checks](../../verification/llvm/mssql.validate_config.saw) for an absent or invalid discovery instance, parallel discovery, a missing database or SQL password, and any zero or overflowing timeout. These checks cover empty and one-byte ASCII instance names, inline and external database and password descriptors, and every TCP port.

The emitted code returns a configuration error marked `NotSent` with the exact first diagnostic, including when several guards fail. For supplied roots, the trust store’s two vector descriptors are empty and both cleanup paths execute without a backing allocation to free. Service storage is unreadable. The controls change the stage or one byte of the constructor diagnostic. Successful validation, a populated trust store, dialing and TLS remain outside these paths.

An [empty trust store](../../verification/llvm/mssql.open_endpoint.saw) fails at the trust stage before DNS or dialing, with no server diagnostic or cleanup error. The proof checks the full message and runs cleanup for a fresh empty store with an IPv4 or IPv6 identity, a static or inline DNS name, or an allocated DNS name. For an allocated name it supplies a data pointer and an eight-byte-aligned capacity from 24 to below 2^48. The length stays unreadable. The uncached worker and empty slab root must survive the real runtime release path.

Separate checks bind both failure sites to the returned error, the original store, and the DNS-only name destructor. They confirm that only a positive capacity reaches the string release routine with the original pointer and capacity. The direct proof excludes dial execution, stores with retained backing storage, other allocator modes and host reclamation.

## Socket preparation

The [compiled preparation check](../../tools/llvm/continuation_socket_setup.blood) tracks the original descriptor through two borrows. Configuration receives the caller's seed and deadline. It must return success before poll registration runs. A [configuration failure](../../verification/continuation/mssql.prepare_socket.configure.saw) becomes a handshake error with no cleanup history. A [registration failure](../../verification/continuation/mssql.prepare_socket.failed.saw) keeps all 208 bytes of the primary error, including any earlier poll cleanup failure. The typed case follows two separate I/O detail pointers.

Both failures pass the descriptor once to the [checked raw close](supplied-transport.md#compiled-descriptor-handoff). Only after close does preparation publish the updated diagnostic. [Success](../../verification/continuation/mssql.prepare_socket.ready.saw) transfers the original descriptor with the full 320-byte watch, including a pointer in the poller. These proofs quantify over configuration and registration results. The separate deadline check below covers refusal before configuration performs I/O.

## TLS to PRELOGIN

The [secure_endpoint control check](../../tools/llvm/continuation_secure.blood) follows the descriptor, identity, trust store, deadline and service reference into `secure_socket`. It checks the handoff around the handshake and PRELOGIN calls for both results.

* A [handshake failure](../../verification/continuation/mssql.secure_endpoint.failed.saw) returns the whole diagnostic, including separate primary and cleanup pointers. It does not construct a channel.
* On success the caller moves the 464-byte transport into [open_channel](../../verification/llvm/mssql.open_channel.saw) and supplies that channel to PRELOGIN with the original configuration and deadline.
* A [PRELOGIN refusal](../../verification/continuation/mssql.secure_endpoint.reject.saw) preserves the cause and any I/O detail. The caller sets the PRELOGIN stage, then transfers the **updated** channel to [close_opening](../../verification/continuation/mssql.close_opening.record.saw) once.
* An [accepted PRELOGIN](../../verification/continuation/mssql.secure_endpoint.ready.saw) transfers all 576 bytes of the updated channel, the original 16-bit dialed port and the returned federated-auth flag. The typed case follows two retained buffer pointers and their extents, capacities and lengths.

The proof starts at the caller boundary. The TLS provider remains responsible for authentication. The check of PRELOGIN argument rejection below covers a separate subset of the protocol step.

## Direct channel and login checks

On ARM64 Darwin, the [channel contracts](../../tools/llvm/targets/channel_clock.blood) execute the emitted wrappers with [one arbitrary clock sample](deadlines.md) and masked cancellation. The [origin check](../../tools/llvm/channel_clock_origin.blood) follows the initial deadline into `time_left` and checks the login reader's 4,096-byte packet size. The transport service slot stays unreadable. A read that needs additional input reaches an unresolved call and cannot pass this proof.

* [configure_socket](../../verification/llvm/mssql.configure_socket.saw) returns a deadline error at the limit and after it. The check leaves the borrowed descriptor and 32-byte seed unreadable and unwritable. Neither nonblocking setup nor random generation can run on those paths.
* [send_all](../../verification/llvm/mssql.send_all.saw), [read_packet](../../verification/llvm/mssql.read_packet.saw) and [read_message](../../verification/llvm/mssql.read_message.saw) return the deadline error without reading the channel when the sample reaches or exceeds the deadline. The write covers every nonnegative signed slice length with unreadable data. [check_login_budget](../../verification/llvm/mssql.check_login_budget.saw) succeeds exactly before the deadline. At equality and later it returns a login-stage failure marked `NotSent` with neither server nor cleanup error.
* With time left, each reader rejects every size outside 512 through 32,767, a changed size within a pinned message and a change of delivery mode. It identifies the exact wire diagnostic. A malformed response header leaves the queue head and any assembled prefix intact. A message exceeding 16 MiB fails the length check even when only the header is queued.
* For a complete packet, the view covers exactly its body at every valid queue offset. At offset zero the check also compares the returned pointer with the original queue pointer plus eight. A continuation pins the size and streaming mode. An end-of-message packet clears both.
* A final packet that fits an existing assembly buffer transfers that exact allocation to the caller, including a result of exactly 16 MiB. The [shared checks](../../verification/llvm/channels.saw) compare the old prefix, appended body and unused suffix, verify the reader loses its payload descriptor and preserve the transport, scratch buffer descriptor and every queue byte, including following messages. An empty final packet also works with a fresh null buffer. [login_message](../../verification/llvm/mssql.login_message.saw) performs the same transfers and reports rejected reads at the login stage.

[integrated_login](../../verification/llvm/mssql.integrated_login.saw) and [process_challenge](../../verification/llvm/mssql.process_challenge.saw) reject at the exact deadline and later, checked separately. Neither path can read the channel, configuration or challenge contents. Both return a login-stage timeout marked `NotSent` with no server or cleanup diagnostic. The identity provider remains unresolved. The second deadline check after a provider response has a checked call site but is outside these executions.

Negative controls shift the expected body start back into the header, shorten the expected head advance, reverse the write result, change the timeout cause, accept equality or alter the login outcome. The buffered cases cover a single packet at the current cursor. Allocation on growth, waiting for more input and combinations of several queued continuation packets remain outside these direct checks.

## Rejection before sending login bytes

The [send_login](../../verification/llvm/mssql.send_login.saw) proof runs the compiled LOGIN7 encoder and checks the first failing credential, packet-size or field guard and the 131,071-byte total limit. It reuses the [encoder’s inputs](../../verification/llvm/tds.encode_login7.saw) for SQL, token and integrated authentication. Integrated admission checks the non-credential fields before the provider runs. Its later output can still be empty, exceed the credential bound or put the total over the limit. The wrapper must preserve the exact wire diagnostic at the login stage with `NotSent`.

Three other checks cover defensive branches. Ordinary admission already rejects invalid instances, malformed SQL and token credentials, and invalid login fields. The LOGIN7 and SSPI callers also cap messages at 131,071 bytes.

* [prelogin](../../verification/llvm/mssql.prelogin.saw) rejects lengths above 65,490 without reading the data. At or below that bound, a nonprintable byte in the first 23 positions selects the printable-ASCII diagnostic. The checks include inline and external storage.
* [login](../../verification/llvm/mssql.login.saw) forwards SQL and token field failures with one ASCII byte per field, including NUL, an absent or one-byte username or token, all packet sizes and either value of each requested feature.
* [send_secret](../../verification/llvm/mssql.send_secret.saw) rejects LOGIN7 and SSPI payloads above 16 MiB through the largest signed slice length with the payload unreadable.

Each proof leaves the channel and service slot unreadable. The controls change a stage, error tag or diagnostic byte. The proved paths stop before reserving a successful message or acquiring a buffer to wipe. They establish no encryption or erasure property.

## Publishing a connection or closing the opening channel

The [compiled login handoffs](../../tools/llvm/continuation_login_handoff.blood) check both ways of consuming a 584-byte opened endpoint. [Standard login](../../verification/continuation/mssql.establish.endpoint.saw) takes the federated-auth flag. [Integrated login](../../verification/continuation/mssql.establish_integrated.endpoint.saw) takes the actual 16-bit dialed port. Both transfer the same channel, clear the temporary channel copy and forward the original configuration, deadline and service reference.

The returned login outcome selects one of two transfers. The [candidate session](../../verification/continuation/mssql.establish.accepted.saw) includes all 80 bytes and a case with independent database and language allocations. The [failure](../../verification/continuation/mssql.establish.denied.saw) includes all 208 bytes and a case with an owned server message. Both paths move the post-login channel and corresponding result exactly once into `finish_open`. These checks cover the caller for either returned login result. They make no assumption that a provider or peer will respond.

The [finish_open control check](../../tools/llvm/continuation_opening_control.blood) follows both incoming login tags. An existing failure bypasses the clock and carries the [entire error](../../verification/continuation/mssql.finish_open.failed.saw), including a possible owned server message, to the close owner. A successful login calls `check_login_budget` with the original deadline. A failed budget drops the candidate session once, then sends its diagnostic and the same channel to that close owner.

Only the successful budget arm reaches [publication](../../verification/continuation/mssql.finish_open.publish.saw). It moves all 576 channel bytes, installs the 80-byte session, snapshots its database, language and collation, transfers both timeouts and the decoding policy, and initializes both retirement diagnostics to absent. A separate case follows distinct queue and scratch allocations through the move, with a consumed queue, an empty payload and cleared reader pins. The session strings are inline or static, so cloning requires no heap allocation.

[close_opening](../../verification/continuation/mssql.close_opening.cfg) calls `release_channel` with graceful shutdown disabled. It drops a previous cleanup if one exists, then [installs the reported outcome](../../verification/continuation/mssql.close_opening.record.saw) without changing the other 152 bytes of the primary error. The checks include an absent report with no initialized payload and a report owning a diagnostic buffer.

These continuation proofs quantify over the budget and release results. The [clock-conditioned budget check](../../verification/llvm/mssql.check_login_budget.saw) separately establishes the deadline comparison under its stated assumptions. Destructor calls are checked at their exact compiled sites. The host close, heap deallocation and an allocating login snapshot remain outside the verified regions.

## Session and provider identity

SQL transaction descriptors and `sql.Db` transaction IDs occupy separate domains. The server issues the descriptor and only a matching ENVCHANGE may release the pin. An ordinary SQL error can require rollback while retaining the same descriptor. The provider reserves a distinct runtime ID for each admitted BEGIN, including a failed attempt. After loss of the server session there is no pin to publish. A clean close can preserve an already confirmed operation if its caller needs no active transaction.

The [identity model](../../verification/smt/identity.smt2) checks these rules over 64-bit bit-vectors. [Direct driver comparisons](session-decisions.md) test the concrete transition functions at each equivalence class including pairs that differ only above bit 31. The [optional provider](../../upstream/README.md) uses actual nested scopes and an independently enumerated model. Runtime uniqueness assumes one Blood runtime root and no wrap of the runtime-wide 64-bit counter. The wire descriptor carries no claim of uniqueness across servers.

Neither solver input is extracted automatically from generated machine code. A passing solver transcript cannot establish compiler correctness, network delivery, or the absence of an implementation error in an untested branch.
