# Retry schedules and ownership

The [lifetime replay](../../mssql/lifetime/probe_tests.blood) checks 186 concrete transitions across 45 recorded histories. The following three inductive models cover longer schedules. Each has an initial condition and steps quantified over **every** state satisfying the invariant and every admitted input. Induction therefore covers every finite prefix, with no bound on the number of retries. Only the progress result requires a fairness condition.

The [SMT runner](../../tools/proofs/solver.blood) checks 23 obligations, 23 satisfiable domains and 22 deliberate counterexamples for the retry, ownership and parallel models, including nine groups for [login and handoff](opening-ownership.md). All three are handwritten models. Separate LLVM contracts cover individual compiled decisions, and native executions test whether actual callers follow the models on selected traces.

The compiled [read interest](../../verification/llvm/mssql.has_buffered_input.saw) follows the TLS stream down to the length of the received ciphertext. Every nonzero length counts, even before a complete record arrives. The [write interest](../../verification/llvm/mssql.has_pending_output.saw) compares the cursor with the queued length over all pairs of unsigned 64-bit values. The checks supply only those fields. They establish the driver’s decision to request progress. The production of those values by the TLS engine and the behavior of the poller remain host assumptions.

## Compiled channel boundaries

With an ordered reader cursor and length, a nonzero partial-packet size
or unread bytes must stop [response inspection](../../verification/llvm/mssql.response_boundary.saw),
[the required boundary](../../verification/llvm/mssql.require_boundary.saw),
[the idle probe](../../verification/llvm/mssql.inspect_idle.saw) and
[the pre-write wait](../../verification/llvm/mssql.wait_until_idle.saw).
The proof allows every TLS buffer length in these states. Each call returns
the wire protocol error with the exact message `unrequested bytes after response`.
With an idle reader and zero buffered input, response inspection returns
`Clean` and the required boundary succeeds. The altered claims change the
clean tag or substitute a different error kind.

[Transfer](../../verification/llvm/mssql.transfer.saw) rejects a zero packet
size with `NoProgress` for every data length. Empty data and any nonzero
packet size succeed when the TLS write cursor has reached or passed the
queue length. The negative control substitutes end of stream.

These checks use disjoint read-only inputs and expose only the specified
fields to the compiled functions. The service table and application bytes
are unreadable. The checks cover exits before I/O. Receiving a buffered
record, making a write and executing a wait require separate evidence.

## Host contracts

