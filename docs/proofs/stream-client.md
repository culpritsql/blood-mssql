# Streaming a SQL Server response

## Contract and owner

For a query that must survive a function return, [`Conn.query_stream`](owned-stream.md) transfers the connection into an owned reader. Both interfaces use the same request preparation, cursor, validation and recovery code.

A call to `Conn.stream` takes an exclusive borrow from bind through finalization. A scoped transaction takes the same borrow out of its private slot. A callback sees one owned metadata, row or end-of-set event at a time and may retain it. It cannot issue another statement on the borrowed connection. No I/O or callbacks run while a transaction-slot lock is held. Metadata, rows and end markers are provisional. Only a successful terminal return confirms the entire exchange.

The caller selects a trusted batch or a parameterized RPC explicitly. Both share permission checks, preparation, packetization and send ownership with buffered queries. The return value has counts, return status and diagnostics. Streamed rows do not accumulate in it.

The decoder waits for consumer demand before decoding another event or reading another packet. Each read checks the monotonic deadline. A callback runs on the calling task and must return cooperatively. Time spent in it counts toward the request budget. `Continue` requests another event. `Drain` calls [discard_events](../../tds/response/stream/reply.blood) once. The decoder stops emitting metadata, rows and end markers. It validates every remaining token, including late server errors, without allocating a row vector for each discarded row. The same deadline remains in effect as the cursor drains queued bytes and reads further packets. There is no separate per-row callback or clock sample during that drain. `Cancel` requests interruption. A user error propagates unchanged and retires the unfinished connection. An active transaction cannot be reused after that exit.

## Boundary and recovery

The packet reader pins the negotiated size and the selected mode at the first unread byte, including an incomplete header. Reads may change modes only between messages. A complete packet is removed exactly once. Buffered reads enforce the message cap before waiting for a declared packet body. Packet-at-a-time reads must use a separate bounded consumer. The SQL driver uses `tds.ReplyStream` with its independent message, token, row, cell and queue limits.

Once a request has been flushed, an interrupted read before EOM keeps both the partial packet and the incremental decoder. Cleanup sends ATTENTION once, finishes that decoder in cancellation mode and accepts at most one racing ordinary completion before an acknowledgement. Once EOM is in hand, cleanup can finish the terminal grammar locally without sending ATTENTION. No callback runs during cleanup. Recovery has its own bounded budget and requires a clean channel boundary. Timeouts, malformed input, missing acknowledgement, fatal server errors and extra buffered bytes during recovery retire the session. A transaction whose statement was interrupted can only roll back.

## The next item in a callback stream

The [cursor loop](../../mssql/connection/stream_cursor.blood) serves typed events, batch events and raw fragments. Each concrete compiler specialization has a separately reviewed control flow graph. Each graph contains eleven regions with eighteen symbolic postconditions and eleven deliberately incorrect postconditions. The proof runner requires a counterexample for each incorrect claim.

| Item | Optional storage | Absence test |
| --- | ---: | --- |
| [Reply event](../../verification/continuation/mssql.next_item.typed.cfg) | 40 bytes | tag zero |
| [Batch event](../../verification/continuation/mssql.next_item.batch.cfg) | 104 bytes | tag zero |
| [Raw bytes](../../verification/continuation/mssql.next_item.raw.cfg) | 24 bytes | capacity equal to the all-ones 64-bit word |

An empty raw vector with capacity zero is a present item. The [wrapper check](../../tools/llvm/continuation_items_control.blood) binds the closure code and environment separately, including the 136-byte result destination, the status byte and the copy of the remaining 135 bytes. Seven bytes of padding precede either active payload. A failed pull forwards the full 128-byte reply failure to the decoder error converter.

The [region checks](../../verification/llvm/exchanges.saw) quantify initialized item words with legal option tags or arbitrary raw capacity. Two additional executions test a missing item with unreadable payload and a present row or raw vector with a real opaque allocation. For that pointer case, length is at most capacity and capacity lies in 1 through 2⁵⁹−1. Neither the fields of a row nor the fragment contents can be read. A present item bypasses the EOM load. Otherwise EOM separates exhaustion from refill.

A successful first checkpoint permits the decoder call. A second successful checkpoint against the same deadline is necessary for publication, even for terminal absence. Refusal preserves the complete 208-byte error, including a separate pointer-bearing diagnostic check. An owned item reaches the matching destructor exactly once on that branch. No event is published on a packet or push failure. Only a successful push of the exact borrowed pointer and length commits the EOM byte and takes the loop backedge. Every other cursor byte remains unchanged by that region.

