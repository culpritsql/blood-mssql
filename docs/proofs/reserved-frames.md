# Uncached allocation in frame and vector writers

Each [registered writer requiring a verified non-null grant](../../tools/llvm/targets/uncached.blood) has two
independent symbolic executions of the same extracted module. SAW first
enters the actual allocator. It then starts afresh at the actual
writer and executes its reachable allocator code again. Neither proof
installs an override. The [runner](../../tools/llvm/uncached_writer.blood)
requires both positive transcripts, both wrong-postcondition
counterexamples, and the comparison hazard check at both roots.
The additional allocator transcript has the suffix `.grant.log`. Each row in `reservation-grants.tsv` links the writer to the allocator symbol, nominal byte count used by the control, number of proofs and counterexamples, and the transcript. The same script goes through the declaration preflight. These runtime proofs are counted separately from the directly checked driver functions.

## Frame inputs and result observations

| Compiled entry | Quantified inputs | Checked result |
| --- | --- | --- |
| [encode_unprepare](../../verification/llvm/tds.encode_unprepare.saw) | Every 64-bit transaction descriptor and 32-bit handle. Only the handle field of the statement may be read. | All 37 bytes including procedure ID 15 and the positional INTN argument. |
| [encode_prelogin](../../verification/llvm/tds.encode_prelogin.saw) | No arguments. The compatibility entry supplies the empty instance and disables the federated option. | All 39 bytes of the compatibility request. |
| [prelogin_request](../../verification/llvm/tds.prelogin_request.saw) | Both offer bits. All inline lengths 0–23. External lengths 0–65,490, with a readable prefix of that length and any storage word whose top three bits differ from `100`. Each byte is arbitrary. | The first `min(length, 68)` output bytes, including every option entry and the complete frame for every inline case. |

Here `length` denotes the published frame length. All three writers
return one 24-byte `Bytes` descriptor by value. The proofs check all
three words in order. The pointer must name a fresh allocation, the
used length must match the frame, and the capacity must match the
independently computed size class. Both fixed entries also check the
zero guard word after 56 usable bytes.

The direct variable-size observer is bounded because the verifier does
not represent a fresh `malloc` result as an initialized symbolic array.
The [full-frame composition](../../verification/composition/tds.prelogin_request.finish.saw)
separately compares every initialized output byte for external views
with the high capacity bit clear and an array-backed grant. It also
checks execution with no initialized destination bytes. The two
experiments have different memory premises.

## Why the frame address is defined

SAW 1.6 cannot load the emitted `nonnull` operand bundle. The
[entry checker](../../tools/llvm/reservation_site.blood) requires the
byte allocator to be the first call. Only scalar stack allocations
and the checked size computation may precede it. Neither can change
the modeled heap counters or thread state.

The [grant checker](../../tools/llvm/composition_grant.blood) verifies
the source-site pointer, four zero inputs for the previous allocation,
the requested byte count and the byte-mode flag. It follows the
allocator's 64-bit address in lane zero through the cast to address
space zero and checks the exact pointer in the non-null assumption.
Lane two supplies the capacity. The emitted comparison and assumption
require at least the requested size. The independent allocator proof
also checks the length returned in lane one.

The two fixed requests use literal sizes 37 and 39. In the variable
case, the checker follows the instance representation and offer bit
through loads, signed tag comparison, shift, mask, selections and the
non-wrapping addition. The `tds.prelogin_size` law independently
quantifies 64-bit lengths, the offer bit and both descriptor forms.
For every admitted length it checks that widening the low 16 bits
recovers the original argument passed to LLVM. It also checks
the length reconstructed from the descriptor and an overflow-free
addition of 39 or 45 giving a size in the allocator proof’s domain.
The inline size marker is checked with arbitrary inactive word bits.
The private entry assumes the validated upper length bound. It does
not itself certify ASCII validation or the public rejection path.

At the runtime symbol, the [grant contract](../../verification/llvm/reservations.saw)
covers every size from 37 through 65,535 inclusive. It uses the exact
allocation-site pointer and the production allocator’s integer result
ABI. It requires a newly allocated writable block, returned length
equal to the request, usable capacity rounded to the independent size
classes, and a charged allocation of capacity plus eight. The compiled
return checks reject a zero address, incorrect length or insufficient
capacity before returning. SAW verifies those branches without executing
any caller assumption. The return value names the new block, so the
64-bit integer cast back into address space zero is a defined,
non-poison, non-null pointer in this model.

Only under these premises does the proof runner expand the bundle
as `icmp ne ptr %address, null` followed by the same `llvm.assume`
on the comparison. The conversion has a fresh SSA name, a checked
inverse and an exact LLVM assembly round trip. The private allocator
return uses the [complete aggregate argument](compiled-returns.md).
Both fixed writers update an already complete triple. The
[named PRELOGIN writer](../../tools/llvm/writer_output.blood)
constructs a new triple after the payload paths join. It must pass the
same complete-return check for all three fields before the verifier
can use that representation.

The [input controls](../../tools/llvm/reservation_site_tests.blood)
reject changed operands, earlier effects, wrong size calculations,
pointer mismatches and missing scope checks. Every run also replaces
the returned capacity by one less for a size reachable by that owner
and requires a real postcondition witness. Writer controls change the
RPC procedure ID, default PRELOGIN option offset or published length.

## Output slots and bulk plans

