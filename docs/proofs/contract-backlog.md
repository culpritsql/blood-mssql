# Compiled contracts and open proof work

[Proof scope](index.md) · [Verification plan](roadmap.md) · [Run the checks](../verification.md)

On 2 January 2027 the [compiled proof run](https://github.com/culpritsql/blood-mssql/actions/runs/53269544524/job/164980062457) at [`a4ba9b93`](https://github.com/culpritsql/blood-mssql/tree/a4ba9b9311bd8d63ca8a8840c7137ef2876e4c3d) passed with Blood 0.0.30.
Every tracked production function and trait implementation had a direct
contract. The eight proof jobs covered 1,389 verification tasks in 1,457
dispatches, including work repeated across jobs.

| Package | Passing direct contract | Tracked | Missing |
| --- | ---: | ---: | ---: |
| `tds` | 510 | 510 | 0 |
| `mssql` | 377 | 377 | 0 |
| `mssql.sql` | 27 | 27 | 0 |
| **Total** | **914** | **914** | **0** |

This measures **function coverage**. A function counts once if one
contract covers one property on a stated set of inputs. For example, a
proof of cleanup after a failed TLS call does not establish a successful
handshake. No percentage of end-to-end correctness follows from this table.

## What the proof assumes

The first numeric column counts each source subject once. A source
function can have several compiled specializations or observers. The
remaining columns count the compiled checks in the linked run. The last
column counts deliberate changes to expected behavior for which the
solver found counterexamples.

| Host contract | Source subjects | Compiled checks | Direct goals | Negative controls |
| --- | ---: | ---: | ---: | ---: |
| No external service model | 816 | 862 | 3,615 | 972 |
| Monotonic clock | 73 | 78 | 311 | 156 |
| Darwin close | 10 | 10 | 70 | 20 |
| Monotonic clock and wipe barrier | 1 | 1 | 2 | 2 |
| Monotonic clock and Darwin close | 6 | 6 | 44 | 12 |
| Darwin socket failure | 1 | 1 | 4 | 2 |
| Darwin poller creation failure | 1 | 1 | 3 | 2 |
| Darwin loader unavailable | 1 | 1 | 1 | 2 |
| Clock, Darwin close and wipe barrier | 2 | 2 | 24 | 4 |
| Random byte provider and wipe barrier | 1 | 1 | 7 | 2 |
| Clock, Darwin close and provider handoff | 1 | 1 | 4 | 2 |
| Wall clock and manual TLS client failure | 1 | 1 | 5 | 2 |
| **Total** | **914** | **965** | **4,090** | **1,178** |

The checker also proved 147 separate partition laws. The 816 subjects in
the first row have at least one direct contract without a modeled host
call. All proofs have other assumptions, including the compiler, the
modeled memory operations and each function's preconditions. For the other
98 subjects, see the [clock contract](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption),
[transport models](transport.md), [instance discovery](browser.md) and
[provider handoffs](authentication.md). The contracts apply to the caller
under each stated service behavior. They do not prove the host services.

## What still needs proof

For each item, check the exact inputs, ownership and postconditions in the
linked evidence. Extend those checks until the caller can establish every
callee precondition for both successful and failing executions.

| Area | Work to close |
| --- | --- |
| [Framing](symbolic-framing.md) | Compose header and packet checks across arbitrary fragmentation, sequence wrap, malformed frames and end-of-message boundaries. |
| [Values](symbolic-values.md) and [text](text-decoding.md) | Cover every admitted metadata and payload combination, including nulls, cursor changes on errors, encoding policy and buffer reuse. |
| [Reply loops](response-loops.md) | Join each checked iteration to its entry, exit and caller. Prove progress and error precedence across arbitrarily split replies. |
| [Stream delivery](owned-stream.md) | Establish ownership of every live row, partial field and buffered event through interruption, reuse, discard and early close. |
| [Procedures](stream-procedures.md) and [bulk data](bulk-client.md) | Compose request, reply, output and acknowledgement checks through failures at each write and read boundary. |
| [Session history](session-sequences.md) | Extend transaction, reset and recovery checks over arbitrary histories and successful as well as failed transitions. |
| [Opening](opening-ownership.md) and [authentication](authentication-guards.md) | Cover successful host handoffs, later waits, rejection, cancellation and release of every initialized provider and transport resource. |
| [Scheduling](transport-schedule.md) and [pooling](pool.md) | Discharge the assumptions for progress, deadlines, cancellation and exact ownership transfer under allowed interleavings. |
| [Resource failures](release-failures.md) | Establish cleanup of partially populated allocations, descriptors and task registrations under each supported failure. Document the behavior of any unrecoverable runtime failures. |
| [SQL adapter](symbolic-adapter.md) | Connect the supported SQL, parameter and row mappings to the native contracts beyond the current concrete instantiations and bounds. |
| [Server exchanges](server-wire.md) | Compare additional server configurations and wire transcripts with the models. Keep live interoperability evidence separate from universal claims. |

## Rechecking a revision

Run the [compiled proof procedure](../verification.md) at the revision
under review. Compare `proof-status.tsv` and `proof-counts.tsv` with the
[requirements by function](../../verification/obligations.json). Recheck
new helpers, moved functions and specializations. A registered contract
must pass on the emitted code before it counts. Follow the
[closure rule](roadmap.md#closure-rule) for each end-to-end claim.
