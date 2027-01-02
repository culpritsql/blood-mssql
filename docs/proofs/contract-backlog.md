# Direct contract backlog

[Proof scope](index.md) · [Verification plan](roadmap.md) · [Run the checks](../verification.md)

This inventory lists the functions and trait implementations without a direct compiled contract at [`691fced`](https://github.com/culpritsql/blood-mssql/tree/691fced3083a90358adf755ca111ee4d7e8c586a). The [compiled proof run](https://github.com/culpritsql/blood-mssql/actions/runs/53220435550/job/164826329446) passed on 2 January 2027 with Blood 0.0.30. Rebuild `symbolic` and compare `proof-status.tsv` and `proof-counts.tsv` to check a different revision.

| Package | With a contract | Reviewed | Open |
| --- | ---: | ---: | ---: |
| `tds` | 480 | 480 | 0 |
| `mssql` | 356 | 377 | 21 |
| `mssql.sql` | 27 | 27 | 0 |
| **Total** | **863** | **884** | **21** |

Of the 863 subjects with a direct contract, 786 have one without either host assumption. Among the remaining subjects, 73 rely on the [external clock](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption) and 4 on the [Darwin close model](transport.md#recording-a-handshake-close). The proof treats each host operation as a stated contract. The operating system implementation remains outside its scope.

| Host assumptions | Compiled functions | Direct goals | Altered claims rejected |
| --- | ---: | ---: | ---: |
| Neither | 831 | 3,512 | 924 |
| Clock only | 78 | 310 | 156 |
| Close only | 4 | 38 | 8 |
| **Total** | **913** | **3,860** | **1,088** |

The checker also verified 115 separate partition laws. Observers and multiple compiled specializations of one source function explain the difference between compiled and source totals. Each source counts once even if the contract only covers one input path or field.

**How to read the list.** Each row links to the owning file. Names omit the package prefix. Review the [requirements by function](../../verification/obligations.json) and each caller before choosing an input domain. A new helper, specialization or moved symbol requires a fresh comparison.

## Native connection and transactions (13)

| Source | Functions and trait implementations |
| --- | --- |
| [bulk.blood](../../mssql/connection/bulk.blood) | `finish_bulk` |
| [channel.blood](../../mssql/connection/channel.blood) | `release_channel` |
| [conn.blood](../../mssql/connection/conn.blood) | `discard_channel` |
| [connect.blood](../../mssql/connection/connect.blood) | `close_opening`, `establish`, `secure_endpoint`, `system_roots` |
| [integrated.blood](../../mssql/connection/integrated.blood) | `establish_integrated` |
| [query_stream.blood](../../mssql/connection/query_stream.blood) | `QueryStream.close_checked` |
| [supplied.blood](../../mssql/connection/supplied.blood) | `connect_integrated_with_stream`, `connect_integrated_with_stream_roots`, `connect_with_stream`, `connect_with_stream_roots` |

## Transport and deadlines (7)

| Source | Functions and trait implementations |
| --- | --- |
| [handshake.blood](../../mssql/transport/handshake.blood) | `advance_handshake`, `authenticate_peer`, `fill_seed`, `prepare_socket`, `secure_socket` |
| [transport.blood](../../mssql/transport/transport.blood) | `release_transport` |
| [watch.blood](../../mssql/transport/watch.blood) | `watch_socket` |

## Instance discovery (1)

| Source | Functions and trait implementations |
| --- | --- |
| [exchange.blood](../../mssql/browser/exchange.blood) | `query_browser` |

## Beyond the direct contracts

Closing this list still leaves the [end-to-end argument](roadmap.md). Prove every valid and invalid input branch, every loop under arbitrary fragmentation, each caller’s preconditions, recovery over whole session histories, memory and handle ownership, and progress under the stated scheduling assumptions. Track the external contracts of the allocator, runtime, operating system, TLS provider and server separately. Live tests verify interactions with a specific configuration and server. They cannot establish those universal claims.
