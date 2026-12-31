# Bulk row encoding

The [pure encoder](../../tds/requests/bulk.blood) implements the client stream in [MS-TDS 42](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/) sections 2.2.5.2, 2.2.5.4–6, 2.2.6.1, 2.2.7.4, 2.2.7.6, 2.2.7.20 and 4.12.

## Driver boundary

* `BulkLayout.new(columns: [Column]) -> BulkLayout` validates an ordered projection from COLMETADATA. The layout stores compact wire descriptors, nullability and one encoded header. It owns no row data.
* `BulkLayout.header(layout) -> [u8]` borrows the complete COLMETADATA body. The client can write it immediately after SQL Server accepts INSERT BULK.
* `BulkLayout.row(layout, values: [Value]) -> std.bytes.Bytes` validates one complete row and returns a new ROW body. Failure exposes no partial bytes. Reuse the layout for as many rows as the driver allows.
* `bulk_done() -> [u8; 13]` returns DONE with zero status, command and count. The client reads the actual count in the server reply.
* `bulk_declaration(column: Column) -> str` returns the canonical SQL type specification for one validated column. Table names, column names, collation names and options belong to the driver. This helper never interpolates untrusted names.

Construction, row encoding and type declaration fail with a typed `tds.Error`. Header access and the constant terminator are infallible. The packet writer owns packet type 0x07, numbering, EOM on the final packet only, cancellation and transaction state. The codec emits no packet headers or ALL_HEADERS. The layout is immutable. It cannot certify protocol order, table permissions or successful insertion.

## Metadata

The client owns projection order, column selection, server-side insertability checks, identity policy and discovery of defaults. The encoder validates a nonempty projection, the column count, physical tag, declared width, precision and scale, collation and representability of each name. Each emitted entry contains a zero UserType, flags, TYPE_INFO and a byte-counted UTF-16LE name. Only flags for nullability, case sensitivity and updateability survive. Reject computed fields, rowversion, alias types and unnegotiated CLR, sparse or encrypted metadata. No column names or auxiliary metadata are duplicated per row.

Keep fixed-width scalar tags and nullable tags distinct. Propagate exact scalar lengths, temporal scales and DECIMALNTYPE or NUMERICNTYPE. Normalize a server's widened decimal capacity to the storage width required by its precision. Character and binary columns retain their fixed or variable storage, byte capacity and exact collation. A MAX marker is valid only on the variable-length forms. For XML and negotiated JSON targets, INSERT BULK uses NVARCHAR(MAX) with strict UTF-16LE. The application still supplies the declared XML or JSON type, including for NULL. Negotiated VECTOR targets retain their native float32 format and declared dimension count. Use character or binary transfer types for legacy LOBs and CLR values. The native schema-qualified XML and UDT descriptors stay on the client.

The [header observer](../../verification/llvm/mssql.sql.observe_header_byte.saw) checks every index in a borrowed COLMETADATA buffer with length from three bytes to 16 MiB and every fitting capacity through that maximum. It rejects exposing unused capacity and distinguishes every octet from an absent byte. The [constant terminator](../../verification/llvm/tds.bulk_done.saw) is separately checked for the exact DONE tag and twelve zero bytes. Neither obligation proves the complete sequence of packets.

## Rows and limits

Each row begins with 0xD1. Exactly one value is required per declared column. A typed NULL must agree with the column and be representable by its storage form. Reject NULL for required and fixed-width scalar columns. Use the zero byte for nullable scalars, 0xFFFF for short data, eight 0xFF bytes for PLP and a four-byte zero for sql_variant. For a non-null PLP field, the bulk writer sends the unknown-total sentinel followed by zero or one data chunk and one zero terminator. The ordinary RPC and TVP encoders continue to supply exact totals. SQL Server 2025 rejected known totals for bulk MAX and XML with errors 4804 and 9403 in isolated loads. A row is independent of packet boundaries.

Validate scalar ranges and exact decimal and temporal types before serialization. Check string widths in encoded bytes, reject unrepresentable characters and preserve binary bytes. The message ceiling applies separately to the generated header and each row. Compute each exact size and check cumulative growth before allocating the output. An encoding failure cannot leave a partial row on the network.

## Row storage and lifetime

The layout owns the validated projection. It can produce either an
independent row or an encoder for the lifetime of a transfer. Both call
the same width check, exact size planner and emitter. The planner stores
lengths and type metadata only. It never keeps a pointer into producer
data. A rejected row cannot supply a token to the packet writer.

* `layout.row(values)` transfers an independent buffer of the planned
  length. A rejected width requires no allocation.
