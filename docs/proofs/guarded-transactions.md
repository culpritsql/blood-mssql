# Transaction authority across a callback

[Conn.tx](../../mssql/connection/tx.blood) begins a transaction, gives the callback a borrowed [Tx](../../mssql/connection/tx_scope.blood), and decides how to finish the original transaction. A successful body still needs a confirmed COMMIT. A body error or refused COMMIT can leave a descriptor that must be rolled back before the caller regains the connection.

## Compiled request checks

Five [SAW contracts](../../verification/llvm/README.md) execute functions from the emitted driver and codec. They quantify over canonical tags. The operation classifier and request preparation checks leave irrelevant fields uninitialized, so consulting text, parameter vectors, isolation or savepoint names would fail.

* [operation_command](../../verification/llvm/mssql.operation_command.saw) classifies eight operations as statements. They are batch, RPC, procedure, prepare, execute, unprepare, notified batch and notified RPC. It distinguishes BEGIN, COMMIT and full ROLLBACK. SAVE and ROLLBACK TO both map to Savepoint.
* [prepare_request](../../verification/llvm/mssql.prepare_request.saw) covers all 251 forbidden combinations among seven phases, three transaction states and thirteen operations for every 64-bit deadline. The 22 permitted cases all require Ready. Idle permits eight statements and BEGIN, active permits everything except BEGIN, and rollback-only permits only full ROLLBACK. Each refusal must report Bind, NotSent, absent server and cleanup diagnostics, and the correct outer cause. Retired yields Closed, other non-ready phases yield Wire, and a forbidden Ready command yields Transaction. The descriptor, decoding policy and rest of the connection are uninitialized. Execution must return before consulting the supplied clock.
* [control](../../verification/llvm/mssql.control.saw) checks all 99 denied cases among the 105 combinations for five transaction commands. Its inputs include the complete action record, arbitrary deadline and every connection word. It must preserve the connection and return the same refusal without using any service.
* [encode_operation](../../verification/llvm/mssql.encode_operation.saw) and [encode_transaction](../../verification/llvm/tds.encode_transaction.saw) independently reject a nonzero BEGIN descriptor or a zero descriptor on any of the four other controls. Both return the Value error tag over all 64 descriptor bits.

Each check has an altered postcondition that must fail. These contracts cover dispatch and early refusals. Positive request construction, complete diagnostic payloads and physical transmission need separate evidence.

## Executing a pinned operation

The [reachability program](../../verification/llvm/reachable_mssql.blood) forwards an operation as a parameter. This preserves a standalone QueryResult instance of [with_pinned](../../mssql/connection/tx_scope.blood) that Blood otherwise inlines at literal call sites. The [binding checks](../../tools/llvm/pin_callback.blood) trace the captured error slot, forwarding call and exact compiled callback before linking. The [direct proof](../../verification/llvm/mssql.with_pinned.saw) runs the production claim, callback and deferred return without a host assumption.

Each of the transaction, prepared statement and pooled session tags has seven cases. An empty pin rejects a transaction as busy at Transaction and the other issuers as StatementBusy at Bind. The callback descriptor and services are unreadable on those paths.

The six occupied cases pair success and failure with three connection images. One supplies all 976 bytes as arbitrary words subject to the phase. The second gives the session database and language distinct borrowed storage whose bytes are uninitialized. The third adds a retained rollback message. It also checks the three channel buffers on success and the absent channel after retirement. Each live pointer and descriptor must survive.

The verification callback copies the cleanup timeout into the request timeout before checking whether the session is retired. A retired owner reports Closed at Bind with outcome NotSent through its captured error slot and returns tag 2. Other represented phases return an empty query and leave the captured error absent. Both paths restore the modified owner, preserve every other field and any prepared signature, and restore the mutex and thread state including the defer depth. Two controls lose the timeout update or substitute the driver's error tag for the callback tag.

These checks assume a quiescent slot, the normal untracked lock profile and one concrete callback. They cover normal and fallible return. They leave exceptions, arbitrary callbacks, concurrent use and validity of nested opaque data open.

