# Optional SQL Server dialect and scoped provider

Stock Blood 0.0.30 has a closed `sql.Dialect` enum. The ordinary [adapter](../docs/adapter.md) works with a borrowed `mssql.Conn`. The `sql.Db` provider here requires the additional `Mssql` case. These files stay outside the three package roots.

| Component | Purpose |
| --- | --- |
| [mssql-dialect.patch](mssql-dialect.patch) | Changes Blood's pure SQL renderer, derived table DDL, capability checks, tests and migration notes. No driver dependency. |
| [provider](provider) | Adds `mssql.sql.Open` and its verification model to the staged adapter. |
| [provider-peer](provider-peer) | Tests the layer through the driver's [loopback TLS peer](../mssql/peer). The staged driver gains test-only dependencies on `sql` and `mssql.sql`. |

The [local patch](mssql-dialect.patch) adds a dedicated SQL Server dialect. The verification tool applies only the `pkg/sql` changes to an isolated copy of Blood 0.0.30. Stock consumers keep the unmodified package. The [Blood license](LICENSE-BLOOD.txt) covers the original source excerpts in the patch.

[Driver issue #1](https://github.com/culpritsql/blood-mssql/issues/1) tracks [Blood’s SQL Server dialect proposal](https://github.com/anomalyco/blood/issues/5851) and the checks required to retire the patch.

## Run the integration

With Blood 0.0.30 on `PATH`, start at the repository root.

```sh
blood pkg fetch
cd tools
blood run --frozen -- dialect
```

The [Blood verifier](../tools/stage.blood) copies the pinned SQL package and driver workspace into a temporary directory, applies the `pkg/sql` part of the diff, resolves the local dependency offline, and checks, lints and tests that workspace. It leaves the original package sources, lockfile and cached SQL package unchanged. The loopback tests use synthetic certificates and require no SQL Server credentials.

To check the complete patch, including the migration note and the existing SQLite and PostgreSQL test suites, set `BLOOD_CHECKOUT` to a local Blood repository containing the v0.0.30 release. Start in this repository.

```sh
patch_file="$PWD/upstream/mssql-dialect.patch"
base=c28f09053cb2fdabfd3bd6ee6aa8222ad3614309
scratch=$(mktemp -d)
git -C "$BLOOD_CHECKOUT" archive "$base" | tar -xf - -C "$scratch"
(
    set -e
    cd "$scratch"
    git apply --check --whitespace=error-all "$patch_file"
    git apply --whitespace=error-all "$patch_file"
    blood check pkg/sql
    blood lint pkg/sql
    BLOOD_NO_VERDICT_CACHE=1 blood test pkg/sql/
)
```

The complete patch applies to the [v0.0.30 source tree](https://github.com/anomalyco/blood/tree/c28f09053cb2fdabfd3bd6ee6aa8222ad3614309), including its migration file. The packaged dependency contains only the SQL library. The verifier applies the `pkg/sql` portion there. Use automatic engine selection so the deterministic fiber tests can run on the VM. The full SQL suite passed 252 tests. Full-checkout lint reported the same 36 advisories as the unmodified release.

## Use the scoped provider

Pass one open, idle connection to the layer. The caller chooses the trust store when connecting and keeps the same TLS layer for the whole scope. This fragment assumes the surrounding function provides the driver's host and TLS services and propagates `mssql.Error` and `sql.Error`.

```blood
let connection = mssql.connect(config)?
provide { mssql.sql.Open(move connection) } {
    sql.scalar<i64>("SELECT ? AS i", [sql.int(42)])?
}
```

- Each call checks out the sole connection. A concurrent caller gets `Busy`. The lock only protects the handoff. A batch borrows once, stops at the first failure and adds no implicit transaction.
- Use `sql.tx` or `Db.begin(.Deferred)`. Each BEGIN attempt takes a fresh candidate from Blood’s `std.sync.next_unique_id()`. Reserve only nonzero values above the last accepted candidate, including a failed BEGIN. Within one runtime root this distinguishes nested providers until the runtime counter wraps. The model assumes no global counter wrap and no ID transfer between independent runtimes. Only the current ID may use a pin. A rollback-only pin admits just the matching rollback or cleanup, including when a requested batch is empty. Unsupported transaction modes and savepoints return `Usage`.
- Failed commits keep the pin when the driver still has an active transaction. A lost acknowledgment retires the connection. A confirmed terminal command or autocommit operation keeps its successful result across a clean TLS close, with the slot retired. A lost active pin cannot be handed back. Scope exit attempts a bounded rollback if needed and always closes the transport. Cleanup preserves the caller's result. Use the driver directly when detailed failures or a checked close are required.
- `exec_script` sends one trusted T-SQL batch, with no `GO` splitting. Statement cache hints are ignored. The stock adapter's restrictions on untyped NULLs, extensions and result shapes also apply here.

## Rendering and limits

- Adding `Dialect.Mssql` requires downstream exhaustive matches to handle the new case. `DialectCaps.quote_byte` is the opening delimiter. SQL Server identifiers use `[name]`. Generated values use `?` slots translated by the adapter. Literal SQL stays intact.
- Generated values must occupy their own slots. `Query.build` and predicate rendering reject values inside quotes, identifiers or comments, and values joined to a variable name, a digit or another marker. A batch checks these positions before submitting its first statement. Explicitly indexed placeholders such as `?2 - ?1` remain available in raw SQL with a separate argument list.
- The [SQL Server limits](https://learn.microsoft.com/en-us/sql/sql-server/maximum-capacity-specifications-for-sql-server) allow 2,100 procedure parameters. The renderer reserves the statement and declaration arguments of `sp_executesql`, leaving **2,098 binds**. The bulk helpers also honor the [1,000-row limit](https://learn.microsoft.com/en-us/sql/t-sql/queries/table-value-constructor-transact-sql#limitations) on `INSERT ... VALUES`. A multi-chunk insert uses one deferred transaction. Running it under an existing `InTx` needs a savepoint and is unsupported.
- `sql.order(col, .Asc, .First)` and `sql.desc(col)` use native NULL placement. Non-native placement, including the `sql.asc` default, returns `Usage`. Ordering suffixes are now deferred, so equality and display of those fragments can differ from equivalent raw literals.
- The patch supports `SET DEFAULT`, rejects generated `RETURNING`, and advertises no `ON CONFLICT` or array support. Write T-SQL `OUTPUT INSERTED.column` or `OUTPUT DELETED.column` explicitly and use a `Query.returning_*` method. `Batch.returning_*` is disabled.
- Derived `Table.create_table_sql` uses an `OBJECT_ID` guard, explicit nullability and SQL Server types. Text and binary key columns default to `NVARCHAR(450)` and `VARBINARY(900)` for the 900-byte key budget. Custom types and default expressions must be valid T-SQL. The guard assumes serialized schema setup. Nonempty `sql.migrate` calls return `Usage` before any schema change.

## Verification scope

The [A03 model](provider/provider_model_tests.blood) explores two nonconsecutive runtime IDs, zero, a foreign ID, competing requests, all supported and unsupported modes, failed BEGIN reservations, cleanup and eight operation outcomes. It exhausts 23 states and 539 edges to depth 6. Eventual release assumes weak fairness of driver completion.

The [native refinement](provider/provider_refinement_tests.blood) exercises the actual mutex and linear slot operations with a status value standing in for the transport. It checks outputs over 23 concrete states and 539 edges to depth 5. Eight deliberate faults test stale and repeated IDs, rollback-only permissions, losing a confirmed result, returning a lost pin, misclassified contention, omitted rollback and duplicate close. The [encrypted peers](provider-peer) check nested scopes with two simultaneous transactions, completion and buffered closure, contention, cancellation and cleanup. Live SQL Server evidence is in the [verification record](../docs/proofs/index.md).
