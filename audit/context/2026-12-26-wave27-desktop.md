# Wave 27 · synthetic desktop review

2026-12-26 12:55 UTC (07:55 EST). GPT-6.3 Astra, with isolated Claude
Code Opus 5.5 high reviews. Detached #56 `d402377a`, #57 `6189b1a8`
and 27H `f6e0a836`. Git diff and guard checks passed. Focused Dune tests
through Nix passed for `forced_etf`, `preferred`, `tender_payoff`,
`plan_terms`, `plan_eval` and `feasibility`. The cases below use invented
inputs and the drafts' own conventions. No registration or market test.

## 24D · a switching plan must actually switch

For `mmplans verdict`, use 35 closed-end funds, 15 BDCs and 50 other
plans. Other plans alternate between market and issue. All are dated.
Each buying fund reports shares equal to 0.004 × payments × shares
outstanding: 40% of one day's volume per payment at 1% daily turnover.

| Change only this | Observed switching verdict |
|---|---|
| All 50 funds switch at NAV, and all buy | PASS |
| All 50 funds buy in the market unconditionally | Byte-identical PASS |
| 16 switchers buy, 34 disclose zero | KILL, 16 disclosed |
| Omit those 34 zero rows | Byte-identical KILL |

The first pair shows that the size screen cannot establish the contrast
between issuance and market purchases. In the second pair the count of
disclosures is wrong when zero is explicit. A zero can mean the fund
issued shares above NAV, consistent with large purchases below NAV.
Report the source, disclosure and number of purchase-side payments
separately. The memo's disclosure screen alone cannot rule out large
conditional flow.

**Timing across modules.** With a dated plan using the extractor test's
`2b..25` window, `mmplans extract` and `verify` found the correct terms.
For payment Monday 2025-07-14, buying starts Wednesday. The [24D
hold](../../wiki/research/wave24/24d-dividend-reinvestment.md) ends
Tuesday morning. With 2% yield, default participation and turnover bands,
and 15–31 bp costs, `events` still exported Q/V from 0.00353 to 0.8.
`feasibility report` counted one possible qualifying event and printed
119 bp best net, with overall verdict insufficient evidence. The direct
purchase inside the hold is zero. Anticipation needs another argument.

**Independent wording challenge.** An Opus worker saw the guide but no
extractor or test documents. It wrote 16 passages and 86 labels before
execution. `mmplans verify` located all 92 returned clauses. `score`
counted 8 right, 1 wrong, 1 invented, 2 missed and 4 quiet on source.
This is an adversarial set with one author-labeler, not a precision
estimate. The label file SHA-256 before and after was
`c5bcfa3798f72bd2701785f277f5cf16cb4e92d0f63c697a687beec62fdc4a7f`.

Follow-up: added an effective date to two undated passages, kept one
dated amendment as written, and ran `resolve` for July 14. All three
returned `market`:

- Market purchase **except** above NAV, when the fund issues: supplied
  side above. The parser missed the exception.
- An amendment changes the commission on market purchases, all other
  terms unchanged. With no base plan the amendment cannot settle source.
- Above NAV issue, below NAV buy, equality unstated: supplied side at.
  The text does not settle that side.

These are errors even relative to the supplied side. Whether that side
is the one used by the agent is a separate timing question.

## 24H · a gap between tested cutoffs

The draft checks mean impact as well as the Wave 24 minimum-size rule.
That addresses the earlier simple pooling objection. But its grid skips
from 0.37 to 0.50. Called `Forced_power.cuts` and `judge` directly with
`wave24`, no missingness and two complete invented years. Each year:

- Twelve separate weeks, one date each with five distinct issuers at
  Q/V = 0.48. Add 100 other issuers at 0.38 on a thirteenth date in a
  separate week. One fund and one sector per date. No repeated issuers.
- At 0.37, all 160 give effective N = 21.255 and require 0.74761.
  At 0.50 none remain. Both grid rules fail: `Impossible_under_favourable_assumptions`.
- At 0.48, the 60 give effective N = 42.493 and require 0.42005.
  Both rules pass in both years. Check distinct observed breakpoints
  or limit the rejection to the grid. This is a design diagnostic,
  not a recommendation to optimize a strategy on returns.

## 24C · ordinary-holder acceptance

`tenderpay check` reported 0.9075 NAV as the highest all-tender entry
for a 25% offer at 0.98 NAV, unchanged with `odd_lots=yes` or even
`cancelled=yes`. The aggregate acceptance can be 25% while the ordinary
rate is (0.25 − 0.10) / 0.90 = 16.67% when a senior 10% of outstanding
shares is taken first. The filing interface supplies the priority flag,
not the priority quantity. Suppress a cancelled limit and label the
equal-priority assumption before using a floor.

