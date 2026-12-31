# Direct contract backlog

[Proof scope](index.md) · [Verification plan](roadmap.md) · [Run the checks](../verification.md)

This **31 December 2026** inventory lists the source functions and trait implementations without their own compiled contract. It compares the production sources at `1c00e4c` with the contracts registered for Blood 0.0.28. The complete compiled check passed on this revision and its results match the table. To check a different build, compare the generated `proof-status.tsv` with its own source inventory.

| Package | Registered | Reviewed | Open |
| --- | ---: | ---: | ---: |
| `tds` | 408 | 408 | 0 |
| `mssql` | 228 | 372 | 144 |
| `mssql.sql` | 27 | 27 | 0 |
| **Total** | **663** | **807** | **144** |

The 698 contracts include 27 observers outside the source inventory. Several compiled bodies can represent the same source function. The table counts each source once, so 8 additional specializations contribute evidence without increasing the number of sources covered. A direct contract can cover a single input partition or observable field. Compositions, loop proofs and tests may already exercise a function listed here. For example, the bulk release paths have separate composition checks.

**How to read the list.** Each row links to the owning file. Names omit the package prefix. Review the [requirements by function](../../verification/obligations.json) and each caller before choosing an input domain. A new helper, specialization or moved symbol requires a fresh comparison.

## Native connection and transactions (88)

| Source | Functions and trait implementations |
| --- | --- |
| [attention.blood](../../mssql/connection/attention.blood) | `recover_interruption` |
| [batch.blood](../../mssql/connection/batch.blood) | `Conn.simple_batch` |
| [bulk.blood](../../mssql/connection/bulk.blood) | `Conn.bulk_copy`, `enter_bulk`, `finish_bulk` |
| [bulk_writer.blood](../../mssql/connection/bulk_writer.blood) | `send_bulk_packet`, `write_bulk_row`, `write_bulk_rows` |
| [channel.blood](../../mssql/connection/channel.blood) | `collect_bytes`, `read_message`, `read_packet`, `receive_available`, `release_channel`, `relieve_backpressure`, `send_all`, `supply_input` |
| [conn.blood](../../mssql/connection/conn.blood) | `Conn.exec`, `Conn.query`, `Conn.query_with_notification`, `Conn.simple_query`, `discard_channel` |
| [connect.blood](../../mssql/connection/connect.blood) | `close_opening`, `connect`, `connect_with_roots`, `dial_endpoint`, `establish`, `finish_open`, `open_endpoint`, `secure_endpoint`, `system_roots` |
| [exchange.blood](../../mssql/connection/exchange.blood) | `execute_request`, `prepare_statement`, `read_reply`, `receive_response`, `run_statement`, `send_request` |
| [health.blood](../../mssql/connection/health.blood) | `Conn.ping` |
| [integrated.blood](../../mssql/connection/integrated.blood) | `connect_integrated`, `connect_integrated_with_roots`, `establish_integrated`, `integrated_login`, `process_challenge`, `send_initial` |
| [login.blood](../../mssql/connection/login.blood) | `check_login_budget`, `login`, `login_message`, `prelogin`, `send_login`, `send_secret` |
| [notification.blood](../../mssql/connection/notification.blood) | `read_notification`, `receive_statement` |
| [notification_read.blood](../../mssql/connection/notification_read.blood) | `Conn.receive_notification`, `broker_statement`, `receive_and_end` |
| [pooled_session.blood](../../mssql/connection/pooled_session.blood) | `invoke_session` |
| [prepared.blood](../../mssql/connection/prepared.blood) | `Conn.prepare`, `prepare_on_server` |
| [procedure.blood](../../mssql/connection/procedure.blood) | `Conn.call`, `Conn.stream_call` |
| [query_stream.blood](../../mssql/connection/query_stream.blood) | `Conn.query_stream`, `QueryStream.cancel`, `QueryStream.close_checked`, `QueryStream.finish`, `interrupt_query` |
| [raw.blood](../../mssql/connection/raw.blood) | `Conn.stream_raw` |
| [reset.blood](../../mssql/connection/reset.blood) | `prepare_reset`, `read_reset` |
| [stream.blood](../../mssql/connection/stream.blood) | `Conn.stream`, `prepare_stream`, `start_delivery`, `stream_delivery`, `stream_request` |
| [stream_cursor.blood](../../mssql/connection/stream_cursor.blood) | `check_cursor`, `next_event`, `next_item` |
| [supplied.blood](../../mssql/connection/supplied.blood) | `connect_integrated_with_stream`, `connect_integrated_with_stream_roots`, `connect_with_stream`, `connect_with_stream_roots`, `open_supplied`, `supplied_target` |
| [tx.blood](../../mssql/connection/tx.blood) | `Conn.begin`, `Conn.commit`, `Conn.rollback`, `Conn.rollback_to`, `Conn.save`, `Conn.tx` |
| [tx_scope.blood](../../mssql/connection/tx_scope.blood) | `with_pinned` |

