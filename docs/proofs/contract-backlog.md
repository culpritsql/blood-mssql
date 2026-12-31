# Direct contract backlog

[Proof scope](index.md) · [Verification plan](roadmap.md) · [Run the checks](../verification.md)

This **31 December 2026** inventory lists the source functions and trait implementations without their own compiled contract. It compares the production sources at `8eb3c2f` with the contracts registered for Blood 0.0.28. The complete compiled check passed on this revision and its results match the table. To check a different build, compare the generated `proof-status.tsv` with its own source inventory.

| Package | Registered | Reviewed | Open |
| --- | ---: | ---: | ---: |
| `tds` | 405 | 408 | 3 |
| `mssql` | 136 | 361 | 225 |
| `mssql.sql` | 26 | 27 | 1 |
| **Total** | **567** | **796** | **229** |

The 595 contracts include 27 observers outside the source inventory. Two instantiations of `tds.take_first` contribute one source function. A direct contract can cover a single input partition or observable field. Compositions, loop proofs and tests may already exercise a function listed here. For example, the bulk release paths have separate composition checks.

**How to read the list.** Each row links to the owning file. Names omit the package prefix. Review the [requirements by function](../../verification/obligations.json) and each caller before choosing an input domain. A new helper, specialization or moved symbol requires a fresh comparison.

## TDS protocol (3)

| Source | Functions and trait implementations |
| --- | --- |
| [framing/bulk.blood](../../tds/framing/bulk.blood) | `BulkPacket.release`, `BulkPackets.discard` |
| [requests/bulk_encoder.blood](../../tds/requests/bulk_encoder.blood) | `BulkEncoder.release` |

## Native connection and transactions (137)

| Source | Functions and trait implementations |
| --- | --- |
| [attention.blood](../../mssql/connection/attention.blood) | `recover_interruption` |
| [batch.blood](../../mssql/connection/batch.blood) | `Conn.simple_batch`, `Tx.simple_batch` |
| [bulk.blood](../../mssql/connection/bulk.blood) | `Conn.bulk_copy`, `Conn.bulk_insert`, `Conn.column_metadata`, `enter_bulk`, `finish_bulk`, `prepare_bulk` |
| [bulk_writer.blood](../../mssql/connection/bulk_writer.blood) | `send_bulk_packet`, `write_bulk_row`, `write_bulk_rows`, `write_bulk_token` |
| [channel.blood](../../mssql/connection/channel.blood) | `collect_bytes`, `read_message`, `read_packet`, `receive_available`, `release_channel`, `relieve_backpressure`, `require_boundary`, `response_boundary`, `send_all`, `supply_input`, `transfer`, `wait_until_idle` |
| [conn.blood](../../mssql/connection/conn.blood) | `Conn.exec`, `Conn.query`, `Conn.query_with_notification`, `Conn.simple_query`, `discard_channel`, `statement_counts` |
| [connect.blood](../../mssql/connection/connect.blood) | `close_opening`, `connect`, `connect_with_roots`, `dial_endpoint`, `establish`, `finish_open`, `open_endpoint`, `secure_endpoint`, `system_roots` |
| [exchange.blood](../../mssql/connection/exchange.blood) | `execute_request`, `prepare_statement`, `read_reply`, `receive_response`, `run_statement`, `send_request` |
| [health.blood](../../mssql/connection/health.blood) | `Conn.ping`, `Tx.check_idle`, `Tx.ping` |
| [integrated.blood](../../mssql/connection/integrated.blood) | `connect_integrated`, `connect_integrated_with_roots`, `establish_integrated`, `integrated_login`, `process_challenge`, `send_initial` |
| [login.blood](../../mssql/connection/login.blood) | `check_login_budget`, `login`, `login_message`, `prelogin`, `send_login`, `send_secret` |
| [notification.blood](../../mssql/connection/notification.blood) | `Show_for_NotificationReadError`, `read_notification`, `receive_statement` |
| [notification_read.blood](../../mssql/connection/notification_read.blood) | `Conn.receive_notification`, `broker_statement`, `receive_and_end` |
| [pooled_session.blood](../../mssql/connection/pooled_session.blood) | `PooledSession.exec`, `PooledSession.prepare`, `PooledSession.query`, `PooledSession.simple_query`, `PooledSession.stream`, `PooledSession.tx`, `end_session`, `invoke_session` |
| [prepared.blood](../../mssql/connection/prepared.blood) | `Conn.prepare`, `Prepared.exec`, `Prepared.query`, `Prepared.stream`, `Tx.prepare`, `prepare_on_server`, `release_statement` |
| [procedure.blood](../../mssql/connection/procedure.blood) | `Conn.call`, `Conn.stream_call`, `Tx.call`, `Tx.stream_call` |
| [query_stream.blood](../../mssql/connection/query_stream.blood) | `Conn.query_stream`, `QueryStream.cancel`, `QueryStream.close_checked`, `QueryStream.finish`, `interrupt_query` |
| [raw.blood](../../mssql/connection/raw.blood) | `Conn.stream_raw`, `Tx.stream_raw`, `next_fragment`, `raw_cell`, `raw_fragment` |
| [reset.blood](../../mssql/connection/reset.blood) | `prepare_reset`, `read_reset` |
| [stream.blood](../../mssql/connection/stream.blood) | `Conn.stream`, `Tx.stream`, `prepare_stream`, `start_delivery`, `stream_delivery`, `stream_request` |
| [stream_cursor.blood](../../mssql/connection/stream_cursor.blood) | `check_cursor`, `next_event`, `next_item`, `pull_reply` |
| [supplied.blood](../../mssql/connection/supplied.blood) | `connect_integrated_with_stream`, `connect_integrated_with_stream_roots`, `connect_with_stream`, `connect_with_stream_roots`, `open_supplied`, `supplied_target` |
| [tx.blood](../../mssql/connection/tx.blood) | `Conn.begin`, `Conn.commit`, `Conn.rollback`, `Conn.rollback_to`, `Conn.save`, `Conn.tx`, `control` |
| [tx_scope.blood](../../mssql/connection/tx_scope.blood) | `Tx.bulk_copy`, `Tx.bulk_insert`, `Tx.column_metadata`, `Tx.exec`, `Tx.query`, `Tx.rollback_to`, `Tx.save`, `Tx.simple_query`, `claim_command`, `claim_statement`, `commit_pinned`, `return_pinned`, `take_pinned`, `take_transaction`, `with_pinned` |
| [update.blood](../../mssql/connection/update.blood) | `Tx.update` |

