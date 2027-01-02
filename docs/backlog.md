# Roadmap

[Features available today](features.md) · [Component ownership](feature-plan.md) · [Conformance inventory](conformance.md) · [Proof obligations](proofs/roadmap.md)

An application can use the [three packages](../README.md#choose-a-package) on Blood 0.0.30. The remaining work covers both new functionality and qualification of existing paths. A release needs repeatable evidence for each behavior it advertises.

See the [integration sequence](implementation-plan.md#work-remaining-before-release) for package owners, requirement IDs and evidence needed before release.

## Delivery order

This order puts connection ownership and recovery first. Work on independent proofs and real test environments can proceed in parallel. Each row remains open until its acceptance checks pass for the supported environments.

| Order | Work | Acceptance checks |
| ---: | --- | --- |
| 1 | [**Connection pooling**](pool.md). Link the implemented ticket and physical permit transitions to the ownership model. Repeat the [live pool load matrix](pool-performance.md#pool-load-and-forced-saturation) on each supported deployment. | Prove exclusive checkout, capacity return and disposal. Test expiry, saturation, concurrent callers, cancellation, rollback failure, reset failure, stale input and shutdown errors. On SQL Server, show that the next borrower inherits no session state. |
| 2 | **Transport and configuration**. Qualify connection string parsing, named instances, caller-supplied sockets, parallel address selection, routing and certificate rotation. | Exercise actual DNS, SQL Browser, multiple subnets and a routed endpoint. Check destination authorization, trust and host identity at each hop. Account for losing sockets, pollers and elapsed time under one deadline. |
| 3 | **Authentication**. Complete the application and provider contracts for principal selection, service names, single and multi-round exchanges, expiring access tokens and refresh. | Keep deterministic TLS peers for malformed and interrupted exchanges. Check real Windows domain, Unix integrated and Entra logins separately. Verify the principal observed by SQL Server and the handling of revoked, expired and wrong credentials. |
| 4 | **Command and result boundaries**. Qualify dynamic binding, prepared reuse, procedure outputs, table-valued parameters, multi-result commands, notifications and streaming interruption. | Compare counts, `COUNT_BIG`, trigger effects, output arguments and error ordering with independent SQL. Interrupt each operation before writing, after partial delivery and during cleanup. Require either verified recovery or retirement. |
| 5 | **Value coverage**. Complete the [direction matrix](proofs/extended-types.md) for scalars, decimal and money, dates, text and collations, large values, XML, variants, CLR bytes and [negotiated JSON and VECTOR](proofs/native-types.md). | For each supported direction, cover query results, parameter input and output, bulk input and typed NULL. Check metadata, encoding, exact bytes, lengths, precision, bounds and server conversions. Reject unsupported combinations before transmission when the caller provides enough information. |
| 6 | **Diagnostics**. The driver now retains [all reported release failures](proofs/release-failures.md). Prove the complete path from each service failure to the application, including transaction outcomes. | Check nested errors, lost commit replies, server messages, secret redaction, growing strings and partial delivery. Ensure that displaying a diagnostic cannot expose credentials or trigger a retry. |
| 7 | **SQL integration**. Complete the [adapter](adapter.md) and qualify the optional [SQL Server dialect](../upstream/README.md) when the stock SQL package supports it. | Cover lexical states, placeholder ordering, typed row mapping, conversion failures, transaction identity, savepoints, quoting, limits, DDL and unsupported requests. Keep the stock adapter independently installable. |
| 8 | **Client certificates**. Integrate client identity selection when the TLS provider exposes that interface. | Test absent, accepted, rejected and rotated identities against a server that requires them. Account for key lifetime, failed handshakes and owner cleanup. |
| 9 | **Always Encrypted**. Define an audited provider boundary for column encryption, metadata and key ownership. | Until supported, refuse encrypted metadata. Qualify negotiation, typed parameters and results, key rotation, denied access and provider failure with real encrypted columns. |
| 10 | **Platform qualification**. Extend the [SQL Server lab](verification.md#4-real-sql-server-end-to-end) across supported operating systems, hosted SQL deployments, collations and authentication environments. | Record the exact server version, negotiated protocol, login method, configuration and observed SQL state. Treat unavailable environments as outstanding. Assert session cleanup independently after failures. |
| 11 | **Performance and release**. Repeat [benchmarks](performance.md) and install each package and the combined dependency graph from a published revision. | Match inputs and output checksums. Compare throughput, median and tail latency, memory, allocations and copies. Test frozen offline consumers, transitive capability grants and invalid ownership examples. Keep verification time measurements separate from driver performance. |

## Verification in every step

1. **Define the boundary.** Give the requirement an ID, state who owns each resource and record every success, rejection, cancellation and terminal state. Include unsupported inputs and the point beyond which retry is unsafe.
2. **Check the implementation.** Use independent wire examples, property tests, deterministic schedules, failure injection, compiler refusals and production mutations. Retain the first failing input and its expected outcome.
3. **Prove the compiled behavior.** Start with the [open proof work](proofs/contract-backlog.md#what-still-needs-proof). Widen existing contracts over unproved inputs. Prove loop entry, preservation, progress and terminal cases. Discharge the preconditions of every callee.
4. **Connect the layers.** Follow the [full verification plan](proofs/roadmap.md) from application arguments through serialization, transport, decoding, resource settlement and return. Cover both successful and interrupted runs. List remaining external assumptions and resource failure modes.
5. **Observe a real server.** Run each supported scenario against a fresh database and use an independent connection to inspect committed state, transactions, side effects and remaining sessions. Confirm that a client rejection cannot be mistaken for a server rejection.
6. **Reconcile the evidence.** Match the exact source revision, compiler, host model and configuration across reports. Record untested combinations, assumptions and negative controls. Reopen affected claims whenever a dependency or behavior changes.

## Deliberate limits

The transport profile starts with TLS 1.3 and verifies the server name and chain. Plaintext, pre-TDS 8.0 negotiation and disabling certificate verification are outside this profile. A caller supplies identity material and decides when to retry an operation. The driver never silently retries an uncertain write.

MARS, transparent session recovery and data classification need separate protocol designs before they enter the supported profile. The [conformance inventory](conformance.md) records the current rejection boundaries.