* `layout.encoder()` borrows the projection. The resulting linear
  `tds.BulkEncoder` owns at most one plan per column and one row buffer.
  The view from `encoder.row(values)` is valid only until the next mutation
  or release. A new call first clears the previous token. Failure also
  clears partial output and discards any pending plans.
* The first allocation fits the exact token. If more space is needed,
  the encoder wipes the old empty allocation, releases it and requests
  the larger of the exact size and twice the old capacity, capped at
  16 MiB. Growth therefore avoids copying the previous row. Doubling is
  safe because the old capacity is smaller than the validated size.
* The connection owns one encoder after successful header handoff.
  It clears each complete row after the packet writer has consumed it,
  including on byte-budget rejection or a failed write. A producer never
  shares an active borrow with the writer. `release()` consumes the owner
  and wipes the row byte buffer on normal and exceptional exits. The plan
  vector contains lengths and descriptors. Clearing it discards entries,
  and release frees the allocation.
  A direct user of the codec must also arrange one consuming release.

## Sharing and evidence

Bulk, TVP and procedure inputs share [checked descriptor conversion and metadata writing](../../tds/codec/declared_type.blood) and [cell sizing and writing](../../tds/codec/declared_value.blood). Each envelope retains its own flags, name policy, row token and completion rules. Bulk requires an explicit physical descriptor. A wholly defaulted descriptor can infer a type in the parameter helpers.

The [wire fixtures](../../tds/requests/bulk_tests.blood) check the section 4.12 packet body, nullable primitives, mixed-endian values, Unicode and code pages, binary, exact decimals, temporal fields, XML and sql_variant. They include a mixed row whose rejected successors must leave its original bytes and the layout intact. Names cross the 128-unit SQL identifier limit with both BMP and supplementary characters.

[Native wire fixtures](../../tds/requests/bulk_native_tests.blood) compare the exact JSON and VECTOR headers, row bodies and NULLs. They also reject mismatched types, VECTOR dimensions and unsupported user types. [L72](../../tests/live/native_types_tests.blood) checks both transfers against SQL Server inside a transaction.

The [finite domains](../../tds/requests/bulk_domains_tests.blood) cover 6,912 logical type and tag pairs at representative widths. Of these, 43 are supported. Each of the 27 supported logical types is crossed with every value type and typed NULL. The 1,458 checks admit exactly 54 matches. Six physical character and binary tags cross all 65,536 declaration words, including MAX. A two-column row checks the exact 16 MiB boundary, failure one byte over and successful reuse.

The [compiled size contract](symbolic-values.md) checks all pairs of 64-bit counts using a widened sum. These checks do not prove every composed row, arbitrary SQL-side conversions or connection reuse after network failure. The driver and live lab cover those concerns separately.

## Transfer types for legacy and CLR columns

The projected SQL column owns its original descriptor. The row encoder needs a second, independent choice of transfer type. The [bulk protocol](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/ab4a7d62-cd1f-4db1-b67d-ecae58f493e3) requires binary transport for CLR user-defined types. Use the same validated transfer descriptor for the SQL declaration, COLMETADATA, length prefix and body. Never synthesize SQL from an assembly or a table name found in column metadata.

| Destination | Required application value | Transport |
| --- | --- | --- |
| text | `LegacyText` | varchar(max) in the column's code page |
| ntext | `NText` | nvarchar(max) |
| image | `Image` | varbinary(max) |
| CLR | `Udt` containing the server's serialized bytes | varbinary(n) or varbinary(max) |

Keep the nominal type in the layout so an incorrect value or typed NULL is rejected before the row can be observed. Check code-page conversion, the physical width of a fixed CLR instance, column limits and aggregate length before writing. Retain the single-owner packet and callback rules, including retirement after a rejected row in a started load. The driver treats serialized CLR bytes as opaque. Only the server can decide whether they encode a valid instance of a particular type.

[Byte fixtures](../../tds/requests/bulk_storage_tests.blood) check declarations against COLMETADATA, NULLs, empty and nonempty bodies, fixed CLR width, wrong types and malformed descriptors. [L49–L51](../../tests/live/bulk_storage_tests.blood) check code pages, Unicode, binary edges, `hierarchyid`, `geometry` and rejection after a valid prefix. A separate [SQL session](../../tests/sql/readback.sql) verifies stored text and binary bytes, path, SRID and coordinates, and confirms that no row from the rejected load was committed. The outstanding proof obligations include transfer selection, typed NULLs, width enforcement and the relationship between the generated declaration and packet metadata.
