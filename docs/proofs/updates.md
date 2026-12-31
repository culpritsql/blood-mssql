# Dynamic field updates

Choose the fields to update and bind their values in one pass. Each [Update](../../mssql/update.blood) owns its statement text and parameters together. It accepts a table name, assignments and equality predicates. Callers supply identifiers as individual unquoted names. There is no fragment or literal-value input.

```blood
let patch = mssql.Update.new("Account", "dbo")?
patch.set("DisplayName", .Text("Marta"))?
patch.set("PreviousName", .Null(.Text))?
patch.where_equal("Id", .Int(42))?
patch.where_equal("ArchivedAt", .Null(.Date))?
let counts = c.update(patch)?
```

The generated SQL is

```sql
UPDATE [dbo].[Account] SET [DisplayName]=@P1,[PreviousName]=@P2 WHERE [Id]=@P3 AND [ArchivedAt] IS NULL
```

The parameter vector contains text, a typed text NULL and an integer. A NULL predicate adds no parameter. Another equality value would get `@P4`. `Update.new`, `set` and `where_equal` report `mssql.ErrorKind`. Both [execution methods](../../mssql/connection/update.blood) borrow the builder and return the same counts and errors as `exec`. The transaction form is `tx.update(patch)?`.

## Admission rules

* [Shared validation](../../mssql/identifiers.blood) rejects empty, whitespace-only, NUL-containing and oversized names. Limits are 128 UTF-16 units per component and 116 for local temporary tables. Dots remain literal. Brackets delimit each component and an embedded closing bracket is doubled. A database requires a schema. Temporary tables must be unqualified.
* Repeated SET names with identical UTF-8 bytes fail locally. Distinct spellings such as `A` and `a` remain distinct locally. A case-sensitive target can have both. The server may reject two spellings that its collation resolves to one column. No value silently overwrites another. Callers still decide which columns users may change.
* At least one assignment must precede the first predicate. Additional predicates use AND. Assignments after a predicate fail. A failed append permanently invalidates the builder, even when the caller catches that error. An attempt to execute an incomplete builder returns a local Bind error without consuming it. The caller can still finish a valid prefix.
* The 2,098-term cap includes assignments and all predicates, including IS NULL. The ordinary [RPC encoder](../../tds/requests/request.blood) still enforces the complete 16 MiB wire budget, native capabilities and string encoding. Values can already occupy application memory before binding. A predicate can match many rows. No uniqueness check or affected-row guarantee is implied.

## Evidence

The [SMT model](../../verification/smt/update.smt2) has seven obligations. Each checks a satisfiable domain, an unsatisfiable violation and a satisfiable counterexample to a modified rule.

| Obligation | Domain and conclusion |
| --- | --- |
| `brackets` | One arbitrary nonzero UTF-16 unit, starting inside a bracketed identifier. Doubling a closing bracket preserves the unit and restores the inside state. A final closing bracket followed by a fixed delimiter or end terminates the name. |
| `grammar`, `separators` | From the empty builder, every accepted step preserves assignment and predicate counts. Every executable prefix has exactly one WHERE and the required commas and ANDs. |
| `refusal`, `assignment` | A rejected step preserves prefix counts and enters the invalid state. The assignment set grows only on accepted assignments. A predicate may reuse any name. |
| `ordinal` | For an arbitrary prior position and typed-value identity, a step preserves each old binding and adds exactly the next ordinal when needed. A NULL assignment binds a slot. A NULL predicate skips it. |
| `budget` | A three-component target with fixed syntax needs at most 788 UTF-16 units. Each additional term costs at most 273. Even with the maximum declaration allowance and RPC envelope, generated syntax alone fits the message limit. Parameter payloads are priced separately. |

These are handwritten transition and arithmetic proofs. Induction uses the initial empty assignment set and the previous binding relation at an arbitrary position. The model assumes correct string append, decimal formatting, set operations and validated Unicode names. Its bracket rules describe the delimiters emitted here.

The compiled contracts check narrower properties on emitted LLVM. [Construction](../../verification/llvm/mssql.Update.new.saw) must return the same configuration diagnostic as table resolution for excessive byte lengths, blank or NUL-containing identifiers, invalid qualification and qualified temporary targets. These paths stop before any name append or the literal ` SET ` write. The verifier retains the original guards and fails if a case reaches a write. [Clause selection](../../verification/llvm/mssql.next_update_clause.saw) covers all four states, both actions and all 64-bit counts, including unreachable combinations. [Failed appends](../../verification/llvm/mssql.append_update_term.saw) must return Configuration and change only the invalid-state byte of the 192-byte owner. The [assignment](../../verification/llvm/mssql.Update.set.saw) and [predicate](../../verification/llvm/mssql.Update.where_equal.saw) methods each run the compiled append with the action chosen by the method. The contracts cover every denied transition and oversized external column names on admitted transitions for non-owning value tags 0–7 and 10–19. The column header remains unreadable when the transition itself fails. [Connection admission](../../verification/llvm/mssql.Conn.update.saw) requires Configuration, Bind and NotSent on all three incomplete states with the connection and vectors unreadable. [Identifier checks](../../verification/llvm/mssql.check_identifier.saw) cover both limits, early byte-length refusal, short ASCII and single multibyte scalars. Each contract has a witnessed wrong postcondition.

The [pure tests](../../mssql/update_tests.blood) exercise quoting, NULLs, exact SQL, bytewise duplicate policy and both term boundaries. The [encrypted peer replay](../../mssql/fault/update_tests.blood) compares complete sp_executesql payloads in autocommit and on a transaction descriptor. It also checks local refusal and transaction reentry during a stream. [Source controls](../../tools/proofs/update_mutants.blood) change slot numbering, NULL syntax, invalidation, duplicate admission and the limit. [L82](../../tests/live/update_tests.blood) exercises quoted identifiers, NULL filtering and parameter order on SQL Server.

The proofs do not cover the complete constructor, every successful allocation or append, all SQL parser behavior or database collation and update semantics. The tests exercise those boundaries on concrete examples.
