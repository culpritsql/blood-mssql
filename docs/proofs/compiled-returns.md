# Complete aggregate returns

Blood sometimes builds a return register with a sequence of LLVM
`insertvalue` instructions. SAW 1.6 can stop while evaluating the initial
`poison`, even when the code immediately fills every member. A staged
caller can still observe the result. The following check also reaches
the production function itself.

## Why the first operand can change

For a flat aggregate, [LLVM’s instruction semantics](https://llvm.org/docs/LangRef.html#insertvalue-instruction)
preserve every member except the selected one. The example in the
language reference starts from a poison aggregate and produces a
partially initialized value. Induction on the chain gives the following
invariant. After step `i` every field through `i` comes from its own
input operand. Every later field still comes from the initializer.
Two initializers therefore give identical completed aggregates if no
intermediate can escape and the sequence fills every field.

The [SMT check](../../verification/smt/aggregate.smt2) represents
members by opaque values. This retains identity for pointers and
exceptional values. It compares all visible members after stores to
two or three distinct slots, allowing the two starting arrays to differ
at the selected member. Reading a pair after one write or repeating
a slot in a triple must produce a counterexample. Both the offline and
the compiled verifier check these verdicts. The compiled run requires
them whenever at least one selected contract uses this profile.

## Binding the claim to the compiler

The [runner](../../tools/llvm/return_shape.blood) requires an explicit
return shape in the registry. It works only on LLVM 21's verified and
printed form of the selected definition. The owner and its return
type have to match the extracted symbol and an exact flat type.

| Profile | LLVM members |
| --- | --- |
| Pair | two 64-bit words |
| Triple | three 64-bit words |
| Slice | pointer followed by a 64-bit word |
| StringDescriptor | pointer followed by two 64-bit words |

The initial insert must select field zero. Every later insert must
consume the preceding local value and write the next index. A field
operand may be a local value of the declared type or a canonical signed
decimal `i64` literal. LLVM can fold a constant diagnostic code or an
unused word to such a literal. Parsing it as a signed 64-bit word and
requiring an exact decimal round trip excludes alternate spellings,
expressions, poison and undefined values. The aggregate argument already
quantifies over every field value. Each literal is preserved and
overwrites its lane independently of the seed. Each intermediate occurs exactly
twice in the owner, once as a definition and once at that checked use.
The only permitted intervening instructions prepare other fields by
loading, computing addresses or zero extension. The unique return
consumes the final local immediately after assembly, with one exception.
For [Pool.close](pool.md#consuming-the-pool) the runner requires the exact
pool destructor on the original stack slot between the completed triple
and its return. No register from the chain can be passed to that call.
The call remains executable. The [shutdown tests](../../tools/llvm/pool_shutdown_tests.blood)
reject a changed receiver, reordered or duplicated drop and a reference
to any lane before return. The [rejection tests](../../tools/llvm/return_shape_tests.blood)
exercise early reads, extra references, control flow, wrong input,
incomplete or overlapping writes, a second return and a wrong owner.

Only the first aggregate operand changes from `poison` to
`zeroinitializer`. No inserted field, return, branch, memory access,
callee or SAW postcondition changes. The verifier retains
`<name>.original.ll` and `<name>.complete.ll`, assembles the second,
requires a byte-for-byte LLVM text round trip and checks the final
call graph before running SAW. Each proof and its negative control load
that same final bitcode. The `return_shape` column in `symbolic.tsv`
identifies these profiles.

## Scope of the first contracts

* [The database getter](../../verification/llvm/mssql.Conn.database.saw)
  checks the static pointer identity for lengths below 2^48 and all three
  descriptor words on the inline path. It grants no other connection
  field. Deep copies of owned or dynamically borrowed strings still
  require the allocator contract.
* [Request options](../../verification/llvm/mssql.request_options.saw)
  checks both return words for every initialized collation payload,
  both presence tags and independent Boolean JSON, VECTOR and Unicode
  flags. [The observer](../../verification/llvm/mssql.observe_request_options.saw)
  checks the corresponding projection from an enclosing connection.
* [Positive decimal](../../verification/llvm/mssql.positive_decimal.saw)
  covers arbitrary inputs of zero through ten octets and every 32-bit
  maximum. It checks the entire result and first syntax or range error.
  [The observer](../../verification/llvm/mssql.observe_decimal.saw) retains
  its separate check. For longer fields with leading zeroes, see the
  [prefix step and remaining caller obligations](connection-strings.md#a-single-decimal-rule).
* [Column descriptors](../../verification/llvm/tds.column_descriptor.saw)
  include the exact three return words, with arbitrary initialized
  collation storage and either legal presence tag. All other incoming
  fields may be unreadable. The [independent caller](../../verification/llvm/tds.observe_column_descriptor.saw)
  also checks the 17 logical bytes.
* [Bulk headers](../../verification/llvm/tds.BulkLayout.header.saw) and
  [bulk packets](../../verification/llvm/tds.BulkPacket.view_of.saw) must
  return the original borrowed data pointer and logical length for
  every positive extent below 2^48 and every length through that extent.
  Separate empty owners use Blood's empty buffer. Payload bytes, capacity
  and unrelated fields remain unreadable. The [header](../../verification/llvm/mssql.sql.observe_header_byte.saw)
  and [packet](../../verification/llvm/mssql.sql.observe_bulk_byte.saw)
  callers continue to observe actual contents, including out-of-range
  indices.
* [Certificate name selection](../../verification/llvm/mssql.verified_host.saw)
  checks both fields of the borrowed slice after the Compare profile
  merges the two returns. The [caller](../../verification/llvm/mssql.observe_verified_host.saw)
  independently checks bytes and out-of-range indices.
* [Bulk width](../../verification/llvm/tds.check_bulk_width.saw) uses the
  ordinary Packet profile. It checks both 64-bit counts in full and the
  exact error when they differ.

The correspondence between the accepted LLVM syntax and the abstract
member model remains a small trusted part of the verifier. These claims
depend on the compiler, optimizer, SAW memory model and solvers. They
do not establish the absence of poison elsewhere, semantics of a field
whose own source is undefined, or correctness of arbitrary LLVM rewrites.