## Transport and deadlines (25)

| Source | Functions and trait implementations |
| --- | --- |
| [dial.blood](../../mssql/transport/dial.blood) | `io_failure`, `open_socket`, `resolve_endpoint` |
| [handshake.blood](../../mssql/transport/handshake.blood) | `advance_handshake`, `close_failed_socket`, `configure_socket`, `fill_seed`, `prepare_socket`, `secure_socket` |
| [parallel.blood](../../mssql/transport/parallel.blood) | `choose_socket`, `finish_attempt`, `finish_race`, `open_parallel_socket`, `parallel_targets`, `register_attempt`, `wait_for_attempt` |
| [transport.blood](../../mssql/transport/transport.blood) | `release_transport`, `try_receive`, `try_send`, `wait_for_stream` |
| [watch.blood](../../mssql/transport/watch.blood) | `handshake_failure`, `release_watch`, `set_interest`, `wait_ready`, `watch_socket` |

## Instance discovery (15)

| Source | Functions and trait implementations |
| --- | --- |
| [exchange.blood](../../mssql/browser/exchange.blood) | `browser_watch`, `close_browser`, `query_browser`, `receive_browser_reply`, `retry_datagram`, `send_browser_request` |
| [protocol.blood](../../mssql/browser/protocol.blood) | `browser_field`, `browser_identity`, `browser_request`, `browser_value` |
| [resolve.blood](../../mssql/browser/resolve.blood) | `browser_targets`, `open_named_socket` |
| [transports.blood](../../mssql/browser/transports.blood) | `browser_transports`, `check_via`, `skip_banyan_vines` |

## Bulk operations (12)

| Source | Functions and trait implementations |
| --- | --- |
| [catalog.blood](../../mssql/bulk/catalog.blood) | `project_column`, `project_table`, `read_catalog`, `record_column` |
| [plan.blood](../../mssql/bulk/plan.blood) | `insert_bulk`, `order_sql`, `plan_bulk` |
| [target.blood](../../mssql/bulk/target.blood) | `append_identifier`, `bulk_projection`, `metadata_query`, `projected_query`, `table_address` |

## Connection settings (4)

| Source | Functions and trait implementations |
| --- | --- |
| [properties.blood](../../mssql/configuration/properties.blood) | `add_setting`, `fold_property_name`, `take_setting` |
| [quoted.blood](../../mssql/configuration/quoted.blood) | `copy_quoted_property` |

## Connection pool (23)

| Source | Functions and trait implementations |
| --- | --- |
| [admission.blood](../../mssql/pool/admission.blood) | `checkout`, `discard_reservation`, `idle_failure`, `open_reserved`, `refuse_slot`, `reserve_connection`, `reserve_slot` |
| [checkout.blood](../../mssql/pool/checkout.blood) | `Pool.exec`, `Pool.query`, `Pool.with_session` |
| [policy.blood](../../mssql/pool/policy.blood) | `Show_for_PoolError` |
| [pool.blood](../../mssql/pool/pool.blood) | `Pool.close`, `Pool.open`, `Pool.open_with_roots`, `Pool.stats`, `checked_limits`, `close_connections`, `create_pool`, `dispose_connection` |
| [release.blood](../../mssql/pool/release.blood) | `close_session`, `publish_session`, `retire_session`, `settle_session` |

## Other native client functions (9)

| Source | Functions and trait implementations |
| --- | --- |
| [deadline.blood](../../mssql/deadline.blood) | `after_ms`, `checkpoint`, `time_left` |
| [error.blood](../../mssql/error.blood) | `Show_for_Error` |
| [identifiers.blood](../../mssql/identifiers.blood) | `bracket`, `table_reference` |
| [update.blood](../../mssql/update.blood) | `Update.new`, `Update.set`, `Update.where_equal` |

## SQL adapter (1)

| Source | Functions and trait implementations |
| --- | --- |
| [rows.blood](../../mssql.sql/rows.blood) | `typed_rows` |

## Beyond the direct contracts

Closing this list still leaves the [end-to-end argument](roadmap.md). Prove every valid and invalid input branch, every loop under arbitrary fragmentation, each caller’s preconditions, recovery over whole session histories, memory and handle ownership, and progress under the stated scheduling assumptions. Track the external contracts of the allocator, runtime, operating system, TLS provider and server separately. Live tests verify interactions with a specific configuration and server. They cannot establish those universal claims.
