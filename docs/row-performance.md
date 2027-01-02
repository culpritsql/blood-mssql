# Moving a complete result through the driver

For a fixed query and one active connection, what does it cost to receive,
validate and release every row? The [lab](testing.md#live-sql-server) runs
the same work through three public interfaces by default. `--visit` adds a fourth.

| Interface | What the application owns |
| --- | --- |
| `Conn.simple_query` | All result sets until it releases the result |
| `Conn.stream` | One event per callback |
| `Conn.query_stream` | A live cursor, one event slot and the obligation to finish or cancel |
| `QueryStream.for_each` | A borrowed event for the duration of a callback |

In the [four-interface measurements on Linux and macOS](measurements/live/2872da30/README.md#row-delivery),
pull and visit each used eight allocations for a 65,536-row numeric query
and nine for an 8,192-row Unicode query. The [earlier baseline](#baseline-on-a-local-sql-server)
used `next()` with a fresh event on each read. Compare results from the
same API and source tree when measuring a change.

Use the [offline audit](testing.md#live-sql-server) to rebuild the row table
from a completed measurement directory. The audit checks both orders,
including the optional `Visit` series when selected.

## Reproduce the measurement

Review the [SQL Server Developer terms and setup](testing.md#live-sql-server).
Run this from `tools` with the locked dependencies already fetched.

```sh
ACCEPT_EULA=Y blood run --frozen -- live --measure-rows --reports ../.blood/evidence
```

Append `--visit` for the fourth interface.

The [lab runner](../tools/lab/row_timings.blood) starts a separate release
process per interface, workload and pass. Each opens one strict TLS connection,
checks the session ID, runs three warm-ups and measures 25 complete queries.
The order reverses in the second pass. Login, compilation, fixture setup and
report writing are outside the timed interval. Server work, network traffic,
decoding, application checks and final completion are inside it. Each process
must finish idle on the same connection and close it successfully.

* **Numeric** returns 65,536 ordered INT values and their BIGINT squares.
  The final square is 4,294,967,296. The expected sum of both columns is
  93,829,287,247,872.
* **Unicode** returns 8,192 ordered INT values and 128 repetitions of
  `λz` in each row. Check every character. The sum of the ordinals and
  lengths in UTF-8 bytes is 36,704,256.

The [reader](../tests/live/row_delivery_tests.blood) requires the correct
column names, types, order, values, row count and terminal result. A row is
provisional until the query completes. [L94](../tests/live/row_probe_tests.blood)
uses 36 queries to check these rules across all three APIs, including
a server error after a valid row. The [parent](../tools/performance/row_samples.blood)
checks the raw report independently using closed-form sums. Keep
`row-samples.json` and `row-timings.tsv` only from a completed run with
the intended source tree.

## Baseline on a local SQL Server

The [300 raw samples](measurements/rows.tsv) cover 11,059,200 measured rows.
Each cell with two numbers gives the forward pass first, then the reverse
pass. Throughput divides all rows by all measured seconds within that series.
Median and p95 are the 13th and 24th sorted durations.

| Workload | Interface | Median (ms) | p95 (ms) | Rows/s | Peak RSS (MiB) |
| --- | --- | ---: | ---: | ---: | ---: |
| Numeric | Buffered | 34.19 / 19.00 | 54.97 / 19.66 | 1,909,175 / 3,475,827 | 29.25 / 23.86 |
| Numeric | Callback | 17.70 / 15.45 | 22.41 / 16.95 | 3,564,196 / 4,222,163 | 2.97 / 3.00 |
| Numeric | Pull | 14.83 / 14.16 | 15.60 / 23.67 | 4,420,834 / 4,302,295 | 2.98 / 2.97 |
| Unicode | Buffered | 30.25 / 25.15 | 33.41 / 29.11 | 269,817 / 318,282 | 22.48 / 22.36 |
| Unicode | Callback | 16.90 / 15.90 | 25.92 / 17.46 | 462,388 / 511,295 | 2.98 / 2.97 |
| Unicode | Pull | 15.85 / 16.90 | 17.26 / 22.30 | 511,736 / 472,388 | 2.97 / 2.98 |

The buffered numeric times varied considerably. The small memory footprint
of streaming was more consistent. Peak resident memory covers the entire
child process, including startup and warm-up. The allocation counts below
are cumulative increments of Blood’s thread counters per query. Buffer
copies count the runtime’s recorded copy events. They do not measure every
memory transfer.

| Workload | Interface | Allocations | Heap bytes | Buffer copies |
| --- | --- | ---: | ---: | ---: |
| Numeric | Buffered | 65,566 | 9,958,656 | 0 |
| Numeric | Callback and pull | 65,771 | 5,653,672 | 1 |
| Unicode | Buffered | 32,798 | 28,439,680 | 0 |
| Unicode | Callback and pull | 33,819 | 15,554,152 | 1 |

The measured driver matches revision `508c697`. The client used Blood
0.0.28 in release mode on an Apple M4 Pro with 14 cores, 48 GiB and
Darwin 25.6.0 arm64. SQL Server Developer 17.0.5075.4 ran in the
[pinned Linux x86-64 image](../tools/lab/container.blood) under emulation.
The same run passed 95 live tests with the optional dialect enabled and
checked connection reuse separately. Other work shared the host. Repeat
measurements on the intended deployment before using these figures for
capacity planning.
