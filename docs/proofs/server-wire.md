# Server reply proof obligations

These checks cover the server-to-client token decoder for [O05 and R01–R07](../conformance.md) in the supported [MS-TDS revision 42.0](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/) profile. The input is one already assembled TDS 8.0 message and a caller-supplied reply kind. The [public decoder](../../tds/response/decoder.blood) returns a complete reply or a structural failure, which can retain the first fully validated ERROR diagnostic. A structurally complete reply may itself report server failure.

## Exact state exploration

The [grammar model](../../tds/response/grammar_tests.blood) offers 23 actions, including illegal actions, at each reachable state. Its projection retains completion, row phase, procedure and return status presence, acknowledgment, failure and fatality. Blood's `verify` library checks the model against `read_reply_token` and `finish_reply`, including refusals. The model abstracts payloads, multiplicities and resource limits.

| Reply kind | States | Edges | Depth | Boundary rule |
| --- | ---: | ---: | ---: | --- |
| Login | 18 | 57 | 4 | Success requires a LOGINACK |
| Query | 34 | 343 | 5 | A final completion is required. DONE can resume the parent batch after trigger work. |
| Rpc | 34 | 283 | 5 | Successful outer procedure requires its own status and DONEPROC |
| Cancel | 40 | 376 | 5 | A racing SQL batch leaves attention unacknowledged |
| CancelRpc | 40 | 316 | 5 | A successful racing RPC needs the outer status and DONEPROC. A direct DONE_ATTN can interrupt an unfinished procedure. |

The [return status rule](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/ed493f4c-f63d-4173-9476-e64261400119) still applies to an ordinary RPC completion in the [Sent Attention state](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/61fb4f9d-95ec-4171-8d4b-dac4eb16149f). A failed RPC can terminate before returning a status. Both cancellation modes suppress result sets, counts and procedure status. Only DONE_ATTN acknowledges cancellation.

MS-TDS §2.2.7.7 requires DONEINPROC to be followed by DONEINPROC or DONEPROC. SQL Server 2025 emitted two DONEINPROC tokens followed by DONE for a SQLBatch INSERT with an AFTER trigger running SET NOCOUNT OFF and writing an audit row. The [completion rule](../../tds/response/completion.blood) accepts this transition for Query and Cancel only. The parent's DONE may be final or carry MORE. Sections 2.2.7.6–8 leave CurCmd opaque to TDS, so a client cannot distinguish a trigger from any other batch with the same token shape. This compatibility exception therefore accepts that shape even when no trigger ran. DONEINPROC still requires MORE, an ordinary RETURNSTATUS still requires DONEPROC and the rule for direct DONE_ATTN is unchanged.

The [trigger fixtures](../../tds/response/fields/done_tests.blood) replay the observed 39-byte response in both modes. The buffered query returns both statement counts in order, `[1, 1]`. The buffered cancellation race exposes neither count and does not acknowledge ATTENTION. The incremental decoder checks both outcomes at each of the 40 split positions, interrupting the cancellation case after the first fragment. A second fixture distinguishes the two counts, resumes with MORE and decodes another set. RPC and CancelRpc reject the same ordinary transition even with a later valid status or a terminal failure bit.

Under weak fairness of the input boundary, every grammar path eventually settles in publication or rejection. This assumes a finite message. Connection retirement, deadlines and waiting for attention acknowledgment belong to the [client](client.md).

