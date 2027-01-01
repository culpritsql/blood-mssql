# Statement count ownership

The [count extractor](../../mssql/connection/conn.blood) consumes a completed query. It transfers the count vector only when there are no row sets. A row set with zero rows still causes a shape error. This distinction matters after a command has executed, when a retry can repeat its changes.

## Direct compiled check

The [four direct goals](../../verification/llvm/mssql.statement_counts.saw) cross success and failure with a present count buffer or a null empty descriptor. Vector lengths are unsigned values below 2⁴⁸. The final eight bytes of the input record, including return status, are arbitrary and preserved. All three source descriptors clear on either exit.

* Success preserves the count pointer, length and capacity exactly. The backing storage is read-only and no payload bytes are initialized for the transfer. The code must work without inspecting any count, even when the descriptor has nonzero capacity. Owned capacity ranges from the length through 2⁴⁸ minus one. For static storage its capacity field is zero.
* With any positive set count, the error is Shape with the complete static text `unexpected row sets`, Result stage, Completed outcome and neither a server nor cleanup diagnostic. The count descriptor has zero capacity on this direct failure path.

Both outcomes allow arbitrary static message and set descriptors. Their capacity fields are zero, so the real drop functions can return without touching heap storage. Arbitrary address words in these descriptors test the absence of payload reads. They do not establish that each descriptor is constructible through a public API.

The two checked counterexamples swap the returned count length and capacity or leave a stale count length in the consumed owner. The [pooled execution fixture](../../mssql/fault/pool_session_tests.blood) separately exercises counts and a completed shape failure over a scripted connection.

## Disposal across heap-backed results

The runner performs six additional [continuation checks](../../verification/continuation/mssql.statement_counts.cfg). These separate the vector transfers from effects on heap storage. Each region uses actual compiled blocks. The runner reverses the four inserted unconditional block boundaries and compares the canonical module with the original. It also checks the loaded owner, call targets, declarations, multiplicities, operands, branch destinations and stack lifetimes against the reviewed control flow.

1. The message destructor receives the descriptor at byte 48. The first region clears exactly those three words and records whether the set length is zero, for every set length below 2⁴⁸.
2. The set destructor receives the descriptor at byte zero. The second region clears exactly that descriptor, preserves the other words and returns the saved decision for either value of the bit.
3. On rejection the capacity region returns the count descriptor address, the original capacity and the exact zero-capacity test. Only positive capacity reaches the sized free. The caller loads the backing pointer from that descriptor and passes its integer address, the saved capacity and element width eight.
4. Both rejection paths clear the three count words, including when the count length is zero. The other words stay unchanged.
5. The error region returns the same active shape error fields as the direct check.
6. Only the successful path transfers all three count words to the active result and clears the source count header. It bypasses the free.

Each descriptor region accepts an arbitrary ten-word input image subject only to the stated set-length bound where it reads that length. The six required counterexamples change the empty test, saved decision, capacity guard, source clear, error outcome and returned descriptor order, respectively.

### Assumptions at each effect

* The three descriptors refer to valid, disjoint storage under the vector ABI. Any owned allocation covers its capacity and each initialized element is valid.
* The message and set destructors take unconditional responsibility for their own live elements and allocations. They retain no pointer into the source record and do not alter other descriptors, the saved decision or status. The runtime must dispose of each live element and release each owned allocation exactly once. The emitted row-set destructor calls `__blood_schedule_drop` with a copied descriptor when capacity is positive. Its eventual disposal can outlive the caller's descriptor.
* For a positive capacity, the loaded address denotes the original count allocation. The caller check follows its exact pointer-to-integer operand. The runtime must accept that representation and free the allocation exactly once without retaining the descriptor or accessing unrelated storage.

These obligations remain assumptions about the allocator, provenance and destructor bodies. The component checks establish call placement and the transitions around those calls. Only the direct check follows a typed count pointer through the entire function.

## Execution caller

The [execution caller](../../verification/continuation/mssql.Conn.exec.cfg) passes its original connection, SQL text, parameter slice and services to the query. A single compiled region has four goals over that call's two possible outcomes. The success arm transfers all 80 bytes of the query result to a distinct slot. It calls the count extractor with that moved slot and the caller's result address. The failure arm transfers all 208 bytes of the error and bypasses the extractor.

Two checks cover arbitrary initialized byte images. The other two retain typed pointers. A successful descriptor contains three independent read-only allocations at element widths 64, 8 and 88 bytes for sets, counts and messages. Each capacity is positive and below 2⁴⁸, with its length anywhere from zero through that capacity. Backing payloads remain uninitialized. The failed case carries the [transaction diagnostic](guarded-transactions.md) with its static string pointer. A control replaces the moved result with zeroes.

These are continuation checks. The runner requires the direct count contract and the disposal regions, verifies the query's exact declaration and call site, and checks the success-only handoff. It assumes the query returns a valid owned result or error under that ABI. It does not execute the query, traverse result data or prove the origin of heap allocations.

