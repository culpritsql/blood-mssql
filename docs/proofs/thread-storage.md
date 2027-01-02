# Calling-thread storage in compiled proofs

Some paths read or update private runtime state. An extraction marked
`@thread(...)` in `symbolic.tsv` models one invocation on a fixed thread.
Here thread-local storage means the operating system thread’s own
runtime globals. It has no connection to transport encryption.

## Scope of the address conversion

Assume one calling thread, no migration during the invocation and no
concurrent access to its slots. Each selected global denotes a distinct,
live, aligned object in address space zero. A contract initializes the
state it uses before execution. The LLVM initializer identifies the
definition and does not imply the running program still has that state.

Under this interpretation [LLVM’s thread-local address intrinsic](https://llvm.org/docs/LangRef.html#llvm-threadlocal-address-intrinsic)
returns the address of the named object for the current thread. The
verifier represents exactly that instance by one object with the same
name. A zero-byte `getelementptr` on it retains its address and provenance.
This correspondence between the running thread and the verifier’s
objects is a trust boundary. No theorem about loader behavior, thread
creation, migration or synchronization follows.

An optional `tid=N` in the extraction identifies the exact number of
references to `__blood_tls_tid`. This separate one-byte runtime object
is aligned to 16 bytes. The fast mutex path takes its address as the
calling thread's owner token. The check keeps the address distinct from
the runtime block and the mutex, without inventing a numeric thread ID.
The caller starts with an uncontended lock and tracking disabled. Claims
about mutual exclusion across different threads require a separate proof.

The optional `copy` marker applies only to the
[adapter byte-copy observation](symbolic-adapter.md). The compiled clone
requests the address of `__blood_buffer_copies` twice and that of
`__blood_copy_deadline` once. Both slots are 64-bit words aligned to eight
bytes. The [binding tests](../../tools/llvm/parameter_copy_tests.blood)
require both definitions and all three sites. The proof starts with
the copy count at zero and the limit at one. The count reaches one
while the copy limit remains unchanged.
These limits are independent of the adapter’s remaining input bytes
and the runtime heap allowance.

## What the runner checks

The [binding checks](../../tools/llvm/thread_storage.blood) select the
runtime block, mutex owner identity, allocated-block count, charged-byte
count and allocation deadline separately. The extraction keeps each
selected definition visible. Each call must use that global directly with the reviewed
alignment, intrinsic declaration, SSA destination and use count.
An alias, cast operand, different address space, unknown intrinsic
use or uninitialized external declaration fails the check. The
runner preserves the global definitions, loads, stores, control flow
and all other calls.

Each replacement must translate back to exactly the original instruction.
Only the optional use-list ordering directive for the now unused intrinsic
is removed, after checking that its indices permute every observed call.
The [assembly checks](../../tools/llvm/assembly.blood) verify the input,
verify the reassembled bitcode and require exact redisassembly while
preserving LLVM use-list order. The original and transformed text remain
available under the `.unbound.ll` and `.thread.ll` suffixes in the proof
directory. [Negative cases](../../tools/llvm/thread_storage_tests.blood)
exercise changed layouts, operands, declarations, counts and orderings.
