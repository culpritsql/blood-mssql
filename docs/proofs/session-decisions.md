# Session decision checks

The [session contract](../../mssql/session/session_model_tests.blood) explores reachable command histories, observable effects and progress under a finite deadline assumption. The [decision tests](../../mssql/session/decisions_tests.blood) also call the [session rules](../../mssql/session/session.blood) and [transaction rules](../../mssql/session/transactions.blood) directly. This reaches illegal handoffs that the sequence harness can refuse before they reach a function. It also distinguishes a protocol refusal, a transaction mismatch and a server error when each could eventually close the connection.

The finite model reaches 37 states and 346 edges through depth 10. Its output refinement covers 47 states and 388 edges through depth 9. The 22 stimuli include descriptor values 1 and `2^64 − 1`. Four negative controls detect premature reuse, clearing a wrong pin, duplicate ATTENTION and losing a descriptor. These counts are separate from the direct probes and the compiled contracts.

## Domains

The independent tables enumerate seven phases, seven events, five commands and twenty outer error kinds, including StatementBusy and CleanupFailures. A permission table indexed by command specifies the required initial transaction status. A separate table indexed by final status specifies which commands could have completed. An event table gives each event's permitted sources and unique destination. Expected outcomes never call the production transition functions.

The six wire descriptors are `0`, `1`, `2^32 + 1`, `2^63`, `2^63 + 1` and `2^64 − 1`. Flipping only bit 32 or only bit 63 of `1` leaves its low 32 bits unchanged. The high bit alone also has a zero low word. Each nonzero descriptor appears in both active and rollback-only states. Together with idle this gives eleven valid transaction states. Two synthetic zero-valued pins bring the local descriptor test to thirteen. They check the nonzero guard independently of equality.

A descriptor event is one of BEGIN, COMMIT or ROLLBACK with any of the six wire values. There are eighteen events. The 27 authorized command and initial pin pairs comprise six statements, one BEGIN, five COMMIT, ten ROLLBACK and five Savepoint requests.

## Exact comparison counts

The eleven tests perform **479,482** direct comparisons across the domains below. One comparison denotes a probe of a stated input and its expected outcome, including any associated state fields. Subcalls, assertions on totals and setup are excluded. Rows overlap in the behavior they observe.

| Rule | Probes | Domain and expectation |
| --- | ---: | --- |
| Event handoff | 49 | 7 phases × 7 events. Eight transitions succeed. The other 41 fail with a protocol error and preserve the phase. All preserve the pin. |
| Pin projection | 11 | Each valid transaction state has the expected public status and exact wire descriptor. |
| Permission | 385 | 7 phases × 11 pins × 5 commands. There are 27 permissions, 28 transaction refusals, 55 closed-handle refusals and 275 out-of-phase refusals. |
| Completion postcondition | 55 | 11 final pins × 5 commands. Twenty-three pairs satisfy the postcondition. |
| Retirement | 77 | 7 phases × 11 pins. Retirement always reaches the terminal phase with an idle transaction. |
| Descriptor change | 1,430 | 13 pins × 5 commands × 22 changes. Twenty of the 1,170 descriptor cases succeed. Four other change types preserve each of the 65 command and pin pairs. |
| Consecutive descriptor changes | 8,748 | 27 authorized pairs × 18 first events × 18 second events. No pair can satisfy one managed command. A following database change must remain unapplied. |
| Packet negotiation | 458,752 | All 65,536 unsigned sizes in every phase. Only opening accepts 512 through 32,767 inclusive. Every rejection preserves the preceding size. |
| Other environment changes | 63 | 7 phases × 3 first fields × 3 last fields. Distinct witnesses for database, language and collation check last-write order and preservation of the remaining fields. |
| Interrupt permission | 7,700 | 7 phases × 11 pins × 5 commands × 20 cause representatives. The 22 approvals are limited to a statement in the reading phase and either a request timeout or cancellation. A nested I/O timeout does not qualify. |
| Login flags | 112 | 7 phases × all 16 combinations of login acknowledgment, attention acknowledgment, failure and fatality. Only a clean login acknowledgment during opening authenticates. |
| Statement flags | 112 | The same flag grid with an active pin. Acknowledgments fail before any server classification. Only reading accepts ordinary completion or a recoverable failure. |
| Recovery handoff | 64 | 7 phases × 8 flag combinations without LOGINACK, plus 2 recovery phases × 4 control commands with an acknowledgment. A racing ordinary response never clears an outstanding ATTENTION. |
| Changes during recovery | 864 | 6 eligible statement pins × 2 recovery phases × 4 failure and acknowledgment pairs × 18 descriptor events. None can silently change the pin. |
| Completion with descriptor evidence | 1,026 | 27 authorized pairs × 2 failure states × 19 choices of absent or single descriptor event. There are 37 synchronized completions, 46 server errors and 943 transaction mismatches. A matching server rollback on a failed statement keeps the server error primary. |
| Withheld results | 34 | All 31 successful completions above and 3 commands after clean peer closure. A lost BEGIN result retires the pin. A lost statement or savepoint result poisons an active transaction. Acknowledged COMMIT and ROLLBACK remain ended. A closed session stays closed. |

