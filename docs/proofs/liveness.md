# Checking a SQL Server connection

Local state, idle inspection and a round trip each answer a different question about a connection.

| Operation | Evidence on success | Cost |
| --- | --- | --- |
| `c.is_closed()` | A true result means the driver has already retired the handle | Local state |
| `c.check_idle()` | `.Quiet` means the nonblocking TLS read ran out of input. `.PartialRecord` means a record prefix is still buffered | Read available input without polling or issuing a TDS request |
| `c.ping()` | SQL Server completed a batch and returned exactly one integer cell containing 1 | One ordinary batch round trip |

None can predict whether the next request will complete. An owner must
still consume the connection with `close` or `close_checked` exactly once.
A TLS read can flush pending control traffic, including a reciprocal key
update. Applications never receive a socket or raw access to the stream.

## Ownership and failure policy

The [channel](../../mssql/connection/channel.blood) owns partially received
records and unconsumed packet bytes. Before each write the existing exchange
path waits up to the request deadline to finish an ambiguous record. The
nonblocking check uses the same inspection and reports the partial state
to the caller immediately. A partial input alone gives no authority to
write, discard the prefix or treat a connection as synchronized.

The [connection](../../mssql/connection/health.blood) takes the channel
only after checking the session and cancellation. The same deferred release
as an ordinary request restores a reusable channel and closes a retired one.
EOF, a TLS or network error, or unsolicited application data retires the
connection. An idle probe reports these failures with `NotSent`. A busy
transaction callback cannot reenter the pinned connection. A transaction
requiring rollback rejects both probes.

The round trip uses the same binder, transaction descriptor, request and
cleanup deadlines, ATTENTION recovery and final boundary check as a simple
query. A close notification received alongside the final DONE retires the
handle. The ping returns `EndOfStream` with outcome `Completed`, even if
the integer arrived. A well-formed reply with a different shape gives a completed
shape error. The caller can still inspect the synchronized session and
decide whether to release it. A server error, interruption or transport
failure retains the ordinary exchange's stage, outcome and diagnostic.
No probe retries a command or changes isolation.

## Evidence and bounds

* [Shape tests](../../mssql/connection/health_tests.blood) cross 972 combinations of counts, SQL types and values. Just one combination succeeds.
* [Paired TLS tests](../../mssql/fault/health_tests.blood) check quiet input, cancellation before acquisition, close, truncation, unsolicited replies, reentry through a pinned descriptor, the exact batch, server errors, late diagnostics, ATTENTION and reuse. The [boundary sweep](../../mssql/fault/boundary_tests.blood) observes every incomplete prefix of a second TLS record before the write gate processes the rest. [Busy](../../mssql/fault/tx_reentry_tests.blood) and [rollback-only](../../mssql/fault/transaction_matrix_tests.blood) probes fail without transmitting anything.
* [L83](../../tests/live/health_tests.blood) checks the session ID, active transaction depth, transaction state and clean reuse on a live server.
* The [SMT model](../../verification/smt/health.smt2) classifies buffered and socket outcomes, separates waiting from authority to write, models release of the channel and checks the cardinality guards. Each property has a nonempty domain and a mutant. It assumes the TLS results and models one arbitrary observation. It establishes no peer progress or time bound.
* The [admission contract](../../verification/llvm/mssql.Conn.check_idle.saw) proves refusal for a retired, busy or rollback-only session without reading a socket or host service. The [channel contract](../../verification/llvm/mssql.inspect_idle.saw) checks that a partial packet or unread TDS bytes cause a protocol error before either TLS read.
* The [compiled contract](../../verification/llvm/mssql.ping_reply.saw) covers the length domain of a Blood slice and the emitted 48-bit vector length ranges, all 27 SQL and 28 value tags, and every 32-bit integer payload. Only the fields justified by earlier tests are initialized. The altered contract accepts other nonzero words and must yield a counterexample.
* [Source controls](../../tools/proofs/health_mutants.blood) remove the outer count check, weaken the value comparison, lose partial input, keep a broken channel, ignore cancellation or overlook a known close. Each requires a fresh failure at the intended assertion.

The compiled shape proof covers a borrowed result, after TDS decoding. It does not prove that the TLS implementation, exchange, scheduler or server always produces a safe result. Those links still need independent proof.

## Completion of a compiled ping

The [reviewed owner](../../verification/continuation/mssql.Conn.ping.cfg)
ties five LLVM regions to one synchronous `simple_query` call. Ten
region checks and five altered postconditions cover these decisions.

* The query receives a static descriptor borrowing `SELECT 1 AS i`.
  The reviewed call names the immutable global. The [entry proof](../../verification/llvm/mssql.Conn.ping.saw)
  also checks its payload pointer, length 13, capacity zero and all
  14 bytes including the NUL terminator under the external clock assumption.
* A failed query returns its 208-byte diagnostic immediately. A successful
  query transfers its 80-byte result before the session phase is read.
  Both transfers check arbitrary byte images. Separate checks preserve a
  borrowed diagnostic pointer and three live vector pointers with
  positive capacities below 2^48 and lengths within capacity.
* All seven phases select either retirement or inspection. A retired
  connection reports `EndOfStream` even after a correct response. Only
  the other branch inspects sets. The original nonempty storage guard
  and the optimized pointer selection are checked separately. For an
  empty result the caller selects the shared aligned empty buffer.
* Inspection reads singleton prefixes using the same tag and value
  oracle as `ping_reply`, with every vector count below 2^48. A second
  check passes the empty buffer with zero sets. Success requires exactly
  one set, column, row and integer cell, SQL type INT and value 1.
  The alternative reports `Shape("unexpected ping reply")`. Both local
  errors have stage `Result`, outcome `Completed` and no server or
  cleanup diagnostic.

The [edge checks](../../tools/llvm/continuation_ping_edges.blood) require
one release of the returned owner on each successful-query path, after
its last use and before publishing the local result. They assume the
query returns a valid owned result or diagnostic, the vector storage
satisfies the emitted alignment and disjointness rules and the
destructors honor ownership. They check release sites and arguments,
leaving actual reclamation and network effects outside this proof.
The query continuation, phase and shape checks are prerequisites.
These obligations count as a continuation. The separate deadline-based
entry refusals depend on the [external clock assumption](deadlines.md).
