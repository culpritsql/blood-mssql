# Direct contract backlog

[Proof scope](index.md) · [Verification plan](roadmap.md) · [Run the checks](../verification.md)

This inventory lists the functions and trait implementations without a direct compiled contract at [`addd2e0`](https://github.com/culpritsql/blood-mssql/tree/addd2e05bcffa2d6cbe0d38a20536c574f3bc985). The [compiled proof run](https://github.com/culpritsql/blood-mssql/actions/runs/53234879437/job/164865648473) passed on 2 January 2027 with Blood 0.0.30. Rebuild `symbolic` and compare `proof-status.tsv` and `proof-counts.tsv` to check a different revision.

| Package | With a contract | Reviewed | Open |
| --- | ---: | ---: | ---: |
| `tds` | 499 | 499 | 0 |
| `mssql` | 370 | 377 | 7 |
| `mssql.sql` | 27 | 27 | 0 |
| **Total** | **896** | **903** | **7** |

Of the 896 subjects with a direct contract, 805 have at least one without a modeled host call. The rest depend on a specific assumption. 73 use only the [external clock](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption), 10 use only the [Darwin close model](transport.md#recording-a-handshake-close) and 6 require both. One covers a [socket failure](transport.md#resolving-and-opening-sockets) and one covers a [poller creation failure](browser.md#poller-creation-failure). The proof treats each host operation as a stated contract. The operating system implementation remains outside its scope.

| Host assumptions | Compiled functions | Direct goals | Altered claims rejected |
| --- | ---: | ---: | ---: |
| No host assumption | 850 | 3,551 | 949 |
| Clock only | 78 | 311 | 156 |
| Close only | 10 | 98 | 20 |
| Clock and close | 6 | 44 | 12 |
| Socket failure | 1 | 4 | 2 |
| Poller creation failure | 1 | 3 | 2 |
| **Total** | **946** | **4,011** | **1,141** |

The checker also verified 132 separate partition laws. Observers and multiple compiled specializations of one source function explain the difference between compiled and source totals. Each source counts once even if the contract only covers one input path or field.

**How to read the list.** Each row links to the owning file. Names omit the package prefix. Review the [requirements by function](../../verification/obligations.json) and each caller before choosing an input domain. A new helper, specialization or moved symbol requires a fresh comparison.

## Native connection and transactions (3)

| Source | Functions and trait implementations |
| --- | --- |
| [bulk.blood](../../mssql/connection/bulk.blood) | `finish_bulk` |
| [connect.blood](../../mssql/connection/connect.blood) | `secure_endpoint`, `system_roots` |

## Transport and deadlines (4)

| Source | Functions and trait implementations |
| --- | --- |
| [handshake.blood](../../mssql/transport/handshake.blood) | `advance_handshake`, `authenticate_peer`, `fill_seed`, `secure_socket` |

## Beyond the direct contracts

Closing this list still leaves the [end-to-end argument](roadmap.md). Prove every valid and invalid input branch, every loop under arbitrary fragmentation, each caller’s preconditions, recovery over whole session histories, memory and handle ownership, and progress under the stated scheduling assumptions. Track the external contracts of the allocator, runtime, operating system, TLS provider and server separately. Live tests verify interactions with a specific configuration and server. They cannot establish those universal claims.