## Compiled decisions

The [obligations](../../verification/obligations.json) associate the session rules with O05, R05, Q03, Q04, S01 and S02 and the transaction rules with Q03, R05 and S02. The [symbolic runner](../../tools/llvm/contracts.blood) checks all 16 functions across **19 LLVM proof goals and 16 altered postconditions**. Each altered postcondition must produce a counterexample on the same emitted function. These claims concern individual decisions on the [pinned build](../../verification/llvm/README.md).

| Compiled functions | Domain and result |
| --- | --- |
| [next_phase](../../verification/llvm/mssql.next_phase.saw), [transition](../../verification/llvm/mssql.transition.saw), [retire](../../verification/llvm/mssql.retire.saw) | Every phase and event. An invalid transition returns a protocol error and preserves the whole session. Retirement clears the pin and descriptor from any phase. |
| [status_of](../../verification/llvm/mssql.status_of.saw), [descriptor](../../verification/llvm/mssql.descriptor.saw), [mark_rollback_only](../../verification/llvm/mssql.mark_rollback_only.saw) | Every transaction tag and all 64 descriptor bits. Idle projects to zero. Marking preserves the descriptor, including its high bit. |
| [allow_command](../../verification/llvm/mssql.allow_command.saw), [require_ready](../../verification/llvm/mssql.require_ready.saw), [check_completion](../../verification/llvm/mssql.check_completion.saw) | All five commands, including Savepoint, and all transaction tags. The two transaction checks verify success versus refusal. Admission also checks phase precedence and the particular refusal class. |
| [transaction_change](../../verification/llvm/mssql.transaction_change.saw), [apply_changes](../../verification/llvm/mssql.apply_changes.saw) | All seven change tags. The single transaction reducer checks acceptance and the resulting pin on success. The list contract checks every session field after the successful prefix, including on failure. |
| [authenticate](../../verification/llvm/mssql.authenticate.saw), [complete_response](../../verification/llvm/mssql.complete_response.saw), [discard_response](../../verification/llvm/mssql.discard_response.saw) | All 16 reply flag combinations, every phase, all pin values and each applicable command. Two goals per function distinguish a reserved vector and a null empty vector. Check the exact error class and resulting state, including partial changes before refusal. |
| [can_interrupt](../../verification/llvm/mssql.can_interrupt.saw), [withhold_result](../../verification/llvm/mssql.withhold_result.saw) | Every phase and command. Only top-level Timeout and Cancelled can qualify among the 20 error tags. A withheld BEGIN retires. A withheld statement or savepoint can restrict an active pin without replacing its ID. |

The [shared session specifications](../../verification/llvm/sessions.saw) use separate allocations for each input object and the result. The 80-byte session includes two string representations, the transaction, packet size, collation, phase and UTF-8 setting. The phase and transaction tags are valid. Other words can vary, including an unused idle descriptor or a synthetic zero-valued active pin. A replaced old string must need no free, and its incoming replacement must need no deep clone. Untouched string fields are opaque. The contracts check the outer failure tag and the nested Protocol tag for wire errors. They leave error text and heap operations outside the proof.

The [decoder](../../tds/response/environment.blood) admits at most 256 changes. The compiled list proof covers lengths zero through two, and every longer admitted length when the independent specification predicts rejection in the first two changes. It initializes only those two entries and checks that no later data is needed. The reply decisions cover zero or one change. For vector capacities through 256 they also cover longer lists rejected by the reply flags or the first change. Those cases leave the tail uninitialized. The unexamined query result and server diagnostic fields are left uninitialized in the proof. A successful longer list is addressed by the induction below and the concrete tests.

## Induction over change lists and command histories