## Probing a pinned transaction

The [Tx.check_idle contract](../../verification/llvm/mssql.Tx.check_idle.saw) follows a production caller with the pin helper inlined. An empty pin still rejects the probe as busy. With an owner, a non-ready phase or a Ready transaction requiring rollback must return at Bind with outcome NotSent. These refusals restore all 976 connection bytes. Separate cases preserve the three channel buffer pointers with unreadable backing storage and check the active diagnostic text.

A Ready connection with an admissible transaction, masked cancellation and no channel instead returns Closed at Receive. The channel stays absent and the remaining fields survive. Its inactive payload is unspecified after the take. Every case checks the pin mutex and the thread state. The controls change the transaction cause or remove the returned owner. No probe reaches a transport service.

## Returning a transaction pin after a command

[Tx.save](../../verification/continuation/mssql.Tx.save.cfg) and [Tx.rollback_to](../../verification/continuation/mssql.Tx.rollback_to.cfg) must forward the original marker name. [Tx.ping](../../verification/continuation/mssql.Tx.ping.cfg) and [commit_pinned](../../verification/continuation/mssql.commit_pinned.cfg) take only the owner and services. The [command profiles](../../tools/llvm/continuation_borrowed.blood) require the busy guard, both pin operations and the matching connection continuation for each caller. Each has eight regions, 19 symbolic checks and eight altered postconditions.

A refused claim publishes its own diagnostic without issuing the command or returning a pin. Otherwise the caller issues the command on the claimed connection. Its success and failure paths each return a fresh current owner exactly once to the claimed pin. The checks trace the cancellation shield around that transfer and restoration of the saved depth before publication. Each transfer covers an arbitrary 976-byte image, a retained rollback message and the three channel buffers separately. A failure moves the complete diagnostic, including the message pointer in the typed case. Success changes only the tag, leaving 215 other bytes intact.

These obligations assume that the opaque command returns. They do not model simultaneous pin use, host I/O or abrupt termination.

```sh
cd tools
blood run --frozen -- symbolic --jobs 1 --subject mssql.Tx.save --subject mssql.Tx.rollback_to \
  --subject mssql.Tx.ping --subject mssql.commit_pinned
```

## Transactions and statements on a borrowed session

The [pooled transaction](../../verification/continuation/mssql.PooledSession.tx.cfg) and [pooled prepare](../../verification/continuation/mssql.PooledSession.prepare.cfg) callers each have nine checked regions, 25 transfer checks and nine altered postconditions. These checks cover the emitted QueryResult instances. Both require the direct busy guard, claim and pin return contracts and the matching inner scope continuation.

* A failed claim returns its 208-byte diagnostic and skips the inner scope and pin return. A successful claim moves the connection to the borrower, clears the temporary and saves the returned pin pointer. The transaction receives the original isolation and callback. Prepare receives the original SQL, type slice and callback.
* On every normal exit from the inner scope the caller passes the **current** connection to the returned pin exactly once. The wrapper checks cover the cancellation mask across this call. Publication follows restoration. Success preserves the three query vector owners. Driver failure preserves the diagnostic. Callback failure changes only the tag.
* The [transfer checks](../../verification/llvm/exchanges.saw) use an arbitrary byte image, a retained rollback diagnostic and three distinct channel allocations with no readable payload. The [edge checks](../../tools/llvm/continuation_nested_edges.blood) verify the argument order and destination slots independently of the recorded wrapper.

The [transaction prepare caller](../../verification/continuation/mssql.Tx.prepare.cfg) has nine regions, 23 checks and nine controls. It takes the owner directly from the transaction and returns it to the original pin. This specialization returns unit. Both a successful callback and a callback failure publish only a tag, leaving the other 215 bytes untouched. Its prerequisite is the unit specialization of Conn.prepare.

The proof assumes the inner scope and pin operations return under their contracts. It does not execute arbitrary callbacks, concurrent use of the pin, network operations or exceptional unwinding.

