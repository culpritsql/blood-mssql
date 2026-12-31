# Scoped prepared statements

[Request encoding](../../tds/requests/prepared.blood) · [Connection lifetime](../../mssql/connection/prepared.blood) · [Shared pin](../../mssql/connection/tx_scope.blood)

A callback-scoped `Prepared` handle reuses a server-side statement with different parameter values. Connection-local identifiers and statement caches must never outlive the session that created them.

```blood
let last = c.prepare<tds.QueryResult>("SELECT @P1 AS sample", [.Int], |p: mssql.Prepared| -> tds.QueryResult {
    let _ = p.query([.Int(17)])?
    p.query([.Int(42)])?
})?
```

The same callback works with `tx.prepare`. Each execution uses the current transaction descriptor and follows ordinary result, cancellation and authorization policy. `p.exec` requires a count-only response. `p.stream` uses the ordinary typed stream visitor. A failed local bind sends no execution RPC.

## Protocol and ownership

1. Validate parameter types, feature permissions and SQL before transmission. The signature owns wire types and ordinals. Text and binary declarations use MAX so a later execution can send a longer value. Inferred VARCHAR uses the current database code page. Execution never changes that signature.
2. Use RPC ID 11 for `sp_prepare` with a by-reference INT handle, declarations and unchanged SQL. Omit the optional flags. On SQL Server 17.0.5075.4 a probe supplying 0 failed with error 214. A valid reply can include metadata without rows. Require success status and exactly one positive handle at output ordinal zero.
3. `Conn.prepare` pins the connection. `Tx.prepare` also holds the outer transaction slot. Each call to `Prepared.query`, `Prepared.exec` or `Prepared.stream` checks out that same connection for RPC ID 12. Concurrent reentry fails before I/O. A binding refusal leaves the handle usable. A streaming callback owns its provisional values.
4. Both normal and exceptional exits return the slot and attempt RPC ID 15 under the cleanup deadline. A lost prepare reply could hide a server allocation. An unconfirmed release could leave a live handle. Retire the physical session on either uncertainty. Preserve the prior callback error on a second failure. A released handle cannot escape the owner.

The [pin](../../mssql/connection/tx_scope.blood) holds an optional connection. A command takes the connection, releases the mutex and restores the owner on every ordinary exit. A recursive call during a stream therefore sees a vacant slot and fails locally with `StatementBusy`. During a transaction-scoped prepare the outer transaction slot is also vacant. Reentering that transaction reports the transaction's own busy error. No mutex is held across a callback or network operation.

A prepare failure after sending may conceal a live server allocation. The driver retires that connection even if ATTENTION restored protocol synchronization. An invalid completion also retires it. After acquiring the handle, both successful and failing callback exits reclaim the pin. A live connection gets one bounded unprepare attempt. An already closed connection needs no further write. Blocked cleanup, a missing acknowledgement or a bad release reply retires the connection. In particular a rollback-only transaction cannot accidentally retain an unreachable statement. A callback error takes precedence over a later release error.

## Parameter binding

The driver accepts at most 2,098 parameters. Each assembled message must fit 16 MiB including the TDS transaction header, flags, metadata and framing of each argument.

A prepared text or binary type uses MAX because the declaration has no sample value. Ordinary inferred RPC inputs may use the short form up to 8,000 encoded bytes. The [binding policy](../../tds/requests/options.blood) defaults to NVARCHAR. `Config.send_string_parameters_as_unicode = false` or JDBC `sendStringParametersAsUnicode=false` selects VARCHAR for inferred text inputs, including typed text NULLs. The session collation determines the encoding. Missing or unsupported collations and unrepresentable characters fail locally. SQL and declaration strings remain Unicode. Explicit output and table column descriptors retain their declared encodings. Native JSON and VECTOR each require their own negotiated capability.

## Verification obligations

[Codec fixtures](../../tds/requests/prepared_tests.blood) include SQL Server prepare, execution and unprepare fixtures. [Encrypted peer tests](../../mssql/fault/prepared_tests.blood) check repeated use, reentry and the transaction descriptor. [Cleanup cases](../../mssql/fault/prepared_cleanup_tests.blood) inject timeout, cancellation after each flushed RPC, invalid SQL, lost replies and callback errors. [Compile refusals](../../tests/refusals/ownership.blood) check lexical ownership.

