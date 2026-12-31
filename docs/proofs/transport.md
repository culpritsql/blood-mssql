# Packet delivery and transaction identity

The [frame builder](../../tds/framing/packet.blood) emits full intermediate packets followed by one final packet. The [sender](../../mssql/connection/channel.blood) has a second obligation. One TLS write must stop at a TDS packet boundary even when the peer is slow or the packet spans several TLS records. An earlier client coalesced packets, and SQL Server closed the connection during live tests. The byte stream alone cannot distinguish this failure.

## Sender induction

The [arithmetic model](../../verification/smt/transfer.smt2) uses mathematical integers bounded by the unsigned 64-bit range. The input is a valid framed request with a fixed packet size. The transport caps an offer to one 16,384-byte record. At the top of a step the accepted prefix is `sent`. The current packet occupies the half-open interval from a ghost offset `start` up to `end`. The first step has an empty interval at zero. Advancing to the next packet is legal only at the previous end. The last packet may be short.

Check the initial state, the offered interval, positive progress, a blocked write, and the terminal flush. The accepted bytes always form the next contiguous prefix. A blocked or flush-only step advances no plaintext. When all bytes have been accepted there may still be pending ciphertext. Successful return needs the entire prefix and no pending write. An error after a partial write ends this reasoning by retirement. This proof assumes the [TLS stream](../../mssql/transport/transport.blood) reports accepted lengths truthfully. Progress requires advancing time and host calls that return.

Exercise the corresponding code with the [simulated encrypted pair](../../mssql/fault/flow_tests.blood). The peer checks plaintext record boundaries and reassembles the entire request independently. The [lifetime tests](../../mssql/lifetime) separately try backpressure, interruptions, stalls, failures and cleanup. The algebra establishes bounds and byte accounting, while the implementation tests cover specific schedules.

## Session and provider identity

SQL transaction descriptors and `sql.Db` transaction IDs occupy separate domains. The server issues the descriptor and only a matching ENVCHANGE may release the pin. An ordinary SQL error can require rollback while retaining the same descriptor. The provider reserves a distinct runtime ID for each admitted BEGIN, including a failed attempt. After loss of the server session there is no pin to publish. A clean close can preserve an already confirmed operation if its caller needs no active transaction.

The [identity model](../../verification/smt/identity.smt2) checks these rules over 64-bit bit-vectors. [Direct driver comparisons](session-decisions.md) test the concrete transition functions at each equivalence class including pairs that differ only above bit 31. The [optional provider](../../upstream/README.md) uses actual nested scopes and an independently enumerated model. Runtime uniqueness assumes one Blood runtime root and no wrap of the runtime-wide 64-bit counter. The wire descriptor carries no claim of uniqueness across servers.

Neither solver input is extracted automatically from generated machine code. A passing solver transcript cannot establish compiler correctness, network delivery, or the absence of an implementation error in an untested branch.