The [client's RPC race test](../../mssql/fault/racing_rpc_tests.blood) separately exercises the call into this decoder. Its 28 encrypted simulated-peer scenarios cross cancellation and timeout with autocommit and an active transaction. Each combination covers direct acknowledgment, interruption within a procedure, a successful racing result, a server error, missing and stale outer status, and a missing acknowledgment. The peer checks the original RPC, exactly one ATTENTION and the transaction descriptor. Recovery must permit a fresh query after any required rollback. An incomplete or malformed exchange must retire the connection.

The [aggregation model](../../tds/response/aggregation_tests.blood) explores up to four concrete Query tokens with a one-column nullable INT, two row forms, ERROR, zero and nonzero counts, procedure summaries and a final marker. Its graph has 613 states and 1,368 edges at depth 5. Output refinement preserves 1,232 concrete snapshots and 2,294 edges at depth 4. Every accepted prefix is also decoded as a complete message, checking truncation, ordered sets, typed nulls, counts and first-error retention.

The [notice model](../../tds/response/proof/notice_model_tests.blood) and [publication driver](../../tds/response/proof/publication_tests.blood) check a different projection. Each reply kind has 31 abstract states and 283 edges at depth 3. Keeping concrete wire order in snapshots gives 44 realizations and 387 edges at depth 2. All terminal transitions share one settled state. Its incoming outputs are checked separately.

* The prefix is a LOGINACK for login. The other kinds start with a counted integer row, DONEINPROC and RETURNSTATUS.
* The decoder sees zero, one or two notices drawn with repetition from two distinct INFO messages, recoverable ERROR, fatal ERROR, database change and language change. Interleavings remain distinct even when per-channel order is identical.
* Each of the 43 traces has eight endings. These are ordinary completion, DONE_ERROR, DONE_SRVERROR, attention acknowledgment, missing completion, an invalid ERROR envelope, an unsupported token and a further ERROR after final completion.
* Across all five kinds, `try_refine_out` checks 1,720 terminal decisions. There are 731 complete replies and 989 structural failures. A complete reply must match all flags, first diagnostic, ordered INFO and environment sequences, columns, rows, counts and signed status. Server failure and cancellation suppress data, counts and status. Structural failures must match the error category and retained diagnostic.

## Direct finite checks

Each count below measures executions of a stated comparison against shipping Blood code. Setup and sanity checks are excluded. Some checks seed private counters or flags directly, including combinations that normal token ordering would exclude. Those probes test local guards. The state models separately establish reachability within their alphabets. Domains overlap across rows. The counts measure probes, so they cannot be interpreted as unique messages, path coverage percentages or a Cartesian product of all fields.

| Check | Probes | Domain and independent expectation |
| --- | ---: | --- |
| [DONE](../../tds/response/fields/done_tests.blood) · R03 | 1,071,235 | Every status word × three tags × five initial kinds. All 64 supported bit patterns × thirteen active kind/phase pairs × three error histories × three tags × three counts. Of the 22,464 active-context probes, 6,768 succeed. Every shorter prefix and every CurCmd on fixed witnesses. Numeric ranges classify flags independently of production masks. |
| [COLMETADATA](../../tds/response/fields/columns_tests.blood) · R01 | 655,360 | Every flags word and every count with definitions absent. Four type witnesses each vary all low words under high zero, nonzero high words over low 0x0050 and the maximum UserType. Padding, unsupported extensions, reserved identifiers and timestamp narrowing are distinguished. |
| [ROW and NBCROW](../../tds/response/fields/bitmap_tests.blood) · R02 | 158,032 | All one-byte maps at widths 7 and 8, all two-byte maps at 9 and 16 including padding, every prefix and single-field contradiction on nine-column patterns, and retained/discarded phase transitions. Repeated division supplies expected null positions independently of bitmap indexing. All 12,544 incomplete rows and 13,824 contradictory fields also check the exact reader position on failure. The [partition proof](../../verification/smt/lengths.smt2) checks coverage in both directions. Each ordinary ROW is shared across padding variations of the following NBCROW. Every bitmap is decoded and compared to both the ordinary row and the ordinal oracle. |
| [ENVCHANGE](../../tds/response/fields/environment_tests.blood) · R05 | 1,248,508 | Every change code × kind. Every outer length and every embedded length pair on each of seven fixed forms. Complete shape grids for collation and descriptors, boundary name lengths, decimal USHORT candidates and ASCII insertions into 512. |
| [Dispatch](../../tds/response/proof/dispatch_tests.blood) · R07 | 3,840 | Each octet × five kinds as the sole tag, after a complete ERROR and after a successful terminal reply. A 12-tag allowlist separates truncation or bad placement from unsupported input. All post-terminal data fails. |
| [LOGINACK](../../tds/response/proof/login_tests.blood) · O05 | 70,656 | Each interface × kind × acknowledgment history. Every USHORT envelope, every declared name length on a one-unit body, every complete BYTE-sized name and each octet in each version position. Only interfaces 0 and 1 qualify. TDS 8.0 is established before LOGIN7 under section 1.7. |
| [ERROR and INFO](../../tds/response/proof/diagnostic_tests.blood) · R04 | 395,522 | Both tags × every state/class pair and each outer USHORT. All message lengths and all server/procedure length pairs on a fixed ERROR witness. Number and line vary through every octet in each position. Complete short names use complementary lengths, plus two 65,534-byte bodies. |
| [ORDER](../../tds/response/proof/order_tests.blood) · R06 | 196,644 | Every envelope length on a three-ordinal permutation and every ordinal at widths 1 and 4,096. A 17-column list checks zero and out-of-range entries at every position, exact capacity and one extra. |
| [RETURNSTATUS](../../tds/response/proof/status_tests.blood) · R06 | 131,104 | All low words over one negative high word and all high words over one fixed low word. Eight endpoints and every cut of a second status after nested completion in each non-login kind. Widened arithmetic predicts signed values. |
| [Text fields](../../tds/response/proof/text_tests.blood) · O05, R01, R04, R05 | 1,484 | All ordered pairs from nine UTF-16 boundary units in twelve carriers. These include previous names and the ignored program name. Arithmetic reconstruction predicts 29 valid pairs per carrier. All 256 column name lengths are also checked complete and one byte short. |
| [Adjacent fields](../../tds/response/proof/adjacency_tests.blood) · R01, R02 | 1,521 | Every ordered pair of 39 independently supplied field witnesses covering 29 wire tags and 19 logical SQL type families. Eleven fixed fields and 28 present-or-null fields give 67 choices per position. Both row forms yield 8,978 rows checked for typed values, omission and alignment. |
| [Budgets](../../tds/response/proof/budgets_tests.blood) · R02–R05, R07 | 49,690 | Widths 1 through 4,096 × three remaining-cell margins × zero/one row slots × both forms. An empty discarded row distinguishes pre-read limits from truncation. Also all positions of one ERROR among 257 diagnostics, prior packet negotiation at each of 255 positions, and count capacity including NOCOUNT and summaries. |

The first four rows account for 3,133,135 probes. The remaining eight account for 850,461. The model states, output checks, trigger fixtures, [example responses](../../tds/response/decoder_tests.blood), [malformed fixtures](../../tds/response/invalid_tests.blood), [capacity checks](../../tds/response/capacity_tests.blood) and [fuzz inputs](../../tds/response/response_fuzz_tests.blood) are separate evidence.

The [drained storage checks](symbolic-streams.md#drained-reply-storage)
cover the handoff between a streaming reply and its packet reader,
including refusal on partial input and erasure of spare queue bytes
before reuse.

## Negative controls and reproduction

The grammar and aggregation models challenge premature completion, invented attention acknowledgment, stale nested RPC status, duplicate summaries and lost diagnostics. For both RPC modes, substituting the corresponding batch decoder must yield an incorrectly accepted transition. Publication refinement must additionally catch five kinds of output mutations. They drop INFO on failure, reverse changes, overwrite the first error, expose cancelled status in either cancellation mode or trust an invalid diagnostic.

The [production mutation runner](../../tools/proofs/mutations.blood) operates on temporary source trees. Its [field controls](../../tools/proofs/specimens.blood) and [eight additional reply controls](../../tools/proofs/response_mutants.blood) pair each edit with an exact test and assertion location. A qualifying pair needs an uncached passing baseline, a changed source revision and test cone, and the intended assertion failure on the edited version. Timeouts, skipped tests, compiler errors and unrelated failures cannot satisfy the gate.

Run the following from the workspace root under Blood 0.0.30. The VM omits the four existing `large` allocation tests. They exercise the message cap, both compressed capacity paths and the million-column aggregate. The finite partitions and exact models also run in the VM.

```text
blood test tds/response --frozen --engine native --dev
blood test tds/response --frozen --engine native --guard
blood test tds/response --frozen --engine vm --skip-tag large
blood lint tds/response --frozen
blood test tds/transfer --frozen --engine native --guard
blood test tds/transfer --frozen --engine vm --skip-tag host
blood test mssql/fault/racing_rpc_tests.blood --frozen --engine native --guard
```

From `tools`, run `blood run --frozen -- mutations` for the isolated source controls. The [verification command](../verification-tool.md) also checks listing and execution identity, complete outcomes and uncached verdicts.

## Assumptions and outstanding scope

The profile treats ERROR as a failed operation even at low class values. INFO accepts classes 0 through 10. Fatal classification starts at 20, and classes above 25 fail parsing. ORDER checks each projected ordinal against the active columns. L16 observed SQL Server 2025 emitting zero for unprojected keys and more sort keys than result columns. Zero is advisory and never indexes a column. The receiver checks the declared length and consumes the entire list without trying to infer SQL sort semantics. The tests distinguish the driver's conservative policies from server-side enforcement.

The grammar handles cycles in its finite abstraction. The concrete sequence checks cover only their stated windows and fixtures. Arbitrary longer combinations, all payloads, complete 32-bit field products and host allocation or scheduling outcomes remain outside these proofs. The [scalar codecs](../../tds/codec), standard library UTF-16 and cursor implementations, compiler, runtime and [arithmetic lemmas](../../verification/smt/README.md) have separate evidence or assumptions. The proofs start after framing and stop before session effects. They do not establish network behavior, server interoperability or correctness of the full protocol.
