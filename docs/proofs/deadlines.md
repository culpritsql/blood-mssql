# Deadlines at service boundaries

Three compiled continuations check the [deadline helpers](../../mssql/deadline.blood) around their calls to the clock and task services. Each result depends on the values those services return. The proof makes no assumption that a clock reading increases or that cancellation persists.

| Owner | Inputs | Proved outcomes |
| --- | --- | --- |
| [after_ms](../../verification/continuation/mssql.after_ms.cfg) | All unsigned 64-bit millisecond counts and all 64-bit clock readings | The [duration](../../verification/continuation/mssql.after_ms.duration.saw) is the lesser of the exact 84-bit product by one million and the largest unsigned 64-bit value. The [deadline](../../verification/continuation/mssql.after_ms.deadline.saw) similarly saturates the 65-bit sum of duration and clock. Both operands of the second calculation are unrestricted. |
| [time_left](../../verification/continuation/mssql.time_left.observe.saw) | Every pair of 64-bit deadline and clock values, both cancellation states | Cancellation wins even at expiry. Otherwise equality and late arrival fail with Timeout. The active branch returns exactly the positive difference. The failure check reads only the written error tag. |
| [checkpoint](../../verification/continuation/mssql.checkpoint.observe.saw) | Same domain | The caller discards the successful duration and preserves the same failure decision and error kind. The outlined return bit identifies the failed exit. The caller publishes the result through its result buffer. |

The [split check](../../tools/llvm/clock_cut.blood) inserts unconditional branches at verified instruction boundaries, checks the exact inverse of each insertion and compares the modules after identical LLVM control simplification. The [transfer checks](../../tools/llvm/continuation_clock_control.blood) require one clock sample and verify the direction and lifetime of both duration slots. The other two wrappers require cancellation immediately after the clock and pass both observations in order. The [binding checks](../../tools/llvm/continuation_clock_effects.blood) pin declarations, call counts and the isolated copy of time_left left by inlining in checkpoint. The two budget checks also require the [direct arithmetic contract](../../verification/llvm/mssql.remaining_ns.saw). Checkpoint requires the time_left continuation first.

Five LLVM goals across four regions have four altered postconditions. These change the multiplier, invert overflow selection, add one nanosecond or give expiry priority over cancellation. Independent [negative tests](../../tools/llvm/continuation_clock_tests.blood) alter the service ABI, order, count and data flow. Run the focused check from the tools directory.

~~~text
blood run --frozen -- symbolic --jobs 1 --subject mssql.after_ms --subject mssql.time_left --subject mssql.checkpoint
~~~

These are continuation checks. The host clock, cancellation implementation, task scheduling and wake-up latency stay outside the proof. Calls must return according to their ABI. No upper bound on real elapsed time follows from the arithmetic.

## Transaction budgets and command storage

The five [public transaction operations](../../mssql/connection/tx.blood) select a timeout, invoke after_ms, construct a request on the stack and dispatch control. Each compiled continuation checks the [budget and command construction](../../tools/llvm/continuation_transaction.blood) in separate LLVM regions. Only the two timeout words are initialized in the 1,016-byte connection for the load. Their 64-bit values vary independently.

| Method | Timeout | Command bytes checked |
| --- | --- | --- |
| [begin](../../verification/continuation/mssql.Conn.begin.action.saw) | Request | All 24 bytes. Every 8-bit isolation input is preserved at byte eight and every other byte is zero. |
| [commit](../../verification/continuation/mssql.Conn.commit.action.saw) | Request | First word equals one. |
| [rollback](../../verification/continuation/mssql.Conn.rollback.action.saw) | Cleanup | First word equals two. |
| [save](../../verification/continuation/mssql.Conn.save.action.saw) | Request | Tag three, pointer to the original name and its exact byte length. |
| [rollback_to](../../verification/continuation/mssql.Conn.rollback_to.action.saw) | Request | Tag four, pointer to the original name and its exact byte length. |

The marker checks cover inline lengths zero through 23, external storage with arbitrary unsigned 64-bit length and a 63-bit capacity field, and a null external pointer with zero length and capacity. For a nonempty name the leading byte cannot be a UTF-8 continuation. Only that first external byte needs readable storage under the [view contract](../../verification/llvm/sessions.saw). Full text validity, complete backing storage and access after dispatch are outside this check. Commit and rollback leave the inactive payload outside their claims.

The [wrapper checks](../../tools/llvm/continuation_transaction_control.blood) require the original connection and services, the local command address and the sampled deadline, and pass the caller's result pointer straight through. Both calls have exact declaration and identity checks. The after_ms continuation and the [direct refusal check for control](../../verification/llvm/mssql.control.saw) are prerequisites. This evidence assumes that control respects the lifetime of its borrow. It leaves network execution, server acceptance, commit outcome and later cleanup to the surrounding protocol checks.

Fourteen LLVM goals have ten altered postconditions. These swap the two timeout sources, change the isolation byte or exchange tags. The [negative tests](../../tools/llvm/continuation_transaction_tests.blood) also replace the command pointer, marker source, deadline, result pointer and services. Reproduce in the tools directory.

~~~text
blood run --frozen -- symbolic --jobs 1 --subject mssql.Conn.begin --subject mssql.Conn.commit --subject mssql.Conn.rollback --subject mssql.Conn.save --subject mssql.Conn.rollback_to
~~~

## Statement preparation

The [ordinary statement wrapper](../../verification/continuation/mssql.prepare_statement.cfg) uses the same checked deadline boundary. It reads the request timeout at byte 992, takes one sample through `after_ms` and passes its result unchanged. Its other [compiled region](../../verification/continuation/mssql.prepare_statement.policy.saw) computes the exact address of the connection's two-byte text policy at offset 1008. It checks all 65,536 raw settings through that same borrow. The caller passes that borrow, the original operation, connection and result slot to `prepare_request`.

The two controls substitute the cleanup timeout and interchange the two policy bytes. A separate address mutation fails the alias check. Tests independently distinguish the temporary pointer and integer slots and the exact result types in the ordinary and bulk callers. These are continuation checks with prerequisites on `after_ms` and the [direct refusal check](../../verification/llvm/mssql.prepare_request.saw). They stop at request preparation. The operation must remain borrowed for the synchronous call.

~~~text
blood run --frozen -- symbolic --jobs 1 --subject mssql.prepare_statement
~~~
