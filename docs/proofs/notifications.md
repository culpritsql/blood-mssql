# One-shot SQL Server query notifications

SQL Server registers interest in the
result of an eligible query. It reports invalidation once. The caller
must read the result again and request another notification to continue
watching. Invalidation can also mean timeout, permission failure,
unsupported query or a schema change.

## Responsibilities

* The application provisions a dedicated queue and service, grants
  permissions, chooses an eligible query and SET options, and generates
  a distinct correlation string per active request. The service must
  only accept query notifications. Ending one conversation removes its
  remaining messages. This API cannot serve as a general broker listener.
  One application may dispatch several registrations on the same queue. The driver
  never drops or drains that queue implicitly.
* `tds` owns the request header. A borrowed notification value supplies
  the correlation text, deployment options and an optional timeout. A
  private plan checks those fields, header and message budgets and the
  negotiated packet bound. Only a successful plan may write a batch or
  sp_executesql payload. Reuse normal binding and validation.
* `mssql` submits the request through the normal statement lifecycle.
  Preserve the session descriptor, encoding options, deadline, error
  classification, ATTENTION behavior and shutdown owner. Neither
  transaction management nor unrelated statements inherit a subscription.
  A completed query alone does not confirm registration.
* Use any idle connection to the service database for a receive. To run
  other SQL concurrently, dedicate a separate connection to the receiver.
  Use a short server wait under one absolute deadline
  for BEGIN, RECEIVE, END and COMMIT. Rollback uses its own shielded
  cleanup allowance. Return one message or an empty result. Finite waits allow
  cancellation without background polling, shared tasks or a hidden
  socket. Quoting each of the queue's schema and name as one identifier
  keeps dots and closing brackets inside that component. Bind timeout
  as a parameter.