The [refill rank](../../verification/smt/pull.smt2) uses the remaining stream budget plus one before EOM. Its arithmetic applies to each successful refill with a positive nonfinal payload or an empty or nonempty final payload. The [direct and continuation checks](../../tools/llvm/continuation_items.blood) take the decoder, checkpoint, transport and destructor calls as returning effects at these boundaries. They assume valid, disjoint owners, the native status and option representations, a correctly typed closure and normal return. They do not prove callback termination, recursive deallocation, the host clock or network progress.

The [recovery cursor](../../verification/continuation/mssql.drain_cursor.cfg) also requires the typed item and decoder proofs. A separate [forwarding check](../../tools/llvm/continuation_event_forward.blood) inspects the linked bodies of `next_event`, its generated thunk and its adapter. It checks the original output address, channel, cursor, packet size, deadline and service argument, the exact typed specialization and the null capture. The two forwarding bodies must invoke the bound adapter and then `pull_reply` with the original result and decoder pointers. This structural check covers that particular chain of calls. Independent direct checks cover the following narrower paths.

### Expiry before the first pull

On ARM64 Darwin, the compiled [typed](../../verification/llvm/mssql.next_item.typed.saw), [batch](../../verification/llvm/mssql.next_item.batch.saw) and [raw](../../verification/llvm/mssql.next_item.raw.saw) readers and the [recovery entry](../../verification/llvm/mssql.next_event.entry.saw) each execute the first checkpoint. The [shared contract](../../verification/llvm/exchanges.saw) quantifies all five reply kinds, every 16-bit packet size, and every pair of 64-bit deadline and clock sample with the deadline at or before the sample. Cancellation is masked on one non-migrating thread. Only the kind and first diagnostic in the read-only cursor are initialized. The diagnostic can be absent or contain inline or static strings. Channel, services and callback storage are disjoint and have no initialized contents.

Each proof checks the failure tag, Timeout, the original 96 diagnostic bytes, absence of a secondary cause, the stage and outcome for that kind, and the unchanged modeled thread state. Changing either the result tag or the primary cause must give a counterexample. The [origin check](../../tools/llvm/item_clock_origin.blood) binds both checkpoint sites to the same deadline and the compiled `time_left`. The [clock binding](../../tools/llvm/clock_binding.blood) assumes one arbitrary 64-bit result from `clock_gettime_nsec_np(8)` with no memory writes. A proof-local Boolean starts false, changes to true on that call and must be true on return. A path that skips the call fails the final condition. A second call fails its precondition. This bit has no representation in the driver.

The [recovery decoder](../../verification/llvm/mssql.next_event.pull.saw) separately runs the seven [pull_reply](../../verification/llvm/mssql.pull_reply.saw) cases without the clock assumption. They cover first-byte decisions, a stopped decoder, diagnostic retention, incomplete controls, delivered and suppressed rows, and an end-of-set event. The controls change sticky failure precedence and the end-of-set tag. This one adapter cannot establish unconditional coverage of `next_event`. Neither the sampled paths nor these seven cases establish execution of an arbitrary callback, progress on a live socket or expiry after a refill.

## Cursor and channel acquisition

The [start_delivery wrapper](../../verification/continuation/mssql.start_delivery.cfg) links the checked cursor constructor to request transmission. Eleven regions prove 22 postconditions. Each region has a separate counterexample to an altered result. The [three splits](../../tools/llvm/delivery_cut.blood) preserve the original constructor, send, buffer exchange, release and destructor calls. The verifier binds the result allocations to 60 and 26 payload words by layout before extracting those regions.

The [output handoff](../../verification/continuation/mssql.start_delivery.outputs.saw) takes the first 40 bytes of a request and reads its reply kind. It clears only the option tag. It checks a complete 88-byte image for all five reply kinds and separately follows an output vector and a disjoint frame allocation. The [branch checks](../../tools/llvm/continuation_start_control.blood) preserve the decoding policy, mode and negotiated types. They route a cursor refusal directly to cleanup without taking the channel.

| Returned effect | Ownership at the return |
| --- | --- |
| Cursor refused | Preserve the error, leave the channel in the connection. |
| Cursor accepted, channel absent | Dispose of the cursor and report Closed at Send. The absent tag cannot reach the channel destructor. |
| Send failed | Save the diagnostic, dispose of the cursor and give the current channel to the shielded release exactly once. |
| Send succeeded | Attempt one buffer exchange. Publish the resulting 536-byte channel followed by the 480-byte cursor without calling release. |

