# Statement count ownership

The [count extractor](../../mssql/connection/conn.blood) consumes a completed query. It transfers the count vector only when there are no row sets. A row set with zero rows still causes a shape error. This distinction matters after a command has executed, when a retry can repeat its changes.

## Direct compiled check

The [four direct goals](../../verification/llvm/mssql.statement_counts.saw) cross success and failure with a present count buffer or a null empty descriptor. Vector lengths are unsigned values below 2⁴⁸. The final eight bytes of the input record, including return status, are arbitrary and preserved. All three source descriptors clear on either exit.

* Success preserves the count pointer, length and capacity exactly. The backing storage is read-only and no payload bytes are initialized for the transfer. The code must work without inspecting any count, even when the descriptor has nonzero capacity. Owned capacity ranges from the length through 2⁴⁸ minus one. For static storage its capacity field is zero.
* With any positive set count, the error is Shape with the complete static text `unexpected row sets`, Result stage, Completed outcome and neither a server nor cleanup diagnostic. The count descriptor has zero capacity on this direct failure path.

Both outcomes allow arbitrary static message and set descriptors. Their capacity fields are zero, so the real drop functions can return without touching heap storage. Arbitrary address words in these descriptors test the absence of payload reads. They do not establish that each descriptor is constructible through a public API.

The two checked counterexamples swap the returned count length and capacity or leave a stale count length in the consumed owner. The [pooled execution fixture](../../mssql/fault/pool_session_tests.blood) separately exercises counts and a completed shape failure over a scripted connection. Reproduce the compiled check from the tools directory.

~~~text
blood run --frozen -- symbolic --jobs 1 --subject mssql.statement_counts
~~~
