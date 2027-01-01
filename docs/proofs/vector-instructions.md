# Vector operations in the compiled proofs

The SQL Browser parser searches a byte slice. The UTF-16 decoder uses
a vector mask to select byte positions from a read-only table. It packs
the active bytes of each half-block into the caller's destination.
On AArch64 the compiler emits two operations that the pinned symbolic
executor cannot simulate. The verifier translates those instructions
to portable LLVM and proves each definition inside the same module as
its caller. Production builds use the original instructions.

## Instruction contracts

[Arm's intrinsic reference](https://arm-software.github.io/acle/neon_intrinsics/advsimd.html)
maps `vpaddq_u8` and `vqtbl1q_u8` to the following A64 operations.

* `ADDP`
  adds adjacent pairs in the first input followed by adjacent pairs in
  the second. Addition wraps at 256. Two
  [shuffles](https://llvm.org/docs/LangRef.html#shufflevector-instruction)
  select even and odd bytes from the concatenated vectors. A vector add
  has no overflow flags. The [specification](../../verification/instructions/addp.saw)
  instead splits each input into eight pairs. The two negative checks
  reverse the halves or subtract the paired bytes.
* `TBL`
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
3. The UTF-16 [packing gate](symbolic-utf16.md#llvm-boundary) checks
   all 256 selector rows, their references and the two half-block shuffles.
   It leaves their original lanes intact. The instruction translation
   changes the callee and supplies its definition. Original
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

## Property fingerprints

The [settings profile](../../tools/llvm/setting_masks.blood) checks 18 pairwise additions each for insertion and removal. A compiler-generated broadcast writes one byte to lane zero of a poison vector and immediately shuffles that lane into all 16 positions. The checker requires exactly this producer, a sole use by the adjacent shuffle and an all-zero selection mask. It initializes only the unused seed and second input to zero so SAW can evaluate the broadcast. The inserted byte and all selected lanes stay unchanged.

The [map ABI checks](../../tools/llvm/setting_abi.blood) pin the owner, the retained helpers, each call, the argument order and the result layout. The secondary probe takes the same key vector at all three call sites. The removal helper has a literal absent return and a three-word return. The [aggregate check](../../tools/llvm/return_shape.blood) requires all three fields to be written in order with each partial result private through the next insertion before it can initialize the return seed in either function. This check leaves the literal absent return intact.

## Limits

These checks rely on the Arm semantics above, LLVM's verified module and
the symbolic executor's model of the portable instructions. They do not prove
the compiler backend, processor, scheduler or every length of a search.
The [browser contracts](browser.md) give the bounds for parser inputs.
The [compact writer](symbolic-utf16.md#compact-writer) checks the encoded
prefix and write bounds for arbitrary admitted 16-unit blocks.
