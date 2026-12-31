# Lossless column streaming

A single Unicode scalar can straddle two rows of a native SQL
Server document. A per-row Unicode decoder cannot recover that character.
SQL NULL, row boundaries and result boundaries are semantically meaningful
for general queries. Joining arbitrary rows by default would change them.

## Contract

* Choose `Conn.stream_raw` or `Tx.stream_raw` before sending a batch or a
  parameterized statement. Each call accepts a single result set with one
  text, binary or native JSON column. Each non-NULL row contributes its original bytes.
  Empty values and zero-row sets are valid. No separators, conversions or
  extra byte-order marks are added. For SQL Server FOR JSON and non-TYPE FOR XML, decode the
  combined UTF-16LE payload or preserve decoder state across fragments.
  Native JSON (F4) uses UTF-8 when `Conn.utf8_enabled()` is true and
  UTF-16LE otherwise. [L78](../../tests/live/document_tests.blood) checks
  both encodings against independent byte strings.
* The caller owns the sink. The callback receives an owned `Vec<u8>` for
  each delivered field. It can transfer that vector directly to its writer.
  `Continue` requests the next field. `Drain` stops delivery and reports the
  accepted prefix length after the remaining protocol is validated. No
  claims about the shape of the discarded suffix follow from this count.
  `Cancel` requests interruption. Writes remain provisional until the
  database and driver finish. Roll back or discard external output on any
  failure. The driver never closes the sink.
* During delivery, an incompatible shape, a NULL or a second set stops delivery. Continue
  draining the response before reporting a completed shape error. A server,
  transport or validation failure during that drain takes precedence.
  User cancellation goes through normal ATTENTION recovery. A thrown sink
  error propagates unchanged and retires the unfinished connection. The
  transaction owner retains the same rollback and reentry rules.
* The 16 MiB token limit still applies, including PLP framing. One complete
  row is buffered. The larger response has independent byte, row and
  cell budgets. The transport does not read ahead of a running visitor.

## Components and review

The TDS constructor selects a query-local payload policy before any input
arrives. The existing metadata parser validates names, lengths, flags and
collations. Preserve that original metadata for the caller. Only the private
row reader descriptor is projected onto its binary equivalent. Short and
MAX fields retain their original widths. TEXT and NTEXT use the IMAGE
envelope with its pointer and timestamp. Binary, rowversion and IMAGE
keep their existing readers. No UTF-16 or code-page decoder sees projected
bytes. Projection occurs once per eligible set, including while draining.
The packet scanner, NULL bitmap, PLP chunk checks, budgets and final DONE
checks stay shared. An unrequested projection must be unreachable from
ordinary streams, procedure outputs or buffered queries.

The client owns cardinality, callback sequencing and the byte total.
Use the same request, deadline, cursor, attention and release functions
as typed streaming. Do not expose a connection or a decoder to a callback.
Reject arbitrary reinterpretation of numbers, variants and CLR values.
Do not infer a document from a column label or a packet size.

## Evidence required

1. Check the descriptor transformation for all eligible type families and
   each length class. Establish frame and payload identity, including
   omitted NULLs, zero lengths and legacy pointers. Prove successful
   accounting cannot overflow under the stream byte limit.
2. Enumerate fragment cuts for split-surrogate values, known and unknown
   PLP totals and malformed lengths. Check original metadata, exact bytes,
   idempotent drain, interruption, ordering and strict ordinary decoding.
3. Exercise writer failures, cancellation, timeout, empty sets, extra
   columns, NULLs, additional sets and late server errors. Confirm the
   original connection is either synchronized or retired on every exit.
4. Force a surrogate split across real JSON and XML rows. Compare the
   complete output byte-for-byte, check the split actually occurred, and
   reuse the same SQL Server session for an independent read.
5. The proof inventory distinguishes the compiled projection, model
   reasoning, bounded fixture checks and live observations. Keep unproved
   scanner, callback and lifecycle compositions open.