[L76](../../tests/live/prepared_tests.blood) binds an INT and Unicode text, rejects a type mismatch locally, streams a typed NULL, refuses reentry, and executes again before connection reuse. L77 prepares repeated INSERTs and a zero-parameter query inside a transaction, commits and verifies the sum outside that scope.

## Machine-checked boundaries

The compiled contracts check actual emitted functions and use the repository's [LLVM procedure](../../verification/llvm/README.md). Each has a changed postcondition that must fail with a witness. The following domains matter when interpreting those checks.

* [Type selection](../../verification/llvm/tds.prepared_type.saw) ranges over 27 logical tags, both payload octets, feature bits, policy and the collation option. [Signature admission](../../verification/llvm/tds.prepared_signature.saw) checks too many types before reading the backing array and the empty success. [Prepare admission](../../verification/llvm/tds.encode_prepare.saw) rejects external byte lengths above 25,165,824 before reading the text or signature. It also checks NUL rejection for every inline or external ASCII prefix of 0 through 15 bytes containing a NUL.
* [Completion](../../verification/llvm/tds.prepared_id.saw) checks missing and nonzero status and incorrect output counts below 2⁴⁸. With one output it checks zero or one result set, arbitrary row counts below 2⁴⁸, name length, ordinal, type and signed handle. [Acceptance](../../verification/llvm/tds.accept_prepared.saw) preserves the exact signature allocation, length, capacity and ID on success.
* [Execution planning](../../verification/llvm/tds.plan_execution.saw) and the [public encoder](../../verification/llvm/tds.encode_prepared.saw) reject mismatched counts before dereferencing either array. The planner also checks the empty 37-byte case. [RPC](../../verification/llvm/tds.rpc_header.saw) and [handle](../../verification/llvm/tds.prepared_header.saw) writers check the emitted bytes and unchanged surrounding storage. The [unprepare owner](../../verification/composition/tds.encode_unprepare.cfg) must request exactly 37 bytes and pass the returned pointer and lengths to the [writer](../../verification/composition/tds.encode_unprepare.finish.saw). Given fresh storage with 37 ≤ granted ≤ capacity < 2⁴⁸, it returns those same lengths and pointer, 37 used bytes, the exact message and an untouched suffix. The allocator itself is trusted.
* [Request options](../../verification/llvm/mssql.observe_request_options.saw), [VARCHAR type selection](../../verification/llvm/tds.varchar_type.saw), [VARCHAR pricing](../../verification/llvm/tds.plan_varchar.saw) and [binding](../../verification/llvm/tds.plan_bound_parameter.saw) check the relevant session fields, collation selection, typed NULLs, independent native gates and external UTF-8 byte lengths. The length proof assumes a valid string. It does not examine a backing byte or prove every legacy code page transcode.
* [Pin installation](../../verification/llvm/mssql.pin_connection.saw) and [reclamation](../../verification/llvm/mssql.release_pin.saw) cover a 960-byte owner, a quiescent slot and a retired placeholder. The underlying mutex, task scheduler and host I/O remain external. Compiler-refusal tests cover escaping or sharing a statement, accessing private fields and aliasing the parent.

The [SMT model](../../verification/smt/prepared.smt2) is handwritten. Each of its nine obligations requires a reachable guard, an unsatisfiable violation and a satisfiable mutant. `compile` and `execute` check envelope arithmetic including PLP overhead and prefix induction, assuming the [declaration bound](../../verification/smt/request.smt2) and the payload size supplied by each successful cell plan. `acquire` distinguishes unsent from possibly sent requests. `pin` and `step` establish one owner across arbitrary finite command schedules. `reentry`, `blocked`, `cleanup` and `precedence` check occupied slots, rollback-only admission, retirement on lost release and preservation of the first error. This assumes honest send outcomes, settled session transitions and callback exit by return or failure. It proves no liveness property about user code or a peer's physical resource reclamation.

The [VARCHAR fixtures](../../tds/requests/varchar_tests.blood) exercise transcoding and framing. [Production mutants](../../tools/proofs/prepared_mutants.blood) check that the corresponding assertions fail for changed IDs, zero handles, reversed binding policy, owner confusion and lost retirement. These are concrete runs. The contracts do not prove every nonempty value sequence, every reply with many metadata sets or the entire encrypted callback end to end. Database compilation and optimization remain external.
