# The mssql.sql adapter

[Architecture](architecture.md) · [Conformance inventory](conformance.md) · [Verification](verification.md)

## Dependency boundary

`mssql.sql` depends on the public `mssql` API and `tds` value types, Blood’s [`sql` package](https://github.com/anomalyco/blood/tree/v0.0.30/pkg/sql) and `tls` for opening connections. The driver owns the socket, SQL authentication, TDS, value representation, synchronization and transaction descriptor. The adapter owns the mapping to Blood’s database contract. It cannot reach into a socket, token reader or private transaction field.

An adapter call borrows one SQL Server connection. The [driver pool](pool.md) lends a scoped session and keeps its underlying connection private. The adapter does not provide its own pool.

## Upstream dependency

Blood 0.0.30 requires [`Db.dialect()`](https://github.com/anomalyco/blood/blob/v0.0.30/pkg/sql/db.blood) to return a member of its closed [`sql.Dialect` enum](https://github.com/anomalyco/blood/blob/v0.0.30/pkg/sql/error.blood). The available cases are SQLite, PostgreSQL, MySQL and DuckDB. The [dialect proposal](../upstream/README.md) supplies a separate provider for testing.

1. The stock package exposes binding, execution and row conversion using the public `sql.Val`, `sql.Rows` and `sql.Row` interfaces. It works with an exclusively borrowed driver connection.
2. The full `sql.Db` layer requires the genuine `Mssql` case. Keep the upstream change reviewable as a separate patch and exercise that integration in an isolated checkout. The normal driver build and the user’s global toolchain stay untouched. Do not market stock `sql.Db` compatibility until it actually builds there.
3. When a Blood release includes the dialect, run both compatibility suites against it before removing the patch and including the layer in the normal adapter build. Keep the dialect patch independent of the three published packages.

## Who owns SQL text

| Concern | Owner | Policy |
| --- | --- | --- |
| Native T-SQL | Application and driver | `SELECT @P1` uses one typed RPC argument. Repeated references share a value. The driver never parses arbitrary SQL to interpolate data. |
| Query builder | Upstream `sql` | Select the dialect before rendering. Produce stable parameter slots and valid quoted identifiers. Use SQL Server bind and row limits. Reject features that cannot be represented faithfully. |
| Raw `?` and `?1` placeholders | Adapter | Scan T-SQL once. Ignore markers in strings, double-quoted and bracketed identifiers, line comments and nested block comments. Understand doubled delimiters. Reject invalid indices, mixed modes, unterminated constructs and ambiguous parameter collisions. Keep SQL bytes unchanged elsewhere. |
| Parameter metadata and values | Driver | Produce declarations and binary values from one validated type. No parameter string concatenation or guessing the type of a null from raw SQL. |
| Returning rows | Caller, then adapter | Accept explicit T-SQL `OUTPUT INSERTED.column` or `OUTPUT DELETED.column`. The proposed dialect permits guarded derived `CREATE TABLE`. It rejects generated `RETURNING` and nonempty migrations. User-supplied SQL expressions and type overrides are trusted. |
| Session commands | Driver | All begin, commit and rollback operations use driver methods. No duplicate control statements or descriptor cache in the adapter. |

## Translation

* Input `Bool`, `Int`, `Real`, `Text` and `Bytes` use BIT, BIGINT, FLOAT(53), NVARCHAR and VARBINARY by default. Inferred text follows the explicit VARCHAR binding option when configured. The adapter must document a concrete SQL type for an untyped `sql.Val.Null` or reject it. The initial policy is to reject untyped nulls and accept explicitly typed NULL through the driver. Reject foreign dialect extensions.
* Map a wire null to `sql.Val.Null`. Preserve the exact signed integer, Unicode text and byte sequence. Native JSON maps to text. A non-null VECTOR fails with `Decode` because `sql.Val` has no lossless vector type. For values outside `sql.Val`’s native types use a documented lossless representation or fail with `Decode`. Never round exact decimals through floating point or shift a timezone silently.
* Non-null CLR user-defined types now return `sql.Val.Bytes` where earlier adapter versions reported `Decode`. Use `Vec<u8>` in a derived row for a required column and `Option<Vec<u8>>` for a nullable one. The bytes are the server's serialization, including an empty payload when present. SQL NULL maps to `.None` in an optional field. Use the native API for the type name, schema and assembly metadata. A `sql.Val.Bytes` input still binds as VARBINARY. To restore a value, specify the original SQL type in the statement, for example `SELECT CONVERT(geometry, ?)` with a serialized geometry.
* Convert a single row set to `sql.Rows` in ordinal order. Resolve requested names with `sql.resolve_columns` and decode with the caller’s `sql.Row` implementation. Reject ambiguous requested names and unexpected additional result sets after full consumption. Affected counts require checked conversion to `i64`. Refuse an unknowable count when the API requires one.
* Retain the rich driver failure at the originating call. Map SQL numbers 2601 and 2627 to `UniqueViolation`, 547 to `Constraint` because both check and referential failures use it, 1205 to `Busy`, and timeouts to `Timeout`. Map shape failures to `Decode`, transaction misuse to `Transaction`, wrong bindings to `Usage` and retired transport to `Connection`. Never parse localized server prose or use a shared last-error slot.

Use `f64` for lossless FLOAT(53) destinations. Upstream `sql.FromVal<f32>` narrows a `Real`, which can round or overflow. A user-supplied `sql.Row` controls the final conversion. See [adapter proof scope](proofs/adapter.md) for precise domains.

## The scoped layer

`Open` owns one linear connection until its provider scope exits. A call checks out that connection exclusively and restores or retires it on every exit. A second concurrent checkout returns `Busy`. No state lock is held across network waits. `run_batch` checks out once, preserves order and stops at the first failure. It introduces no implicit transaction. An unused statement cache hint never changes request semantics.

`begin` reserves a nonzero runtime transaction ID before the driver call and publishes it only after successful BEGIN. Each accepted candidate must exceed that scope’s previous candidate. An ID from another `Open` scope within the same runtime root cannot match while the runtime counter remains unique. While pinned, only requests carrying that live ID may use the session. Refuse automatic operations and wrong or stale IDs before I/O. Once rollback is required, only the matching rollback may check out the connection. This also covers operations that could finish locally, such as an empty batch. Commit and rollback invalidate the ID on terminal outcomes. Provider exit rolls back under a finite deadline or discards the connection. A failed commit must retain enough state for the [caller’s rollback guard](https://github.com/anomalyco/blood/blob/v0.0.30/pkg/sql/tx.blood) or clearly report retirement. Support ordinary deferred transactions first. Reject unsupported modes and savepoints explicitly.

[Scenarios L08–L13](verification.md) exercise both the stock entry points and the patched layer. A successful test of one path cannot count for the other.