~~~sh
cd tools
blood run --frozen -- symbolic --jobs 1 --subject mssql.PooledSession.tx --subject mssql.PooledSession.prepare --subject mssql.Tx.prepare
~~~

## Compiled owner restoration

The [pinning and rollback checks](opening-ownership.md) describe the retired placeholder and the branch that skips rollback. [restore_transaction](../../verification/llvm/mssql.restore_transaction.saw) starts from that placeholder and a quiescent, unlocked mutex holding a 976-byte connection. The stored session is either Retired with arbitrary transaction bits or idle in any of the seven valid phases. The placeholder has no channel or error, its four string capacities are zero and its phase is Retired. Other placeholder fields are uninitialized. The services are unreadable. The runtime lock tracking word is arbitrary, and the mutex has no registered tracking ID.

The compiled guard consumes the slot, skips implicit rollback, swaps the original connection back into the parent and closes the placeholder. The check compares all 976 returned bytes and the runtime word. An altered postcondition forcing retirement on a successful idle owner fails. This checks movement of an opaque object image. Live rollback I/O, pointer provenance, a registered lock and overlapping lock operations are outside the contract. In particular SAW 1.6 cannot directly execute the thread-local address intrinsic in the checkout and return paths.

The [rollback diagnostic accessor](../../verification/llvm/mssql.Conn.scoped_rollback_error.saw) initializes only the stored optional error in a read-only connection. Its copy must reproduce all 216 bytes, including any server message and nested cleanup cause. The domain covers both option states and the nineteen outer error tags with no grouped cleanup vector. Two more checks preserve each static text pointer and length in a rejected rollback or an invalid reply with a server error. The two altered postconditions drop the cleanup cause or the server message.

Symbolic execution covers the non-allocating retain path. The [compiled copy checks](../../tools/llvm/diagnostic_copy.blood) also inspect the emitted code for the allocating path. The accessor must copy all 216 bytes from offset 544 into the caller's result and retain that destination only when present. The checks follow the error and server options through the generated retain routines. A positive capacity or the borrowed-string tag selects a deep copy independently for the message, server and procedure. Each call to `str_clone_val` must receive that field's address, length and capacity. The emitted stores must replace the same field with the three returned words.

The [negative fixtures](../../tools/llvm/diagnostic_copy_tests.blood) redirect the source, swap retain and drop, change a branch, omit a borrowed copy or corrupt the arguments and stores. The checks assume the runtime implements the copy and returns distinct owned storage when required. The [procedure tests](../../mssql/fault/procedure_scope_tests.blood) compare owned copies after the connection closes. The [consuming close](../../verification/llvm/mssql.Conn.close_checked.saw) uses the [same error layout](../../verification/llvm/sessions.saw) with a different condition for non-allocating drops.

## Automatic rollback after owner restoration

The [rollback caller](../../verification/continuation/mssql.rollback_uncommitted.cfg) has five additional compiled regions with 15 goals and five counterexamples. These checks cover what happens before and after the synchronous rollback call. They require the direct skip and [vacant-channel abandonment](../../verification/llvm/mssql.abandon.saw) contracts and the [explicit rollback handoff](deadlines.md).

* Admission reads only the phase and transaction tags. All seven phases and all three transaction states participate. Retired suppresses the call even for arbitrary stale transaction bytes. In any other phase, Active and RollbackOnly select the same owner and service arguments for rollback.
* Both reply tags determine the exact intermediate status and next branch. The success case supplies no initialized payload. Its zero status also rules out running the temporary error destructor. The guard is checked over both legal tags.
* On failure the previous diagnostic tag alone chooses whether to drop that value. The checked slot address is byte 544 of the original connection. Both branches first stage the new failure. They converge on publication, then call abandonment on that same connection.
* Publication sets the option tag and transfers the complete active error, preserving all connection words outside the 216-byte option. The seven padding bytes after its tag are unspecified.

