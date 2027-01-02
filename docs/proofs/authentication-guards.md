# Authentication decisions

The [integrated exchange](../../mssql/connection/integrated.blood) permits at most sixteen provider advances per context. A challenge can occupy an entire TDS message or share it with a login reply. The second form leaves no opportunity to send another proof. The provider may also complete locally while returning a final proof that still needs transmission.

## Identity and admission

The [configuration contract](../../verification/llvm/mssql.validate_config.saw) executes the compiled driver guard in seven partitions. Three select SQL, access token or integrated authentication. Each endpoint ranges over all 10,000 IPv4 addresses with one decimal digit per octet and the corresponding malformed names with an unmatched opening bracket replacing the first digit. Both names vary independently. For a supported packet size, the selected TLS address must equal the override when supplied and the physical address otherwise. An invalid physical target always fails, even with a valid override. An invalid selected override fails too. These rejections check the configuration error tag and message length. Reversing the expected selection yields a counterexample.

Those three partitions cover all nonzero TCP ports, all 65,536 packet sizes and both values of read-only intent, parallel dialing, Unicode string binding, UTF-8, JSON and VECTOR. A packet size outside 512 through 32,767 requires `Wire(Value)` before either name check. Replacing that outcome with `Configuration` fails at size 35,840 with a malformed physical name and a valid override. The database and each supplied credential string have one ASCII byte. Application, client and instance names are empty and the three timeouts are one millisecond each.

Four more partitions cover early refusals. They combine both storage forms for the database and password, all three authentication tags, all ports, an absent or one-byte ASCII instance, both parallel dialing settings and three arbitrary unsigned 64-bit timeouts. Inline lengths range from zero to 23. External strings expose arbitrary 64-bit lengths, nonnegative signed capacities and one readable byte. Nonempty strings begin at a scalar boundary. At least one of the following errors must apply. The proof checks the first one in this order, including every byte of its constant diagnostic.

1. Discovery without a valid instance. The one-character case requires an ASCII letter.
2. Discovery with parallel TCP dialing enabled.
3. Missing database, then missing SQL password.
4. Any timeout of zero or too large to convert to nanoseconds.

The [login field contract](opening-ownership.md) separately checks borrowed references. The [identity replay](../../mssql/configuration/target_tests.blood) covers 60 valid combinations and 120 refusals with DNS, IPv4 and IPv6 fixtures. It distinguishes the original LOGIN7 host, the exact identity supplied to the provider and the parsed TLS name. [Three source mutations](../../tools/proofs/identity_target_mutants.blood) independently change those choices or skip target validation. Neither the replay nor the symbolic checks establish general DNS parsing, TLS authentication or external identity-provider behavior.

## When a token may be sent

The [FEDAUTHREQUIRED value proof](../../verification/llvm/tds.fed_auth_requirement.saw) covers every 16-bit field length and every flag byte. Only a single zero or one is legal. The driver then decides whether to release a bearer token. The [compiled confirmation guard](../../verification/llvm/mssql.confirm_federation.saw) distinguishes an omitted option from explicit zero. A bearer request with an omitted option fails with Wire and Unsupported before the idle check. A zero confirms support and clears the echo. A one sets the echo. Without an offer, the codec rejects an unsolicited field. The independent guard proof still exercises both present options for that input.

A [six-case table](../../mssql/connection/federation_tests.blood) checks the result and the exact missing-option diagnostic. The [encrypted exchange](../../mssql/peer/security_tests.blood) exercises both echo values, missing support and unsuccessful logins. Two [source mutations](../../tools/proofs/auth_mutants.blood) confuse absence with explicit zero or invert the echo. Both must fail an assertion. At the LLVM boundary the altered absence condition yields a counterexample with an offered token and a zero reply.

## Credential and LOGIN7 sizes

The fourteen partitions of [authentication_bytes](../../verification/llvm/tds.authentication_bytes.saw) check the authentication contribution before any complete message is built.