The [vector site checker](../../tools/llvm/vector_reservation.blood)
pins the emitted allocation site, element size, operands and result
fields for each of two additional constructors. They use the same
non-null expansion and fresh-block argument as the frame writers.
The slot allocator returns an address and capacity. The plan allocator
returns an address, length and capacity. These are separate ABI checks.

[handle_output](../../verification/llvm/tds.handle_output.saw)
has no input. Its aligned allocation requests index two in an empty
vector of 64-byte slots at alignment eight. Three required slots yield
four usable slots and a zero guard word at offset 256. The constructor
must publish the allocated pointer, length three, capacity four and
one expected output. The first slot must contain the empty name,
INTN descriptor and flags for an output handle. Slots one and two
must be absent. Unused payloads and padding are outside the observation.
The controls reduce capacity to three and change the type byte from
`0x26` to `0x38`.

[BulkLayout.encoder](../../verification/llvm/tds.BulkLayout.encoder.saw)
covers every count from one through 4,096. Only the field pointer
and count are initialized in the 48-byte layout. Their field storage
is allocated but unreadable. The 64-byte encoder must preserve the field
view, have an empty byte buffer and publish a fresh empty vector of
56-byte plans. Its capacity equals the number of whole plans that
fit in the rounded bytes before the eight-byte guard. The dynamic
observer checks the size of the block, without inspecting its contents.
The `tds.bulk_plan_grant` law independently checks the accepted count
interval over all 64-bit inputs, the product against 128-bit arithmetic,
sufficient whole slots and space for the guard without wraparound.
The allocator control reduces the expected capacity only at 4,096
fields, a nominal request of 229,376 bytes. The constructor control
changes the published field count.

Zero fields are checked both with a null pointer and with retained
field storage. Both paths must use the runtime's empty field sentinel,
an empty plan vector and no allocation. Existing composition checks
still exercise the constructor regions independently of the concrete
allocation policy.

## Literal socket addresses

[resolve_endpoint](../../verification/llvm/mssql.resolve_endpoint.saw) parses
canonical IPv4 text on the calling thread with the buffer cache disabled.
Each case covers all valid decimal octets of the specified digit widths
and every 16-bit port. The equal-width forms use one, two or three digits
for every octet. The mixed forms use widths `3.1.1.1`, `3.3.2.1` and
`1.2.3.2`. Each form runs as an inline string and as a separate read-only
allocation with only the declared text readable.

The compiled parser produces its first octet and next position as a pair.
The [assembly guard](../../tools/llvm/literal_endpoint.blood) checks all
three possible insertions of the first word and their private consumers.
Each path completes both words before branching. The same check permits
an inert initial value in the slow allocator's pair return.
The numeric path retains the real allocator call without a nonnull bundle.

The [independent allocator check](../../verification/llvm/reservations.saw)
passes index zero, element width 32 and alignment eight at the same
source site. Both roots check four address slots, a zero guard at byte
128 and one 136-byte charge. The resolver returns exactly one initialized
slot with the IPv4 tag, the input address in network order and the
original port. The three controls change the allocator capacity, address
or port. DNS fallback and malformed names are outside this direct check.

## Procedure stream storage

The [procedure stream constructor](../../verification/llvm/tds.ReplyStream.for_procedure.saw)
runs with both the receipt initialization and the procedure box allocation
in its production code. Ordinary LLVM passes leave no non-null operand
bundle to expand. The calling-thread proof therefore uses direct
execution, with no separate grant assumption or allocator override.

The five concrete widths are 0, 1, 3, 39 and 40. They include an empty
request, a single output, the width used for a prepared handle and
both sides of the final allocation class. For each width the proof
ranges over every output count from zero to the slot count and all
valid decoding and native-feature settings. The empty declaration
vector has no storage. Other vectors have arbitrary capacity from
their length through 2,100 slots. Declaration bodies stay uninitialized.

The constructor must install a fresh 176-byte procedure box backed by
a 200-byte allocation. Zero slots require no receipt storage. For
positive widths each receipt adds 104 bytes. The exact vector is
charged its payload plus the eight-byte guard while the backing block
follows the runtime size classes. The proof checks a zero guard at
the end of the payload and an absent value tag in every slot. Its
negative control requires a present tag. The original declaration
descriptor and count, receipt descriptor, policies, active decoder
state and procedure box identity must match the independent
[installation observer](../../verification/llvm/reservations.saw).

The [installation region](../../verification/composition/tds.ReplyStream.for_procedure.initialize.saw)
continues to cover widths through 2,100 subject to its own allocation
premises. The [fill step](../../verification/loops/tds.empty_returns.step.saw)
checks individual receipt transitions. Neither extends the five
whole-constructor executions to other physical allocation sizes.

## Runtime premises

This execution uses the [calling-thread profile](thread-storage.md)
on the pinned 64-bit little-endian Blood 0.0.30 layout. Model a
thread with allocation accounting initialized, caching disabled,
no prior charges and other runtime bytes zero. The allocation
deadline is one except for a stream with receipt storage, where
it is two. All paths check the exact allocation count and byte
charge while preserving the thread block and deadline. The allocator
uses LLVM’s compiled class tables and the verifier’s
successful `malloc` model.

The result is conditional on the host allocator, compiler and LLVM
passes, the verifier’s pointer model, the checked normalizations and
the stated thread state. It excludes out-of-memory behavior, cache
reuse, profiling, migration, other heap configurations and later
release. These checks concern outbound encoding, expected handle
slots and stream initialization. Processing a reply is outside this scope.