* A monotonic unsigned 64-bit clock can return equal samples and can jump past the deadline. The caller retains one absolute deadline for the operation. Successful, interrupted or empty waits can return late. A poll timeout bounds the requested wait only.
* A poll queue borrows registered descriptors. Closing the queue consumes the queue alone. A close attempt consumes its own handle even when it reports an error. An error leaves the underlying OS result uncertain. Retrying the raw descriptor number could close an unrelated resource after reuse. See the pinned [Poll](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/std/sys/poll.blood) and [Net](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/std/sys/net.blood) services.
* Each successful connect start supplies one uniquely owned descriptor. A failed start retains none. A failed asynchronous completion leaves its descriptor owned by the caller. The vector preserves distinct live entries and implements the documented swap-removal operation.
* The pinned [TLS adapter](https://github.com/anomalyco/blood/blob/c3b7430d145ebedb7248e0b92a86780d14c8c211/pkg/tls/io/stream.blood) consumes its descriptor on failed construction or failed handshake advance. A waiting handshake keeps ownership. Opening transfers it to one stream. Read and write return their stream on all flow results. TLS close can hide a lower-level close error.
* A host call may fail but must return for cleanup or further checkpoints to run. This includes a TLS advance that can itself perform several reads. Progress assumes the task runs and any infinite retry sequence eventually leaves each clock value. Cancellation is cooperative. There is no wall-clock bound on an unresponsive provider.

## Retrying an operation

[retry.smt2](../../verification/smt/retry.smt2) uses mathematical integers with clock samples, lengths and deadlines in the unsigned 64-bit range. Ghost counters need no machine representation. At each checkpoint the model partitions elapsed time into work and poll time, retains the original deadline, tracks a single outstanding poll episode and counts positive advances of a bounded byte prefix. A blocked or polling step never advances that prefix. An interrupted poll with a dirty event count earns no wake. A wake can be spurious and lead back to polling.

The next checkpoint admits exactly one of work or another poll while the elapsed time remains below the original budget and cancellation is absent. Cancellation wins a tie with expiry at a checkpoint. [wait_ready](../../mssql/transport/watch.blood) can return late readiness before the next [handshake](../../mssql/transport/handshake.blood) or [channel](../../mssql/connection/channel.blood) checkpoint. [wait_for_attempt](../../mssql/transport/parallel.blood) checks before returning normally. A fatal poll error exits through [io_failure](../../mssql/transport/dial.blood) directly. That path preserves an ordinary I/O error even on a late return unless cancellation is observed.

For a continuing step the pair of remaining nanoseconds and remaining same-time steps decreases lexicographically. At an equal sample the second term decreases. After a clock advance the first term decreases and the second can be arbitrarily large again. The second term counts a finite run under the progress assumption, with no fixed bound and no runtime counter. Without that assumption repeated zero-time interruptions could persist indefinitely. This proves eventual exit from the modeled retry loop, including by error. It gives no guarantee of successful delivery.

The [deadline lemmas](../../verification/smt/deadline.smt2), [compiled remaining-time contract](../../verification/llvm/mssql.remaining_ns.saw) and [sender proof](transport.md) address the arithmetic of each admitted step. This schedule proof leaves successful termination, packet boundaries and TLS byte acceptance to those separate checks and the host contracts.

## One socket and its watch

[ownership.smt2](../../verification/smt/ownership.smt2) starts at one raw descriptor, no queue, no TLS acceptance and no client handoff. The transition relation follows socket preparation, registration, pending and waiting handshakes, peer selection, transport use, publication and retirement. Each resource satisfies

```text
acquired = still owned + successful close attempts + close attempts with uncertain result
```

The descriptor starts acquired. The poller is acquired at most once. A successful TLS check precedes publication, and publication occurs at most once. The channel state abstracts subsequent login and use. The [opening tests](opening.md) check the intervening protocol separately.

Registration failure retires the queue before closing the raw socket. A failed TLS constructor or advance, abandonment of a pending handshake or rejection of an opened stream can instead spend the descriptor first. The resulting **spent** state still owns a queue but has no valid socket. The model exhibits a path there after a successful wait, refuses all three wait transitions there, and admits only queue retirement. An established [transport](../../mssql/transport/transport.blood) retires its queue before disposing the stream. Once only one resource remains in cleanup, either outcome of its release consumes the last obligation. The terminal state has no successor. This is a control-flow property. The driver has no public operation that attempts a wait on an already spent registration.

## Parallel selection and diagnostics

[parallel.smt2](../../verification/smt/parallel.smt2) uses 64-bit bit vectors. Before selection, pending and spent tokens partition the dense vector prefix. Every append below capacity creates a fresh bit. Each eligible claim consumes a live bit at an index below the current length and leaves the remaining allocation unchanged. Late and repeated events cannot revive it. The model uses a shift by 64 to describe a full mask. The [driver](../../mssql/transport/parallel.blood) only shifts by checked indices below 64.

After selection, swap removal induces a bijection between the remaining slots and the old losers, including when the winner is already last. Event processing stops. In a separate induction, the first cleanup job is the queue, followed by every loser. Each release decreases the remaining job count even on failure. Error slots saturate at the first two diagnostics, including a prior selection or deregistration error. The winner transfers only if both deadline checks and all required releases succeeded. Otherwise it too is consumed. The final count balances acquired sockets against release attempts plus at most one handoff.

Two [LLVM contracts](../../verification/llvm/README.md) check parts of this argument on the pinned build.

* [claim_attempt](../../verification/llvm/mssql.claim_attempt.saw) covers all masks, token values, canonical readiness flags and padding. See [parallel dial](parallel-dial.md) for the independent index oracle.
* [record_dial_close](../../verification/llvm/mssql.record_dial_close.saw) takes disjoint, initialized 27-word and five-word objects with valid option and result tags. Remaining payload words are opaque. It checks retention of the primary, server and previous cleanup data, and the exact I/O payload and tags when filling either vacancy. A fresh primary has stage Dial and outcome NotSent. Only when dropping a further failure after both slots are full does the contract require an inline or non-owning incoming path, represented by a nonpositive signed capacity. This excludes the allocator call. Allowing a later error to overwrite the first cleanup produces a counterexample with all three discriminants set.

## Production replays

| Native fixture | What it observes |
| --- | --- |
| [Wait schedules](../../mssql/fault/transport_schedule_tests.blood) | Per waiter, all 27 length-three words over quiet, interrupted and ready, followed by each of four terminal outcomes. Four more traces synchronize cancellation with the terminal poll. One trace alternates 257 interrupt and readiness pairs before the final poll. The 226 runs check requested intervals, admitted work, final clock, call count and typed errors. A deliberately dirty interrupted event vector exceeds the normal Poll contract. |
| [TLS and watch order](../../mssql/fault/transport_schedule_close_tests.blood) | Six early exits, each with normal releases and with both close calls reporting errors. A malformed record is readable before cutoff, at cutoff or at simultaneous expiry and cancellation. The three outcomes distinguish the next real TLS checkpoint. The trace records all waits and both release attempts, including the actual socket ID. Two further traces exercise graceful and abortive disposal of an authenticated stream. |
| [Parallel cleanup](../../mssql/fault/transport_schedule_parallel_tests.blood) | Six full races use winner indices 0, 31 and 63 and both queue close outcomes. All 64 socket closes return distinct heap-owned diagnostics. Check every launch, selection, queue retirement, loser in swap-removal order, final winner revocation and the two retained errors. |

These tests use simulated sockets and virtual time. Native sibling cancellation uses a bounded rendezvous. No database or external listener is involved. The four tests passed on Blood 0.0.27 under guard, release, AddressSanitizer and UndefinedBehaviorSanitizer. Nine temporary implementation mutations each failed at a regular assertion. They changed the wait cap, retained interrupted events, omitted the parallel checkpoint, inverted cancellation priority, omitted the TLS checkpoint, added a wait after descriptor consumption, reversed stream release order, removed the wrong winner or overwrote the first cleanup error. These source controls were run in an isolated copy.

Run the following checks from the workspace with a private compiler store in `SCHEDULE_DB`. The [SMT suite runner](../../verification/smt/README.md) checks exact ordered transcripts. The native tests need service layers excluded from the pure VM run.

```text
blood test mssql/fault/transport_schedule*_tests.blood --engine native --guard --db "$SCHEDULE_DB" --frozen
blood lint mssql/fault/transport_schedule*_tests.blood --db "$SCHEDULE_DB" --frozen
z3 -smt2 -t:3000 -T:30 verification/smt/retry.smt2
z3 -smt2 -t:3000 -T:30 verification/smt/ownership.smt2
z3 -smt2 -t:3000 -T:30 verification/smt/parallel.smt2
```

The inductions assume the stated transitions and host contracts. The replays leave other interleavings, actual kernel reclamation, clock behavior, TLS internals, allocator correctness, compiler correctness and whole-program equivalence outside the proof.