The [channel transfer](../../verification/continuation/mssql.start_delivery.ready.saw), [assembly](../../verification/continuation/mssql.start_delivery.sent.saw) and [publication](../../verification/continuation/mssql.start_delivery.owned.saw) use both full word images and real addresses for three channel buffers and six cursor allocations. The cursor holds three query vectors, the change list, the byte queue and the procedure box. The successful send can update the channel. Only that branch lends the cursor’s 472-byte decoder and the 64-byte reader at byte 448 of the returned channel to [exchange_buffer](../../verification/llvm/tds.ReplyStream.exchange_buffer.saw). Assembly copies the two owners after the call. For failures the diagnostic checks cover 208 arbitrary bytes and a separate active message pointer. No other variant payload is required.

All four exits [wipe and release the frame](../../tools/llvm/continuation_start_cleanup.blood) before publishing. The wrapper wipes the frame at byte 48 of the original request and tests the capacity at byte 64. A nonzero capacity requires a sized release of the original buffer with byte stride one. Both paths clear the three descriptor words and restore the saved unwind depth. The continuation requires the [send](../../verification/continuation/mssql.send_request.cfg) and [release](../../verification/continuation/mssql.release_exchange.cfg) proofs. It assumes well-typed disjoint owners, valid discriminants, a fixed runtime thread during each shield and returning effects that respect ownership. It checks which code runs and which data crosses each boundary. Socket progress, allocator behavior, actual deallocation and physical erasure remain outside this result.

## Terminal cursor ownership

[Stopping delivery](../../verification/continuation/mssql.stop_delivery.cfg) consumes the cursor exactly once without exchanging buffers. The decision covers all seven phases, five commands and 20 primary error tags. Only a statement interrupted by Timeout or Cancelled in Reading may enter recovery. The caller passes the original channel, session, request, configured cleanup interval, cursor, diagnostic and services. Every other combination drops the cursor locally. Either arm publishes the current diagnostic after that operation. Recovery may have added a server diagnostic or a separate cleanup failure.

The [cursor transfer](../../verification/continuation/mssql.stop_delivery.cursor.saw) checks all 480 bytes and independently tracks live addresses for three query vectors, the change list, the byte queue and the procedure box. The proof leaves the backing storage unreadable. It requires the [cleanup budget](../../verification/continuation/mssql.after_ms.cfg), [deadline check](../../verification/continuation/mssql.checkpoint.cfg), [attention exchange](../../verification/continuation/mssql.interrupt_request.cfg), [message boundary](../../verification/continuation/mssql.require_boundary.cfg) and [cleanup failure](../../verification/continuation/mssql.recover_interruption.failed.saw) evidence. The interrupted pull API also requires this stop path.

[Finishing delivery](../../verification/continuation/mssql.finish_delivery.cfg) attempts one buffer exchange with the original decoder and the reader at channel offset 448. The [cursor move](../../verification/continuation/mssql.finish_delivery.consume.saw) then transfers all 480 bytes to the terminal decoder. A second check follows the same six live cursor allocations as the stop path. A decoding failure goes straight to the caller. Success transfers the reply's 208 bytes to [session completion](../../verification/continuation/mssql.finish_response.cfg) and clears the moved slot. The separate 24-byte output vector stays with the caller of that effect. A late failure saves the diagnostic before dropping the vector. Success joins the 80-byte query result and the original outputs. Both outcomes clear the local output descriptor. These checks cover full word images and distinct live addresses, including a server diagnostic with no readable message text. They require the terminal deadline check too.

On ARM64 Darwin both wrappers require the [separate exchange contract](../../tools/llvm/targets/exchange_buffer.blood) with its modeled compiler barrier. The [caller checks](../../tools/llvm/continuation_guard.blood) keep that assumption separate from unconditional prerequisites. On other targets the scheduling rules omit the conditional contract. The wrapper checks cover the ABI, arguments, order and transfers around the returning call. They require valid disjoint owners, correct return layouts and effects that respect each borrow. In particular, the [decoder proof](../../verification/llvm/mssql.finish_cursor.saw) covers drained streams and incomplete control tokens at EOM with no procedure box. The continuation also accepts a nonempty output vector as a decoder result. It checks where that vector goes. It does not derive arbitrary outputs from packets, execute a destructor or establish successful recovery. The shielded cleanup assumes a stable runtime thread. Clock reads, socket progress, cancellation delivery and peer cooperation remain external.

