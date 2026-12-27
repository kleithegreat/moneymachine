# 13F ingest at scale (`subprojects/institutional-holdings/scale/`)

Synthetic scale, streaming and equivalence checks for the 13F ingest in `services/filings/thirteenf/` (`mm13f`). Every input here is generated; nothing reads real filings.

| Piece | What it does |
|---|---|
| `synth13f.ml` | Deterministic generator of submissions, holdings and split TSVs, from a seed and a size. |
| `gen13f` | `gen13f --out DIR [--seed N --managers N --quarters N --mean-rows N --max-rows N --cusips N --clean --crlf --bom --amendment-overflow]` writes the three files and prints the line counts. `gen13f --out DIR --amendment-chain N` writes one CIK and period amended N times instead. |
| `pipeline13f.ml` | Runs the `Thirteenf` library on any line source and writes exactly what `mm13f` writes. |
| `bench13f` | The same generator options, or `--dir DIR`, plus `--no-splits`. Generates in process (nothing on disk) and prints time, heap, peak RSS and the sha256 of each output as JSON. It is a benchmark: no check runs it at scale. |
| `scale_test.ml` | Runs in `@runtest` (check `ingest-ocaml`), about 7 s. |

## Generator

- Use a fresh output directory. Both generator modes refuse to overwrite existing extracts.
- One accession group at a time from a SplitMix64 stream seeded per manager and quarter, with integer-only size draws, so the bytes depend on the seed and options alone. `next_group` keeps one group in memory.
- Manager sizes are heavy-tailed (most filings small, a few thousand rows, capped by `--max-rows`). Positions walk a CUSIP universe of `--cusips` entries.
- With anomalies on (the default), it plants every holding flag and every exclusion reason `mm13f` emits: amendments (restatement, new holdings, blank type, repeated number, same second as the original), notices with stray rows, second originals, verbatim and conflicting submission rows, unknown accessions, bad dates and orders, availability ties, malformed and placeholder CUSIPs, duplicate rows, keys and ids, identity conflicts, class variants and splits. `--clean` turns them all off.
- `--amendment-overflow` (off by default, drawn from its own stream so other bytes do not move) also gives some amendments a number too large for an int, which `mm13f` excludes as `amendment_number_out_of_range` (PR 20 since 1508ee6).
- The amendment chain is one filer and period with N filings (N up to about 53,000): an original every 400th, the rest restatements with repeated numbers, mostly distinct receipt times with some ties and an occasional unknown receipt, one holding row each.
- Every date stays before the protected window: the latest period is 2026-06-30 and the latest timestamp 2026-10-30.

## What the test checks

- The generator is deterministic and its in-process sources equal its files.
- `mm13f.exe` and `Pipeline13f` give the same bytes, from files and from generator sources.
- Pinned sha256 digests of all three outputs for two generated configurations and two crafted single filings, taken from `mm13f` at bf569e7 (PR 20's head) before any change here; and for the oversized-amendment configuration and a 3,000-filing amendment chain, taken from 1508ee6 before the amendment-check change. A mismatch means the output changed.
- Coverage of every flag and exclusion reason; a clean run excludes nothing. The oversized-amendment run reaches `amendment_number_out_of_range`.
- CRLF line ends with a BOM give the same bytes.
- Reversing the submission rows, or the order of holding accession groups, changes only line numbers and holding order, never the multiset of outputs or the summary.
- An 80,000-row filing at one position, and one with 80,000 class titles for one CUSIP, finish in under 20 s. So does a 50,000-filing amendment chain.
- Peak RSS grows by under 1.5× plus 8 MiB when holding rows grow more than fivefold at the same number of filings.

## Measurements

On a 4-core cloud container, synthetic inputs, 2026-12-16:

| Input | Time | Peak RSS |
|---|---|---|
| 3.6M holding rows, 2,000 managers × 8 quarters (`mm13f` on files) | 23–28 s | 58 MB |
| Same, `bench13f` in process (includes generation) | 33 s | 59 MB |
| 456k submission lines, 0.96M rows (10,000 managers × 50 quarters) | 15 s | 574 MB |

Memory is about 1 KB per submission row, because `mm13f` keeps every submission in memory; holdings stream, so memory beyond that grows with the number of filings and the largest filing, not with total rows.

## Changes to `thirteenf.ml`

Two per-key lists checked with `List.mem` made one large filing quadratic: the distinct values per position, issuer name and class title in the within-filing flags, and the class titles per CUSIP in the summary. An 80,000-row filing took 106 s at one position and 72 s with 80,000 class titles; it now takes under 1 s. Both now keep the first value inline and allocate a set only for a second, so ordinary filings cost the same as before. Outputs were byte-identical to bf569e7 on four generated inputs of up to 3.7M rows and 456k submission lines.

The amendment checks within one CIK and period (`multiple_originals`, `amendment_without_prior_original`, `amendment_ambiguous`, `availability_tie`) compared every pair of filings. Each check only asks whether another filing of the group meets a bound, so it now sorts the group by earliest availability and keeps the two least bounds per original or amendment number, O(g log g). On the amendment chain (outputs compared with `cmp` against 1508ee6):

| Filings | 1508ee6 | Now | Output |
|---|---|---|---|
| 10,000 | 1.7 s | 0.17 s | identical |
| 20,000 | 7.4 s | 0.33 s | identical |
| 40,000 | 25.8 s | 0.81 s | identical |
| 53,000 | 47.5 s | 0.88 s | identical |

No real filer approaches these group sizes; the point is that one odd filer cannot stall a run. Outputs were also byte-identical to 1508ee6 on 3.6M rows (seed 1), 1.1M rows with oversized amendment numbers (seed 11) and 456k submission lines (seed 5), at the same time and memory within run-to-run noise.

## Desktop runs

```
nix build .#checks.x86_64-linux.ingest-ocaml
nix build .#mmingest   # result/bin has mm13f, gen13f and bench13f
./result/bin/gen13f --out /tmp/g13f --managers 2000 --quarters 8 --mean-rows 300
./result/bin/bench13f --managers 2000 --quarters 8 --mean-rows 300
```

Generated files are large (3.6M rows is about 370 MB); write them outside the repository.
