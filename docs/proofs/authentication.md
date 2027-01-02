# Login extensions and authentication

[Wire layout](opening-extensions.md) · [Connection lifetime](opening.md) · [Feature plan](../feature-plan.md)

The configuration contains one credential choice. SQL login uses a user name and redacted password. Entra uses an already-issued access token for the selected SQL Server. Integrated authentication delegates mechanism and identity verification to an application-provided security context. It has a separate constructor with an explicit Blood service dependency. The driver has no platform FFI and performs no ticket acquisition. No path tries a different mechanism on failure.

The owner validates endpoint, options and credential choice before opening, authenticates the TLS chain and selected server name, completes PRELOGIN, and enters a single credential exchange under the original monotonic deadline. The server name used for TLS and for integrated identity is explicit when the dial address differs. An instance name in PRELOGIN confirms the named instance at the selected endpoint. [SQL Browser](browser.md) sends the instance name in cleartext and accepts only a matching unicast endpoint. Its returned port selects a TCP service. It supplies no identity evidence. The driver still authenticates the configured TLS identity and passes that verified name and the actual selected port to the integrated provider. [Supplied sockets](supplied-transport.md) need an explicit positive port and skip discovery.

* **Token.** Send FEDAUTHREQUIRED in PRELOGIN. Distinguish an explicit false from an omitted capability. This client requires an explicit response before disclosing a token. The echo in LOGIN7 equals the returned bit. A successful LOGINACK must include FEDAUTH acknowledgment with no nonce for this profile. Preserve a server error on denial even when no successful acknowledgment was possible.
* **Integrated.** Start one context with the verified target, port and absolute deadline. Initial output goes in LOGIN7. For each [server challenge](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tds/7b617d06-e138-45f3-bcea-35619b14ac72) the driver passes only a borrowed token to that context. A standalone challenge needs a continuation message. A token paired with terminal login data needs provider completion and no further outbound bytes. A successful terminal reply cannot replace missing identity verification. Cap continuation rounds, bound token sizes, wipe owned copies and close the provider context on each exit. The provider owns any platform-specific resources and must close failed starts itself. Implementations must isolate simultaneous contexts.
* **Encoding.** Request UTF8_SUPPORT explicitly. An absent acknowledgment leaves it disabled. Only an offered feature can be acknowledged. Validate identity, uniqueness, length, value and terminator before updating session state.
* **Redirect.** A type 20 ENVCHANGE follows LOGINACK and contains a nonempty TCP address and positive port. Both byte counts and the old value must match. Success still requires the final DONE and a clean channel boundary. Report the validated route to the caller, discard all other state, release the original channel and never forward credentials implicitly.

Review findings include a potential credential leak through derived formatting of a redirect host, ambiguity between a missing feature and false, and a final SSPI token followed by ordinary login tokens. Errors display categories only. Feature validation and the integrated dialogue have distinct state transitions. The driver omits credentials from formatted errors and session state. Treat raw server messages as sensitive. A server may echo input even when the displayed driver error contains only the failure category.

## Provider ownership checks

The [startup schedules](../../mssql/fault/provider_start_tests.blood) stop an integrated provider before LOGIN7. Cancellation wins a tie with the original login deadline. A successful start transfers one context to the driver, including when its first output is empty or arrives too late. A refused start leaves cleanup with the provider. The simulated peer checks that no login bytes arrive. A separate close failure stays in the cleanup diagnostic alongside the refusal.

The [credential writer](../../mssql/connection/login.blood) checks the idle channel again after framing each LOGIN7 or SSPI message. A peer can send data while the application obtains a proof. In [ten simulated exchanges](../../mssql/fault/provider_input_tests.blood), the peer acts during initial or continuation token production. An early LOGINACK or challenge causes a protocol error. A TLS close ends the attempt. A one-byte header prefix or a twelve-byte record prefix stalls until the original deadline. Each case verifies that the peer receives no credential for that step, the driver releases the context once and the caller retains both cleanup errors. The last idle check can detect only input already available to the client.