The independent calculator also checks why acceptance and exit discount
must stay paired. Entry 0.92 NAV, price 0.98, flat NAV, 116 bp costs,
no accretion. For equal-probability (acceptance, residual discount) pairs
(0.25, 0.04) and (0.75, 0.16), mean net is +264.4 bp. Swap discounts:
−61.7 bp. Using separate means gives +101.4 bp in both. This illustrates
model risk, not a finding that the draft multiplies separate means.

## 24B · missing evidence, not a demonstrated ledger bug

103 independent issuers plus A and B. A exchanges one series into B
and retains another. The ledger reported 105 independent issuers without
an updated parent fact, 104–105 with explicit unknown, 104 with B as A's
parent. Earlier counts stayed at 105. A security exchange alone does not
prove an issuer merger; the parent fact must be captured separately.

## Addendum · #56 N-PORT and shared ownership

2026-12-26 14:25 UTC (09:25 EST). Two isolated Opus 5.5 high reviews,
checked on desktop by Astra at `d402377a`. Both targeted Dune suites
passed via Nix. Synthetic counterexamples:

- **Ownership upper bound.** One thematic fund files conflicting originals
  for March 31, 2024 on May 20 and 29. Each of 100 issuers has one million
  shares outstanding. The first filing reports 50,000 each and the second
  100,000. On June 14 `Ownership_view.gate` returned `Fails` with zero
  possible issuers at 8%. Reversing the filing dates gave `Open` with 100
  possible. The second alone gave `Clears` with 100 certain. The ledger
  flags conflict but discards one balance. This high count does not cover
  both readings. Retain alternatives or leave the gate open.
- **Publication versus precedence.** One series, March 31, 2025 report.
  Amendments filed June 2 and 10 show 1,500 and 1,200 shares. Release
  the first on June 20 and the second on June 10. `mmnport asof` correctly
  kept June 15 at 1,200 even after ingesting the delayed filing. On June
  21 it returned 1,500 versus 1,200 under ordinary receipt order, both
  without a conflict. Same result when both were filed June 10 at distinct
  times. Publication controls visibility; whether it should also decide
  which amendment prevails needs evidence about SEC revisions.
- **Contradictory metadata.** With a June 10 filing, June 20 acceptance
  and no public timestamp, the fallback made the amendment visible June
  11, before its supplied acceptance. With no acceptance, an April 4 public
  timestamp was trusted for that June filing. Flag inconsistent clocks;
  acceptance alone cannot establish publication.

## Addendum · #57 tender counts and decision times

2026-12-26 16:43 UTC (11:43 EST). Desktop Astra verified two isolated
Opus 5.5 high probes and the #57 `6189b1a8` → 27H `f6e0a836` export.
The focused `tender_filings` Dune suite passed via Nix. All cases below
are synthetic. None measures error frequency in real filings.

**One sentence reversed the provisional 200-offer screen.** With a
complete weekday index, 100 listed funds each made two distinct offers
in 2025: January 6 to February 4, and April 7 to May 6. The CLI counted
200 certain and 200 possible. Adding only “The Fund's most recent tender
offer expired on February 4, 2025.” to one April original changed both
counts to 199 and the verdict to below threshold. `Tender_events.step`
folded it into January as an amendment. A past expiry alone cannot
establish that link. Preserve ambiguous offers in the upper count.

**Future index rows changed a past answer.** At April 30, 2025, issuer
A had a February offer without a fund report. B had a missing February
offer after three 10-Qs. The upper count was 1. Adding just a December
10-K for A changed it to 0; adding just a December N-CSR for B instead
changed it to 2. The certain count stayed 0. All three sparse-index cases
were undecided. `may_be_fund` filtered issuers before the `--at` cutoff
was applied. Test this at the CLI boundary.

**The feasibility export mixed later terms with launch timestamps.**
`gentender corpus 1035 230` gave an exact match on all 138 planted
listed-offer IDs. `tenderpay check` found no contradictions in 386 rows.
But `events-27h.tsv` stamped 17 later extensions with the original
`known_at`. For synthetic offer `0000990000-16-000756:0007000054`:

| Export for January 19, 2016 entry | Expiry | Hold sessions | Fill floor |
|---|---|---:|---:|
| `--at 2016-01-19T09:29:59` (New York) | February 19 | 29 | 15% |
| Full history including February 17 extension | February 26 | 34 | 15% |
| Also increase size to 25% in that amendment | February 26 | 34 | 25% |

The entry snapshot remained byte-identical after the planted increase.
All 18 cancelled listed offers still had positive minimum fills. Keep
entry terms distinct from subsequent changes and realized acceptance;
do not remove later cancellations from the entry universe. The 27H
report correctly withheld an economic conclusion.

Verified desktop checksum lists under `~/.local/state/moneymachine/`:

| File | SHA-256 |
|---|---|
| `wave27-review/20261226/tender1035/CHECKSUMS` | `f3872f0c179656bfa43a1dc1dd7fca4daa761631460de35eb583624c73e068b0` |
| `noon-handoff/20261226/CHECKSUMS` | `36c3500e4886e116cf332b9b36f568da4e3d60d9e177a3b885677276a1c85b0c` |