## Statement request and response

The [statement wrapper](../../verification/continuation/mssql.run_statement.cfg) has four returning regions and eleven checks. Its preflight requires [ordinary preparation](deadlines.md#statement-preparation). The caller check pins both callees, operation and connection borrows, result slots, service argument and success branches. The runner verifies the original graph and the reversible splits around both calls and the destructor.

1. [Preparation](../../verification/continuation/mssql.run_statement.prepare.saw) moves all 88 request bytes on success. A typed case also preserves the frame pointer and the optional output declarations, with independent vector strides of one and 64 bytes. Preparation failure publishes the complete 208-byte diagnostic and returns without execution.
2. [Response dispatch](../../verification/continuation/mssql.run_statement.response.saw) checks that the success tag alone suffices to continue. Failure publishes the diagnostic and skips projection. Both failure paths include a separate typed diagnostic with a retained static pointer.
3. [Projection](../../verification/continuation/mssql.run_statement.project.saw) transfers all 104 bytes. The two saved addresses must designate the result payload and the final 24 bytes of the transferred response. In addition to an arbitrary raw image, a second case checks the three query vector addresses and the output vector address at stride 96.
4. [Publication](../../verification/continuation/mssql.run_statement.result.saw) starts after output disposal. The query image or its typed owners must survive. The old output descriptor is uninitialized. The caller publishes exactly the first 80 bytes under a success tag and clears all 104 bytes of the local response.

The typed cases use the vector bounds described above. Their backings carry no initialized data. The independent raw cases quantify every bit, including padding. Altered assertions erase the request, change the failure tag, erase the projected response or leave the former owner nonzero.

These checks assume that preparation and execution return valid results under their declared ABI. The exact destructor site must retire only the output vector and preserve the query owners. The checks cover that call, its address and its position. The destructor body, allocator, network progress and server behavior remain outside these regions.

~~~text
blood run --frozen -- symbolic --jobs 1 --subject mssql.run_statement
~~~

## Public query borrows

Three caller checks build the same 48-byte operation used by the direct admission contracts. Each requires the [command classification](../../verification/llvm/mssql.operation_command.saw) proof and the statement wrapper above. The caller must pass the original result, connection and service slots to one synchronous statement call. The count API must pass through the checked RPC wrapper before extracting counts.

| Caller | Checks | Active operation |
| --- | ---: | --- |
| [Simple query](../../verification/continuation/mssql.Conn.simple_query.operation.saw) | 3 | Tag 0 and the SQL view |
| [Parameterized query](../../verification/continuation/mssql.Conn.query.operation.saw) | 6 | Tag 1, SQL view and values slice |
| [Notified query](../../verification/continuation/mssql.Conn.query_with_notification.operation.saw) | 9 | Tag 7 with the notification address when arguments are absent, tag 8 with both borrows when present |

Each case checks the SQL pointer and length for every inline length through 23 bytes, an external descriptor with arbitrary 64-bit length and a clear storage bit, or a null empty descriptor. A nonempty string starts on a UTF-8 scalar boundary. The external fixture supplies only that first byte. The suffix stays outside the proof.

The ordinary RPC accepts a live argument address at any length through 2⁶³ − 1 under the owner's checked signed-length assumption. A notified RPC takes every length below the all-ones sentinel. Both also cover an empty slice with a null pointer. The sentinel case leaves the input pointer uninitialized and checks only active batch fields. Even a present, empty slice must produce an RPC. No value or notification payload is initialized for these checks.

Controls change each operation tag. Separate tests replace argument addresses, the signed-length condition, the host or result slot and the final handoff. The proof checks descriptor construction and identity. Well-formed strings, live backing ranges through the synchronous call and ownership of the returned value are caller and callee obligations. These regions do not interpret SQL or exercise a server.

## Named procedures

The [procedure wrapper](../../verification/continuation/mssql.Conn.call.cfg) borrows the name and argument list to build tag 2. Six [operation checks](../../verification/continuation/mssql.Conn.call.operation.saw) cross the three text layouts above with either a live slice of any nonnegative signed length or a null empty slice. The values have type `tds.ProcedureParam`. Their elements remain uninitialized. A control expects the ordinary RPC tag.

Four [preparation checks](../../verification/continuation/mssql.Conn.call.prepare.saw) apply the same 88-byte request and 208-byte diagnostic obligations as the statement wrapper. A control forbids execution after successful preparation. The checked caller forwards its own result address directly to `execute_request` on that branch. Output parameters therefore stay in the returned procedure result. Execution, server replies and final disposal by the caller remain external.

## Reproduce the checks

Run from the tools directory.

~~~text
blood run --frozen -- symbolic --jobs 1 --subject mssql.Conn.exec --subject mssql.Conn.simple_query --subject mssql.Conn.query_with_notification --subject mssql.Conn.call
~~~