## Delivery and release

The [visitor loop](../../mssql/connection/stream.blood) has separate compiled callers for [typed events](../../verification/continuation/mssql.stream_delivery.typed.cfg), [batch events](../../verification/continuation/mssql.stream_delivery.batch.cfg) and [raw fragments](../../verification/continuation/mssql.stream_delivery.raw.cfg). All three require the terminal cursor proofs. Each event caller has 11 outlined regions with 19 symbolic postconditions. The raw caller has 10 regions with 17. Each of the 32 regions also requires a witnessed rejection of one altered postcondition.

The [region checks](../../verification/llvm/exchanges.saw) start from the returned effect payloads. Initial success separates the 536-byte channel from the 480-byte cursor and clears the 1,016-byte transfer pair. One case quantifies all words. Another traces independent addresses for the unread queue, partial payload, receive scratch and all six cursor allocations. These allocations have no readable payload. The checks for optional items cover initialized words, an owned row or fragment and an absent item with no readable payload. Only the typed and batch callers need a separate move of the inner event. Raw bytes pass by value as pointer, length and capacity.

The [wrapper checks](../../tools/llvm/continuation_delivery_control.blood) validate both action predecessors, the packet size, the original deadline and the callback code, capture and move flag. Status occupies the low byte of a returned visitor word. Only success feeds the next byte back as the action. The region comparisons quantify every action byte. The calling convention promises a defined action on success. A zero-capacity raw vector is live. Only the all-ones capacity reaches completion.

| Outcome | Cursor and caller result |
| --- | --- |
| Start fails | Drop the request and return the driver error. The caller acquired no channel. |
| Cancel or failed pull | Consume the cursor in `stop_delivery` with the cancellation or original pull error. Publish the diagnostic it returns. |
| Visitor fails | Drop the cursor. Return the application-error tag with every remaining output byte unchanged. |
| Drain | Suppress future events. Continue checking the stream with the same deadline. |
| End of stream | Consume the cursor in `finish_delivery`. Propagate its error or return its 104-byte reply and the Drain flag. |

On all four exits after acquisition, the [return checks](../../tools/llvm/continuation_delivery_exit.blood) bind the exact request drop, generated cancellation shield, one handoff of the same channel to [release_exchange](../../verification/continuation/mssql.release_exchange.cfg) and result publication in that order. On success, the proof preserves all four vector addresses independently, including procedure outputs. On both terminal driver-error exits, a separate case keeps a real diagnostic pointer. The start refusal copy and raw visitor tuple are checked structurally in the original caller.

These are continuation proofs with the checked acquisition, matching cursor and channel release as prerequisites. They require returning, correctly typed decoder and visitor effects, valid disjoint ownership and the direct checks of start, interruption, finish and discard within their own domains. They establish caller decisions at those boundaries. They make no claim of arbitrary callback termination, allocator or destructor behavior, a successful recovery or wire completion.

The [visitor induction](../../verification/smt/pull.smt2) follows each finite sequence of returned effects from either a failed start or a live cursor. At a loop head the numbers of acquired items and calls agree. Only a successful callback can reach the backedge. The model splits the 64-bit visitor result into status and action bytes, permits any remaining bits, and requires a valid action only on success. A decoder honoring `discard_events` cannot return another item after a drain. Under that explicit assumption the next step finishes or fails. Cancel bypasses the next pull. The terminal ownership equations count the caller's release even when that release retires the channel.

Six checks each include a feasible case, a refutation of an invariant violation and a witness for an incorrect alternative. The alternatives introduce stale initial Drain, lose an empty fragment, decode Drain from the status byte, skip release on visitor failure, accept a late failure as a drained success or poll after Cancel. This state model neither bounds time spent in the visitor nor proves the host or server will respond.

Five further [visitor checks](../../verification/smt/pull.smt2) connect that prefix to effects before the first item and after the last. They cover cursor admission, recovery diagnostics, cursor ownership, output publication and channel location. A failed send releases the taken channel inside the start handler. After a successful send exactly one live cursor remains on a backedge. On return it reaches recovery, completion or a destructor. The model tracks a returned output descriptor, even for an empty vector, until publication or disposal. A failed callback or terminal decode leaves the session Reading and retires the channel at release. A valid terminal reply can still publish outputs after a peer close has retired the session. Only a Ready session can receive the channel back.

