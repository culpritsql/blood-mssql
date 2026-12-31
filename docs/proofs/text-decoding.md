# Incoming character data

[Type support](extended-types.md) · [Payload boundaries](plp.md) · [Decoding options](../../mssql/config.blood)

## Contract

Use strict decoding unless the caller explicitly requests replacement. A caller can tolerate unpaired UTF-16 surrogates in text columns while continuing to reject invalid code-page data, or do the reverse. Replacement inserts U+FFFD. It loses information and cannot round-trip the original bytes. The switch is local to the result reader. It never changes authentication, outbound encoding, parameter binding or protocol validation.

| Input | Choice |
| --- | --- |
| NCHAR, NVARCHAR including PLP, NTEXT | UTF-16 setting |
| CHAR, VARCHAR including UTF-8 and PLP, TEXT | Code-page setting |
| Character data inside sql_variant | Code-page setting for CHAR and VARCHAR. Require well-formed UTF-16 for NCHAR and NVARCHAR. |
| XML, identifiers, diagnostics, routing, session fields, procedure parameter names, internal catalog requests | Strict |
| Odd UTF-16 lengths, incomplete frames, unsupported collations, a contradictory width, PLP length errors | Reject regardless of either setting |

## Design and review

The codec owns the two choices in one immutable, copyable value. Each connection takes a copy at open. Each user request snapshots it and passes it through the buffered decoder or the incremental decoder. A cancellation drain must retain the original choices, even if an ordinary reply wins the race. A driver-generated metadata request uses strict decoding because its result affects column selection or generated SQL. A caller cannot change the choices partway through a reply.

Assemble and check the complete field before interpreting character data. The parse cursor depends only on the accepted length and framing. A scalar split between PLP chunks, two packets or two callbacks must produce the same result as contiguous input. Preserve BOMs in data. After a malformed multibyte prefix, leave the first valid ASCII suffix available to the decoder. Require forward progress on every nonempty step. Bound decoded storage before growth. No per-connection global decoder, hidden session flag or retry of a failed request is needed.

Keep the existing Windows byte mappings, including mapped private-use characters. For example, code page 936 maps FF to U+F8F5. A fallback based on a different encoding table could corrupt an otherwise accepted value.

## Evidence required

Exercise all four policy combinations with valid and invalid data, unknown collations, unpaired and valid surrogate pairs, odd lengths, arbitrary packet cuts, PLP terminators, variant bases, output parameters and empty and NULL values. Check that the next column and the next request stay aligned. Use a disposable SQL Server to produce bytes and an independent binary projection to verify those bytes. Test invalid metadata, XML, diagnostic strings, catalog input and outbound conversion separately. Discharge byte-step and cursor obligations for each admitted malformed prefix. Keep any assumptions about standard-library text conversion explicit.
