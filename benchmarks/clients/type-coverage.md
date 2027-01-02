# Replay type coverage

The [standard](../../tools/comparison/catalog.blood) and [typed](../../tools/comparison/types.blood)
replies cover 53 workloads. They exercise all 27 logical `SqlType` cases and all 28 `Value` cases
in the [driver](../../tds/types.blood), including typed NULL. They use all
37 [column tags](../../tds/codec/column_type_tests.blood). The
[client capability checks](../../tools/comparison/capabilities.blood) apply
separately to each workload.

## What travels on the wire

Each row begins with a fixed four-byte INT ordinal, `n`, counted from one.
The table describes the remaining fields. Payload sizes exclude row tokens,
the ordinal, length fields and transport framing. A slash separates successive
sizes in the repeating pattern. L1, L2 and L4 prefix each value with a length encoded in
one, two or four bytes. `Numeric` sends the squared ordinal as BIGINT. The NUMERIC tag
appears in `Decimal38`.

| Workload | Rows | Column tag and type | Value | Payload bytes | Framing and content |
| --- | ---: | --- | --- | ---: | --- |
| Numeric | 65,536 | 0x7F BIGINT | BigInt | 8 | fixed |
| Unicode | 8,192 | 0xE7 NVARCHAR(256) | Text | 512 | L2, UTF-16LE |
| Nullable | 65,536 | 0x26 INTN(8) | BigInt or Null(BigInt) | 8 or NULL | L1 or omitted |
| MixedText | 8,192 | 0xE7 NVARCHAR(256) | Text | 0 / 8 / 6 / 144 / 288 / 192 / 510 / 288 | L2, UTF-16LE |
| Bit | 16,384 | 0x32 BIT | Bit | 1 | fixed |
| TinyInt | 16,384 | 0x30 TINYINT | TinyInt | 1 | fixed |
| SmallInt | 16,384 | 0x34 SMALLINT | SmallInt | 2 | fixed |
| Int | 16,384 | 0x38 INT | Int | 4 | fixed |
| BigInt | 16,384 | 0x7F BIGINT | BigInt | 8 | fixed |
| Real | 16,384 | 0x3B REAL | Real | 4 | fixed |
| Float | 16,384 | 0x3E FLOAT | Float | 8 | fixed |
| Decimal | 16,384 | 0x6A DECIMAL(18,4) | Decimal | 9 | L1 |
| Decimal38 | 16,384 | 0x6C NUMERIC(38,8) | Decimal | 17 | L1 |
| SmallMoney | 16,384 | 0x7A SMALLMONEY | SmallMoney | 4 | fixed |
| Money | 16,384 | 0x3C MONEY | Money | 8 | fixed |
| Date | 16,384 | 0x28 DATE | Date | 3 | L1 |
| Time | 16,384 | 0x29 TIME(7) | Time | 5 | L1 |
| DateTime2 | 16,384 | 0x2A DATETIME2(7) | DateTime2 | 8 | L1 |
| DateTimeOffset | 16,384 | 0x2B DATETIMEOFFSET(7) | DateTimeOffset | 10 | L1 |
| SmallDateTime | 16,384 | 0x3A SMALLDATETIME | SmallDateTime | 4 | fixed |
| DateTime | 16,384 | 0x3D DATETIME | DateTime | 8 | fixed |
| Guid | 16,384 | 0x24 UNIQUEIDENTIFIER | Guid | 16 | L1 |
| Binary | 16,384 | 0xAD BINARY(32) | Binary | 32 | L2 |
| VarBinary | 16,384 | 0xA5 VARBINARY(256) | Binary | 128 / 192 | L2 |
| VarChar | 16,384 | 0xA7 VARCHAR(256) | Text | 96 / 168 | L2, Windows-1252 |
| Utf8 | 16,384 | 0xA7 VARCHAR(512) | Text | 128 / 240 | L2, UTF-8 |
| Variant | 16,384 | 0x62 SQL_VARIANT(8009) | Variant | 6 | L4, INT |
| Udt | 16,384 | 0xF0 UDT(32) | Udt | 32 | PLP |
| Json | 16,384 | 0xF4 JSON | Json | 20 / 21 | PLP, UTF-8 |
| Vector | 16,384 | 0xF5 VECTOR(4) | Vector | 24 | L2, float32 |
| LegacyText | 1,024 | 0x23 TEXT | LegacyText | 192 / 336 | legacy, Windows-1252 |
| NText | 1,024 | 0x63 NTEXT | NText | 384 / 512 | legacy, UTF-16LE |
| Image | 1,024 | 0x22 IMAGE | Image | 256 / 512 | legacy |
| Xml | 1,024 | 0xF1 XML | Xml | 36 / 32 | PLP, UTF-16LE |
| BinaryMax | 256 | 0xA5 VARBINARY(MAX) | Binary | 10,000 / 14,000 | PLP |
| UnicodeMax | 256 | 0xE7 NVARCHAR(MAX) | Text | 10,000 / 14,000 | PLP, UTF-16LE |
| MixedRow | 16,384 | Seven fields | mixed | 182 / 242 | mixed |
| NullableBit | 16,384 | 0x68 BITN(1) | Bit or Null(Bit) | 1 / NULL / 1 / 1 | L1 |
| NullableTinyInt | 16,384 | 0x26 INTN(1) | TinyInt or Null(TinyInt) | 1 / NULL / 1 / 1 | L1 |
| NullableSmallInt | 16,384 | 0x26 INTN(2) | SmallInt or Null(SmallInt) | 2 / NULL / 2 / 2 | L1 |
| NullableInt | 16,384 | 0x26 INTN(4) | Int or Null(Int) | 4 / NULL / 4 / 4 | L1 |
| NullableBigInt | 16,384 | 0x26 INTN(8) | BigInt or Null(BigInt) | 8 / NULL / 8 / 8 | L1 |
| NullableReal | 16,384 | 0x6D FLTN(4) | Real or Null(Real) | 4 / NULL / 4 / 4 | L1 |
| NullableFloat | 16,384 | 0x6D FLTN(8) | Float or Null(Float) | 8 / NULL / 8 / 8 | L1 |
| NullableSmallMoney | 16,384 | 0x6E MONEYN(4) | SmallMoney or Null(SmallMoney) | 4 / NULL / 4 / 4 | L1 |
| NullableMoney | 16,384 | 0x6E MONEYN(8) | Money or Null(Money) | 8 / NULL / 8 / 8 | L1 |
| NullableSmallDateTime | 16,384 | 0x6F DATETIMN(4) | SmallDateTime or Null(SmallDateTime) | 4 / NULL / 4 / 4 | L1 |
| NullableDateTime | 16,384 | 0x6F DATETIMN(8) | DateTime or Null(DateTime) | 8 / NULL / 8 / 8 | L1 |
| Char | 16,384 | 0xAF CHAR(32) | Text | 32 | L2, Windows-1252 |
| NChar | 16,384 | 0xEF NCHAR(32) | Text | 64 | L2, UTF-16LE |
| RowVersion | 16,384 | 0xAD BINARY(8) | Binary | 8 | L2, user type 80 |
| BinaryPlp | 256 | 0xA5 VARBINARY(MAX) | Binary | 10,000 / 14,000 | chunked PLP |
| UnicodePlp | 256 | 0xE7 NVARCHAR(MAX) | Text | 10,000 / 14,000 | chunked PLP, UTF-16LE |

