# Comparing rows in Blood

A returned row is a `Vec<tds.Value>`. A test can compare `result.into_row()` directly with `.Some(expected)`, where `expected` is a vector of typed cells. Use [RowSet](../../tds/result.blood) when declarations and the optional DONE count also matter. Cell comparisons use [derived equality](../../tds/types.blood).

## What equality means

* Cells compare in order. Duplicate names remain separate columns. The [first-match lookup rule](../../tds/result_access.blood) has no effect on a comparison.
* Each cell includes its type. Two INT NULLs compare equal. An INT NULL differs from a BIGINT NULL and from an absent row. DECIMAL includes its coefficient, sign, precision and scale. DATETIMEOFFSET retains its offset.
* Text compares exactly, with no case folding, collation or SQL padding rules. Binary values compare by length and contents. XML and JSON compare as stored text. A boxed `sql_variant` includes the base value and its storage properties.
* Column declarations include name, logical type, nullability, physical descriptor and any owned XML, UDT or legacy metadata. A reported count of zero differs from an omitted count. QueryResult also compares the sequence of sets, counts, diagnostics and the optional return status.

REAL, FLOAT and VECTOR elements use IEEE equality. Positive and negative zero compare equal. To inspect the sign, compare `to_bits()` instead. A caller can construct raw values containing infinities or NaNs. Like-signed infinities compare equal. A NaN compares unequal even to itself, so a row containing one also differs from itself. The [scalar](../../tds/codec/scalar.blood), [variant](../../tds/codec/variant.blood) and [vector](../../tds/codec/vector.blood) codecs reject non-finite numbers on typed input and output.

## Finite comparisons

The [row tests](../../tds/row_equality_tests.blood) construct each ordered table twice. The oracle expects equal entries exactly at equal indices. It uses no driver conversion or comparison to determine that answer.

| Table | Ordered pairs | Contents |
| --- | ---: | --- |
| Single-cell rows | 11,881 | 109 × 109. The 75 concrete cells include all 27 non-null constructors. The 34 NULLs cover all 27 logical tags plus changes in precision, scale and both dimension bytes. |
| Empty result sets | 900 | 30 × 30. Fourteen declarations vary individual column and descriptor fields, including each collation byte. The other sixteen cover absent and populated XML, UDT and legacy metadata. |

Each of 129 byte positions changes independently on one binary background for BINARY, IMAGE and UDT. The controls compare a separate allocation and an extra trailing zero. Handwritten ROW and NBCROW messages carry identical duplicate labels and different NULL positions. The tests compare the buffered query result, the transferred first row and each stream event, then check successful completion. Other cases change ordering, counts, status, a diagnostic line and the last cell of a repeated-label result.

The [floating-point cases](../../tds/row_ieee_tests.blood) cover both signs of zero, smallest and largest subnormal, smallest normal, largest finite, infinity and three NaN fractions. Five forms cover REAL and FLOAT directly and boxed, plus the second element of VECTOR(2). An integer oracle uses the sign, magnitude and infinity threshold. It checks all 1,620 ordered pairs within forms against both the original rows and clones. For all 90 words and forms, public RPC encoding and reply decoding check acceptance of the 50 finite cases and rejection of the 40 non-finite cases. Finite replies must preserve the exact bits.

## Compiled scope

The [SAW obligation](../../verification/llvm/tds.observe_descriptor_equality.saw) targets a [staged caller](../../verification/llvm/reachable_tds.blood) of [column_descriptor](../../tds/codec/type_info.blood). It compares the projection against a second descriptor through the actual derived `ColumnDescriptor` comparator. Both physical tags, widths, flags, user types, collation presence bits and five-byte payloads vary independently. The source wire varies over 27 logical tags with two arbitrary payload bytes, all 22 format codes and both fixed-CLR flags. These representation constraints allow declarations outside the SQL grammar. The expected boolean ignores padding and the inactive payload of an absent collation. The negative control drops just the fifth byte of a present collation.

The [output parameter contract](../../verification/llvm/tds.check_output_type.saw) separately checks logical type comparison during output matching. [Scalar contracts](symbolic-values.md) cover validation and decoded floating-point bits. These obligations leave general comparisons of arbitrary rows, text, byte sequences, boxed values and nested collections outside the compiled proof. The finite tables cover only the listed representatives.