All three error transfers cover every initialized 208-byte image and a Transaction diagnostic with a distinct typed string address, length 32 and zero capacity. They also follow a rejected rollback and an invalid reply with a preceding server error. Both failures carry independent message, server and procedure pointers with lengths from 24 through capacity and capacities below 2⁴⁸. The invalid reply adds one of four TDS causes with a separate static detail. The [transfer checks](../../verification/llvm/exchanges.saw) track each address and descriptor through the intermediate unaligned copies. String contents and inactive fields stay unreadable.

The five altered expectations omit RollbackOnly, clear the failure status, invert the prior drop guard, erase the stored diagnostic and invert the final temporary drop guard. Separate abandonment checks start with an empty channel slot and either typed rollback error next to a grouped shutdown failure. Retiring the session clears the transaction and preserves both failures, including the group's backing pointer, length and capacity. An additional control drops the rollback option.

The runner checks both destructor sites and both service calls against the emitted caller, including arguments, branch polarity and lifetimes. It assumes rollback returns a well-formed result, a live prior diagnostic can be dropped without touching the staged failure or other state, and the connection remains valid for abandonment. The caller regions stop at that handoff. Retirement with a live channel, heap reclamation and a service that does not return remain outside this composition.

~~~sh
cd tools
blood run --frozen -- symbolic --jobs 1 --subject mssql.rollback_uncommitted --subject mssql.Conn.scoped_rollback_error \
  --subject mssql.Conn.close_checked --subject mssql.Conn.close
~~~

## The compiled transaction caller

The [direct check](../../verification/llvm/mssql.Conn.tx.saw) starts at the same emitted QueryResult instance as the continuation checks. Its [clock route](../../tools/llvm/clock_transaction.blood) requires the original connection, isolation level and services to reach BEGIN before any pin or callback access. It permits the [single host sample](deadlines.md). All six isolation levels and all request timeouts are covered on the refusal branch.

A non-ready phase or an active or failed transaction in Ready returns the BEGIN diagnostic at Bind with outcome NotSent. Only the phase, transaction status and request timeout are initialized in the read-only connection. The borrowed callback and services have no initialized bytes. All 512 arbitrary bytes of the calling thread must remain unchanged. Two controls change the transaction cause or the stage. Successful BEGIN, user code and cleanup lie outside this direct check.

The [Conn.tx wrapper](../../verification/continuation/mssql.Conn.tx.cfg) checks the emitted `QueryResult` specialization reached from `PooledSession.tx`. The [registered regions](../../tools/llvm/continuation_scope.blood) have 26 obligations and ten altered postconditions.

* A failed BEGIN copies the 208-byte diagnostic and returns tag 1 before pinning. On success the caller transfers a 1,000-byte pin and calls the visitor loaded from the closure with the original environment. The callback has an 88-byte tagged result.
* Callback success preserves the 80-byte query until COMMIT. Commit success moves it to the publication slot. Commit failure saves its own diagnostic, leaves the provisional query intact and calls the query destructor once on that slot. Callback failure reads no query and attempts no commit.
* Separate checks follow each of the three returning cleanup arms. Every arm copies the current pin to its own outgoing slot, zeros the complete intermediate slot and hands the outgoing pin to `restore_transaction`. The [edge checks](../../tools/llvm/continuation_scope_edges.blood) follow the defer counter on entry and exit, including saturation, preserving the runtime's upper word and restoring the saved low word. After release the caller publishes tag 0 with the confirmed query, tag 1 with the commit diagnostic, or tag 2 alone. In this specialization the callback error itself lives outside the returned union. The tag 2 check preserves all other bytes of the caller's result.

The [region contracts](../../verification/llvm/exchanges.saw) compare arbitrary initialized images. Separate typed cases track three independent vector owners, a diagnostic with a live message pointer, and quiescent pins containing two retained string pointers. Cleanup also covers an absent owner with uninitialized payload. These checks do not read the backing arrays. They assume disjoint, live slots and valid effect results.