## Transport and deadlines (30)

| Source | Functions and trait implementations |
| --- | --- |
| [dial.blood](../../mssql/transport/dial.blood) | `io_failure`, `open_socket`, `resolve_endpoint` |
| [handshake.blood](../../mssql/transport/handshake.blood) | `advance_handshake`, `authenticate_peer`, `close_failed_socket`, `configure_socket`, `fill_seed`, `prepare_socket`, `secure_socket` |
| [handshake_report.blood](../../mssql/transport/handshake_report.blood) | `ReportHandshakeClose`, `handshake_release`, `record_handshake_close` |
| [parallel.blood](../../mssql/transport/parallel.blood) | `choose_socket`, `finish_attempt`, `finish_race`, `open_parallel_socket`, `parallel_targets`, `register_attempt`, `wait_for_attempt` |
| [transport.blood](../../mssql/transport/transport.blood) | `notify_peer`, `release_transport`, `try_receive`, `try_send`, `wait_for_stream` |
| [watch.blood](../../mssql/transport/watch.blood) | `handshake_failure`, `release_watch`, `set_interest`, `wait_ready`, `watch_socket` |

## Instance discovery (8)

| Source | Functions and trait implementations |
| --- | --- |
| [exchange.blood](../../mssql/browser/exchange.blood) | `browser_watch`, `close_browser`, `query_browser`, `receive_browser_reply`, `retry_datagram`, `send_browser_request` |
| [resolve.blood](../../mssql/browser/resolve.blood) | `browser_targets`, `open_named_socket` |

## Bulk operations (5)

| Source | Functions and trait implementations |
| --- | --- |
| [plan.blood](../../mssql/bulk/plan.blood) | `insert_bulk`, `order_sql` |
| [target.blood](../../mssql/bulk/target.blood) | `append_identifier`, `metadata_query`, `projected_query` |

## Connection settings (2)

| Source | Functions and trait implementations |
| --- | --- |
| [properties.blood](../../mssql/configuration/properties.blood) | `add_setting`, `take_setting` |

## Connection pool (7)

| Source | Functions and trait implementations |
| --- | --- |
| [admission.blood](../../mssql/pool/admission.blood) | `checkout`, `reserve_connection` |
| [checkout.blood](../../mssql/pool/checkout.blood) | `Pool.exec`, `Pool.query`, `Pool.with_session` |
| [pool.blood](../../mssql/pool/pool.blood) | `Pool.close` |
| [release.blood](../../mssql/pool/release.blood) | `publish_session` |

## Other native client functions (4)

| Source | Functions and trait implementations |
| --- | --- |
| [deadline.blood](../../mssql/deadline.blood) | `after_ms`, `checkpoint`, `time_left` |
| [identifiers.blood](../../mssql/identifiers.blood) | `bracket` |

## Beyond the direct contracts

Closing this list still leaves the [end-to-end argument](roadmap.md). Prove every valid and invalid input branch, every loop under arbitrary fragmentation, each caller’s preconditions, recovery over whole session histories, memory and handle ownership, and progress under the stated scheduling assumptions. Track the external contracts of the allocator, runtime, operating system, TLS provider and server separately. Live tests verify interactions with a specific configuration and server. They cannot establish those universal claims.
