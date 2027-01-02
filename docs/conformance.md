# Conformance inventory

[Architecture](architecture.md) · [Verification plan and live scenarios](verification.md) · [Adapter](adapter.md) · [Features](features.md) · [Backlog](backlog.md)

This is the design baseline for [MS-TDS revision 42.0, June 2026](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/). The first column identifies a requirement group. Each row defines what must be checked before claiming support. The [verification record](proofs/index.md) distinguishes established properties, tested cases and open obligations. A listed protocol feature does not imply implementation.

**Evidence keys** · M = exact model plus implementation conformance · V = independent byte examples and boundary cases · P = seeded property or differential tests · F = failure injection or scripted peer · L = real server scenario · C = external consumer check. Model coverage applies to control decisions and finite domains. Raw bytes, library behavior and server effects have separate evidence.

Each L reference covers a specific scenario within its group. In O06,
L18 checks UTF-8 negotiation and L70 checks independent feature offers.
The live lab uses SQL authentication. It does not establish a successful
Entra or integrated login. In O07, L52 uses a scripted TLS redirect and
a real SQL Server destination. Availability-group routing remains open.
L11b runs only with the [optional provider](../upstream/README.md).
P01 is measured by [consumer installations](verification-tool.md), separately
from the connection lifecycle test L12.

## Establishment, transport and requests

| ID | Sections | Owner | Required behavior | Evidence |
| --- | --- | --- | --- | --- |
| O01 | 1.7, 2.1, 3.2.2–4 | Transport | Validate endpoint, DNS and trust. Each failure, cancellation and timeout releases the current owner. One shared connection deadline. | M F L01 L02 L12 L28 L29 L34 L46 L52 L98 |
| O02 | 1.7, 1.9, 3.2.5.1 | Transport | TLS before any TDS. Identity and chain verified. Offer `tds/8.0`. Exercise correct, absent and unexpected ALPN. Reject downgrades and incorrect trust. | M F L01 L02 L98 |
| O03 | 2.2.1.1, 2.2.2.1, 2.2.6.5 | Login | VERSION first. Check option offsets, overlap, length, terminator and response direction. No MARS. No second TLS negotiation. | V P F L01 |
| O04 | 2.2.1.2, 2.2.6.4 | Login | SQL authentication. Check field offsets, UTF-16 code units, empty fields, non-BMP text, wire password transformation and redaction on all failure paths. | V P F L01 L02 |
| O05 | 2.2.2.2, 2.2.7.9–14, 3.2.5.4, 3.2.5.10 | Session | Publish only after login acknowledgment and clean completion. Acknowledge valid routes through the O07 outcome. Reject login errors and unexpected feature negotiation. | M V F L01 L02 L52 |
| O06 | 2.2.6.4–5, 2.2.7.11 | Login | Access token only with an explicit server capability. Echo the bit, require FEDAUTH acknowledgment on success and check optional UTF8_SUPPORT. No fallback or unsolicited feature. | M V P F L18 L70 |
| O07 | 2.2.7.9, 3.2.5.4 | Login | Accept one well-formed TCP route only after LOGINACK and before clean DONE. Return the destination as typed data, discard the connection and never relay credentials automatically. | V F L52 |
| O08 | 2.2.6.4, 2.2.6.8, 2.2.7.22 | Login | Isolated integrated service context, host binding, challenge and final-token sequence, bounded dialogue and exactly one provider release. | M V F |
| W01 | 2.2.3.1–2 | Packet | Type, status, big-endian size including header, SPID, packet number wrap and window semantics. Reject invalid sizes, disallowed types and truncated packets. | V P F L05 |
| W02 | 2.2.3–4, 2.2.7.9 | Packet | Reassemble over independent read boundaries. Preserve following bytes. Validate negotiated size for the next message and full non-final client packets. | M V P F L05 |
| W03 | 3.2.2, 3.2.6–7 | Transport | Nonblocking reads, short writes, pending TLS ciphertext, interrupted polls, stalled peer, half-close and EOF. Bounds on both directions. | M P F L09 L10 L12 |
| Q01 | 2.2.1.4, 2.2.5.3, 2.2.6.7 | Request | SQLBatch, little-endian transaction header and UTF-16 text. Reject oversized requests before writing. | V P L03 L05 L08 L73 L74 L79 |
| Q02 | 2.2.1.6, 2.2.6.6 | Request | RPC for `sp_executesql`. Declarations and parameter metadata agree. Repeated placeholders reuse the same argument. No SQL literal expansion. | V P L03 L04 L75 |
| Q03 | 2.2.5.3.2, 2.2.7.9 | Session | Only current transaction descriptor travels in headers. Autocommit uses zero. One request outstanding. | M V F L08 L77 L79 |
| Q04 | 2.2.1.7, 2.2.2.9, 2.2.4.3, 3.2.5.9 | Session | Cancel before send, abort incomplete sends, interrupt complete sends once. Refuse early reuse until acknowledgment and EOM. Test delayed, absent and malformed acknowledgment. | M V F L09 L13 L60–L63 L87 L90 L95 |
| Q05 | 2.2.1.8, 2.2.6.9, 2.2.7.9 | Transaction | Type 0x0E control messages. Begin with current or chosen isolation. Save and undo only on a committable pin. Enforce the name bound, preserve the current descriptor and retire on control ambiguity. | M V F L08 L14 L53 |
| Q06 | 2.2.1.6, 2.2.5.5, 2.2.6.6, 2.2.7.19 | RPC | Named procedures with input, by-reference output and table-valued parameters. Match each RETURNVALUE, including its type and ordinal. Reject missing or extra results. | V F L19 L20 L32 L33 L64–L67 L96 |
| Q07 | 2.2.1.5, 2.2.6.1, 4.12 | Bulk | Typed INSERT BULK and BulkLoadBCP. Quote each identifier and validate projected column metadata. Stream rows under one owner and deadline. Keep submitted and reported counts distinct. Require a synchronized terminal before reuse. | V P F L24–L27 L30 L31 L36–L39 L49–L51 L53 L72 L80 |
| Q08 | 2.2.5.3, 2.2.5.3.1 | Notifications | One header per requested batch or RPC. UTF-16 byte lengths and entire header fit packet one. Keep the transaction descriptor. Preserve a received message through the commit decision. | V P F L88–L90 |