The analysis checks the concrete emitted calls and their order. BEGIN, pin creation, callback behavior, COMMIT, destruction, thread storage and owner restoration remain effect boundaries. The runner requires the BEGIN, implicit rollback and pinned COMMIT continuations plus the individual pin, busy-commit and restoration checks within their own domains. The connection COMMIT continuation must finish before the pinned caller, which in turn must finish before the transaction scope. It does not extend those contracts to arbitrary I/O, prove that a destructor frees every allocation, or establish concurrent or exceptional unwinding behavior. This evidence is conditional on returning effects and covers one emitted specialization.

```sh
cd tools
blood run --frozen -- symbolic --jobs 1 --subject mssql.Conn.tx
```

## Induction over a scope

The last ten groups in [session.smt2](../../verification/smt/session.smt2) use the [session transition](session-decisions.md) for wire effects. One arbitrary nonzero 64-bit value identifies the transaction captured at entry. The invariant relates its current state to three occupancy bits. The slot holds the owner while the body can initiate a call and while restoration awaits cleanup. A visitor, COMMIT or implicit ROLLBACK checks out that owner. Restoration returns it once to the caller. A retired connection remains an owned value. The retired placeholder installed in the parent never has the original channel.

| Groups | Property checked |
| --- | --- |
| `capture`, `guard` | A timely, successful BEGIN with a live session establishes the invariant. An arbitrary admitted step preserves it and leaves exactly one holder. |
| `reentry`, `dispatch`, `visitor` | A nested checkout cannot acquire a second copy or advance the exchange. A returned visitor has settled or retired. Permissions agree with operation dispatch. Statements, savepoints and attention cleanup retain the original descriptor on any live return. A rollback-only pin cannot become committable again. |
| `confirmation`, `unwind` | COMMIT requires a committable pin. Success requires a clean, timely acknowledgment for the exact saved descriptor. A proper peer close can retire the connection after acknowledgment without changing that result. A body error bypasses COMMIT. The guard attempts rollback precisely when a live pin remains, including a rollback-only pin or a local COMMIT refusal. |
| `diagnostics`, `publication` | Primary error identity survives a secondary rollback failure. That failure retires the session. A result becomes visible once, at restoration after a confirmed COMMIT. |
| `settlement` | From body exit, at most eight non-paused transitions remain. An admitted pause preserves rank, every other step decreases it and restoration reaches zero. |

Each group checks that its domain is satisfiable, that a violation is impossible and that a deliberately altered rule admits a counterexample. Examples include losing a descriptor after ATTENTION, skipping rollback on a poisoned pin and mistaking a successful rollback for a successful body.

This is a handwritten induction. It assumes the scope guard runs, take and swap are exclusive, a visitor returns only after [exchange settlement](../../mssql/connection/exchange.blood), and the callback has relinquished its borrow on exit. Error identities are opaque nonzero labels. The progress bound excludes callback execution, transport retries and blocking services. The solver does not execute mutex internals, allocator code or arbitrary callbacks.

## Executable evidence

The [reentry replay](../../mssql/fault/tx_reentry_tests.blood) checks both automatic COMMIT and callback failure followed by ROLLBACK over simulated TLS. Each of three stream events attempts both a nested query and a rollback to a marker. Every attempt must return Transaction and NotSent. The peer must observe the original statement, a subsequent savepoint and exactly one final control on the original descriptor, with no extra traffic. Both schedules execute another statement after restoration.

[Compiler refusals](../../tests/refusals/ownership.blood) include returning the borrow, reading the private slot, replacing the parent and moving the borrow into a worker. [Fault tests](../../mssql/fault/scope_outcomes_tests.blood) exercise primary and rollback diagnostics separately. A [source mutation](../../tools/proofs/auth_mutants.blood) checks that reporting a busy owner as Closed fails the replay.

Run the scope tests with Blood 0.0.30 and a private compiler database. The [solver runner](../../verification/smt/README.md) checks the ordered proof transcript.

```text
blood test mssql/fault/tx_reentry_tests.blood --engine native --guard --frozen --db "$SESSION_DB"
z3 -smt2 -t:3000 -T:30 verification/smt/session.smt2
```
