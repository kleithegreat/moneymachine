# Wave 26 draft review · desktop

2026-12-26 11:27 UTC (06:27 EST). GPT-6.3 Astra with isolated Claude
Code Opus 5.5 high reviews. Checked GitHub draft #54 `6c761a3c` and
#55 `b32b44d2` in separate checkouts. No merge or registration change.
Guard and diff checks passed, as did the focused Nix/Dune tests for the
13F forensic, rebuild, export, development, clock and power modules and
the H-1 matching, sensitivity and F3 flow modules. All 24 files on the
H-1 diagnostic's registered checksum list matched desktop main.

## 13F · published diagnostic on existing 2025 extracts

Rechecked the three TSV hashes before and after. Only the previously
examined [development data](2026-12-26-13f-reconciliation.md). The
rebuild module in #54 matches isolated 26B head `bfa71cd4` byte for byte.
Built `.#mmingest` locally. Used dedicated private output directories.

- `mm13fforensic` reproduced 40/40 merged figures and 30/40 Wave 18
  figures in its initial reading. Of the sixteen subsets of four proposed
  changes, **all eight with `positive_rows_only` reproduced 40/40 Wave 18
  figures; all eight without it reproduced 30/40**. Two manager-screen
  changes in summer, none in spring. Six further single changes, including
  `float_product` and `form_type_only`, preserve all forty counts. We
  cannot infer the complete lost program from the counts.
- Ran `mm13freconcile --issuers cusip --no-isolate` on each adjacent
  pair with the four new `desktop_*_positive_rows` profiles in order
  `all,com,continuing,both`. The four event arrays per quarter matched
  the [isolated one-change experiment](2026-12-26-13f-positive-rows.md)
  byte for byte after the same `jq -c` projection.
- The new `mm13fstages` comparison of the legacy screen against the
  aligned independent rebuild first diverged at manager status in all
  four summer screens. Compared to `776b3c07`, the new rebuild also
  normalizes eight short CIKs; left-only and right-only manager keys each
  fell from eight to zero. All 12,624 summer event rows still agreed
  with the positive-row experiment on key, date, adjusted breadth and
  outcome imbalance. Rows across screens overlap.

These results support the Wave 18 attribution. No new graph test,
validation, target data or economic verdict.

| Artifact | SHA-256 |
|---|---|
| `gap.json` | `90dec83b9fc96e835e9685197f8073321f6ad13c371c2cc3ee88b4d8740de598` |
| `gap.md` | `4681a09142c18c78d61d07330d7e89a3028d779f0ff93069f308f1fc72b7ef6d` |
| Spring `jq -c '[.steps[]\|select(.conventions!=[])\|.step.events]'` | `60462894e115437d9328e4357c454127984d261188e5d1f8c0dd963842c36d2b` |
| Summer, same projection | `7aabde0d889304ccaa24de2a519a4fe3eca8fe49d91e5dc1292c04147ad83c3c` |

## #54 · counterexamples on synthetic inputs

- `mm13fforensic` replaced an existing JSON and consumed an existing
  summary `.partial`. Equal JSON and summary paths succeeded with only
  Markdown left. `mm13fclock` preserved its check for existing final
  names but consumed an existing `report.json.partial`. Request refusal
  before overwriting user files.
- `mm13frebuild compare` reported `5-votes` first when `4-medians`
  differed. Ten ratios at 1, nine at 1.000000001 and one at 1.1000000001
  give middle mean 1.0000000005 vs lower middle 1. The comparator's
  tolerance hides the change; the exact vote differs. With this filer
  July 10 and two more buyers July 11 and 14, one undecided event
  becomes decided. This concerns discrepancy attribution, not evidence
  of a wrong vote.
- `mm13fclock --export live-receipts` wrote a January 2 receipt for a
  February 14 filing with no acceptance, inconsistent with the downstream
  parser's seven-day window. It also exported a 20:00 UTC (15:00 EST) receipt when
  both candidate readings of the unsettled 21:30 API time followed that
  receipt. The latter is a conflict **if** the API timestamp is reliable
  under one of those readings. A settled 16:30 Eastern header correctly
  blocked the same receipt. Fractional receipts were refused, contrary
  to the initial reviewer's rounding concern.
- `mm13fforensic` reported a row of 12.34567 shares as unreadable.
  With 300 other positive rows and ten zeros, it admitted that filer
  under `positive_rows_only`. `mm13freconcile` counted 301 positives
  and excluded the filer. This changed decided events from one to zero.
  No unreadable share counts were reported on the development extracts.

## #55 · synthetic controls and flows

`h1_matching_main.exe 6000 'linked, S and R by coin' 731` on the
release build gave S alone −0.36 bp (SE 0.37) but S minus registered
B0, B1 and R of +1.75, +1.22 and +1.79 bp. Against the first later R
it was −0.16 bp. The registered R lower bound cleared zero in 4.8% of
2,000 resampled studies. That is a comparison in one null world, not
the false-positive rate of the full judge.

An independent eight-step example explains how nearest-time selection
can bias a baseline. Each step is ±1, candidates follow a rise and pay
the next step. S decides at 4; nonoverlapping candidates can occur at
1, 2, 6 and 7. In order of preference: 2, 6, 1, 7. Picking 1 requires
step 2 to be negative, and that is the payoff at 1. Enumerating 256
paths, S minus nearest averages +32/240 among matches, but S minus
first later averages zero. This is a mechanism illustration, not the
feature-distance R matcher.

**A poor daily proxy need not be poor at 15:25–15:45.** Tested five
invented funds for 120 sessions. Let late creations be L (1% standard
deviation), late proxy P = L plus independent 0.2% noise, daily change
L plus independent 1% flow. The late proxy reduced squared error versus
zero by 96.4% on the second half in all three worlds:

| Signed turnover outside the late window | Daily `f3-flow compare` |
|---|---|
| Zero | SURVIVES |
| Independent noise, 15% standard deviation | REJECT |
| −P plus independent noise, 3% standard deviation | REJECT |

The results persisted with all columns except signed volume identical,
including total volume. Daily rejection can address the daily proxy.
Using it to stop F3 would additionally assume a link between daily and
late behavior. These are synthetic diagnostics, not market estimates.
