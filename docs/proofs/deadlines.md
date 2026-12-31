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
