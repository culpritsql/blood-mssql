# Mixed text buffer reuse

Both driver revisions were built with Blood 0.0.30 on
one 14-core Apple M4 Pro running macOS 26.7.5. We ran each method
twice per revision in opposite orders, with a TLS loopback peer.

| Revision | Callback runs | Pull runs |
| --- | --- | --- |
| [6b5d487](https://github.com/culpritsql/blood-mssql/tree/6b5d4872a90d3f43edde4cce0bb5fbd02f45606b) | [1](6b5d487-visit/run-1/profile-summary.tsv) · [2](6b5d487-visit/run-2/profile-summary.tsv) | [1](6b5d487-pull/run-1/profile-summary.tsv) · [2](6b5d487-pull/run-2/profile-summary.tsv) |
| [dcebdca](https://github.com/culpritsql/blood-mssql/tree/dcebdcab9ca423d41c2f0285d1f2688a697436d4) | [1](dcebdca-visit/run-1/profile-summary.tsv) · [2](dcebdca-visit/run-2/profile-summary.tsv) | [1](dcebdca-pull/run-1/profile-summary.tsv) · [2](dcebdca-pull/run-2/profile-summary.tsv) |

## What changed

`MixedText` alternates between text sizes. A short value can live inside
the string itself. When that happens the stream can hold the previous
heap buffer for the next long value in the same column. See the
[storage rules](../../../../../tds/response/text_spare.blood).

For both APIs, every run went from **1,034 to 11 allocations per query**
and **366,760 to 27,124 bytes** on this workload. That saved 92.6% of
the allocated bytes. The other 52 workloads retained the same allocation
counts and bytes. These are counts from the Blood runtime within the
measured operation. They exclude allocations inside the operating system
and peer, and they do not measure peak memory or all memory traffic.

Instructions tell a different story. In the profiling executable,
`MixedText` retired 1.34% fewer instructions with callbacks and 0.85%
fewer with pull. Instructions rose by over 1% on 30 callback workloads
and 39 pull workloads. The largest increases were 6.20% on callback
`DateTimeOffset` and 3.18% on pull `DateTime2`. This executable also
contains separate decoder, consumer and allocation probes, which can
change compiler decisions. The [Linux throughput run](../paired/dcebdca.md)
uses a separate build. These profiles alone do not predict the Linux
ranking or isolate the effect of an individual commit.

## Full-client measurements

Each percentage compares the arithmetic means of the two runs at each
revision, weighting both orders equally. A negative change means fewer
instructions or cycles per row. The host was shared and busy. The cycle
measurements in particular varied between runs. The heap columns give
per-query totals for both methods. A single number means unchanged.

| Workload | Allocations | Bytes | Callback instructions | Pull instructions | Callback cycles | Pull cycles |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `Numeric` | 10 | 25,384 | +0.89% | +1.37% | −24.11% | −2.00% |
| `Unicode` | 11 | 25,776 | −0.64% | −0.18% | −20.22% | −3.10% |
| `Nullable` | 10 | 25,512 | +4.43% | +2.99% | −21.87% | −5.92% |
| `MixedText` | 1,034 → 11 | 366,760 → 27,124 | −1.34% | −0.85% | −26.51% | +1.43% |
| `Bit` | 10 | 25,000 | +0.41% | +1.15% | −0.89% | −0.73% |
| `TinyInt` | 10 | 25,064 | +0.88% | +1.26% | −27.00% | −3.64% |
| `SmallInt` | 10 | 25,064 | +0.71% | +1.53% | −31.12% | −3.63% |
| `Int` | 10 | 25,000 | +0.83% | +1.27% | +5.51% | +45.24% |
| `BigInt` | 10 | 25,064 | +0.56% | +1.32% | −29.24% | −3.34% |
| `Real` | 10 | 25,000 | +0.68% | +1.04% | −24.81% | +19.04% |
| `Float` | 10 | 25,064 | +0.71% | +1.02% | −0.37% | −4.37% |
| `Decimal` | 10 | 25,064 | +3.11% | +2.71% | −16.45% | −2.69% |
| `Decimal38` | 10 | 25,128 | +2.96% | +2.59% | −22.86% | −4.60% |
| `SmallMoney` | 10 | 25,128 | +1.02% | +1.34% | −18.05% | −4.12% |
| `Money` | 10 | 25,064 | +0.89% | +1.32% | −13.56% | −5.12% |
| `Date` | 10 | 25,000 | +3.79% | +2.91% | −4.36% | −2.61% |
| `Time` | 10 | 25,000 | +6.04% | +2.64% | −17.11% | −8.79% |
| `DateTime2` | 10 | 25,128 | +5.97% | +3.18% | −16.46% | −4.27% |
| `DateTimeOffset` | 10 | 25,128 | +6.20% | +3.06% | −0.56% | −3.91% |
| `SmallDateTime` | 10 | 25,128 | +0.49% | +0.91% | −6.89% | −3.52% |
| `DateTime` | 10 | 25,064 | +0.99% | +0.94% | +1.66% | −3.67% |
| `Guid` | 10 | 25,000 | +3.10% | +2.46% | +18.00% | −3.14% |
| `Binary` | 11 | 25,128 | +2.18% | +1.86% | +9.17% | +9.84% |
| `VarBinary` | 12 | 25,464 | +0.93% | +1.33% | −8.85% | +0.13% |
| `VarChar` | 12 | 25,464 | +0.59% | +0.72% | −8.72% | +1.02% |
| `Utf8` | 12 | 25,400 | −0.25% | +0.31% | −0.08% | +8.68% |
| `Variant` | 11 | 25,096 | +2.20% | +1.64% | +10.01% | −2.33% |
| `Udt` | 13 | 25,272 | +1.92% | +1.65% | +6.52% | +7.67% |
| `Json` | 10 | 25,000 | +2.01% | +1.52% | +0.29% | +14.05% |
| `Vector` | 11 | 25,096 | +2.49% | +2.04% | −5.74% | +1.42% |
| `LegacyText` | 14 | 26,088 | +0.88% | +0.83% | +5.27% | −0.42% |
| `NText` | 14 | 26,440 | +0.36% | +0.54% | −1.41% | +2.18% |
| `Image` | 14 | 26,056 | +1.66% | +0.50% | +3.00% | +5.07% |
| `Xml` | 10 | 25,000 | +1.78% | +1.49% | −0.06% | +6.65% |
| `BinaryMax` | 13 | 81,120 | +0.11% | −0.99% | −7.71% | −7.51% |
| `UnicodeMax` | 13 | 88,120 | +0.35% | +0.29% | −3.33% | +2.52% |
| `MixedRow` | 12 | 26,624 | +1.29% | +0.82% | −3.43% | −1.45% |
| `NullableBit` | 10 | 25,128 | +3.99% | +2.60% | +7.03% | −4.36% |
| `NullableTinyInt` | 10 | 25,128 | +4.14% | +2.65% | −2.34% | −4.04% |
| `NullableSmallInt` | 10 | 25,128 | +4.11% | +2.78% | +17.02% | −3.42% |
| `NullableInt` | 10 | 25,128 | +4.03% | +2.97% | +5.61% | −1.15% |
| `NullableBigInt` | 10 | 25,128 | +3.86% | +2.80% | −10.37% | −1.84% |
| `NullableReal` | 10 | 25,128 | +3.89% | +2.86% | −6.06% | −1.05% |
| `NullableFloat` | 10 | 25,128 | +3.72% | +2.80% | −1.66% | −2.39% |
| `NullableSmallMoney` | 10 | 25,128 | +3.91% | +2.94% | −10.62% | +0.03% |
| `NullableMoney` | 10 | 25,128 | +3.93% | +2.78% | −12.27% | −2.18% |
| `NullableSmallDateTime` | 10 | 25,128 | +3.64% | +2.84% | +6.34% | −0.20% |
| `NullableDateTime` | 10 | 25,128 | +3.81% | +2.73% | −4.16% | +0.01% |
| `Char` | 11 | 25,072 | +1.47% | +1.32% | +4.25% | +3.66% |
| `NChar` | 11 | 25,168 | +0.28% | +0.28% | −2.80% | −1.05% |
| `RowVersion` | 11 | 25,160 | +3.08% | +2.18% | +8.53% | −2.85% |
| `BinaryPlp` | 13 | 87,120 | +0.49% | +1.21% | −13.20% | +11.58% |
| `UnicodePlp` | 13 | 88,120 | −0.35% | +0.13% | −4.37% | −1.61% |

## Repeat the comparison

Follow the [profiling instructions](README.md#reproduce-and-inspect)
at each revision. Run callback on `6b5d487` then `dcebdca`, then pull on
`dcebdca` then `6b5d487`. Reverse that sequence for the second round.
The eight runs contain 42,400 timed readings across four layers. All 848
wrong-value and late-error controls rejected the altered responses.

To recheck one run offline from `tools`, use the following command.
The same audit checks any run directory linked above against its raw
samples, allocation trace and rejection controls.

```sh
blood run --frozen -- audit-profile --from ../benchmarks/clients/results/0.0.30/profile/dcebdca-visit/run-1
```
