# Roadmap

[Features available today](features.md) · [Conformance inventory](conformance.md) · [Formal verification plan](proofs/roadmap.md)

An implementation, a live test and a proof answer different questions. A feature can ship for evaluation while specific guarantees remain open. This backlog identifies the next observable result for each area.

## Driver work

| Area | Work to complete | Acceptance check |
| --- | --- | --- |
| Connection pooling | Bound concurrent checkouts, preserve exclusive ownership, reset before reuse and retire uncertain sessions. | Show that a cancelled or failed borrower releases capacity, that each physical connection closes exactly once and that the next borrower sees no session state from the previous one. |
| Authentication | Qualify integrated authentication against a real domain and access-token login against a real Entra tenant. Cover principal selection, expiry and renewal. | Exercise actual identity providers, verify which principal SQL Server sees and reject wrong or expired credentials without leaking them into logs. |
| Transport | Qualify named instances, a routed destination, multiple subnets and cancellation during failover. Evaluate additional caller-provided transports. | Check hostname and trust selection at each endpoint, loser cleanup, routing authorization and a shared deadline. |
| Client certificates | Integrate a client-identity provider when the TLS interface supports it. | Prove certificate selection and owner cleanup, then run accepted, refused and absent client-identity cases against a server that requires them. |
| Always Encrypted | Design a column-encryption boundary with an audited provider and explicit key ownership. | Reject unsupported encrypted metadata, verify negotiation and parameter typing, and test round trips and failure paths with a real provider. |
| SQL integration | Support a native SQL Server dialect for the optional `sql.Db` layer when the SQL package exposes it. | Recheck placeholder scanning, quoting, limits, DDL, savepoints and unsupported operations against the stock package. |
| Data coverage | Expand input and output combinations for collations, large values, variants, CLR bytes and server-side conversions. | Compare metadata, NULL, empty values, precision and ordering on both the bulk and ordinary request paths. |

## Validation and release

- **Formal verification.** Close the [remaining obligations](proofs/roadmap.md) for parsing, allocation, deadlines, cancellation, ownership, errors and adapter conversions. Prove loops and composition across the whole exchange. A function hit or a single proved branch cannot close a whole operation.
- **Server matrix.** Reproduce the [live suite](verification.md#4-real-sql-server-end-to-end) on additional supported hosts and hosted SQL deployments. Cover different collations, COUNT and COUNT_BIG, triggers and network failure during a write.
- **Performance.** Repeat [benchmarks](performance.md) with identical data and checksums. Track latency distributions, throughput, allocations, copies and peak memory. Shorten verification runs while retaining the same inputs, negative controls and proof domains.
- **Packaging.** Check the published Git revision from fresh driver, codec, adapter and combined applications. Verify frozen resolution, transitive capability grants and ownership refusals for each release.
- **Failure reporting.** Extend redaction proofs to growing buffers, nested driver errors and adapter formatting. Test cancellation and late errors after partial delivery, including cleanup failures.

## Deliberate limits

The transport profile starts with TLS 1.3 and verifies the server name and chain. Plaintext, pre-TDS 8.0 negotiation and disabling certificate verification are outside this profile. A caller supplies identity material and decides when it is safe to retry. The driver never silently retries an uncertain write.
