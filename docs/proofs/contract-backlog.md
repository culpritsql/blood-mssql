# Direct contract backlog

[Proof scope](index.md) · [Verification plan](roadmap.md) · [Run the checks](../verification.md)

This inventory lists the functions and trait implementations without a direct compiled contract at [`859b496`](https://github.com/culpritsql/blood-mssql/tree/859b496ca466fdbf1e6ed7d939326d29a907db1f). The [compiled proof run](https://github.com/culpritsql/blood-mssql/actions/runs/53229327783/job/164851334001) passed on 2 January 2027 with Blood 0.0.30. Rebuild `symbolic` and compare `proof-status.tsv` and `proof-counts.tsv` to check a different revision.

| Package | With a contract | Reviewed | Open |
| --- | ---: | ---: | ---: |
| `tds` | 491 | 491 | 0 |
| `mssql` | 367 | 377 | 10 |
| `mssql.sql` | 27 | 27 | 0 |
| **Total** | **885** | **895** | **10** |

Of the 885 subjects with a direct contract, 797 have one without either host assumption. Among the remaining subjects, 73 use only the [external clock](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption), 9 use only the [Darwin close model](transport.md#recording-a-handshake-close) and 6 require both. The proof treats each host operation as a stated contract. The operating system implementation remains outside its scope.

| Host assumptions | Compiled functions | Direct goals | Altered claims rejected |
| --- | ---: | ---: | ---: |
| Neither | 842 | 3,538 | 939 |
| Clock only | 78 | 310 | 156 |
| Close only | 9 | 78 | 18 |
| Clock and close | 6 | 44 | 12 |
| **Total** | **935** | **3,970** | **1,125** |

The checker also verified 127 separate partition laws. Observers and multiple compiled specializations of one source function explain the difference between compiled and source totals. Each source counts once even if the contract only covers one input path or field.

**How to read the list.** Each row links to the owning file. Names omit the package prefix. Review the [requirements by function](../../verification/obligations.json) and each caller before choosing an input domain. A new helper, specialization or moved symbol requires a fresh comparison.

## Native connection and transactions (4)

| Source | Functions and trait implementations |
| --- | --- |
| [bulk.blood](../../mssql/connection/bulk.blood) | `finish_bulk` |
| [connect.blood](../../mssql/connection/connect.blood) | `establish`, `secure_endpoint`, `system_roots` |

## Transport and deadlines (5)

| Source | Functions and trait implementations |
| --- | --- |
| [handshake.blood](../../mssql/transport/handshake.blood) | `advance_handshake`, `authenticate_peer`, `fill_seed`, `secure_socket` |
| [watch.blood](../../mssql/transport/watch.blood) | `watch_socket` |

## Instance discovery (1)

| Source | Functions and trait implementations |
| --- | --- |
| [exchange.blood](../../mssql/browser/exchange.blood) | `query_browser` |

## Beyond the direct contracts

Closing this list still leaves the [end-to-end argument](roadmap.md). Prove every valid and invalid input branch, every loop under arbitrary fragmentation, each caller’s preconditions, recovery over whole session histories, memory and handle ownership, and progress under the stated scheduling assumptions. Track the external contracts of the allocator, runtime, operating system, TLS provider and server separately. Live tests verify interactions with a specific configuration and server. They cannot establish those universal claims.