* Read and settle one conversation under one owned transaction. Transfer
  the conversation identifier, message type and body into the result
  before ending that conversation. Commit after both operations succeed.
  Interpret server-side query invalidations, errors and system messages
  as deliveries. An SQL command error or invalid row is different. Roll
  back after one such failure and surface it. Never replay a destructive
  read. A [repeated receive rollback](https://learn.microsoft.com/en-us/sql/database-engine/service-broker/removing-poison-messages)
  can disable a queue. Investigate deterministic failures before retrying.

## Using a subscription

The [live example](../../tests/live/notification_tests.blood) shows the required
SET options, the bound variant of the query and the error paths. Given
an eligible query, an idle connection to the service database and the
[fixture's queue and service](../../tests/sql/setup.sql), a registration
and one bounded receive look like this.

```blood
let registration = tds.QueryNotification {
    user_data: "line-17-revision-8",
    options: "service=BloodNotifications;local database=blood_lab",
    timeout_seconds: .Some(60),
}
let current = c.query_with_notification(
    "SELECT id, revision FROM dbo.notify_target WHERE id = @P1",
    registration, .Some([.Int(1)]),
)?
let queue = mssql.NotificationQueue { schema: "dbo", name: "notify_inbox" }
let delivery = c.receive_notification(queue, 1_000)?
```

Omit the third argument for a SQL batch. Supplying an argument list,
including an empty one, selects the parameterized RPC path. The current
results are independent of any later broker message. An empty wait can
return `.None` with the subscription still active. The caller must handle
both `mssql.Error` and `mssql.NotificationReadError`.

| Receive result | Meaning for the application |
| --- | --- |
| Success | COMMIT was acknowledged. A present message now belongs to the caller. |
| `.BeforeCommit(cause)` | No COMMIT was sent by this operation. Inspect the error, connection state and any separate rollback failure. |
| `.CommittedLate { cause, message }` | The server confirmed COMMIT before the final cancellation or deadline check. Preserve the message. |
| `.CommitUnconfirmed { cause, provisional }` | COMMIT may have taken effect. Reconcile this delivery with application state before deciding what to do next. |

The queue should be dedicated to this consumer or managed by an
application dispatcher. Correlation values may have meaning to other
readers. The SQL Server lab grants the application permission to
subscribe, send to this service and receive from the inbox and
`dbo.QueryNotificationErrorsQueue` in its disposable database.
Review access to the shared error queue separately in a production
database. No administrative monitoring permission is needed by the client.

## Request framing

[MS-TDS §2.2.5.3](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/e17e54ae-0fac-48b7-b8a8-c267be297923)
permits type 1 on SQLBatch and RPCRequest only. Preserve exactly one
type 2 descriptor including outstanding count 1. Count the four-byte
total, the 18-byte descriptor and exactly one type 1 header. Require
all headers in the first packet, allowing eight bytes for framing.
The caller uses the same negotiated size for encoding and framing. The SQL text or RPC
body can continue across packets. All lengths are little-endian.

[The notification header](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/e168d373-a7b7-41aa-b6ca-25985466a7e0)
contains its own four-byte length and two-byte type. Both Unicode
fields carry their byte lengths in two bytes. Count UTF-16 code units,
including surrogate pairs, before multiplication. Reject empty fields,
embedded NUL, an oversized correlation string, overflowing deployment
text and a zero explicit timeout before exposing a frame. Omission
selects the server default. Do not retain or print the raw fields in
diagnostics.

The wire specification describes milliseconds, while the
[client contract](https://learn.microsoft.com/en-us/sql/relational-databases/native-client/features/working-with-query-notifications)
and [server view](https://learn.microsoft.com/en-us/sql/relational-databases/system-dynamic-management-views/query-notifications-sys-dm-qn-subscriptions?view=sql-server-ver17)
describe seconds. `timeout_seconds` follows SQL Server. In the live
fixture, the server independently reported the encoded values 61 and 4
as seconds. A four-second registration can still take tens of seconds
to deliver its timeout event. The separate `wait_ms` on a receive
controls the broker wait in milliseconds. Allow additional time for
network, transaction and cleanup work.

## Lifetime and failure

A request borrows text and arguments until binding. The session owns its
outbound bytes and all later reads. A successfully installed subscription
belongs to SQL Server and may outlive either connection. Cancelling a
local receive cannot cancel a server subscription. Driver shutdown has
no authority to kill subscriptions. The service must account for
outstanding registrations until they expire or fire. The listener
returns the next message even if its correlation belongs to a different
request. Never silently consume an unmatched message in a filtering loop.
Registration can survive a transaction rollback. Resubmitting an
identical request can renew an existing subscription.

Use [RECEIVE](https://learn.microsoft.com/en-us/sql/t-sql/statements/receive-transact-sql?view=sql-server-ver17)
and [END CONVERSATION](https://learn.microsoft.com/en-us/sql/t-sql/statements/end-conversation-transact-sql?view=sql-server-ver17).
Use an ordinary END, never administrative cleanup. Preserve broker
errors and unexpected message types for the application. Do not rely on
a client-side XML parser with network or file access.

## Review decisions

* Keep the ordinary batch and RPC entry points. Bind optional notification
  data to a single operation. In particular keep the legacy RPC planner,
  add the notification size to its result once and share the argument
  writer. No second 16 MiB buffer or payload rewrite is needed.
* Both lengths count UTF-16 bytes. The fixed sizes are 22 ordinary bytes,
  10 additional bytes before the two fields and four optional bytes.
  Use a combined 237 units with no timeout at packet sizes 514 and 513.
  The latter is a legal packet size that misses the boundary by one.
* Validate identifiers and the wait interval before BEGIN. Require
  a single result set with exactly the expected GUID, text and binary
  columns. A wait with no rows succeeds. Preserve an empty body and a
  NULL body separately. Bind the received handle as a GUID to END.
* The ordinary transaction callback releases its return value if COMMIT
  signals an error. A late cancellation after a verified COMMIT would
  then lose a consumed message. Keep the delivery beside the commit
  decision. On a confirmed late completion transfer the message with the
  warning. On unconfirmed COMMIT preserve the provisional message and
  distinguish it from a confirmed settlement or a precommit failure.
  Before COMMIT, any reported outcome is for the failed command only.
  Retain secondary rollback and shutdown diagnostics on the connection.
  Never display a message body or raw notification options by default.

## Evidence and remaining work

* [Wire fixtures](../../tds/requests/notification_tests.blood) include
  fixed bytes for batch and RPC, a nonzero transaction descriptor,
  absent and explicit timeout, surrogate pairs, a full minimum packet,
  one byte too few and ordinary statement suffixes across packets.
  [Large cases](../../tds/requests/notification_limit_tests.blood) exercise
  exact and overflowing 16 MiB requests. The [layout proof](../../verification/smt/notifications.smt2)
  covers the byte budgets, timeout, first-packet test and continuation
  arithmetic. It models the protocol arithmetic independently of execution.
* The compiled [field counter](../../verification/llvm/tds.notification_field_bytes.saw)
  checks all 16-bit budgets, empty and over-limit descriptors, canonical
  single scalars, ASCII prefixes through 23 bytes inline or 31 externally,
  and selected mixed-width boundaries. For a final scalar after ASCII,
  the input model places four bytes, including any padding, within seven
  fixed positions. Before issuing a partition receipt, the verifier
  checks that every input byte matches a direct write at the end of the
  prefix. It then checks a unique destination for each of the seven
  positions and the exact start of the four-byte field for widths 1–4.
  The [header size](../../verification/llvm/tds.notification_header_bytes.saw)
  checks both length words, packet sizes, and the optional timeout.
  [Batch](../../verification/llvm/tds.encode_notified_batch.saw) and
  [RPC](../../verification/llvm/tds.encode_notified_rpc.saw) contracts
  cover early refusals with unreadable later inputs. The vector scan at
  32 bytes and above and arbitrary mixed Unicode still need direct proof.
* The [plan](../../verification/llvm/tds.plan_notification.saw) and
  [writer](../../verification/llvm/tds.push_notification_headers.saw)
  take two independently chosen nonzero Unicode scalars, each inline
  or externally borrowed. For a matching plan and sufficient initialized
  storage through 16 MiB, the writer checks the cursor, backing pointer,
  capacity and an arbitrary byte chosen before the call. This covers
  the prefix, both headers and all unused storage. Allocation, growth,
  arbitrary-length field contents and the end-to-end success path from
  public request to packet stream remain open.
* The [queue statement](../../verification/llvm/mssql.receive_statement.saw)
  and [transaction owner](../../verification/llvm/mssql.Conn.receive_notification.saw)
  reject every wait above 2,147,483,647 without inspecting either name.
  For every shorter wait, each component is tested with external lengths
  385 through 2^63−1, empty or single whitespace input, and three bytes
  consisting of arbitrary ASCII, NUL and a closing bracket. An invalid
  schema leaves the queue name unreadable. Cases rejecting the queue name
  use a one-byte schema in 33–127. Each check preserves the exact
  configuration diagnostic. The owner returns `BeforeCommit` with
  `Bind` and `NotSent` under the [clock assumption](deadlines.md).
  The [append checks](../../tools/llvm/binding_stacks.blood) retain the
  separator and timeout calls with their exact sites, literal bytes
  and destination buffers. Each helper has a declaration only, so
  reaching either call fails verification.
* The [RECEIVE builder](../../verification/continuation/mssql.receive_statement.cfg)
  continues through both validation results. It requires the direct
  identifier and quoting checks. The [caller](../../tools/llvm/continuation_queue_control.blood)
  validates the schema before the name and quotes each only after both
  checks succeed. Either failure preserves the six-word error, including
  separate pointer cases. For every wait the high bit selects exactly
  the values above 2,147,483,647.
  The successful path constructs the qualified name with a single period,
  moves its descriptor, sets the 83-byte WAITFOR prefix and appends the
  14-byte `), TIMEOUT @P1` suffix. The [append checks](../../tools/llvm/continuation_queue_append.blood)
  cover the fast writes, the ownership and room decisions, and the same
  literal arguments on both growth paths. The suffix size check uses
  a 65-bit sum and excludes unsigned overflow on the owned path in
  accordance with the emitted addition. All three release decisions
  use the full signed capacity. Publication preserves both a live
  pointer and a raw first word in separate checks. The continuation
  assumes successful quoting, formatting and growth satisfy the string
  ownership and capacity contracts, and assumes correct destruction.
  It does not execute the allocator or verify arbitrary-length contents
  produced inside those calls.
* [Broker dispatch](../../verification/llvm/mssql.broker_statement.saw)
  and [receive and end](../../verification/llvm/mssql.receive_and_end.saw)
  reject every busy, closed or rollback-only RPC state at every absolute
  deadline. They cover inline, external and null-empty SQL descriptors,
  bounded waits and, at dispatch, live or null-empty value slices.
  Only the SQL boundary byte is supplied for nonempty external text.
  These checks leave command execution and settlement outside their scope.
* The [Broker continuation](../../verification/continuation/mssql.broker_statement.cfg)
  verifies the caller around preparation and execution. Eight regions
  cover the same three string layouts and value-slice authorities, the
  strict two-byte policy, the 88-byte request, the 208-byte diagnostic
  from either refusal, and the 104-byte response. The checked caller
  passes through its deadline. It drops the final output vector once
  before examining the status. The actual optional-integer equality
  accepts only a present zero across the full signed 32-bit domain.
  The absent case leaves the status payload unreadable. On acceptance,
  the result keeps its three vector identities and status. Rejection
  drops the query first and reports the exact completed shape error.
  Both exits clear the response slot. Separate opaque-byte and typed
  descriptor checks cover the moves. The typed vector cases assume
  disjoint storage with positive capacity below 2^48 and bounded
  length. These are checks of ownership transfer, including destructor
  identities and operands. They assume the two commands return valid
  outcomes and the destructors honor their ownership contracts.
* The [RECEIVE and END continuation](../../verification/continuation/mssql.receive_and_end.cfg)
  verifies the caller between the Broker and decoder returns. The first
  RPC has one integer argument with the original 32 wait bits. Only a
  decoded message reaches the second RPC, which uses the same deadline,
  the literal `END CONVERSATION @P1` and one GUID containing exactly the
  provisional conversation ID. The [direct admission checks](../../verification/llvm/mssql.receive_and_end.saw)
  inspect the immutable string header, its pointer to the 21-byte global,
  length 20, zero capacity and every byte through the trailing NUL.
  The continuation checks that END borrows this exact header and
  preserves the 16-byte conversation ID in its typed GUID argument.
  A failed END or a nonempty result-set
  vector drops the provisional owner. The vector emptiness check executes
  on all counts below 2^48. The success arm transfers all 64 message bytes.
  Both message moves independently preserve the typed fields for every
  pairing of an inline or external name with a guarded, empty or NULL
  body. External storage is disjoint with positive eight-byte aligned
  capacity below 2^48, length at most capacity and a zero guard.
  The CFG check binds both statements, the decoder, each argument drop,
  the query drop and both message release sites. Those checks assume
  valid returned values, preservation of read-only arguments and correct
  destructor effects. The inactive optional-message destructor must be
  unreachable. The END literal has no release. The continuation stops before
  transaction settlement.
* The [transaction continuation](../../verification/continuation/mssql.Conn.receive_notification.cfg)
  verifies settlement around returned effects. Its entry borrows the same
  976-byte connection as the direct check. The
  [budget read](../../verification/continuation/mssql.Conn.receive_notification.budget.saw)
  selects the request timeout at byte 952. Substituting the cleanup timeout
  at byte 960 must fail the check. The queue receives the original wait
  and both names. A failed validation returns
  `BeforeCommit` with the original error kind at `Bind` and `NotSent`.
  On success the caller constructs BEGIN with current isolation. BEGIN,
  RECEIVE and COMMIT all reuse one deadline. BEGIN failure bypasses
  rollback. The returned status and the full signed SQL capacity govern
  the three drop sites. Only capacities 1 through 2^63−1 require a drop.
  A RECEIVE failure saves the original diagnostic before rollback.
  A successful RECEIVE constructs COMMIT. On COMMIT failure the original
  diagnostic and provisional option go to the classifier before cleanup.
  A successful COMMIT saves the option instead. Each of these three paths
  calls rollback once inside the defer shield, restores the prior depth
  and publishes exactly its own saved result. The
  [control checks](../../tools/llvm/continuation_notification_control.blood)
  bind the owner, host, deadline, status, storage and release operands.
  The [transfer checks](../../verification/continuation/mssql.Conn.receive_notification.classified.saw)
  include the full 288-byte classification, partially initialized errors,
  both late reasons, an absent option and the same six typed message
  layouts and guards as the RECEIVE continuation. They assume that the
  effects return valid results, respect their borrows and honor destructor
  contracts. The clock read, SQL construction, transaction execution,
  server state and the runtime behavior of deferred cleanup remain
  separate obligations. These continuation checks confer no unconditional
  direct execution credit for the public entry.
* The [receipt model](../../verification/smt/receipt.smt2) checks shape,
  settlement, deadlines, ownership and cleanup decisions. The compiled
  [column check](../../verification/llvm/mssql.notification_columns.saw)
  checks arity and SQL tags. The [delivery decoder](../../verification/llvm/mssql.read_notification.saw)
  consumes an owned result with empty counts and diagnostics. It preserves
  all 128 handle bits. For external names and binary bodies it checks
  both descriptors, every backing byte and the guard, with disjoint
  positive 8-byte-multiple capacities below 2^48, length at most capacity
  and name length at least 24. Immediate disposal and deferred disposal
  start with empty worklists. The latter must post the original set, row
  and cell buffers in order, at zero live length with the original
  capacities and the matching three disposal callbacks.
* The same decoder distinguishes an empty wait with the declared columns,
  SQL NULL and present zero-capacity binary. The last two preserve every
  byte of the inline name descriptor at lengths 0–23. Shape refusals cover
  zero or two sets, zero through three metadata entries with every invalid
  tag combination drawn from the 27 represented SQL types, two empty rows,
  row widths 0–4 except three, all other typed NULL bodies and NULLs in
  either required field. The NULL conversation case includes separate
  type name and body allocations in the same capacity range. The
  [identity check](../../tools/llvm/notice_identity.blood) follows both
  name guards and the body presence check to their disposal calls. Their
  operands must be the same descriptors transferred to the caller on
  GUID success. Each refusal must return the exact shape message at
  Result with Completed. These are specific owner layouts with empty
  column names and no extra metadata. They do not prove arbitrary nested
  cleanup, text validity or arrival over a connection.
* The [settlement classifier](../../verification/llvm/mssql.notification_commit_error.saw)
  covers an unsent COMMIT with no message and both sent outcomes with
  arbitrary carrier bytes. Separate pointer-bearing checks track sent
  deliveries. For a present message with an unsent COMMIT, the classifier
  must preserve the separate external diagnostic. The rejected message
  has an owned body and either an inline one-byte name or an owned
  external name in the capacity range above.
  The [release gate](../../tools/llvm/notice_release.blood) follows NotSent,
  presence, field offsets, the optional byte-vector niche and capacity
  to a unique sized release of the original pointer at unit stride.
  The [negative tests](../../tools/llvm/notice_release_tests.blood)
  reject changed decision edges, operands and call counts.
* Both owners use the [checked release path](response-loops.md) with
  an empty slab, cache disabled and an aligned zero guard. LLVM promotes
  the string address before outlining the cold release path. The
  [string check](../../tools/llvm/metadata_address.blood) requires both
  fast and slow runtime alignment probes. The fast path must exit before
  the guard load on nonpositive capacity or a null address. For the
  decoder, LLVM SimplifyCFG then folds the metadata view's disjoint
  storage branch. The proofs use one non-migrating thread and check all
  27 runtime slot uses. They cover the release calls and restoration of
  worker state, with worklist spill and host reclamation outside scope.
* The encrypted peer checks [submission](../../mssql/fault/notification_submission_tests.blood),
  [delivery](../../mssql/fault/notification_read_tests.blood) and
  [cancellation](../../mssql/fault/notification_interrupt_tests.blood).
  It checks the exact commands and handle releases when cancellation
  interrupts BEGIN, RECEIVE, END, or COMMIT. It distinguishes a
  rejection before COMMIT from an interrupted send and a lost reply.
  Responses remain readable after closing the connection and peer.
* [Live cases L88–L90](../../tests/live/notification_tests.blood)
  check registration surviving rollback, an update on another
  connection, re-registration and expiry, an empty wait, denied
  permission and cancellation. The update and timeout messages carried
  `change/data/update` and `change/timeout/none` respectively, with
  their distinct correlation strings. An independent SQL client checks
  [subscription observations and final state](../../tests/sql/readback.sql).
  These observations cover the configured SQL Server 2025 lab. Server
  durability, asynchronous broker scheduling, distributed queues and
  general exactly-once processing remain outside the proof.