- `Nullable` alternates ROW and NBCROW. Every fifth value is NULL. ROW uses
  a zero length and NBCROW marks the bitmap and omits the field.
  The eleven other nullable workloads use ROW only, repeating A, NULL, A, B.
  The nullable tag's width in parentheses selects the underlying scalar.
- `MixedRow` adds `k` BIGINT, `enabled` BIT, `amount` DECIMAL(18,4),
  `changed` DATETIME2(7), `id` UNIQUEIDENTIFIER, `payload` VARBINARY(256)
  and `label` NVARCHAR(64). Its byte counts sum the seven payloads.
- Collation `09 04 D0 00 34` selects Windows-1252 for narrow text. National
  text uses the same metadata and UTF-16LE. `Utf8` uses `09 04 D0 24 00`.
  Native JSON and schemaless XML carry no collation. Legacy fields include
  a 16-byte text pointer, an eight-byte timestamp and a four-byte count.
- PLP means partially length-prefixed. `BinaryMax`, `UnicodeMax`, `Udt`,
  `Json` and `Xml` have known totals and a single data chunk. `BinaryPlp`
  and `UnicodePlp` carry the same data as their MAX counterparts with an
  unknown total. Full chunks have 4,095 bytes. The last chunk has 1,810 or
  1,715 bytes. This splits a UTF-16 code unit. A zero chunk terminates each
  PLP field. Packet and chunk boundaries are independent.
- `Variant` has an 8,009-byte limit. Its six bytes contain `38 00`
  (INT and no properties) and four data bytes. `Udt` carries
  `blood_lab.dbo.PacketBytes` with an empty assembly name. `Vector` has
  user type 255, an eight-byte header and four float32 components.

## Additional correctness coverage

The [standard checks](../../tests/live/row_delivery_tests.blood) and
[typed wire witnesses](../../tests/live/row_type_fixture_tests.blood)
validate replay values. The following driver tests exercise additional
paths outside the timed workloads.

| Path | Additional cases | Driver tests |
| --- | --- | --- |
| Column formats | Neighboring variable fields, partial inputs and NBCROW for different nullable types | [Adjacent fields](../../tds/response/proof/adjacency_tests.blood), [split rows](../../tds/response/stream/splits_tests.blood) |
| Row layout | Invalid rowversion lengths and wide fixed projections | [Data](../../tds/codec/data_tests.blood), [fixed rows](../../tds/response/stream/fixed_rows_tests.blood) |
| Numbers and time | Five- and thirteen-byte decimals, clock scales below seven, UTC range limits | [Decimals](../../tds/codec/decimal_width_tests.blood), [clock](../../tds/codec/clock_tests.blood), [offsets](../../tds/codec/offset_tests.blood) |
| Text | Other single-byte and double-byte pages, malformed input, replacement policies | [Code pages](../../tds/codec/code_pages_tests.blood), [double-byte domains](../../tds/codec/double_byte_domains_tests.blood), [policies](../../tds/response/stream/text_decoding_tests.blood) |
| SQL_VARIANT | Different base types, property lengths, invalid nesting and storage reuse | [Variant headers](../../tds/codec/variant_tests.blood), [ownership](../../tds/response/stream/variant_storage_tests.blood) |
| Large values | VARCHAR(MAX), empty and NULL, malformed chunks and invalid lengths | [PLP composition](../../tds/codec/plp_composition_tests.blood), [text](../../tds/codec/plp_text_tests.blood), [storage](../../tds/response/stream/max_storage_tests.blood) |
| Structured values | UDT and XML metadata, malformed native values, larger dimensions and text fallback | [Columns](../../tds/codec/column_tests.blood), [native types](../../tds/codec/native_tests.blood), [vectors](../../tds/codec/vector_storage_tests.blood), [fallback](../../tds/response/stream/vector_fallback_tests.blood) |