[session.smt2](../../verification/smt/session.smt2) checks **23 obligations, 23 nonempty domains and 22 negative controls**. The first thirteen groups describe the session. The last ten extend the same transition to [transaction callbacks](guarded-transactions.md). The 72-bit session state combines phase, pending command, transaction tag and all 64 descriptor bits. Free variables range over every input satisfying the stated invariant. This is a handwritten composition of the function contracts and caller policies. It does not derive a transition system automatically from LLVM.

1. For a fixed expected command, summarize an accepted change prefix by a witness. Zero means no descriptor event. A witnessed BEGIN creates the exact nonzero wire ID. A witnessed COMMIT or ROLLBACK ends the matching prior ID. The next step checks the current pin while the summary describes the original pin. A second descriptor event must fail. Packet-size changes require opening and a legal size. Ordinary environment fields preserve the pin. The relative offset of each 32-byte slot and the decreasing number of entries remaining are checked through the decoder cap. Induction assumes the loop visits entries in order and returns at the first fault.
2. Start in Opening with no descriptor. Each step preserves valid pins and restricts an outstanding command to the permission of its starting pin. Login requires clean acknowledgment, no redirect, a live boundary and timely handoff. A local refusal leaves the current owner untouched. A retired owner stays closed.
3. On ordinary completion, matching descriptor evidence is mandatory for BEGIN, COMMIT and full ROLLBACK. Neither SAVE nor ROLLBACK TO may supply such evidence. A failed statement without descriptor evidence leaves an existing transaction rollback-only. A matching server rollback on that failure keeps Server primary and retires the connection. A wrong descriptor fails before reuse. A proper peer close still ends usability after a known completion.
4. Only a reading statement with a driver timeout or cancellation can enter recovery. A stream already at end of message consumes the ordinary completion and withholds its result. Otherwise one racing DONE can precede the attention acknowledgment. A second racing DONE, fatal error, change fault, failed cleanup or unusable acknowledgment boundary retires. Successful acknowledgment preserves the pin and requires rollback if one exists.
5. The authority invariant rules out replacing a live descriptor. A new live ID comes only from a matching BEGIN. A live connection can lose a previous ID only after matching transaction control. Rollback-only cannot become committable again. Under progress, the outstanding work descends from Sending to Reading, Cancelling, Raced and settlement, with ranks 4 through 0. Opening has rank 1. Pauses and refused starts may stutter. Eventual settlement requires eventual progress events.

The separate [identity proof](../../verification/smt/identity.smt2) checks projection to zero, equal and unequal descriptor classes and distinguishes ROLLBACK TO from full rollback. It also checks the independent runtime IDs used by the optional provider. The provider has no Savepoint call.

The induction relies on [release_exchange and terminal handling](../../mssql/connection/exchange.blood), [recovery](../../mssql/connection/attention.blood) and [login publication](../../mssql/connection/login.blood). The [reply grammar](server-wire.md) must reject LOGINACK during cancellation. The compiled discard function checks fatality, change errors, command, phase and the attention bit. It does not independently reject a synthetic LOGINACK. A rejected change list can leave prior updates on a private session. The caller must retire that state before exposing a reusable connection.

## Negative control and reproduction

In an isolated source mutation, comparing only the low 32 bits of the rollback descriptor allowed an incorrect rollback. The test `transaction changes compare all 64 descriptor bits and reject zero` failed at its refusal assertion. The [client mutation checks](../../tools/proofs/session_mutants.blood) target production decisions with isolated test witnesses.

Use Blood 0.0.30 with a private compiler store in `SESSION_DB`. The two session files contain the eleven decision tests and one sequence refinement. They passed in native guard, native release and VM modes. See the [solver instructions](../../verification/smt/README.md) for the ordered proof transcripts.

```text
blood test mssql/session --frozen --engine native --guard --db "$SESSION_DB"
blood test mssql/session --frozen --engine native --release --db "$SESSION_DB"
blood test mssql/session --frozen --engine vm --db "$SESSION_DB"
blood lint mssql/session --frozen --db "$SESSION_DB"
z3 -smt2 -t:3000 -T:30 verification/smt/session.smt2
z3 -smt2 -t:3000 -T:30 verification/smt/identity.smt2
```

## Limits

The direct tables sample descriptors. The compiled checks quantify all descriptor bits within each stated domain. The induction extends the projected state rules to arbitrary finite histories. It assumes valid decoded representations, the stated caller behavior, vector ownership and iteration order. It excludes general heap-string operations, the full compiled change loop on successful long lists, arbitrary callback or network behavior, compiler correctness and server semantics. See [client evidence](client.md) for the surrounding ownership and transport checks.