* For integrated authentication the initial slice length ranges from zero to `2^63 − 1`. Its contents are unreadable. Zero fails with Value, one through 131,071 contribute the length unchanged and larger counts fail with Limit.
* A missing or oversized SQL user name fails before the password can be read. The proof covers zero and 385 through `2^63 − 1` bytes. With user name `u`, an empty password contributes zero additional bytes. An empty access token is invalid. The early length limits reject external password metadata above 384 bytes and access token metadata above 196,605 bytes. As in the configuration check, only the first byte is readable.
* For both SQL passwords and access tokens, the inline cases cover every one- or two-byte ASCII string and every canonical encoding of a single non-ASCII Unicode scalar. A NUL in either ASCII position fails. Otherwise the proof counts one UTF-16 unit per ASCII or BMP scalar and two for supplementary scalars. SQL contributes two bytes for the user name plus the password. Token authentication contributes ten bytes of feature framing plus the token.

The six partitions of [login_size](../../verification/llvm/tds.login_size.saw) check every packet size and all eight combinations of UTF-8, JSON and VECTOR. Each mechanism runs with empty name fields and with independent two-byte ASCII pairs for host, database, application and client. Integrated lengths span the same full slice range. Passwords and tokens use one ASCII byte in the empty-name cases and two bytes in the others. The compiled result must match the predicted length or the first applicable error category, including invalid credentials, packet sizes, embedded NULs and the combined 131,071-byte limit. The calculation includes 94 fixed bytes, 22 interface bytes, five bytes for a feature list when present and six per offered capability.

Reducing the integrated limit by one and omitting one feature byte must each cause a solver counterexample. These checks cover sizing. They do not prove complete encoding, arbitrary strings or erasure of credential storage. LLVM expands the one-byte library comparison into explicit loads before symbolic execution. See the [opening checks](opening-extensions.md) for wire fixtures.

## Compiled challenge guards

Two [SAW contracts](../../verification/llvm/README.md) check the corresponding decisions in emitted LLVM. They refine the eligibility and output conditions of the [opening induction](opening-ownership.md).

* [next_challenge](../../verification/llvm/mssql.next_challenge.saw) ranges over both completion states and every 64-bit round count. It increments exactly when incomplete and below sixteen. All other inputs fail before incrementing, including the maximum unsigned count.
* [continuation_required](../../verification/llvm/mssql.continuation_required.saw) ranges over both completion states, every output count in the emitted `Bytes.len` range from zero through `2^48 − 1` and every remaining slice length from zero through `2^63 − 1`. Only these fields are initialized. No challenge or proof bytes are readable.

| Remaining login bytes | Provider result | Decision |
| --- | --- | --- |
| None | 1 through 131,071 output bytes, complete or incomplete | Send one SSPI message |
| Present | Complete with no output | Decode the remaining reply without sending |
| Either | Any combination outside the two allowed cases | Reject |

Both rejection paths require Login, Authentication, NotSent and absent server and cleanup diagnostics. Allowing one more round or byte in the postconditions must produce solver counterexamples. These are driver limits. The guards constrain values passed to the provider and transport in the surrounding code. Their proofs do not execute either service or establish the validity of arbitrary provider buffers.

## Feature negotiation on receipt

The [TDS decoder](../../verification/llvm/tds.decode_login.saw) and [driver wrapper](../../verification/llvm/mssql.decode_opening.saw) each execute eight login reply shapes. The driver can read only the authentication tag and three requested feature bytes. Configured credentials remain unreadable. The decoder receives four independent request bits.

The [common input model](../../verification/llvm/sessions.saw) covers every prefix of a LOGINACK with an empty server name, optional feature acknowledgment and final completion. The forms cover no feature token, FEDAUTH and UTF-8 separately and in both orders, each native type alone, and all four features together. Interface byte, protocol and version bytes, UTF-8 capability, JSON and VECTOR versions, completion status, command and count vary independently. Completion tags range from DONE through DONEINPROC. The expected result checks the login flag, failure and severity, empty data vectors, absent server message and route, and the three enabled features. A failed login must clear every grant, even when a preceding token carried a valid acknowledgment. The driver must preserve Protocol or Unsupported at Login with NotSent and no cleanup error on a decoder rejection.

Changing the expected access-token tag from one to two fails on a complete ordinary LOGINACK and DONE for integrated authentication. Omitting the authorization condition at the decoder fails on the same shape with a requested token. These frames omit nonempty server names, routing data and ERROR tokens. They do not model general token streams or service I/O.

## From a decoded reply to a session

