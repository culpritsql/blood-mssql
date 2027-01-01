# Direct contract backlog

[Proof scope](index.md) · [Verification plan](roadmap.md) · [Run the checks](../verification.md)

This inventory lists the functions and trait implementations without a direct compiled contract at [`5893245`](https://github.com/culpritsql/blood-mssql/tree/5893245a9032b54e6082086c37be58302f17ca77). The [compiled proof run](https://github.com/culpritsql/blood-mssql/actions/runs/53147858116/job/164580087518) passed on 1 January 2027 with Blood 0.0.28. Newer revisions may add proofs or change the list of production functions. Rebuild `symbolic` and compare the resulting `proof-status.tsv` and `proof-counts.tsv` for the revision you are using.

| Package | With a contract | Reviewed | Open |
| --- | ---: | ---: | ---: |
| `tds` | 445 | 445 | 0 |
| `mssql` | 301 | 374 | 73 |
| `mssql.sql` | 27 | 27 | 0 |
| **Total** | **773** | **846** | **73** |

Of the 773 covered subjects, 725 have a direct contract without the [external clock assumption](deadlines.md#direct-caller-checks-with-the-darwin-clock-assumption). The other 48 are client subjects. The clock itself remains outside the proofs.

The checker verified 3,185 direct goals across 766 compiled bodies without the clock assumption and 196 goals across 50 bodies with it. It rejected 914 deliberately altered claims and checked 84 separate partition laws. Observers and multiple compiled specializations of one source function explain the difference between compiled and source totals. Each source counts once even if the contract only covers one input path or field.

**How to read the list.** Each row links to the owning file. Names omit the package prefix. Review the [requirements by function](../../verification/obligations.json) and each caller before choosing an input domain. A new helper, specialization or moved symbol requires a fresh comparison.

## Native connection and transactions (34)

| Source | Functions and trait implementations |
| --- | --- |
| [attention.blood](../../mssql/connection/attention.blood) | `recover_interruption` |
| [bulk.blood](../../mssql/connection/bulk.blood) | `finish_bulk` |
| [channel.blood](../../mssql/connection/channel.blood) | `collect_bytes`, `receive_available`, `release_channel`, `relieve_backpressure`, `supply_input` |
| [conn.blood](../../mssql/connection/conn.blood) | `discard_channel` |
| [connect.blood](../../mssql/connection/connect.blood) | `close_opening`, `dial_endpoint`, `establish`, `finish_open`, `secure_endpoint`, `system_roots` |
| [exchange.blood](../../mssql/connection/exchange.blood) | `read_reply`, `receive_response` |
| [integrated.blood](../../mssql/connection/integrated.blood) | `establish_integrated`, `send_initial` |
| [prepared.blood](../../mssql/connection/prepared.blood) | `Conn.prepare`, `prepare_on_server` |
| [query_stream.blood](../../mssql/connection/query_stream.blood) | `interrupt_query`, `QueryStream.cancel`, `QueryStream.close_checked` |
| [reset.blood](../../mssql/connection/reset.blood) | `read_reset` |
| [stream_cursor.blood](../../mssql/connection/stream_cursor.blood) | `next_event`, `next_item` |
| [stream.blood](../../mssql/connection/stream.blood) | `stream_delivery`, `stream_request` |
| [supplied.blood](../../mssql/connection/supplied.blood) | `connect_integrated_with_stream`, `connect_integrated_with_stream_roots`, `connect_with_stream`, `connect_with_stream_roots`, `open_supplied`, `supplied_target` |

## Transport and deadlines (29)

| Source | Functions and trait implementations |
| --- | --- |
| [dial.blood](../../mssql/transport/dial.blood) | `io_failure`, `open_socket`, `resolve_endpoint` |
| [handshake_report.blood](../../mssql/transport/handshake_report.blood) | `handshake_release`, `record_handshake_close`, `ReportHandshakeClose` |
| [handshake.blood](../../mssql/transport/handshake.blood) | `advance_handshake`, `authenticate_peer`, `close_failed_socket`, `fill_seed`, `prepare_socket`, `secure_socket` |
| [parallel.blood](../../mssql/transport/parallel.blood) | `choose_socket`, `finish_attempt`, `finish_race`, `open_parallel_socket`, `parallel_targets`, `register_attempt`, `wait_for_attempt` |
| [transport.blood](../../mssql/transport/transport.blood) | `notify_peer`, `release_transport`, `try_receive`, `try_send`, `wait_for_stream` |
| [watch.blood](../../mssql/transport/watch.blood) | `handshake_failure`, `release_watch`, `set_interest`, `wait_ready`, `watch_socket` |

## Instance discovery (8)

| Source | Functions and trait implementations |
| --- | --- |
| [exchange.blood](../../mssql/browser/exchange.blood) | `browser_watch`, `close_browser`, `query_browser`, `receive_browser_reply`, `retry_datagram`, `send_browser_request` |
| [resolve.blood](../../mssql/browser/resolve.blood) | `browser_targets`, `open_named_socket` |

## Connection settings (2)

| Source | Functions and trait implementations |
| --- | --- |
| [properties.blood](../../mssql/configuration/properties.blood) | `add_setting`, `take_setting` |

## Beyond the direct contracts

Closing this list still leaves the [end-to-end argument](roadmap.md). Prove every valid and invalid input branch, every loop under arbitrary fragmentation, each caller’s preconditions, recovery over whole session histories, memory and handle ownership, and progress under the stated scheduling assumptions. Track the external contracts of the allocator, runtime, operating system, TLS provider and server separately. Live tests verify interactions with a specific configuration and server. They cannot establish those universal claims.
