# Default diagnostic displays

A SQL Server error can echo a bound value. A transport error can include
an endpoint or a file name. The driver emits no automatic log event.
Callers can inspect the original structured errors, including the complete
server message. The default `std.Show` path has a narrower contract.

## Visible fields

| Input | Default display |
| --- | --- |
| [Value](../../tds/display.blood) | The outer tag alone, such as `Text`, `Decimal`, `Variant` or `Vector`. Every typed NULL displays as `Null`. |
| [ProcedureParam](../../tds/display.blood) | `Input(Text)`, `Output(Null)` and similar combinations of direction and initial value tag. A table always displays as `Table`. |
| [TDS error](../../tds/error.blood) | `Protocol`, `Unsupported`, `Limit` or `Value`. |
| [ReplyFailure](../../tds/response/failure.blood) | A fixed phrase for the wire category and an optional server error number. |
| [ErrorKind](../../mssql/error.blood) | A fixed category. A wire cause adds only the wire category, for example `Wire(Protocol)`. Transport errors retain `DNS`, `I/O`, `TLS` or `routing requested` without payloads. |
| [Driver error](../../mssql/error.blood) | Operation stage, safe cause, optional server error number, outcome and a marker if cleanup failed. |
| [Pool error](../../mssql/pool/policy.blood) | The refusal or wrapped driver error. A nonempty shutdown list adds one marker. |
| [Notification read error](../../mssql/connection/notification.blood) | The commit state and driver error. The message and provisional receipt stay private. |
| [Adapter error](../../mssql.sql/error.blood) | Portable code and, when available, driver stage, optional server error number and outcome. |

The category tables use exhaustive matches. A new variant must be assigned
a policy. Reading a value's outer tag requires no type conversion, nested
variant traversal or metadata lookup. Even a value that the encoder would
reject has a display. The adapter retains the rich driver failure.

## Evidence

[Parameter tests](../../tds/display_tests.blood) change the payload of each
non-null tag and check all 27 logical typed NULLs. Additional cases include
invalid precision and scale, nonfinite floats, impossible dates, malformed
JSON, an empty vector and a nested variant. The same fixtures check input
and output binding displays. A derived record containing vectors checks
the public formatting path with private names, XML schema metadata and
table rows. The parameter appender has a zero-allocation runtime budget
when the caller reserves enough space first.

[Wire](../../tds/response/failure_tests.blood) and
[driver](../../mssql/display_tests.blood) tests compare complete strings for
each category. They also compare the structured failures before and after
display. The nested cases include TLS carrying an I/O failure, a routing
destination, all four wire categories, an independent cleanup cause and
server text containing application data. The [adapter matrix](adapter.md)
checks 3,432 non-server combinations with exact retained errors.

[External compiler checks](../../tests/refusals/ownership.blood) reject
default display of a configuration, a raw or bound stream query, an update
builder, a prepared statement, a procedure packet and a server diagnostic.
The compiler checks run in a separate package so they exercise the public API.

The two [source controls](../../tools/proofs/display_mutants.blood)
replace the text category with the raw string and the TLS category with the
underlying TLS error. Each change must fail its own assertion after the
unmodified test passes.

## Compiled checks

The [independent tables and contracts](../../verification/llvm/display.saw)
use the [pinned compiler, ABI and solver assumptions](../../verification/llvm/README.md).
The aligned read-only input has its production size. Only the needed
discriminants are initialized. No value data, SQL type, column, table,
endpoint, transport error or diagnostic string is supplied.

The selector checks use LLVM’s `instsimplify,dce` function passes. This
folds the emitted literal constructors while preserving the complete
three-word return. For every valid tag the result must have the expected
length, zero capacity for static storage and the exact visible bytes.
Partitioning by label length bounds reads from the returned pointer.
The same list used to invoke SAW must cover every table entry. Vacuity
checking rejects any partition with no matching tag.

| Selector | Tags | Distinct lengths |
| --- | ---: | ---: |
| [Value](../../verification/llvm/tds.value_label.saw) | 28 | 10 |
| [Wire category](../../verification/llvm/tds.wire_error_label.saw) | 4 | 3 |
| [Driver category](../../verification/llvm/mssql.error_kind_label.saw) | 20 | 13 |

Four additional contracts execute the compiled formatters themselves.
The destination is a writable external string buffer of exactly 32 bytes.
The initial bytes are arbitrary. A five-bit starting length covers every
offset with room for the specific nonempty label. A second independent
five-bit index selects any destination byte, including the old prefix
and the unused tail. Each check requires unchanged owner and capacity,
the exact final length and the specified byte at every index.

* [Value](../../verification/llvm/tds.Show_for_Value.saw) and
  [wire error](../../verification/llvm/tds.Show_for_Error.saw) each
  quantify over every outer tag.
* [ProcedureParam](../../verification/llvm/tds.Show_for_ProcedureParam.saw)
  checks all 28 initial tags separately for each scalar direction. The
  table case supplies only the table discriminator.
* [ErrorKind](../../verification/llvm/mssql.Show_for_ErrorKind.saw)
  checks all 19 non-wire categories with only their outer tag. The wire
  case supplies the outer tag and each of the four wire categories.

