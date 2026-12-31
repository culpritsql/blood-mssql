# Returning a connection to an idle owner

Reset session state before another caller borrows the connection.
`Conn.reset()` is a barrier on the existing authenticated,
linear owner. A successful return is the only permission to offer the
connection to a new borrower. On failure a pool must consume the handle
with `close_checked()`. The driver never retries the previous borrower’s
operation. A pool, its wait queue, open limits and shutdown remain separate.

## Protocol boundary

The MS-TDS [status field](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/ce398f9a-7d47-4ede-8f36-9dd6fc21ca43)
defines RESETCONNECTION on the first packet of a batch. It leaves isolation
and distributed transactions outside the reset. The driver admits an idle
session only, supports no distributed enlistment and chooses READ COMMITTED
explicitly. A borrower that needs a different level selects it at BEGIN.

The driver builds exactly one parameterless batch containing
`SET TRANSACTION ISOLATION LEVEL READ COMMITTED` with descriptor zero.
`tds.frame_reset_batch` accepts the encoded payload. The ordinary packet
encoder owns lengths, packet numbers and EOM. Only the first status octet
gains 0x08. No caller-supplied SQL,
credentials or transaction descriptor can enter this request. The batch
fits in the minimum supported packet. The 0x10 variant is excluded.

`tds.decode_reset` uses its own narrow response grammar on a bounded
message. It shares the ordinary diagnostic, environment and statement
completion readers. Each iteration consumes a token or fails. Accept
INFO, ERROR, database, language and collation changes, one
[reset acknowledgement](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/2b3eb7e5-d43d-4d1b-bf4d-76b9e3afc791)
and one terminal DONE. Acknowledgement is an ENVCHANGE with length three,
kind 18 and two empty values. It consumes one environment slot. A
successful reply needs exactly one. A server rejection can arrive
without one. Preserve the first validated ERROR even if a later token is
malformed. Reject rows, RPC and login tokens, descriptor or packet size
changes, duplicate acknowledgements, unexpected counts, continuation,
transaction status, ATTENTION and any bytes after final DONE. Ordinary,
streamed, login and cancellation replies keep rejecting type 18.

## Ownership and publication

* On successful authentication, capture only the negotiated database,
  language and collation in the connection. Keep this immutable baseline
  separate from the current environment. Later USE and SET commands can
  change only the latter. The baseline contains no authentication material.
* The connection must be ready with an idle transaction. Refuse an active
  transaction, rollback-only state, reentry, closed channel or cancellation
  before writing. There is no reset method on a pinned transaction or
  prepared statement. An admission refusal leaves the owner responsible
  for its existing transaction.
* Use the ordinary send path, bounded reader and absolute request deadline.
  Hold exclusive ownership until the response and TLS boundary have been
  checked. A private candidate starts with the login environment and applies
  accepted changes in order. Only a successful completion installs the
  candidate. A failed reset keeps the last published database visible on
  the retired handle. Retain the negotiated packet size and capabilities.
  A completed reply accompanied by a peer close cannot authorize reuse.
* After the write begins, any error, cancellation or deadline expiry
  retires the session. A complete server error preserves its diagnostic.
  Report a known completion even when the channel has to be closed.
  Do not interrupt a reset into an ordinary query drain. A late reply
  must never reach the next borrower. The deferred exchange owner releases
  the channel exactly once.

## Evidence and limits

The [seven SMT properties](../../verification/smt/reset.smt2) cover
admission, packet marking, the ACK envelope, the change budget, completion,
the restored environment and channel ownership. Each requires a satisfiable
starting state and a counterexample to an altered rule. The model
abstracts the socket and server.

| Compiled boundary | Checked domain |
| --- | --- |
| [Framing](../../verification/llvm/tds.frame_reset_batch.saw) and [status](../../verification/llvm/tds.mark_reset.saw) | Invalid frame sizes and message lengths. For an existing buffer with a complete header, only bit 3 of byte 1 is set. The used length, capacity, address and other bytes remain unchanged. |
| [Length](../../verification/llvm/tds.sized_payload.saw) and [acknowledgement](../../verification/llvm/tds.reset_acknowledged.saw) | Length and cursor for short and full inputs. The successful view has exactly the declared bytes. Only the exact three-byte value is an ACK. |
| [Change](../../verification/llvm/tds.reset_environment.saw) and [token](../../verification/llvm/tds.reset_token.saw) | Both ACK states, 0 through 256 prior changes, and all 16-bit DONE flags. Include a collation that fits existing capacity, its first-slot content and rejects after insertion. Database and language inputs stop before nonempty text decoding. |
| [Direct reset](../../verification/llvm/tds.decode_reset.saw) and [loop](../../verification/loops/tds.decode_reset.step.saw) | The direct checks cover oversized inputs and every prefix of DONE with or without ACK for statuses without COUNT. The loop checks initialization, progress, failure, finalization and publication in [nine regions](../../verification/loops/tds.decode_reset.cfg). The step covers all tags under its stated vector and text guards. It retains the first empty-text error and checks the ACK quota independently. |
| [Admission](../../verification/llvm/mssql.require_reset.saw), [preparation](../../verification/llvm/mssql.prepare_reset.saw) and [connection](../../verification/llvm/mssql.Conn.reset.saw) | Admission covers all seven phases and three transaction states. Both callers cover the 20 rejected pairs, preserving the cause, Bind stage and NotSent outcome before a clock or channel call. The Ready and Idle pair continues outside those refusal checks. |
| [Login snapshot](../../verification/llvm/mssql.login_environment.saw) and [private candidate](../../verification/llvm/mssql.reset_candidate.saw) | Inline and static strings, all collation bytes, the transaction, negotiated packet size and feature flags. Neither input changes. |

These checks leave proof work on allocation and growth, arbitrary text
and INFO insertion, composition over every token sequence, and the
successful network exchange under all possible task schedules. In
particular, validating the response cannot prove how the server actually
cleans its internal state.

* [Packet tests](../../tds/framing/reset_tests.blood) exercise every packet
  size, multiple packets, packet ID wrap and the message limit.
  [Reply tests](../../tds/response/fields/reset_tests.blood) enumerate all
  DONE status words both with and without ACK, both one-byte length fields
  of the ACK, every cut of a mixed reply and quota boundaries. Separate
  [stream tests](../../tds/response/stream/reset_tests.blood) reject reset
  acknowledgements in unrelated exchanges.
* [Paired TLS tests](../../mssql/fault/reset_tests.blood) compare the
  full 122-byte request with an independent fixture. They check
  cancellation before and after the write, early and late expiry,
  duplicate or missing ACK, server errors, malformed replies, extra data,
  stale acknowledgements before the first write (whole or partial TLS records),
  authenticated close and resource release. [Consumer tests](../../tests/refusals/ownership.blood)
  forbid reading the baseline and calling reset through a transaction or
  prepared statement. [Eleven source mutations](../../tools/proofs/reset_mutants.blood)
  exercise the boundaries in the codec and driver.
* [SQL Server test L84](../../tests/live/reset_tests.blood) changes the
  database, language, DATEFIRST, isolation, a temporary table and read-only
  session context. Two successful resets must clear both objects, restore
  the settings, retain the SPID and permit a new transaction. The independent
  observer checks session cleanup. Evidence is specific to the tested server.
