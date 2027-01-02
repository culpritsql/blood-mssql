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

## Direct caller checks with the Darwin clock assumption

On ARM64 Darwin, the [registered driver contracts](../../tools/llvm/targets/clock.blood) execute the emitted clock wrappers through `clock_gettime_nsec_np(8)`. The [binding](../../tools/llvm/clock_binding.blood) assumes that each call returns an arbitrary 64-bit value and writes no memory. Each proof and negative control gets fresh samples. The single-read contracts need no ordering assumption. The [terminal recovery checks](#deferred-cancellation) assume nondecreasing samples and allow equality. No contract assumes accuracy or establishes the implementation of the host call, system clock or scheduler.

The [origin check](../../tools/llvm/clock_origin.blood) matches the compiler target and linked layout, exact external declaration, argument, use count and control flow after standard LLVM simplification. The host call occurs in the entry block of each direct budget helper. For the [socket owners](transport.md#resolving-and-opening-sockets), every static sample must use the original deadline. In a single-read contract where a second site or a loop could sample again, each admitted path must change a proof-local bit from unused to used exactly once. For `run_statement`, `prepare_stream` and [`Conn.query_stream`](../../tools/llvm/clock_query.blood) the runner also checks the sole forwarding call into the emitted `prepare_statement`, including both arms of the one-bit stream tag. [Transcript checks](../../tools/llvm/transcript.blood) require the exact number of named applications of the assumption for each simulation. There is no override of a driver or runtime implementation.

The two budget helpers run on one non-migrating thread. Their [task scope checks](../../tools/llvm/task_scope.blood) admit arbitrary task slots when cancellation is masked. Otherwise both 64-bit task words must be empty. The proof checks the [address law](../../verification/llvm/channels.saw) for offsets 72 and 80 within 512 bytes, retains both atomic reads and verifies the actual overflow traps. [Clock validation](../../tools/llvm/task_clock.blood) pins those two internal calls and the cancellation loop after the single host sample. A live, unmasked token remains outside these direct checks.

Each helper has independent counterexamples for the two scopes. With cancellation masked, the altered duration or treatment of equality fails. With cancellation unmasked, an inverted result tag or altered timeout code fails.

| Caller | Direct guarantees under this assumption |
| --- | --- |
| [after_ms](../../verification/llvm/mssql.after_ms.saw) | For all 64-bit durations and readings, an 85-bit reference adds the reading to the duration in nanoseconds, then clamps at the maximum 64-bit result. |
| [time_left](../../verification/llvm/mssql.time_left.saw), [checkpoint](../../verification/llvm/mssql.checkpoint.saw) | All deadlines and readings with cancellation masked or both task words empty. A deadline at or before the reading yields Timeout. Otherwise `time_left` returns the exact remaining duration and `checkpoint` succeeds. Both preserve all 512 bytes of thread state. |
| [check_cursor](../../verification/llvm/mssql.check_cursor.saw) | For all five reply kinds, 64-bit deadlines and readings with cancellation masked, success requires time left. On timeout the first server diagnostic remains byte-exact, with no secondary cause and the appropriate stage and execution status. The borrowed cursor may have no diagnostic or one with static or inline strings. No other cursor bytes are initialized. |
| [next_item and next_event](stream-client.md#expiry-before-the-first-pull) | Every initially expired deadline with cancellation masked. The typed, batch, raw and recovery callers preserve the diagnostic, stage and outcome with exactly one dynamic clock read. |
| `Conn.begin`, `commit`, `rollback`, `save`, `rollback_to` | Every refusal by the session and transaction gate, all six isolation levels for begin, the two nonempty marker storage forms and the null empty view. |
| `prepare_statement`, `run_statement`, `prepare_stream` | All nine operation tags and five control actions applicable to statement refusal. Stream checks cover batch and RPC with symbolic SQL and argument views, including all null empty combinations. |
| [Conn.simple_query](../../verification/llvm/mssql.Conn.simple_query.saw), [query](../../verification/llvm/mssql.Conn.query.saw), [query_with_notification](../../verification/llvm/mssql.Conn.query_with_notification.saw), [exec](../../verification/llvm/mssql.Conn.exec.saw) | A denied request returns a binding error with its original cause tag. The caller cannot write the borrowed connection, process any rows or access the services. |
| [Conn.ping](../../verification/llvm/mssql.Conn.ping.saw) | The health probe retains its exact static SQL, reaches the ordinary batch gate and propagates the binding failure. |
| [Conn.call](../../verification/llvm/mssql.Conn.call.saw), [stream_call](../../verification/llvm/mssql.Conn.stream_call.saw) | Six procedure-name and argument layouts reach the same refusal gate. The visitor path needs no callback contents. |
| [Conn.stream](../../verification/llvm/mssql.Conn.stream.saw) | Each of the six borrowed stream layouts propagates the binding failure with an unreadable visitor. |
| [Conn.simple_batch](../../verification/llvm/mssql.Conn.simple_batch.open.saw) | A denied batch with any of the three SQL descriptor forms leaves its visitor uninspected. |
| [Conn.stream_raw](../../verification/llvm/mssql.Conn.stream_raw.open.saw) | Both stream operations and all six SQL and argument layouts reach the same refusal gate before sink delivery. |
| [Conn.query_stream](../../verification/llvm/mssql.Conn.query_stream.saw) | For all six stream layouts, refusal returns the original owned connection with a binding error and rejected outcome. |
| [Pool admission and release](pool.md) | Check publication, checkout and reservation under the pool's mutex and storage assumptions. The cases include a clock earlier than the connection's birth, exhaustion and closure. |
| [Bulk writer](bulk-client.md#bulk-writer-deadlines) | Check expiration before sending a packet or writing a row and validation before the timeout check for a malformed row width. |
| [send_request](../../verification/llvm/mssql.send_request.saw) and [enter_bulk](../../verification/llvm/mssql.enter_bulk.saw) | A deadline already reached at the first sample prevents the first wait and leaves request and transport state intact. |
| [Conn.bulk_copy](../../verification/llvm/mssql.Conn.bulk_copy.saw) | Invalid targets fail during planning before the caller's row producer or services are touched. |

The remaining-time, checkpoint and cursor checks use the [single-thread runtime layout](../../verification/llvm/pool.saw). Only the eight bytes at offset 280 vary. The low 32 bits must exceed the low 31 bits of the upper word. Unmasked cancellation is covered separately by the continuations above. Local refusals cover the [authorization predicate](../../verification/llvm/sessions.saw) on seven phases and three transaction states. For borrowed connections only those two fields and the applicable 64-bit budget are initialized. The expected error records the binding stage and distinguishes closed, unavailable and transaction-invalid states. These contracts stop at the public refusal result. They do not prove successful sends, server execution or the contents of borrowed SQL and argument buffers.

The [public SQL wrappers](../../mssql/connection/conn.blood) use inline text of length 0 through 23, a null empty string or an external descriptor with any 64-bit length and a clear storage bit. Nonempty text must start on a UTF-8 boundary. The checks initialize only the first external byte. The parameter slice has an opaque live address and any count through 2⁶³−1, or a null empty representation. The optional slice for notifications also covers the full range up to its reserved all-ones count, which selects a batch with an uninitialized pointer. The notification and value contents remain unread.

The [dispatch check](../../tools/llvm/clock_sql.blood) binds the parameters and original caller, including the additional call from `exec` to `query`. It checks both compiler UTF-8 guards before preparation, their trap exits and the convergence of notification arms. Every proved input reaches the clock. The refusal tests do not depend on trap behavior. One negative control changes the rollback cause. A second changes the stage only on a retired or busy session. The [operation checks](../../tools/llvm/continuation_query.blood) cover tag and view construction separately.

The [ping dispatch](../../tools/llvm/clock_ping.blood) checks the global literal `SELECT 1 AS i`, its 13-byte length, NUL terminator and zero capacity before forwarding the connection and services. Named procedures use operation 2 with the same three name layouts and two argument layouts as RPC. The visitor contracts give each callback 16 opaque read-only bytes. No callback implementation is assumed or substituted. These obligations stop before opening a stream. The [ping shape check](../../verification/llvm/mssql.ping_reply.saw) separately tests the result-set predicate.

The stream constructor moves its connection. Each borrowed view is either a null empty pair or an opaque live address with any 64-bit length, including zero. The refusal path cannot inspect the source bytes. One set of checks compares all 122 returned connection words, including padding. Three more sets use a present channel with independent, read-only allocations for the receive queue, partial payload and scratch buffer. They check all three pointer identities, lengths and capacities, plus the active diagnostic. A retired session reports Closed. A ready session requiring rollback returns the static transaction message. Other refused phases return the protocol tag and the exact busy message. The two strings have checked bytes, lengths and zero capacity. These checks cover active fields and opaque storage, with no claim about the validity of arbitrary inactive payloads or transport internals.

The [contract inventory test](../../tools/llvm/transcript_tests.blood) pins the number of clock-dependent callers and goals. The [runner](../../tools/llvm/run.blood) reports these checks separately and excludes them from unconditional prerequisites. On another host, use `--target aarch64-apple-darwin` to verify this profile. A focused request for one of these callers on another target fails. Other targets retain the separate continuation checks.

## Transaction budgets and command storage

The five [public transaction operations](../../mssql/connection/tx.blood) select a timeout, invoke after_ms, construct a request on the stack and dispatch control. Each compiled continuation checks the [budget and command construction](../../tools/llvm/continuation_transaction.blood) in separate LLVM regions. Only the two timeout words are initialized in the 976-byte connection for the load. Their 64-bit values vary independently.

| Method | Timeout | Command bytes checked |
| --- | --- | --- |
| [begin](../../verification/continuation/mssql.Conn.begin.action.saw) | Request | All 24 bytes. Every 8-bit isolation input is preserved at byte eight and every other byte is zero. |
| [commit](../../verification/continuation/mssql.Conn.commit.action.saw) | Request | First word equals one. |
| [rollback](../../verification/continuation/mssql.Conn.rollback.action.saw) | Cleanup | First word equals two. |
| [save](../../verification/continuation/mssql.Conn.save.action.saw) | Request | Tag three, pointer to the original name and its exact byte length. |
| [rollback_to](../../verification/continuation/mssql.Conn.rollback_to.action.saw) | Request | Tag four, pointer to the original name and its exact byte length. |

The marker checks cover inline lengths zero through 23, external storage with arbitrary unsigned 64-bit length and a 63-bit capacity field, and a null external pointer with zero length and capacity. For a nonempty name the leading byte cannot be a UTF-8 continuation. Only that first external byte needs readable storage under the [view contract](../../verification/llvm/sessions.saw). Full text validity, complete backing storage and access after dispatch are outside this check. Commit and rollback leave the inactive payload outside their claims.

The [wrapper checks](../../tools/llvm/continuation_transaction_control.blood) require the original connection and services, the local command address and the sampled deadline, and pass the caller's result pointer straight through. Both calls have exact declaration and identity checks. Every wrapper requires the after_ms continuation, the [direct refusal check for control](../../verification/llvm/mssql.control.saw) and the [transaction command continuation](../../verification/continuation/mssql.control.cfg). The transaction owner for [notification reads](notifications.md) also requires both checks of control.

The [action transfer](../../verification/continuation/mssql.control.operation.saw) checks every initialized 24-byte image, then the active fields of each variant with inactive bytes left unreadable. Begin accepts any isolation byte. Commit and rollback need only the tag. A marker keeps its original pointer and length. The view cases use an interior pointer with any 64-bit length, a live allocation of the specified length between 1 and 2^63−1, or null with length zero. The opaque interior view checks the transfer of the descriptor without permitting any byte read. The surrounding operation retains all inactive bytes and initializes both decoding policy fields to strict mode.

The [handoff checks](../../tools/llvm/continuation_control_request.blood) follow the same connection, services and deadline through request preparation and execution. Admission success transfers the full 88-byte request. Both failures forward the 208-byte diagnostic. A successful response hands all 104 bytes to one destructor before writing the success tag. Each transfer has a separate case with actual pointers and only active fields initialized. These claims assume well-formed returns, respect for the input borrows and a correct response destructor. The regions leave network execution, server acceptance, transaction outcome and runtime reclamation outside their scope.

Fourteen LLVM goals have ten altered postconditions. These swap the two timeout sources, change the isolation byte or exchange tags. The [negative tests](../../tools/llvm/continuation_transaction_tests.blood) also replace the command pointer, marker source, deadline, result pointer and services. Reproduce in the tools directory.

~~~text
blood run --frozen -- symbolic --jobs 1 --subject mssql.Conn.begin --subject mssql.Conn.commit --subject mssql.Conn.rollback --subject mssql.Conn.save --subject mssql.Conn.rollback_to
~~~

## Statement preparation

The [ordinary statement wrapper](../../verification/continuation/mssql.prepare_statement.cfg) uses the same checked deadline boundary. It reads the request timeout at byte 952, takes one sample through `after_ms` and passes its result unchanged. Its other [compiled region](../../verification/continuation/mssql.prepare_statement.policy.saw) computes the exact address of the connection's two-byte text policy at offset 968. It checks all 65,536 raw settings through that same borrow. The caller passes that borrow, the original operation, connection and result slot to `prepare_request`.

The two controls substitute the cleanup timeout and interchange the two policy bytes. A separate address mutation fails the alias check. Tests independently distinguish the temporary pointer and integer slots and the exact result types in the ordinary and bulk callers. These are continuation checks with prerequisites on `after_ms` and the [direct refusal check](../../verification/llvm/mssql.prepare_request.saw). They stop at request preparation. The operation must remain borrowed for the synchronous call.

~~~text
blood run --frozen -- symbolic --jobs 1 --subject mssql.prepare_statement
~~~

## Deferred cancellation

The [recovery contract](../../verification/llvm/mssql.recover_interruption.saw) starts with the primary error already set and an empty cleanup slot. Its preflight rejection case quantifies over all 64-bit cleanup durations, clock readings and cancellation control words. The [entry check](../../tools/llvm/recovery_clock_origin.blood) binds the saturating shield increment, deadline arithmetic, the same receiver pointers and the freshly computed deadline at the single call to `interrupt_request`. The caller must restore its saved depth on return.

The compiled nested call covers the [three preflight failures](../../verification/llvm/mssql.interrupt_request.saw). An unsupported reply grammar fails immediately. Query and RPC allow either no cursor or an allocation-free cursor before EOM. A session outside Reading rejects the transition. Reading reaches packet construction with any invalid 16-bit packet size. Neither the channel nor host services have readable contents. On every covered failure the complete original diagnostic, outcome and primary cause survive. The cleanup stores the exact wire error tag, message bytes and length. The transaction pin clears, the session retires, and the calling thread's original control word is restored. The controls retain the original session or misclassify the malformed packet as a protocol error.

The EOM cases run the typed decoder on a complete statement, an
empty boundary before final DONE or an
[incomplete control token](symbolic-exchanges.md#incomplete-control-tokens).
Each Query and Rpc path has its own transcript. The session is Reading and
the message reader is idle on a plaintext channel. The complete response
has an empty decoder queue. The partial token occupies a guarded,
uncached allocation. Neither case has pending events, output parameters
or metadata. The saved cancellation depth is at least the active
cancellation threshold, so the nested shield protects the drain.

The original Receive error starts with a timeout or cancellation and
no cleanup cause. Either diagnostic may be absent or contain local
strings. A saved diagnostic takes precedence over the reply's diagnostic.
An incomplete token retires the session and leaves the original outcome
Unknown. Expiry before or after the pull stores a cleanup timeout. With
time remaining the decoder instead reports the exact protocol string
`truncated response token`. At an empty boundary before completion
it reports `missing final DONE`. The three channel buffers, prior error,
thread state and empty slab range survive the drain.

The [clock origin gate](../../tools/llvm/terminal_clock_origin.blood) checks the fresh budget, deadline forwarding through both decoder edges and the typed pull, the two distinct clock users and all four checkpoint sites. The [scope check](../../tools/llvm/recovery_aliases.blood) resolves each call’s alias list to the compiled checkpoint result. Each nested pair must also name the same cursor guard for its input and result. The four samples must have distinct scopes. LLVM can renumber the records without changing those relationships. The [clock binding](../../tools/llvm/recovery_samples.blood) samples a fresh cleanup budget and counts each use on every path with a proof-local ordinal. It assumes nondecreasing samples over the full unsigned 64-bit range. Equality with the saturated deadline expires the budget. The [transcript check](../../tools/llvm/transcript.blood) independently requires the registered number of applications for each simulation, including controls.

| Reads | Last action | Outcome and ownership |
| --- | --- | --- |
| 1 | ATTENTION preflight rejection | Keep the prior outcome and retire. |
| 2 | Timeout before the decoder pull | Keep Unknown, add the cleanup timeout and retire. |
| 3 | Timeout after the terminal pull | Keep Unknown, add the cleanup timeout and retire. |
| 3 | Incomplete control token at EOM inside the budget | Keep Unknown, add the wire error and retire. |
| 3 | EOM before final DONE at a token boundary | Keep Unknown, add the missing-DONE error and retire. |
| 4 | Timeout after accepting the ordinary response | Set Completed, add the cleanup timeout and retire. |
| 4 | Completion inside the budget | Set Completed, restore Ready and mark an active transaction rollback-only. |

Both [interrupt_query](../../verification/llvm/mssql.interrupt_query.saw) and [QueryStream.cancel](../../verification/llvm/mssql.QueryStream.cancel.saw) execute the timely case through release. Failed progress retains its original timeout or cancellation. Reading and End report cancellation. The returned connection receives the same channel, including all three backing pointers, sizes and capacities. The cancellation wrapper moves the full 2,296-byte stream through both local slots, clears the intermediate slot and forwards the same output pointer and service table. The receive stage, prior transaction descriptor, cancellation shield, diagnostic precedence and empty cleanup slot are checked independently.

These scopes exclude socket traffic, disposal of a retired channel, active
allocator caches, host memory reclamation, replacement of an earlier
cleanup cause and a valid ATTENTION send. The [separate continuation](../../verification/continuation/mssql.recover_interruption.failed.saw)
starts after an arbitrary cleanup error returns and checks storage and
retirement independently.

~~~text
blood run --frozen -- symbolic --jobs 1 --target aarch64-apple-darwin --subject mssql.recover_interruption --subject mssql.interrupt_query --subject mssql.QueryStream.cancel
~~~

### Recovery proof timing

The [hosted run](https://github.com/culpritsql/blood-mssql/actions/runs/53305820294)
at `043b157c` ran this contract on two of its 13 shards. Their job times were
197.84s and 162.29s, including preparation. Both shards still need the
complete proof for their own callers.

The updated script uses Yices for path feasibility and shares What4
expressions. Z3 continues to check the postconditions and the growth law.
Each local replay checked all 17 goals, the law and both counterexamples
on identical `aarch64-apple-darwin` bitcode. Each had the same sequence
of clock reads, including one in each control.

| Replay order | Path solver | Simulation | Elapsed | User and system CPU |
| ---: | --- | ---: | ---: | ---: |
| 1 | Z3 | 78.34s | 131.04s | 106.74s |
| 2 | Yices | 30.72s | 81.03s | 75.59s |
| 3 | Yices | 31.73s | 82.95s | 75.44s |
| 4 | Z3 | 78.36s | 131.21s | 105.23s |

The replays used SAW 1.6 with `-T --detect-vacuity +RTS -A32m -RTS`,
Yices 2.6.5 and Z3 5.4.1. They ran serially without a solver cache.
Simulation sums the 17 intervals from `Simulating` to
`Checking proof obligations`. Elapsed time covers the whole direct script,
including controls. Other work shared the host. These observations exclude
compiler emission, extraction, prerequisite jobs and CI collection.