[accept_opening](../../verification/llvm/mssql.accept_opening.saw) executes the compiled response boundary, login authentication, route handling and construction of a private session or Login error. The first check supplies a read-only channel with only the transport input count and three reader fields available. A pending packet or unread TDS bytes require a protocol error before the transport is consulted. For an idle reader this check uses zero buffered TLS input. The four terminal flags, negotiated UTF-8, JSON and VECTOR bytes, and configured Unicode binding preference vary independently. Result and ENVCHANGE vectors are empty.

With a clean boundary, a failed or fatal reply gives Server. Otherwise the login acknowledgment must be present and ATTENTION absent. An ordinary success returns Ready, no transaction, the configured database, empty language, default 4,096-byte packet size, no collation, the negotiated feature set and the original binding preference. The database uses non-allocating string storage. The optional server error can contain arbitrary payload bytes on a refusal. A successful login drops any unused message, so discarded strings must need no heap deallocation.

The routing domain includes absence, all 10,000 IPv4 dotted quads with one digit per octet and every seven-byte nonzero ASCII string starting with an opening bracket and missing a final closing bracket. Every nonzero 16-bit port is covered. After successful authentication the compiled TLS name parser rejects the malformed subset. Every valid redirect yields Routed and preserves the exact destination. All errors preserve the server diagnostic and require NotSent with no cleanup error. The negative control treats an accepted redirect as an open session. A login acknowledgment with a valid route falsifies it.

Two additional checks retain the same flag, routing and diagnostic domains on a [live channel](transport-schedule.md#compiled-channel-boundaries). The reader is idle with either a partial next header or a complete application-data header followed by a strict payload prefix. Both cases reach the same login decisions as an empty boundary. They retain the channel, watch and buffer addresses and clear the scratch length without reading plaintext or calling a socket or provider.

A fourth check gives the read-only boundary a reply with one packet-size change in a four-slot allocation. Only the live 32-byte slot and the trailing zero guard are readable. The [release checks](../../tools/llvm/opening_reply_storage.blood) follow the original descriptor through boundary rejection, authentication failure and acceptance. The loop visits the live length and frees the original allocation by capacity. The uncached worker and zeroed runtime root are preserved. All four checks require cleared diagnostic, change and route slots on return.

All 16-bit sizes and the inactive change bytes vary. An accepted session publishes the requested size from 512 through 32,767. After a clean acknowledgment, any other size must give a protocol error before redirect handling. The [wire decoder](../../tds/response/environment.blood) already rejects these values, so the out-of-range cases exercise the session guard on constructed replies. An additional negative control forces the returned size to 4,096 regardless of negotiation.

These checks assume decoded input. They leave out DNS and IPv6 destinations, complete buffered records, multi-item change lists, cached allocations and allocating string clones. The [opening owner](opening-ownership.md) still checks the final deadline and cleanup before releasing a connection to the caller.

## Constructor replay

The [challenge fixture](../../mssql/fault/challenge_tests.blood) runs eleven independent schedules through `connect_integrated_with_roots` over Blood TLS and a simulated network. A synthetic [provider](../../mssql/peer/security_provider_tests.blood) records starts, advances, deadlines and releases separately from the peer's observation of credentials. The caller supplies a trust root, explicit port and certificate name. A poll layer drives the peer. No server, directory or identity service is required.

* At round sixteen the peer checks all 131,071 bytes of the last continuation. A separate seventeenth challenge must fail before another provider call. A challenge after local completion makes zero advances.
* Empty and oversized standalone responses fail. A completed step with no bytes can consume a coalesced login. An incomplete step or leftover outbound proof must fail on that path.
* Provider failure, expiry during advancement and cancellation during advancement each preserve the expected error. The last two schedules inject the interruption before returning output to the driver.

Each successful start must have one matching release. Both successful schedules check release before a query returns a row. All schedules check handle cleanup. Five [source mutations](../../tools/proofs/auth_mutants.blood) alter the round or size boundary, weaken either coalesced check or release a different context. Each must fail an assertion.

The tests cover concrete service schedules. The [ownership model](../../verification/smt/ownership.smt2) assumes provider operations return and that a failed start cleans up its own partial state. Credential confidentiality inside an external provider, erasure of every physical copy, real tenant or domain interoperability and arbitrary host behavior remain outside these checks. See [authentication](authentication.md) for the application contract.

```text
blood test mssql/fault/challenge_tests.blood --engine native --guard --frozen --db "$SESSION_DB"
```
