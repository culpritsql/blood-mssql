# Direct contract backlog

[Proof scope](index.md) · [Verification plan](roadmap.md) · [Run the checks](../verification.md)

This inventory lists the functions and trait implementations without a direct compiled contract at [`426f0a8`](https://github.com/culpritsql/blood-mssql/tree/426f0a8d815787dd1835964d3f6c755f0f9bc64f). The [compiled proof run](https://github.com/culpritsql/blood-mssql/actions/runs/53241994815/job/164893400310) passed on 2 January 2027 with Blood 0.0.30. Rebuild `symbolic` and compare `proof-status.tsv` and `proof-counts.tsv` to check a different revision.

| Package | With a contract | Reviewed | Open |
| --- | ---: | ---: | ---: |
| `tds` | 500 | 500 | 0 |
| `mssql` | 372 | 377 | 5 |
| `mssql.sql` | 27 | 27 | 0 |
| **Total** | **899** | **904** | **5** |

Of the 899 subjects with a direct contract, 806 have at least one without a modeled host call. The rest depend on a specific assumption. Of these, 73 use only the [external clock](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption), 10 use only the [Darwin close model](transport.md#recording-a-handshake-close) and 6 require both. One uses the clock with a [modeled wipe barrier](transport.md#socket-preparation). One covers a [socket failure](transport.md#resolving-and-opening-sockets), one covers a [poller creation failure](browser.md#poller-creation-failure) and one covers an unavailable Darwin framework loader. The proof treats each host operation as a stated contract. The operating system implementation remains outside its scope.

| Host assumptions | Compiled functions | Direct goals | Altered claims rejected |
| --- | ---: | ---: | ---: |
| No host assumption | 851 | 3,571 | 952 |
| Clock only | 78 | 311 | 156 |
| Close only | 10 | 99 | 20 |
| Clock and wipe barrier | 1 | 2 | 2 |
| Clock and close | 6 | 52 | 12 |
| Socket failure | 1 | 4 | 2 |
| Poller creation failure | 1 | 3 | 2 |
| Darwin loader unavailable | 1 | 1 | 2 |
| **Total** | **949** | **4,043** | **1,148** |

The checker also verified 136 separate partition laws. Observers and multiple compiled specializations of one source function explain the difference between compiled and source totals. Each source counts once even if the contract only covers one input path or field.

**How to read the list.** Each row links to the owning file. Names omit the package prefix. Review the [requirements by function](../../verification/obligations.json) and each caller before choosing an input domain. A new helper, specialization or moved symbol requires a fresh comparison.

## Native connection and transactions (1)

| Source | Functions and trait implementations |
| --- | --- |
| [connect.blood](../../mssql/connection/connect.blood) | `secure_endpoint` |

## Transport and deadlines (4)

| Source | Functions and trait implementations |
| --- | --- |
| [handshake.blood](../../mssql/transport/handshake.blood) | `advance_handshake`, `authenticate_peer`, `fill_seed`, `secure_socket` |

## Beyond the direct contracts

Closing this list still leaves the [end-to-end argument](roadmap.md). Prove every valid and invalid input branch, every loop under arbitrary fragmentation, each caller’s preconditions, recovery over whole session histories, memory and handle ownership, and progress under the stated scheduling assumptions. Track the external contracts of the allocator, runtime, operating system, TLS provider and server separately. Live tests verify interactions with a specific configuration and server. They cannot establish those universal claims.
