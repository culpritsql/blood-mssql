# Streaming CPU and allocation profiles

## Linux x86-64 callback profile at 043b157c

The [043b157c profile](043b157c/profile-summary.tsv) measured **two or
three fewer allocations per query on all 53 workloads** compared with
[9e838c4f](9e838c4f/profile-summary.tsv). The heap charge fell by 23,992
to 55,968 bytes per query. These are averages over 25 queries in the
`client-visit` layer. The [CI job](https://github.com/culpritsql/blood-mssql/actions/runs/53305820294/job/165081691214)
collected the profile separately after the [paired replay](../paired/043b157c.md).

| Workload | Allocations before | Allocations after | Bytes before | Bytes after |
| --- | ---: | ---: | ---: | ---: |
| [Numeric](043b157c/profile-Numeric.json) | 10 | 8 | 25,384 | 1,392 |
| [Unicode](043b157c/profile-Unicode.json) | 11 | 9 | 25,776 | 1,784 |
| [MixedRow](043b157c/profile-MixedRow.json) | 12 | 10 | 26,624 | 2,632 |
| [BinaryMax](043b157c/profile-BinaryMax.json) | 13 | 10 | 81,120 | 25,152 |
| [BinaryPlp](043b157c/profile-BinaryPlp.json) | 13 | 10 | 87,120 | 31,152 |
| [UnicodePlp](043b157c/profile-UnicodePlp.json) | 13 | 10 | 88,120 | 32,152 |

CPU time per row was lower on 50 workloads and higher on `MixedText`,
`BinaryMax` and `BinaryPlp`. Host scheduling and the changed revision
both vary between CI runs. The profiles alone cannot attribute a timing
change to a specific edit. The [heap trace](043b157c/profile-allocations.tsv)
covers warm-up. All [106 controls](043b157c/profile-controls.tsv) passed.

Run the offline audit from `tools` in a checkout with the archive.

```sh
blood run --frozen -- audit-profile --from ../benchmarks/clients/results/0.0.30/profile/043b157c
```

## Linux x86-64 callback profile at 9e838c4f

The [9e838c4f profile](9e838c4f/profile-summary.tsv) covers 53 workloads
in the [same CI job](https://github.com/culpritsql/blood-mssql/actions/runs/53296009758/job/165050867097)
as the [paired replay](../paired/9e838c4f.md). The profiling run measures
25 queries per layer separately from the client comparison. The following
rows use the full client with `QueryStream.for_each`.

| Workload | Client CPU (µs/row) | Allocations/query | Bytes/query |
| --- | ---: | ---: | ---: |
| [Numeric](9e838c4f/profile-Numeric.json) | 0.053 | 10 | 25,384 |
| [BinaryMax](9e838c4f/profile-BinaryMax.json) | 7.459 | 13 | 81,120 |
| [BinaryPlp](9e838c4f/profile-BinaryPlp.json) | 6.307 | 13 | 87,120 |

Allocation counts and charges match a4ba9b93 for all three workloads.
[Warm-up allocations](9e838c4f/profile-allocations.tsv) are outside the
timed interval. The [106 controls](9e838c4f/profile-controls.tsv) check
wrong values and late errors. Instruction and cycle counts were unavailable.

## Linux x86-64 callback profile at a4ba9b93

The [a4ba9b93 profile](a4ba9b93/profile-summary.tsv) covers 53 workloads
with 25 samples per layer. The [CI job](https://github.com/culpritsql/blood-mssql/actions/runs/53269544524/job/164966689643)
collected it separately after the [paired replay](../paired/a4ba9b93.md).
The full client used `QueryStream.for_each`. The table shows its CPU time
and Blood heap charges for the two workloads where mssql-rs led on
throughput, alongside a fixed-width workload for context.

| Workload | Client CPU (µs/row) | Allocations/query | Bytes/query |
| --- | ---: | ---: | ---: |
| [Numeric](a4ba9b93/profile-Numeric.json) | 0.051 | 10 | 25,384 |
| [BinaryMax](a4ba9b93/profile-BinaryMax.json) | 6.540 | 13 | 81,120 |
| [BinaryPlp](a4ba9b93/profile-BinaryPlp.json) | 6.955 | 13 | 87,120 |

The [allocation trace](a4ba9b93/profile-allocations.tsv) records warm-up
operations. The summary uses timed queries. The four measured layers
overlap. The runner did not report instruction or cycle counts.
All [106 rejection checks](a4ba9b93/profile-controls.tsv) passed.

Run the offline audit from `tools` to check the summaries and controls.

```sh
blood run --frozen -- audit-profile --from ../benchmarks/clients/results/0.0.30/profile/a4ba9b93
```

## Mixed text

[Mixed text buffer reuse](dcebdca.md) compares `6b5d487` with `dcebdca`.
It covers the drop from 1,034 to 11 allocations on mixed text and
the extra instructions seen on some scalar types in the profiling build.

## Earlier comparison

Two Blood 0.0.30 revisions, 53 workloads and both public streaming methods
on one 14-core Apple M4 Pro running macOS 26.7.5. We recorded two profiles
per method and revision, reversing the revision order in the second run.
The [Linux replay](../paired/README.md) compares different SQL Server
clients. These profiles measure Blood alone.

| Revision | Callback runs | Pull runs |
| --- | --- | --- |
| [859b496](https://github.com/culpritsql/blood-mssql/tree/859b496ca466fdbf1e6ed7d939326d29a907db1f) | [1](859b496-visit/run-1/profile-summary.tsv) · [2](859b496-visit/run-2/profile-summary.tsv) | [1](859b496-pull/run-1/profile-summary.tsv) · [2](859b496-pull/run-2/profile-summary.tsv) |
| [addd2e0](https://github.com/culpritsql/blood-mssql/tree/addd2e05bcffa2d6cbe0d38a20536c574f3bc985) | [1](addd2e0-visit/run-1/profile-summary.tsv) · [2](addd2e0-visit/run-2/profile-summary.tsv) | [1](addd2e0-pull/run-1/profile-summary.tsv) · [2](addd2e0-pull/run-2/profile-summary.tsv) |

## What changed

| Workload | Allocations per query | Heap bytes per query | Callback instructions | Pull instructions |
| --- | ---: | ---: | ---: | ---: |
| `NChar` | 32,778 → 11 | 3,301,864 → 25,168 | −24.51% | −22.84% |
| `UnicodePlp` | 781 → 13 | 7,434,296 → 88,120 | −4.43% | −4.10% |
| `Variant` | 11 → 11 | 25,096 → 25,096 | −2.99% | −2.32% |

Mixed-width UTF-16 decoding now reuses the destination for `NCHAR`.
Fragmented `NVARCHAR(MAX)` can use temporary stack space after validating
the pieces. `SQL_VARIANT` transfers an existing box after validation.
Both methods recorded the same heap totals. For the other 51 workloads
the client heap totals stayed unchanged across revisions.

Full-client instruction counts stayed within 0.5% on 40 callback and
42 pull workloads. The largest increases were 0.84% on callback `Udt`
and 0.96% on pull `BinaryMax`. The host was busy with other work. Cycles,
CPU time and latency varied more than instructions. For example, on
`Variant` the callback retired 2.99% fewer instructions while its mean
cycles per row rose 21.5%. These runs do not establish an elapsed-time
improvement.

## Full-client measurements

Each instruction count is the mean per row over two runs of 25 timed
queries. Percentages use unrounded counts. The last two columns report
Blood heap allocations and allocated bytes per query at addd2e0. They
exclude stack space, memory retained from previous queries, native
libraries outside the counters and the replay peer. The [workload
catalog](../../../type-coverage.md) gives the row counts and payloads.

| Workload | Callback before | After | Change | Pull before | After | Change | Calls | Bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Numeric | 507 | 506 | -0.21% | 758 | 758 | +0.05% | 10 | 25,384 |
| Unicode | 4,731 | 4,639 | -1.94% | 4,937 | 4,843 | -1.90% | 11 | 25,776 |
| Nullable | 638 | 635 | -0.39% | 885 | 887 | +0.22% | 10 | 25,512 |
| MixedText | 2,481 | 2,462 | -0.79% | 2,714 | 2,695 | -0.71% | 1,034 | 366,760 |
| Bit | 532 | 534 | +0.35% | 786 | 786 | -0.04% | 10 | 25,000 |
| TinyInt | 531 | 533 | +0.34% | 785 | 785 | -0.01% | 10 | 25,064 |
| SmallInt | 538 | 539 | +0.14% | 789 | 789 | +0.07% | 10 | 25,064 |
| Int | 549 | 550 | +0.14% | 801 | 804 | +0.35% | 10 | 25,000 |
| BigInt | 567 | 570 | +0.44% | 821 | 822 | +0.14% | 10 | 25,064 |
| Real | 587 | 589 | +0.32% | 843 | 843 | +0.03% | 10 | 25,000 |
| Float | 606 | 607 | +0.30% | 862 | 862 | +0.06% | 10 | 25,064 |
| Decimal | 824 | 811 | -1.65% | 1,081 | 1,068 | -1.13% | 10 | 25,064 |
| Decimal38 | 867 | 854 | -1.50% | 1,126 | 1,112 | -1.27% | 10 | 25,128 |
| SmallMoney | 554 | 555 | +0.17% | 808 | 809 | +0.08% | 10 | 25,128 |
| Money | 574 | 576 | +0.39% | 829 | 827 | -0.16% | 10 | 25,064 |
| Date | 721 | 722 | +0.16% | 960 | 958 | -0.15% | 10 | 25,000 |
| Time | 747 | 748 | +0.03% | 1,005 | 1,005 | +0.02% | 10 | 25,000 |
| DateTime2 | 825 | 827 | +0.16% | 1,063 | 1,063 | +0.03% | 10 | 25,128 |
| DateTimeOffset | 871 | 871 | +0.06% | 1,105 | 1,111 | +0.51% | 10 | 25,128 |
| SmallDateTime | 611 | 611 | -0.02% | 865 | 866 | +0.10% | 10 | 25,128 |
| DateTime | 647 | 648 | +0.20% | 902 | 901 | -0.12% | 10 | 25,064 |
| Guid | 786 | 787 | +0.09% | 1,041 | 1,040 | -0.13% | 10 | 25,000 |
| Binary | 977 | 973 | -0.47% | 1,210 | 1,211 | +0.05% | 11 | 25,128 |
| VarBinary | 1,601 | 1,604 | +0.22% | 1,835 | 1,836 | +0.07% | 12 | 25,464 |
| VarChar | 3,690 | 3,693 | +0.09% | 3,932 | 3,925 | -0.17% | 12 | 25,464 |
| Utf8 | 2,453 | 2,463 | +0.39% | 2,692 | 2,692 | 0.00% | 12 | 25,400 |
| Variant | 1,290 | 1,251 | -2.99% | 1,530 | 1,494 | -2.32% | 11 | 25,096 |
| Udt | 1,565 | 1,578 | +0.84% | 1,824 | 1,836 | +0.63% | 13 | 25,272 |
| Json | 1,674 | 1,654 | -1.18% | 1,934 | 1,915 | -0.98% | 10 | 25,000 |
| Vector | 1,055 | 1,057 | +0.12% | 1,297 | 1,298 | +0.02% | 11 | 25,096 |
| LegacyText | 6,342 | 6,351 | +0.13% | 6,598 | 6,607 | +0.14% | 14 | 26,088 |
| NText | 6,011 | 5,978 | -0.54% | 6,275 | 6,250 | -0.40% | 14 | 26,440 |
| Image | 3,139 | 3,156 | +0.54% | 3,355 | 3,365 | +0.31% | 14 | 26,056 |
| Xml | 1,987 | 1,991 | +0.18% | 2,241 | 2,236 | -0.21% | 10 | 25,000 |
| BinaryMax | 62,472 | 62,390 | -0.13% | 62,144 | 62,739 | +0.96% | 13 | 81,120 |
| UnicodeMax | 112,232 | 111,870 | -0.32% | 111,708 | 111,572 | -0.12% | 13 | 88,120 |
| MixedRow | 3,757 | 3,735 | -0.58% | 3,938 | 3,937 | 0.00% | 12 | 26,624 |
| NullableBit | 643 | 643 | -0.11% | 902 | 906 | +0.38% | 10 | 25,128 |
| NullableTinyInt | 643 | 642 | -0.13% | 902 | 904 | +0.20% | 10 | 25,128 |
| NullableSmallInt | 647 | 647 | -0.01% | 907 | 908 | +0.09% | 10 | 25,128 |
| NullableInt | 657 | 657 | -0.11% | 916 | 917 | +0.13% | 10 | 25,128 |
| NullableBigInt | 671 | 671 | -0.01% | 930 | 931 | +0.10% | 10 | 25,128 |
| NullableReal | 682 | 682 | +0.07% | 940 | 941 | +0.10% | 10 | 25,128 |
| NullableFloat | 698 | 699 | +0.18% | 956 | 958 | +0.15% | 10 | 25,128 |
| NullableSmallMoney | 660 | 661 | +0.08% | 920 | 921 | +0.04% | 10 | 25,128 |
| NullableMoney | 674 | 675 | +0.10% | 937 | 938 | +0.05% | 10 | 25,128 |
| NullableSmallDateTime | 702 | 702 | -0.02% | 963 | 960 | -0.32% | 10 | 25,128 |
| NullableDateTime | 730 | 730 | 0.00% | 989 | 989 | -0.02% | 10 | 25,128 |
| Char | 1,912 | 1,918 | +0.31% | 2,153 | 2,154 | +0.03% | 11 | 25,072 |
| NChar | 3,123 | 2,357 | -24.51% | 3,372 | 2,602 | -22.84% | 11 | 25,168 |
| RowVersion | 823 | 821 | -0.16% | 1,062 | 1,062 | -0.06% | 11 | 25,160 |
| BinaryPlp | 63,006 | 63,509 | +0.80% | 63,492 | 63,554 | +0.10% | 13 | 87,120 |
| UnicodePlp | 121,055 | 115,691 | -4.43% | 120,984 | 116,018 | -4.10% | 13 | 88,120 |

## Reproduce and inspect

Each directory holds the raw readings, summary, allocation trace, response
identity, rejection checks and tool versions. From `tools`, check any saved
run without a server or a hardware counter.

```sh
blood run --frozen -- audit-profile --from ../benchmarks/clients/results/0.0.30/profile/addd2e0-visit/run-1
```

To collect the same [four layers](../../../README.md#profiling-blood)
with a supported counter, run the following from `tools` at each revision.

```sh
blood run --frozen -- profile --types --visit --reports ../.blood/evidence
blood run --frozen -- profile --types --reports ../.blood/evidence
```

In the first round we ran callback at 859b496 then addd2e0, followed by
pull at addd2e0 then 859b496. In the second round each order was reversed.
There were 42,400 timed readings across the client, packet-aligned decoder,
chunked decoder and consumer. All 848 wrong-value and late-error
checks rejected the altered responses.

The layers share work. The client includes TLS, the loopback connection,
decoding, value checks and statement completion. The decoder measurements
already include value checks. Subtracting these measurements cannot assign
the remaining cost to a specific function. The three allocation traces in
each raw file attribute the third warm-up query to operations. Per-query
timed totals and those traces are separate observations.
