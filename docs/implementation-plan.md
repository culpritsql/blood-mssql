# Implementation plan

[Architecture](architecture.md) · [Conformance inventory](conformance.md) · [Verification](verification.md)

## Design review and corrections

| Finding | Resolution and check |
| --- | --- |
| A protocol directory in the network package cannot make a capability boundary enforceable. | Extract our own `tds` package with no capabilities. Keep `verify` test-only. Fetch it alone in a clean consumer. |
| A driver at repository root cannot be fetched as a sibling dependency. `sql.mssql` collides with the upstream namespace. | Use sibling packages `tds`, `mssql`, `mssql.sql`. Test the package graph through a tagged local Git fixture with a fresh consumer. |
| An adapter pretending to be another dialect can generate incorrect SQL. | Exercise stock value conversion separately from an isolated [Mssql dialect change](adapter.md). Test generated SQL through a genuine `sql.Db` provider. |
| A PRELOGIN terminator alone or ENCRYPTION before VERSION violates the option order. | Check MS-TDS §2.2.6.5 against independent valid and invalid vectors, including truncations and duplicate entries. |
| Blood’s [decimal package](https://github.com/anomalyco/blood/blob/v0.0.30/pkg/decimal/README.md) cannot represent all 38 digits. SQL Server leaves DONE_INXACT unset. | Keep an exact 128-bit magnitude with declared precision and scale. Update transaction descriptors from ENVCHANGE. Test the maximum precision and lost commit response. |
| Real server success misses invalid states and a finite model can pass while production code diverges. | Require state and output refinement, independent byte examples, injected faults, real-server tests and separate evidence for each. |
| Unbounded error drain or deferred rollback can block after cancellation. | Limit operation, drain and teardown time independently. Require a synchronized boundary or retire the connection. |

## Ordered work

1. **Contracts and ownership.** Freeze package dependencies, shared types, failure taxonomy and the packet, parameter and response interfaces. Run frozen checks after each integration.
2. **Protocol, in parallel.** Build independent packet and login framing, type metadata and value codecs, and response token interpretation. Each owner supplies byte fixtures, malformed cases, properties and exact finite models before integration. Keep the protocol free of host effects.
3. **Driver, alongside protocol work.** Implement the connection state machine, transport ownership, trust and deadline handling. Prove the transition decisions independently and integrate the codec through the public package. Start with a verified login and an integer RPC on a disposable SQL Server.
4. **Lifecycle.** Complete result handling, errors, cancellation, transactions and failure cleanup. Confirm behavior against a scripted peer and a real second session. Retire on uncertain outcomes.
5. **Adapter and upstream change.** Build value and row mappings, placeholder handling, scoped ownership and transaction checks. Test the separate dialect patch in an isolated Blood checkout. Exercise both entry points against SQL Server.
6. **Independent validation.** Run each [verification level](verification.md), review code for hidden ownership transfers, compare the driver and adapter on the same fixtures, repair discrepancies, then rerun the gates on clean consumers. Record the exact pass scope and remaining gaps. Publish nothing externally as part of local validation.