The input phase, command, top-level cause and effect results range over their respective domains. Entering recovery consumes a cursor. The modeled interruption operation preserves the primary cause, may update the server diagnostic and outcome, and reports any cleanup failure separately into an initially empty slot. The model uses the Reading phase established at flush and assumes the callback cannot change the session while it is borrowed. The unhandled-stop rule applies even to inputs in other phases. The five altered cases omit an early release, swap primary and cleanup causes, drop the cursor twice, deliver outputs after a late failure or return a retired channel. Each requires a concrete witness. This hand-written state model counts ownership at call boundaries. It assumes valid returns and disjoint owners, and leaves destructor internals and socket closure to their respective contracts.

## A visitor that holds the connection

[Four live schedules](../../tests/live/stream_scheduling_tests.blood) exercise the point at which the callback gives control back to the reader. A sibling can cancel the surrounding task while the callback is active. The callback can also take longer than the request deadline. The local test host cannot interrupt arbitrary application code. The driver must check cancellation and time again before delivering another event or beginning a drain.

The [independent observer](../../tests/sql/observer.sql) identifies an executing WAITFOR by its full request identity for L60 and L61. A second connection waits for that evidence before the visitor resumes. In L62 the short INSERT OUTPUT has reached the final packet. The client must withhold subsequent events, drain the buffered completion and preserve the committed effect. An application exception in L63 instead abandons the exchange, so there is no opportunity to reuse its transaction. The original error carries the server-returned key and [independent readback](../../tests/sql/readback.sql) rejects a surviving write.

These are four concrete schedules. The proof still needs every relative order of deadline, cancellation, callback completion, packet arrival and release failure.

## Compiled query preparation

The [stream preparation wrapper](../../verification/continuation/mssql.prepare_stream.cfg) hands a 48-byte operation to statement planning from a 40-byte `StreamQuery`. The [six checks](../../verification/continuation/mssql.prepare_stream.operation.saw) partition the two wire choices and each combination of null-empty and live SQL and parameter pointers. A live descriptor has an arbitrary 64-bit length, including zero. The backing byte and argument arrays are deliberately unreadable. The RPC proof checks both pointer identities and counts. The batch proof initializes only the SQL field and checks the active batch payload. Inactive payload and padding bytes are unconstrained. A changed output tag yields a solver counterexample.

The caller contract checks the statement planning call, the borrowed connection, the output slot and the forwarded operation. It depends on the [statement preparation](../../verification/continuation/mssql.prepare_statement.cfg) and [command selection](../../verification/llvm/mssql.operation_command.saw) checks within their own domains. No SQL validation, I/O or callback behavior is inferred from this transfer.

## The typed stream receiver

The [receiver](../../verification/continuation/mssql.stream_request.cfg) passes the original connection, request, mode, visitor and service handle to the typed `stream_delivery`. The [binding check](../../tools/llvm/continuation_event_forward.blood) inspects the generated decoder thunk and the separate closure body. The caller initializes the code pointer with that exact thunk and stores a null capture. The thunk forwards the decoder and output addresses to its adapter. The adapter can only call `pull_reply` with those addresses and return.

Three regions check five properties of the result transfer. Each region has an altered postcondition that must fail.

* [Success](../../verification/continuation/mssql.stream_request.completed.saw) transfers all 104 bytes of the procedure result, clears the moved prefix of the 112-byte temporary and preserves the byte after it there. The drain flag stays private. One case quantifies initialized words and another preserves four independent vector pointers with unreadable backing elements.
* [Driver failure](../../verification/continuation/mssql.stream_request.driver.saw) transfers the 208-byte diagnostic. A second case preserves an actual diagnostic address.
* [Visitor failure](../../verification/continuation/mssql.stream_request.visitor.saw) reads no active payload, publishes tag two and preserves all other output bytes.

The receiver and decoder share one compiler source name. The registry checks both emitted identities in one continuation. The proof requires the matching typed delivery and direct decoder checks with their own preconditions. It assumes disjoint, live arguments and valid returned tags. The [decoder body](../../verification/llvm/mssql.stream_request.decoder.saw) now also executes directly on the same seven decoder cases as the recovery adapter. Delivered and suppressed rows and end-of-set events exercise successful returns. The matching negative controls change sticky failure precedence and the end-of-set tag. Neither path proves execution or termination of an arbitrary visitor.

### Admission without a send