## Replies and data

| ID | Sections | Owner | Required behavior | Evidence |
| --- | --- | --- | --- | --- |
| R01 | 2.2.2.4, 2.2.7.4 | Response | Validate column count, flags, user type, type metadata and lengths. Empty set retains columns. Reject row before metadata. | M V P F L04 L05 L55 L59 L81 |
| R02 | 2.2.7.15, 2.2.7.20 | Response | ROW and NBCROW agree. Cross null bitmap boundaries at 7, 8, 9 and 17 columns. A null bit consumes no value bytes. | V P L04 L05 L57 L58 L59 |
| R03 | 2.2.2.7, 2.2.7.6–8 | Response | Distinguish DONE, DONEINPROC and DONEPROC. Handle MORE, COUNT, ERROR, SRVERROR and ATTN. Require legal termination. Preserve count zero and avoid duplicate summaries. Permit the [observed SQL Server trigger sequence](proofs/server-wire.md) for ordinary or interrupted SQLBatch. Keep RPC barriers intact. | M V F L05 L06 L37 L38 L40 L41 L54 L73 L74 |
| R04 | 2.2.2.8, 2.2.7.10, 2.2.7.13 | Response | Separate ERROR from INFO. Check lengths, state, number, line and class. Discard invalid results. Drain errors or retire. | M V F L06 L07 L56 L69 L73 |
| R05 | 2.2.7.9 | Session | Apply database, language, collation, packet size, begin, commit and rollback events in order. Unsupported critical changes prevent reuse. | M V F L01 L08 |
| R06 | 2.2.2.5, 2.2.7.17–18 | Response | Consume legal ORDER metadata and RPC RETURNSTATUS without treating either as a row or count. Reject mismatched lengths. | V F L03 L06 |
| R07 | 2.2.4.2, 3.2.5.8 | Response | Unknown or malformed tokens, excess metadata, an extra response, impossible flags and late errors cannot publish partial success. | M V P F L07 L54 L55 L56 L57 L58 |
| R08 | 2.2.3–4, 2.2.7 | Response | Provisional owned events across packet fragments. No retained completed rows. Drain interrupted reads or retire. Trailing errors override provisional events. | M V P F L21–L23 L32 L33 L47 L48 L60–L63 L65 L66 L73 L76 L85–L87 L94 |
| D01 | 2.2.5.2, 2.2.5.4, 2.2.5.6 | Codec | Validate fixed and nullable lengths, declared widths, null sentinels, empty values and novel type IDs before allocating. | V P F L04 |
| D02 | 2.2.5.5.1.1, 2.2.5.5.1.5 | Codec | BIT, unsigned TINYINT, signed SMALLINT, INT, BIGINT, REAL and FLOAT. Check signed SMALLMONEY and MONEY at scale four and the two independent 32-bit words of MONEY. Check sign, endian, minima, maxima and unsupported nonfinite parameters. | V P L04 |
| D03 | 2.2.5.1.2, 2.2.5.5.1.3 | Codec | NVARCHAR and NCHAR use UTF-16LE. Reject malformed text by default. VARBINARY and BINARY byte-exact. For CHAR and VARCHAR decode only explicitly supported collations. Never guess a code page. Check [opt-in replacement](proofs/text-decoding.md) without relaxing validation of envelopes or control fields. | V P L03 L04 L18 L35 L42–L45 L68 L75 |
| D04 | 2.2.5.4.4 | Codec | Partially length-prefixed MAX values. Distinguish known, unknown and null totals, validate chunk lengths, sum, terminator and budgets. | V P F L05 L27 L47 L48 L68 |
| D05 | 2.2.5.5.1.6–7 | Codec | Exact DECIMAL and NUMERIC up to precision 38 with sign and scale. UNIQUEIDENTIFIER field byte order. No floating-point detour. | V P L04 |
| D06 | 2.2.5.5.1.8 | Codec | DATE, TIME, DATETIME2 and DATETIMEOFFSET. Validate calendar bounds, scales 0–7 and offset bounds. Preserve 100 ns units. SMALLDATETIME uses minutes and DATETIME uses signed days plus 1/300-second ticks. | V P L04 |
| D07 | 2.2.5.1.2, 2.2.5.5, 2.2.7.4 | Codec | Serialized XML and XML NULL, legacy TEXT, NTEXT and IMAGE with table metadata, UDT bytes and identity. Reject malformed, oversized and truncated lengths. | V P F L15 L16 L49–L51 L68 L80 |
| D08 | 2.2.5.1.2, 2.2.5.5.4 | Codec | Preserve sql_variant metadata, payload and typed NULL. No nested variants. Check declared collations and unsupported code pages. | V P L17 L18 L31 L96 |
| D09 | 2.2.5.4, 2.2.5.5, 2.2.6.4, 2.2.7.11 | Codec and login | Require an explicit offer and matching feature acknowledgment for [native JSON and float32 VECTOR](proofs/native-types.md). Check JSON encoding, raw bytes and bulk conversion. Check vector headers, finite elements, dimensions 1–1,998, exact field length and NULL. Keep textual fallback distinct. | V P F L70–L72 L78 |

