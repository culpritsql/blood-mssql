# Parsing SQL Server connection strings

[Config.from_ado and Config.from_jdbc](../../mssql/configuration/parse.blood) take a borrowed `std.Redacted<str>` and return an owned `Config` or `ErrorKind.Configuration`. They perform no network, file or provider operations. Use a typed `Config` directly for programmatic inputs, especially when handling bearer tokens. Avoid concatenating user input into a connection string.

## Syntax and scope

The parsers accept a strict subset of the [ADO.NET grammar](https://learn.microsoft.com/en-us/dotnet/framework/data/adonet/connection-strings), [SqlClient properties](https://learn.microsoft.com/en-us/openspecs/sql_server_protocols/ms-sccstr/775b2bab-a604-4897-87e6-c36ee23dd3f1), [Microsoft JDBC URL syntax](https://learn.microsoft.com/en-us/sql/connect/jdbc/building-the-connection-url?view=sql-server-ver17) and [JDBC properties](https://learn.microsoft.com/en-us/sql/connect/jdbc/setting-the-connection-properties?view=sql-server-ver17). They use this driver's defaults. The scanner accepts up to 65,536 UTF-8 bytes and rejects ASCII control bytes and DEL, including in quoted values.

* Properties are separated by semicolons. Empty separators are harmless. The first equals sign separates name and value. Surrounding ASCII spaces are ignored in keys and unquoted values. Additional equals signs belong to the value.
* ADO.NET accepts single or double quotes. Double the enclosing delimiter to include it in the value. Unquoted text can contain interior quotes. A trailing unmatched quote is rejected.
* JDBC begins with `jdbc:sqlserver://`. Braces delimit an escaped value. Double each closing brace within the value. Braces that begin an escaped value have to close. Quotes have no special role in JDBC. The parser performs no percent decoding.
* After a closing delimiter only spaces, a semicolon or end of input are valid. Keys and documented keywords compare without ASCII case distinctions. Values such as user names, database names and passwords preserve their case.
* A [canonical key](../../mssql/configuration/properties.blood) may appear once. Repeating a setting with the same spelling, changing case or using another alias fails, even for equal values. This includes endpoint parts supplied by the URL authority. Unknown keys fail. There is no precedence rule that silently replaces credentials or trust settings.

### Compatibility aliases

The ADO.NET and JDBC grammars share aliases for credentials, the database, client identity and certificate host across syntaxes. Resolve each common spelling to one field before checking duplicates. Keep endpoint parsing, quoting and accepted boolean values specific to each syntax. A property cannot introduce a filesystem path for trust, supply a provider, relax verification or combine two identities. The caller supplies any private roots separately.

The acceptance checks cover both syntaxes, every ordered alias pair, conflicting identities and mixed spellings against the same server. Validate the server-observed workstation, application, database and login. Check a certificate name distinct from the numeric target.

| Setting | ADO.NET keys | JDBC keys |
| --- | --- | --- |
| Host | Server, Data Source, Addr, Address, Network Address | serverName or URL authority |
| Instance and TCP port | In the server value | instanceName, portNumber or port, or URL authority |
| SQL credentials | User ID, UserName, User or UID and Password or Pwd | user ID, userName, user or uid and password or pwd |
| Integrated provider | Integrated Security, IntegratedSecurity, Trusted_Connection | integrated security, integratedSecurity, trusted_connection |
| Explicit SQL mode | Authentication set to Sql Password | authentication set to SqlPassword |
| Database | Initial Catalog, DatabaseName, Database | initial catalog, databaseName, database |
| Application | Application Name, ApplicationName, App | application name, applicationName, app |
| Client name | Workstation ID, WorkstationID, WSID | workstation ID, workstationID |
| Requested packet size | Packet Size | packetSize |
| Workload intent | ApplicationIntent, Application Intent | applicationIntent |
| Parallel TCP | MultiSubnetFailover, Multi Subnet Failover | multiSubnetFailover |
| Verified certificate identity | HostNameInCertificate, Hostname In Certificate, Host Name In Certificate | hostNameInCertificate, hostname in certificate |
| TLS policy | Encrypt, TrustServerCertificate or Trust Server Certificate | encrypt, trustServerCertificate |
| Other explicit false settings | Persist Security Info, MultipleActiveResultSets or Multiple Active Result Sets | None |
| Connect deadline | Connection Timeout, Connect Timeout, Timeout | loginTimeout, connectTimeout |
| Request deadline | Command Timeout | queryTimeout |
| Cleanup deadline | None | cancelQueryTimeout |

[Endpoints](../../mssql/configuration/endpoint.blood) require a host. ADO.NET accepts `tcp:host\instance,port` and JDBC accepts `host\instance:port` in the URL. The TCP prefix and named instance are optional. A JDBC URL may leave its authority empty and supply serverName as a property. A bracketed IPv6 literal is unwrapped before identity and address validation. Brackets distinguish the port separator in a JDBC authority. The serverName property also accepts a bare IPv6 literal.

A host without an instance or port defaults to TCP 1433. An explicit positive port always wins, including 1433. A named instance without a port selects [SQL Browser](browser.md) at connection time. For example, `Server=host\DEV;Integrated Security=yes` and `jdbc:sqlserver://host;instanceName=DEV;integratedSecurity=true` select discovery. An explicit zero or a combination of discovery and MultiSubnetFailover fails. Both direct and discovered paths retain the supplied instance for PRELOGIN verification.

The parser uses the portable ASCII subset of [SQL Server instance naming](https://learn.microsoft.com/en-us/sql/sql-server/install/instance-configuration?view=sql-server-ver17), with a leading letter, at most 16 characters, letters, digits, dollar signs or underscores thereafter, and no final underscore. It does not check reserved words or instance existence. This lexical restriction is separate from the [wire codec's byte limit](opening-extensions.md).

Numeric values use unsigned decimal notation. Ports range from 1 to 65,535 and packet sizes from 512 to 32,767. Deadlines here are 1 to 2,147,483,647 seconds converted to milliseconds. Zero and infinite timeouts are unsupported. Application intent accepts ReadOnly or ReadWrite. Booleans accept true or false. ADO.NET additionally accepts yes or no.

### A single decimal rule

A Browser TCP port, a numeric endpoint property and a timeout are all positive unsigned decimal fields with a caller-specific upper bound. The [shared reader](../../mssql/positive_decimal.blood) borrows bytes. Its maximum is a 32-bit integer so multiplying any admitted prefix by ten and adding nine stays inside 64 bits. Leading zeroes are legal. An empty field or non-ASCII digit is a syntax error. A zero result or a prefix exceeding the maximum is a range error. Stop at the first rejection, including a sign or an excessive prefix before a malformed suffix.

The Browser boundary maps both errors to the existing invalid-reply category. Configuration maps them to fixed messages under `Configuration`. This keeps error text independent of user input. Compared to parsing the entire unsigned integer first, a leading plus is now diagnosed as syntax and a too-large prefix as range. Neither was ever an accepted value. Packet negotiation applies its narrower protocol bounds separately. Review the carry bound, empty and zero cases, arbitrary leading zeroes, exact maximum and its successor using the same byte sequences at both callers.

The [loop step](../../verification/loops/mssql.positive_decimal.step.saw) starts from any admitted prefix, byte position and 32-bit bound. It checks end of input, syntax, a widened independent arithmetic result, the next cursor and the remaining length. Mutating the upper digit limit or the amount of progress gives a counterexample. The [direct reader contract](../../verification/llvm/mssql.positive_decimal.saw) checks both ABI words, including the distinction between syntax and range, for every input through ten bytes and every 32-bit maximum. The [observer](../../verification/llvm/mssql.observe_decimal.saw) checks all byte sequences through ten bytes using separate failure sentinels. A [direct caller proof](../../verification/llvm/mssql.setting_number.saw) checks the value or error tag and diagnostic length through ten bytes. Both decimal callers group the three high storage bits by the first bit that differs from inline storage (`100`). This gives four cases, `100`, `0xx`, `11x` and `101`. Each [partition law](../../verification/llvm/properties.saw) checks that exactly one completed case covers each tag. All remaining bits in external storage stay symbolic. A separate [timeout proof](../../verification/llvm/mssql.timeout_setting.saw) includes conversion to milliseconds, both failure codes and all eight storage cases for strings through four bytes. The [deadline arithmetic check](../../verification/smt/deadline.smt2) separately covers the whole range of 1 through 2,147,483,647 seconds. It checks exact millisecond and nanosecond conversion and exposes an erroneous narrowing to 32 bits. The [Browser proof](../../verification/llvm/mssql.browser_tcp_port.saw) covers every sequence through five bytes. Longer zero-padded strings require the induction argument, including the entry and exit paths. The caller proof does not establish a general theorem about connection strings.

## Security and ownership

SQL authentication requires a user and nonempty password. Integrated security requires an explicit true value or ADO.NET SSPI and excludes both SQL fields, even when empty. A separate Authentication key cannot coexist with an integrated security setting, including false. A connection using integrated security still needs the provider-aware constructor. Inline tokens and acquisition modes fail. Microsoft documents [SqlClient's separate AccessToken property](https://learn.microsoft.com/en-us/dotnet/api/microsoft.data.sqlclient.sqlconnection.accesstoken?view=sqlclient-dotnet-core-7.0) and [JDBC's restriction on accessToken in URLs](https://learn.microsoft.com/en-us/sql/connect/jdbc/setting-the-connection-properties?view=sql-server-ver17#accessToken).

Encryption and certificate validation always remain enabled. Encrypt can be true or Strict, with Yes and Mandatory also accepted for ADO.NET. TrustServerCertificate, Persist Security Info and multiple active result sets must be false when present. A certificate hostname selects an explicit verification identity under the same trust roots. Do not accept endpoint or verification names from an untrusted source.

The [reader](../../mssql/configuration/scan.blood) walks the borrowed input and stores decoded values in redacted wrappers until consumed. The SQL password remains wrapped when moved into the result. Error messages are fixed strings and contain no caller-provided keys or values. Redaction prevents accidental display. It does not erase source strings, allocations or compiler temporaries. Nonsecret fields in a successful Config remain ordinary accessible values.

## Evidence and bounds

### Input and cursor checks

The [reader](../../verification/llvm/mssql.read_properties.saw) and both public entry points ([ADO.NET](../../verification/llvm/mssql.Config.from_ado.saw) and [JDBC](../../verification/llvm/mssql.Config.from_jdbc.saw)) reject lengths over 65,536 through the largest positive signed 64-bit length with no readable source bytes. At admitted lengths the contracts reject any control byte in the first four positions. Later control bytes still need a loop argument.

* The [JDBC prefix](../../verification/llvm/mssql.PropertyReader.jdbc_authority.saw) covers all 17 bytes, ASCII case variants and truncation. An empty authority leaves the cursor just after the prefix and preserves any following semicolon. Invalid prefixes preserve the original cursor. A nonempty authority still needs a separate endpoint proof.
* Both [space](../../verification/loops/mssql.PropertyReader.spaces.guard.saw) and [unquoted value](../../verification/loops/mssql.PropertyReader.end_value.guard.saw) scans check the compiled guard from every legal position. Each admitted step preserves the input, advances one byte and decreases the remaining length. The direct contracts cover zero through two iterations.
* A [missing equals sign](../../verification/llvm/mssql.PropertyReader.read_key.saw) stops on a semicolon or end of input after at most four ordinary bytes. An [empty value](../../verification/llvm/mssql.PropertyReader.read_value.saw) ending in up to four spaces returns an empty string. Both cases start at an arbitrary legal cursor.
* The [quote scanner](../../mssql/configuration/quoted.blood) validates before copying. The [direct contract](../../verification/llvm/mssql.scan_quoted_property.saw) compares up to six bytes with an independent model that leaves a delimiter pending until the next byte. The [owner](../../verification/llvm/mssql.read_quoted_property.saw) checks all three openers and missing terminators on the same bound.

For the [repeated quote step](../../verification/loops/mssql.scan_quoted_property.step.saw), let `p` be the absolute cursor and `e` the number of escaped pairs. At entry `e = 0`. The [compiled wrapper](../../verification/loops/mssql.scan_quoted_property.cfg) enters the step only when `p < length`. The contract assumes `e ≤ floor(p / 2)`. A plain byte returns code 0 and consumes one byte. A closing delimiter returns code 1 and consumes only that delimiter. A doubled delimiter returns code 2, consumes both bytes and increments the count. The updated count is used only on that edge. Every edge preserves the bound and strictly decreases the remaining bytes. At exhaustion the wrapper returns a fixed configuration error. Connecting the step to every iteration of the wrapper still relies on this reviewed argument.

The [allocation tests](../../mssql/configuration/quoted_storage_tests.blood) enforce zero heap allocations for the unterminated case and at most one for a complete escaped value, including supplementary characters. The budgets cover the isolated reader and its result. The caller still owns its input, and the complete configuration also allocates a map and field values. These tests do not establish erasure of credentials or equivalence for all unescape operations.

The [quoted value owner](../../verification/llvm/mssql.read_quoted_property.saw) also checks successful ASCII fields up to four bytes for each delimiter. It checks every returned byte and the length tag. The [copy observer](../../verification/llvm/mssql.observe_unescaped.saw) checks arbitrary inputs up to 23 bytes at every output index with zero escapes. It returns 256 for an absent byte. Longer and escaped copies still need byte proofs.

The [key tests](../../mssql/configuration/property_storage_tests.blood) and [quoted value tests](../../mssql/configuration/quoted_storage_tests.blood) exercise the standard library inline threshold. Reserving the exact decoded length on an empty string keeps results through 23 bytes inline. This also covers a 46-byte series of escaped quotes that decodes to 23 bytes.

### Keys and configuration behavior

The [compiled property lookup](../../verification/llvm/mssql.connection_property.saw) checks both syntaxes against an [independent key table](../../verification/llvm/properties.saw). A key can have arbitrary bytes, with either inline or external storage. The table covers the exact normalized spellings. A mismatch must produce the configuration error tag. Separate contracts check the [ADO.NET keys](../../verification/llvm/mssql.ado_property.saw), [JDBC keys](../../verification/llvm/mssql.jdbc_property.saw) and [case-insensitive booleans](../../verification/llvm/mssql.setting_boolean.saw). These checks start after scanning. They assume a valid borrowed layout and do not establish trimming, quoting, redaction or end-to-end parsing.

The compiled [endpoint reader](../../verification/llvm/mssql.read_endpoint.saw) rejects the covered unterminated bracket inputs of up to eight bytes in either string layout. The [empty settings fixtures](../../verification/llvm/properties.saw) expose only the empty map length. In both dialects the [host](../../verification/llvm/mssql.connection_host.saw), [authentication](../../verification/llvm/mssql.connection_auth.saw) and [final configuration](../../verification/llvm/mssql.finish_config.saw) paths fail with a configuration error. The optional [endpoint](../../verification/llvm/mssql.apply_endpoint.saw), [session](../../verification/llvm/mssql.apply_session.saw) and [timeout](../../verification/llvm/mssql.apply_timeouts.saw) paths leave the destination untouched. The [policy check](../../verification/llvm/mssql.check_connection_policy.saw) accepts omitted overrides. Populated maps and copying escaped text still need wider symbolic coverage.

* The [authentication table](../../mssql/configuration/authentication_tests.blood) takes both dialects, three integrated choices, four authentication-mode choices, three user states, three password states and two token states. Of **432 combinations**, six select SQL and two select the integrated provider. The rest fail with redacted configuration errors.
* The [alias sweep](../../mssql/configuration/alias_tests.blood) checks 60 dialect and spelling combinations in 22 alias groups and all **178 ordered pairs** within those groups. It separately tests competing values and conflicts with a JDBC authority.
* The [delimiter sweep](../../mssql/configuration/quoting_tests.blood) checks all length-three words over the relevant closing delimiter, semicolon, equals sign, space and a supplementary character for each of the three quoting forms. The **375 successful examples** each have two negative controls. Removing the closing delimiter or appending arbitrary nonspace text must fail. A seeded property also surrounds 128 generated UTF-8 draws with credential-like text and exercises all three quoting forms.
* [Endpoint and size tests](../../mssql/configuration/authority_tests.blood) include bracket boundaries, bad ports, duplicate components, control limits, decimal overflow, timeout ceilings and UTF-16 limits. [Complete fixtures](../../mssql/configuration/config_tests.blood) check resulting fields and defaults.

These finite checks do not prove equivalence with either vendor parser on unrestricted text. They make no claim about operating-system authentication, identity provider behavior, server acceptance or TLS correctness.