The direct checks for the [receiver](../../verification/llvm/mssql.stream_request.typed.saw) and the [typed](../../verification/llvm/mssql.stream_delivery.typed.saw), [batch](../../verification/llvm/mssql.stream_delivery.batch.saw) and [raw](../../verification/llvm/mssql.stream_delivery.raw.saw) delivery callers run the compiled [cursor opening path](../../mssql/connection/stream.blood) and the request destructors. They share the [admission conditions](../../verification/llvm/exchanges.saw) of [start_delivery](../../verification/llvm/mssql.start_delivery.saw). They use an empty frame and output slots without backing storage, one non-migrating thread, five command tags, both Boolean decoding fields, all six incoming type settings and arbitrary 64-bit deadlines. The services and callback storage are disjoint and uninitialized.

Of the 20 combinations of five reply kinds, two stream modes and presence of an output contract, typed RPC with outputs needs a box allocation and is outside this proof. The checks cover the other 19 at each caller, including combinations a correctly constructed public request would never choose.

* Thirteen invalid bindings produce a wire error at Bind and preserve the whole connection, for either channel state. A declared output mismatch reports `Protocol`. A mode incompatible with the reply kind reports `Value`.
* Six valid bindings with no channel produce Closed at Send. The absent tag and every connection byte after the channel stay unchanged. Inactive channel payload bytes can differ.

Both paths return NotSent without a server or cleanup diagnostic and restore the modeled thread state. A separate incorrect stage must fail on each path. The borrowed request from `start_delivery` retains its policy and deadline with an empty frame and no output owner. The outer callers consume their requests. The checks do not read moved request storage afterward. A successful send, network progress and destruction of a nonempty frame remain outside these direct cases. The continuation proofs cover caller decisions after successful admission under the stated effect contracts.

## The typed stream caller

The [Conn.stream handoff](../../verification/continuation/mssql.Conn.stream.cfg) adds four regions with twelve checks and four altered postconditions. The [request and response checks](../../verification/llvm/exchanges.saw) share their layout oracles with buffered execution. The wrapper checks use each caller's emitted operands independently.

* Successful preparation forwards the 88-byte request to the exact typed stream receiver with mode zero, the original connection, visitor and service handle. A failed preparation publishes its 208-byte diagnostic and bypasses delivery.
* Only success enters projection. A driver failure preserves its diagnostic. A visitor failure writes only the callback-error tag and preserves every other byte of the caller's result.
* Projection moves the 104-byte response and returns two distinct addresses, the result destination and the output vector. The caller drops that vector exactly once. Publication reads only the 80-byte query, sets the success tag and clears the complete response slot. The discarded vector contents are uninitialized at publication.

Arbitrary initialized images and separate pointer-bearing fixtures exercise transfer. The typed cases preserve backing identities with no array elements initialized. The caller depends on both stream preparation and the typed receiver. The output destructor remains an effect with its own ownership obligation. Callback execution, transport and allocation behavior require separate evidence.

```sh
cd tools
blood run --frozen -- symbolic --jobs 1 --subject mssql.Conn.stream
```

## Batch and raw stream receivers

The [batch receiver](../../verification/continuation/mssql.Conn.simple_batch.cfg) and [raw receiver](../../verification/continuation/mssql.Conn.stream_raw.cfg) have nine regions, 28 symbolic checks and nine witnessed rejections in total. Both pass the original connection, visitor and service handle to the matching delivery body. Preparation failure bypasses delivery. The receiver forwards the entire 88-byte request on success. A driver failure preserves its diagnostic. A visitor failure changes only the tag. Neither failure runs the success projection.

* Five batch regions cover constructing the borrowed SQL view, preparation, delivery status, projection and publication. The view uses inline lengths 0 to 23, a live external pointer with arbitrary length or a null empty descriptor. A nonempty view must start at a UTF-8 boundary. The checks bind mode zero, the batch decoder and its null capture. Projection identifies the destination and output vector separately and preserves all 112 bytes of a valid completion. A pointer-bearing case leaves the unused tail padding unreadable. Only the outputs go to the destructor. Publication returns the 80-byte query, clears the 104-byte moved reply and preserves the final word.
* Four raw regions cover preparation, delivery status, completion and final publication. The caller initializes the byte count and phase to zero, passes that tracker to the raw decoder in mode one, then extracts the Drain bit before releasing the entire completion. The [shape check](../../verification/llvm/mssql.finish_raw.saw) covers all four valid phases, both Drain values and all 64-bit counts. The caller publishes the returned count or propagates the diagnostic in full.