## Application semantics

| ID | Owner | Required behavior | Evidence |
| --- | --- | --- | --- |
| S01 | Connection | Exclusive execution, ordered multi-set results, independent returned values and no reuse before a verified boundary. [Idle inspection](proofs/liveness.md) preserves partial input and a round trip preserves the transaction. [Reset](proofs/reset.md) requires an idle owner and a verified acknowledgement. | M P F L05 L07 L73 L74 L76 L77 L79 L83 L84 L85–L90 |
| S02 | Transactions | Commit only own transaction. Caller errors and cancellation roll back or retire. Preserve lost-commit uncertainty. | M F L08 L09 L10 L13 L66 L74 L77 L79 L82 L88–L90 L92 |
| S03 | Connection | Every constructor failure, close, timeout and provider exit releases each resource exactly once. No global secret-bearing state. | M F L02 L12 |
| S04 | [Connection pool](pool.md) | Bound physical sessions including retiring owners. Preserve exclusive checkout, reject unsafe reuse, separate the caller’s result from settlement and close every owner. [Evidence and remaining obligations](proofs/pool.md). | M F C L91 L92 L93 L95 L97 |
| A01 | Adapter | Genuine dialect, lexical handling of placeholders, typed bindings and identifier quoting. Reject unsupported generated SQL before execution. | V P C L11 L11b L82 |
| A02 | Adapter | Validate shape and numeric range, preserve column order, apply explicit null policy, reject silent precision loss, map errors by number. | V P L04 L07 L11 L96 |
| A03 | Adapter | Pin transactions, preserve batch order, refuse wrong or stale IDs and close on scope exit. | M F L08 L09 L11 L11b L82 |
| P01 | Workspace | Fetch the codec alone with zero capabilities, the driver alone, adapter with transitive driver and both directly at one revision. Verify `allow_ffi` is false and test packages stay out of consumers. | C |

## Explicit exclusions

Use negative tests for unsupported wire features that can be observed. Absence of an API is checked by inspection of the public interface and the dependency graph.

* **X01** · Legacy TDS 7.x and TLS 1.2, unverified TLS, alternate transports and automatic redirection. Reject or fail the handshake without a second credential attempt.
* **X02** · Integrated and federated token acquisition, encrypted columns, session recovery after disconnection, MARS and data classification. Applications provide identity tokens or a service context. Never claim unsupported negotiation.
* **X03** · Alternate metadata, unnegotiated native JSON and VECTOR, unsupported vector layouts or element widths, CLR object execution and unsupported nested or vendor-defined value encodings. Reject unknown types without guessing payload widths. See the [type matrix](proofs/extended-types.md) for direction-specific support.
* **X04** · Adapter-managed pooling, statement caching, automatic reconnect or replay, unbounded results, stored streaming cursors, nested transactions and migrations. The driver exposes a separate [scoped pool](pool.md). An unsupported adapter request fails before side effects wherever the unsupported request is known locally.

This inventory covers the proposed profile. It is not a claim that every optional extension or normative sentence in MS-TDS has been implemented. Review differences when the specification changes.