Each [registered target](../../tools/llvm/targets/display.blood) also has
a same-length wrong postcondition. The seven targets cover 33 successful
obligations and seven witnessed counterexamples.

## Driver, pool and notification errors

These compiled checks begin after three arbitrary bytes in an external
destination. Each check requires every visible byte, the original prefix
and all unused bytes, as well as the final length and original storage.
Only the observed fields of each read-only input are initialized. Cleanup
presence is symbolic in every driver observation. There is no cleanup
payload, endpoint, free-form prose, shutdown element or broker message
to read.

* [Driver error](../../verification/llvm/mssql.Show_for_Error.saw)
  checks 25 selected situations in 128 bytes. A separate law over the
  completed checks requires all 13 stages, all 3 outcomes and all 20
  categories, including [grouped release failures](release-failures.md)
  and the 4 nested wire labels. The server cases
  require the decimal spellings of 0, 18456 and 4294967295. The other
  cases have no server diagnostic. These selections give coverage of
  individual labels. The full Cartesian product remains open.
* [Pool error](../../verification/llvm/mssql.Show_for_PoolError.saw)
  checks the five ordinary refusal labels in 64 bytes and two wrapped
  causes in 256 bytes. The wrapped cases use configuration failure at
  Trust and server error 18456 at Login. Each accepts every shutdown
  count from zero through 2⁴⁸ − 1. Only a nonzero count adds the marker.
* [Notification read error](../../verification/llvm/mssql.Show_for_NotificationReadError.saw)
  checks all three headings in 256 bytes. The corresponding causes are
  a server error before commit, timeout after a confirmed commit and an
  I/O failure with an unconfirmed outcome. Only the cause is visible
  after each heading.

The registered controls alter the stage heading, shutdown marker and
before-commit heading respectively. The [adapter checks](symbolic-adapter.md)
use the same tables for stage and outcome spellings.

## Numbered diagnostics, dimensions and column metadata

The [reply failure](../../verification/llvm/tds.Show_for_ReplyFailure.saw)
and [vector dimension](../../verification/llvm/tds.Show_for_VectorDimensions.saw)
contracts check appending to external strings after three arbitrary bytes.
The destinations have 64 and 32 bytes respectively. In each case SAW
checks the entire text, the original prefix, all unused bytes, the final
length and the original pointer and capacity.

The eleven failure checks cover all four wire categories with either
no server diagnostic or any 32-bit server number. Only the category,
presence tag and active number are readable. The number checks split
at each power of ten. The altered suffix must produce a counterexample.

The five dimension checks cover all 65,536 bit patterns, including those
outside the constructor's range. Each byte must be an ASCII digit. Only
single-digit values may start with zero. Parsing the result must recover
the exact count. The control requires the next higher count instead.

The [column descriptor](../../verification/llvm/tds.Show_for_ColumnDescriptor.saw)
checks appends after three arbitrary bytes in 128 bytes of external
storage. Eleven profiles choose independent numeric fields and any
optional five-byte collation, including inactive bytes. The two
additional checks at the smallest and largest profiles leave absent
collation payloads unreadable. Each profile lists a lower bound and
the claimed decimal width for the tag, maximum byte count, flags and
user type. Zero admits zero and one. A positive bound `p` admits every
value from `p` through `2p − 1`. The widths are assertions. The profiles
span every decimal width for each type, including every combination of
lower bits when all four top bits are set. Other combinations across
profiles remain open. The proof checks the full text, length, owner
and surrounding storage. The control substitutes uppercase hex digits.

Each failure or descriptor contract checks the [unsigned rendering
rules](../../verification/llvm/display.saw) before reporting its width
partition. Three separate arithmetic goals require every four-digit
limb to parse correctly, two packed limbs to concatenate in order and
the base-100,000,000 decomposition to stay in range. The high group
is at most 42 and fits a single four-digit limb. Each number checks
that exactly the widths up to eight digits fit one group. For failure
messages, the heading length determines the byte offset of the number.
SAW uses Z3 for this digit comparison at a symbolic offset and Yices
for the other LLVM obligations. The descriptor uses Z3 for all thirteen
LLVM proofs and the altered alphabet. With the Linux x86-64 verifier,
the bundled Yices process exited during this check. The same field
profiles, width assertions and control run on both hosts. A shifted parsing claim must be rejected by the
arithmetic checks. Only then can the
partition proof report that each 32-bit value has exactly one width.
The failure and descriptor contracts each emit one partition receipt.
The arithmetic goals and their regression are separate from the 29
compiled formatter checks and three altered postconditions in this
section. None of these proofs cover growth or reallocation.

## Limits

The selected categories intentionally disclose the NULL marker, value tag
and parameter direction. Displaying a sequence also discloses its length.
The number, stage and outcome can distinguish failures. The tests cover the
enclosing driver, adapter and reply displays, derived records, fresh strings
and collection formatting. Inline storage, growing a destination and other
capacities are outside the compiled formatter proofs. The checks do not
establish constant-time execution, memory erasure, application
logging policy or protection after a caller extracts a string or displays
metadata or a scalar field directly.