The [challenge schedules](../../mssql/fault/challenge_tests.blood) check interrupted continuations and the round limit. The [release schedules](../../mssql/fault/provider_release_tests.blood) stop the provider after LOGINACK and require the client to abandon the session.

The [overlapping logins](../../mssql/fault/provider_overlap_tests.blood) run through one provider and one simulated TLS endpoint. The provider pauses the reader's first challenge while the operator opens a second connection. The two context handles differ only in their high bit. Each has a separate login budget, initial token, challenge and continuation. The reader checks its borrowed challenge after the operator has released its context and closed its connection.

Five schedules cover operator success, provider refusal, cancellation in the operator's task scope, expiry of its shorter budget and a server denial. Each failure also injects poller and socket close errors. Both cleanup reports must survive in order alongside the primary failure. The peer checks the exact proofs and answers `SELECT USER_ID()` with the scripted IDs 43 for the successful operator and 42 for the reader in every schedule. These observations cover driver isolation with the fixture provider. A deployed provider must independently protect its own credentials and concurrent state.

## Application-managed access tokens

The application obtains an access token for the selected principal and SQL target before opening a physical connection. It supplies the redacted value through [Config.auth](../../mssql/config.blood). The driver receives no expiration metadata and never requests a replacement. A denial ends that attempt. To change the credentials of a [pool](../pool.md), construct a separate pool and retire the old one.

The [token renewal example](../../mssql/fault/token_refresh_tests.blood) uses one simulated endpoint, a virtual clock and synthetic grants. It replaces a grant when the requested principal changes or when the grant cannot cover the next connection's full login budget. That timing rule belongs to the example. The peer checks the exact FEDAUTH bytes on four new connections.

| Application action | Expected observation |
| --- | --- |
| Open as the first principal | The peer accepts the original grant and returns database user ID 42. |
| Open again at expiry | A replacement grant yields the same database user ID. |
| Change principal before expiry | The peer receives the other grant and returns user ID 43. |
| Receive a denial for a time-valid grant | Error 18456 remains available to the caller. The display omits the echoed fixture token and the driver closes the connection without retrying. |

The [multi-packet example](../../mssql/fault/token_write_tests.blood) sends a synthetic token containing 10,800 bytes of UTF-16LE in three LOGIN7 packets. After each packet reaches the simulated socket, the fixture triggers cancellation, expiry of the connection deadline or both. Cancellation wins a tie. The peer checks the exact prefix it received and observes no further credential traffic. A login error reports `NotSent` for the application request even when all three credential packets arrived. The caller retains both cleanup errors.

The application explicitly opens another connection with the original grant and reads the expected principal. It keeps the grant while the remaining lifetime exceeds its connection budget by one nanosecond. At equality the application selects a replacement, and the peer checks the new grant on the next connection. The synthetic grant exercises encoding and lifecycle behavior. Its contents have no meaning to an identity service.

The [pool rotation example](../../mssql/fault/token_pool_tests.blood) uses two pools, each limited to one connection. The application opens the second pool for a new principal while the first pool still holds an idle session for user ID 42. A successful replacement yields ID 43. After the first pool closes, the new pool reuses its reset session and returns ID 43 again without another login. In the denial case the callback never runs, the permit returns and the login error retains both cleanup failures. The old session stays idle through both outcomes.

## Live prerequisites

The credential provider is part of the trusted base. An encrypted peer with synthetic provider data establishes message order, redaction, error behavior and lifetime observations. The [live SQL fixture](../../tests/live/fixture_tests.blood) uses SQL authentication. It cannot qualify Windows, Unix integrated or Entra login.

Run each live profile separately with an authorized account, a matching SQL login or database user, and the intended trust roots. For integrated login, supply the platform provider and its expected service name for the verified host and selected port. For Entra, use an authorized tenant and an application token issuer for the target. Compare the login and database principal observed by the server with the expected identities. Record only the comparison outcomes and failure categories. Test expiry, revocation and wrong credentials separately. A scripted denial does not demonstrate those identity-service decisions.