The [decoder binding](../../tools/llvm/continuation_adapter_abi.blood) checks each compiler thunk, its argument order and its exact callee. Each caller requires the corresponding [batch](../../verification/llvm/mssql.Conn.simple_batch.pull.saw) or [raw](../../verification/llvm/mssql.Conn.stream_raw.pull.saw) direct decoder proof and the matching delivery continuation. These are separate receipts. The [scheduler](../../tools/llvm/continuation_adapter_guard.blood) cannot use the decoder receipt as proof of the whole source or of the clock-dependent entry. The direct `.open` checks retain their sampled-clock assumption. On other targets the entry checks are omitted and no whole-source credit follows.

These caller proofs assume valid returned statuses, unique live storage and the indicated destructive effects. The wrapper checks bind each call and release site. The region checks do not execute arbitrary visitor code, prove a destructor implementation or prove every input to the decoder.

```sh
cd tools
blood run --frozen -- symbolic --jobs 1 --target aarch64-apple-darwin \
  --subject mssql.Conn.simple_batch --subject mssql.Conn.stream_raw
```

## Streaming a named procedure

The [procedure stream caller](../../verification/continuation/mssql.Conn.stream_call.cfg) uses the [same two contracts](statement-counts.md#named-procedures) as `Conn.call` on its own compiled regions. The six operation checks cross inline, external and null-empty names with a live argument slice of any nonnegative signed length or a null empty slice. The wrapper must preserve both addresses and both lengths. The checked LLVM length assumption excludes counts with the top bit set. No argument element needs to be readable here.

The four preparation checks cover an initialized request or diagnostic image and separate fixtures with real pointers. On error the caller transfers the diagnostic and skips delivery. On success it passes the moved request, mode zero, visitor, services and its own result address to the [typed receiver](#the-typed-stream-receiver). This preserves output parameters as well as counts and return status. There is no projection or output-vector drop in this caller.

The two altered claims select an ordinary RPC tag or forbid submission after successful preparation. Each requires a solver counterexample. These checks complement the [clock-dependent refusal](../../verification/llvm/mssql.Conn.stream_call.saw). They assume valid descriptors and ownership on return from preparation and the receiver. They do not prove name validation, procedure semantics or actual execution of an arbitrary visitor.

```sh
cd tools
blood run --frozen -- symbolic --jobs 1 --subject mssql.Conn.stream_call
```

## Streams that borrow a connection

The [pooled query](../../verification/continuation/mssql.PooledSession.stream.cfg), [transaction query](../../verification/continuation/mssql.Tx.stream.cfg) and [transaction procedure](../../verification/continuation/mssql.Tx.stream_call.cfg) each have ten returning regions, 26 checks and ten altered postconditions. Each caller requires its own direct entry and visitor adapter in order, and the corresponding `Conn.stream` or `Conn.stream_call` continuation. Each pair of direct instances counts as one source subject. The entry covers a busy pin. The [verification entry point](../../verification/llvm/reachable.blood) supplies distinct `ReplyEvent` visitors that return `Drain`.

* Pool commands carry tag 2 and transaction commands carry tag 0. Both preserve the original pin pointer. Refusal transfers the diagnostic without a restore. Admission takes the returned pin pointer and connection, clears the scratch owner and passes the query or procedure name, visitor and services to the required receiver. A procedure also carries the original parameter pointer and count. The emitted signed nonnegative count assumption is checked and requires a valid Blood slice.
* Each returning outcome transfers the current 976-byte connection to `return_pinned` once. The wrapper checks cover the cancellation shield around that call. Only then can it publish a result, a driver diagnostic or the visitor failure tag. For tag-only failure the other 215 bytes must remain unchanged.
* The transfer checks use arbitrary initialized images and separate pointer-bearing fixtures. These include the three result vectors, the procedure's fourth vector of output parameters, a diagnostic message in the optional connection rollback error and three independently allocated channel buffers on both claim and return. A sibling visitor, switched pin return slots or a change to the original count fails the [wrapper checks](../../tools/llvm/continuation_pinned_tests.blood).
* The checks bind the [claim and return calls](../../mssql/connection/tx_scope.blood) to the emitted instances. They assume their return conventions, valid ownership and the documented thread-control layout. They do not execute arbitrary visitor code, prove a mutex schedule or imply that a retired connection is reusable.

```sh
cd tools
blood run --frozen -- symbolic --jobs 1 --subject mssql.PooledSession.stream \
  --subject mssql.Tx.stream --subject mssql.Tx.stream_call
```

## Batch and raw streams inside a transaction

[Tx.simple_batch](../../verification/continuation/mssql.Tx.simple_batch.cfg) has ten regions with 26 checks. [Tx.stream_raw](../../verification/continuation/mssql.Tx.stream_raw.cfg) has eleven regions with 25 checks. Each region has a witnessed incorrect postcondition. Both use the transaction claim tag and require the exact pair of direct entry and visitor contracts, the corresponding `Conn` receiver continuation and its decoder. The [dependency checks](../../tools/llvm/continuation_pinned_adapter_tests.blood) reject substitution of an entry sample or decoder receipt for the receiver. This rule also applies on hosts without the sampled clock checks.

The batch caller forwards the original 24-byte SQL string descriptor. The raw caller forwards the 40-byte query and passes the visitor its byte vector in three words. The busy path skips delivery and restoration. Each returning delivery path restores the latest connection under the cancellation shield before publishing the query, byte count, driver diagnostic or visitor failure.

The [raw status check](../../verification/continuation/mssql.Tx.stream_raw.response.saw) runs with the count bytes unreadable on success. A separate [count transfer](../../verification/continuation/mssql.Tx.stream_raw.count.saw) reads exactly the live 64-bit field, only on that success arm. The wrapper binds the resulting register across pin return to [publication](../../verification/continuation/mssql.Tx.stream_raw.success.saw). For every count and every prior output image the caller writes only the success tag and count. The other 207 bytes must remain unchanged. The same assumptions on valid returned statuses, termination and exclusive ownership apply as for the query visitor.

```sh
cd tools
blood run --frozen -- symbolic --jobs 1 --target aarch64-apple-darwin \
  --subject mssql.Tx.simple_batch --subject mssql.Tx.stream_raw
```

## Streaming a prepared statement

The [compiled caller](../../verification/continuation/mssql.Prepared.stream.cfg) has 14 regions, 35 successful checks and one altered claim per region. Its prerequisites include both the [busy entry](../../verification/llvm/mssql.Prepared.stream.entry.saw) and [concrete callback adapter](../../verification/llvm/mssql.Prepared.stream.visit.saw), the claim and return contracts, [statement preparation](../../verification/continuation/mssql.prepare_statement.cfg) and the [typed receiver](#the-typed-stream-receiver).

* The command holds tag 1 and the original prepared pointer. A refused claim publishes the driver diagnostic without a pin return.
* The [execute operation](../../verification/continuation/mssql.Prepared.stream.operation.saw) borrows the statement at byte 1,000 of the same prepared object. It retains the parameter address and count for a live pointer with any count from zero to 2⁶³ − 1 and for the null empty view. This matches the entry’s signed count guard. Neither the statement fields nor parameter elements are initialized for this transfer check.
* A preparation error and a delivery error use the same return path. On successful preparation the request passes to the typed receiver with mode zero, the captured visitor and the original services. A visitor failure produces tag 2 without a driver diagnostic.
* Only successful delivery reaches the [104-byte result transfer](../../verification/continuation/mssql.Prepared.stream.project.saw). The caller disposes of the output vector at byte 80 exactly once. The [next transfer](../../verification/continuation/mssql.Prepared.stream.result.saw) starts with those 24 bytes unreadable, checks the complete cleared response and preserves the 80-byte query in both staging slots. Separate cases use arbitrary word images and real vector pointers.
* Each outcome after a claim returns the latest connection once under the checked cancellation shield before publishing the query or failure. The [edge checks](../../tools/llvm/continuation_prepared_stream.blood) also require the same pin in every return and reject changed call operands and branches.

The result assumes valid borrowed lifetimes, effects returning according to their contracts and a destructor that consumes exactly the supplied vector. It does not establish server execution, arbitrary callback behavior, or deallocation by the runtime. In particular, returning this pin does not release the prepared handle.

```sh
cd tools
blood run --frozen -- symbolic --jobs 1 --subject mssql.Prepared.stream
```

## Evidence required

- Compare packet and buffered output under all splits, coalescing, partial headers and alternating modes at boundaries. Check rejected mode changes leave the original reader usable.
- Deliver a row while the peer is withholding the next packet. Check callback stop, cancellation, failure, fragmented acknowledgement, racing DONE and a server error after visible rows. Count releases on both peers.
- Exercise both query forms, many result sets, a reply exceeding the buffered message limit, late errors, scoped transactions and same-session reuse against SQL Server.
- Check compiled size and mode guards with symbolic inputs. Check the recovery state machine over abstract schedules and match concrete traces against it. These obligations remain open wherever only examples have run.
