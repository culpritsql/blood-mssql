# Vector operations in the compiled proofs

The SQL Browser parser searches a byte slice. The UTF-16 writer packs
variable-width encodings using a SIMD byte compression operation.
On AArch64 the compiler emits two operations that the pinned symbolic
executor cannot simulate. The verifier translates those instructions
to portable LLVM and proves each definition inside the same module as
its caller. Production builds use the original instructions.

## Instruction contracts

[Arm's intrinsic reference](https://arm-software.github.io/acle/neon_intrinsics/advsimd.html)
maps `vpaddq_u8` and `vqtbl1q_u8` to the following A64 operations.

* [ADDP](https://www.scs.stanford.edu/~zyedidia/arm64/addp_advsimd_vec.html)
  adds adjacent pairs in the first input followed by adjacent pairs in
  the second. Addition wraps at 256. Two
  [shuffles](https://llvm.org/docs/LangRef.html#shufflevector-instruction)
  select even and odd bytes from the concatenated vectors. A vector add
  has no overflow flags. The [specification](../../verification/instructions/addp.saw)
  instead splits each input into eight pairs. The two negative checks
  reverse the halves or subtract the paired bytes.
* [TBL](https://www.scs.stanford.edu/~zyedidia/arm64/tbl_advsimd.html)
  uses each byte in the second input as an unsigned index into the first.
  Indices above 15 yield zero in this single-register form. The LLVM
  definition starts with zeros and selects each table column wherever the
  index equals its position. The [specification](../../verification/instructions/tbl1.saw)
  uses direct indexing with an explicit range check. The two negative
  checks drop the last valid index or return a nonzero byte outside the table.

Each instruction proof quantifies over both 16-byte inputs and checks every
output byte. The checker calls the internal definition directly with arbitrary
vectors, including tables other than the two constants used by the parser.

## Ownership and checks

1. A direct contract lists the expected operations and call counts.
   Optimization and selection of the caller finish before translation.
2. The verifier reads LLVM's checked text. It requires the operation's
   signature and attributes, each direct call's argument types, both
   operands, one declaration and the exact use count. The declaration may
   follow its calls. The verifier rejects aliases, unexpected references,
   extra metadata, preexisting proof symbols and changes in the call count.
3. The UTF-16 writer first checks all 256 selector rows and the exact
   low-half consumers before [filling unused lanes](symbolic-utf16.md#llvm-boundary).
   The instruction translation changes the callee and supplies its definition. Original
   arguments, result names, uses and instruction order stay intact. The
   use permutation must remain unchanged. LLVM must assemble and
   disassemble the result identically.
4. Each operation in each module must pass its own proof and reject both
   wrong answers. The proof uses a unique name per caller, so parallel
   workers cannot overwrite another caller's evidence. Missing verdicts,
   solver errors and empty input domains fail the run.
5. The caller executes against those same definitions without an override.
   Its postconditions and negative controls are independent. The report
   `vector-instructions.tsv` records instruction checks separately from
   direct coverage of source functions.

## Limits

These checks rely on the Arm semantics above, LLVM's verified module and
the symbolic executor's model of the portable instructions. They do not prove
the compiler backend, processor, scheduler or every length of a search.
The [browser contracts](browser.md) give the bounds for parser inputs.
The [compact writer](symbolic-utf16.md#compact-writer) checks the encoded
prefix and write bounds for arbitrary admitted 16-unit blocks.
