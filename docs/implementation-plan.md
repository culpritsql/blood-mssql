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

## Initial build sequence

1. **Contracts and ownership.** Freeze package dependencies, shared types, failure taxonomy and the packet, parameter and response interfaces. Run frozen checks after each integration.
2. **Protocol, in parallel.** Build independent packet and login framing, type metadata and value codecs, and response token interpretation. Each owner supplies byte fixtures, malformed cases, properties and exact finite models before integration. Keep the protocol free of host effects.
3. **Driver, alongside protocol work.** Implement the connection state machine, transport ownership, trust and deadline handling. Prove the transition decisions independently and integrate the codec through the public package. Start with a verified login and an integer RPC on a disposable SQL Server.
4. **Lifecycle.** Complete result handling, errors, cancellation, transactions and failure cleanup. Confirm behavior against a scripted peer and a real second session. Retire on uncertain outcomes.
5. **Adapter and upstream change.** Build value and row mappings, placeholder handling, scoped ownership and transaction checks. Test the separate dialect patch in an isolated Blood checkout. Exercise both entry points against SQL Server.
6. **Independent validation.** Run each [verification level](verification.md), review code for hidden ownership transfers, compare the driver and adapter on the same fixtures, repair discrepancies, then rerun the gates on clean consumers. Record the exact pass scope and remaining gaps. Publish nothing externally as part of local validation.

## Work remaining before release

The [feature list](features.md) describes the public APIs. The
[roadmap](backlog.md) gives the acceptance checks for each area. The steps
below tie those checks to the [requirements](conformance.md) and to the
evidence still needed. A passing test, a direct proof and an end-to-end
guarantee answer different questions. Track all three for each requirement.

### Integration order

| Step | Owner and requirements | Next work | Evidence needed to close |
| ---: | --- | --- | --- |
| 1 | `mssql` lifecycle · S01–S04 | Connect the pool ledger to the physical permit, connection, ticket and session throughout checkout, failed opening, reset, retirement and shutdown. | [Pool proof](proofs/pool.md) for all interleavings within the stated scheduler model, adversarial schedules and [SQL contention tests](pool-performance.md) showing isolation, capacity return and cleanup. |
| 2 | Transport and login · O01–O08, W01–W03 | Follow the chosen address through trust checks, authentication, routing, cancellation and ownership transfer. Cover provider errors, principal changes and credential expiry. | [Opening](proofs/opening.md) and [authentication](proofs/authentication.md) proofs, interrupted peers, and independent observations from actual network and identity services. |
| 3 | Operations · Q01–Q08, R01–R08, S01–S03 | Carry the request state through prepared execution, procedures, ordered result sets, transactions, bulk operations and notifications. Trace diagnostics through every abort, drain and teardown. | [Exchange proofs](proofs/exchanges.md) for success, failure and interruption, with [resource accounting](proofs/release-failures.md). A second SQL session checks durable effects and the absence of leaked sessions. |
| 4 | `tds` codecs and `mssql.sql` · D01–D09, A01–A03 | Complete the [type matrix](proofs/extended-types.md) for each supported direction, including typed NULL, collation, chunking, XML, CLR, variant and [native types](proofs/native-types.md). Connect binding, rows, errors and transaction scope to the same contracts. | Independent byte vectors, server conversions, failure before transmission where possible, and [adapter proofs](proofs/symbolic-adapter.md) covering transfer, failure and disposal. Test the [dialect](../upstream/README.md) independently until the stock SQL package supports it. |
| 5 | Platform and installation · P01 | Test each package and the combined dependency graph from a published revision. Exercise the supported combinations of client host, server build, authentication, collation and configuration. | Fresh consumer installs, exact server and compiler identities, independent [server evidence](proofs/server-wire.md) and package checks on the same release revision. |

### Work that runs alongside each step

- **Proofs.** Follow the [proof sequence](proofs/roadmap.md) while changing
  each owner. Start with a compiled contract and a bad implementation or
  postcondition that it rejects. Expand the input partitions, prove the
  loop invariants and progress measures, discharge caller preconditions and
  connect the result to the public operation. Record remaining host
  assumptions and unproved paths in the [contract inventory](proofs/contract-backlog.md).
- **Performance.** Compare [both streaming APIs](client-performance.md)
  against the strongest available peer per workload, direction and metric.
  Record throughput, CPU per row, query p95 and peak RSS. Report strict
  wins and the 2× target separately. Keep every pass, including ties and
  losses. Profile the receive path, framing, value conversion and consumer
  before changing ownership or buffering. Check real SQL performance in
  a separate [live workload](performance.md).
- **Verification time.** Aim for ten minutes each for the full offline
  and compiled proof runs. Count setup, dependencies, execution and
  combining evidence. Report queue delay and elapsed time from push
  separately. Compare the same checks and controls before and after each
  optimization. Keep [CI](../.github/workflows/ci.yml) and the reproducible
  [local checks](testing.md) aligned.

### External dependencies and scope

Start environment qualification early. Track live Windows domain sign-in,
Unix integrated authentication, Entra, named instances, multiple subnets,
availability-group routing and certificate rotation separately from
scripted peers. A passing simulation leaves the corresponding live case open.

Client certificates require a TLS provider interface for client identities.
Always Encrypted requires a separate design for the provider, metadata,
key access and failure handling. Keep rejecting unsupported attempts.
Record both capabilities as open until their positive paths, failure
paths and real server configurations have evidence.

For each release, reconcile the source tree, toolchain, proof receipts,
host models and live results. Apply the [closure rule](proofs/roadmap.md#closure-rule)
to each public operation. Publish the evidence and the remaining limits.
Keep the [deliberate protocol limits](backlog.md#deliberate-limits) visible.
