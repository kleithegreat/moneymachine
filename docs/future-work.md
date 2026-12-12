# What would count as progress?

Find a relationship that survives new evidence, and measure what an agent
contributed to finding it. A reliable forecast can be useful before anyone
can trade it. A simulation with a planted answer tests the apparatus.

## Next experiments, in order

**1. Separate proposing from choosing.** [Study 1](findings.md) gave the
agent a guide illustrating the shape of the plant. The [follow-up](../pods/ocaml/selection.ml)
shows that G100 sometimes replaced an earning leader, but a single earlier
stopping budget recovers at most one additional market in that sample.
Do not tune on these labels again. The published records do not include
the full candidate pools; the original agent ledgers were not at the paths
in the [review](../audit/reviews/2026-11-22-opus-study1-evidence.md) on Dec 11.

In [two disposable trials](../audit/context/2026-12-11-selector.md), the
training leader, a simplicity penalty and both agents chose the planted
signal. The [second probe](../audit/context/2026-12-11-disagreement.md)
selected three disagreements on training data alone. The agent chose the
planted rule on both non-null packets. This shows the policies can be
distinguished, not how often one is better. The noise case forced a pick.

**Unscreened calibration** (`386048b`, `nix run .#calibrate`). No agent
choices. Each policy could abstain for zero if its best score was nonpositive.
All 2,000 markets per family retained. Each has 96 training rounds and 4,096
fresh rounds, paired with a noise-only twin. Net returns include 0.01 per
active round. Δ is penalized minus training leader, averaged over markets.

| Plant | Leader | Penalized | Δ | Paired SD | Disagree | Planning n |
|---|---:|---:|---:|---:|---:|---:|
| Majority vote | 0.26369 | 0.20636 | −0.05733 | 0.07990 | 36.05% | 502 |
| None | −0.00862 | −0.00398 | +0.00465 | 0.01198 | 51.15% | 12 |
| Single | 0.27447 | 0.27437 | −0.00010 | 0.04893 | 6.80% | 188 |

The penalty traded on 37.15% of noise markets versus 85.25% for the
leader, saving costs. Both lost to always abstaining there. The penalty
hurt most when the best candidate used all three inputs. Next separate
the decision to trade from ranking: compare both ranks under a common
entry rule. Use fresh seeds. Planning n uses the observed paired SD for
a hypothetical 0.01 difference (normal approximation, two-sided 5%, 80%
power). The small null n is especially tenuous: the target exceeds the
leader's mean loss. These numbers cannot size an agent comparison.

**What drove disagreement?** Replaying `nix run .#calibrate` at `5ab8a9b`:
the penalty only lowers scores, so it cannot enter a market the leader
skips. Thus the coverage difference counts entry disagreements exactly.
Subtract that from total disagreement to count different active picks.

| Family (2,000 each) | One abstained | Different active picks | Total disagreements |
|---|---:|---:|---:|
| Majority | 65 | 656 | 721 |
| None | 962 | 61 | 1,023 |
| Single | 43 | 93 | 136 |

On noise, avoiding trades saves an expected `0.01 × 962 / 2000 = 0.00481`
per round, close to the observed 0.00465. On majority, even giving the leader
the maximum possible 0.99 on all 65 skipped markets explains at most 0.03218
of its 0.05733 advantage. Different active picks account for the rest or more.
These are diagnostics of the same simulation, not independent confirmation.

**S1:** On new unscreened seeds cross two decisions: enter if the largest
raw or penalty-adjusted training score is positive; conditional on entry,
take the highest raw or adjusted rank. Compute the entry mask once per
rule and share it across ranks. Retain all four combinations, abstentions
included. Compare ranks at fixed entry and entry rules at fixed rank.
Report coverage, paired net differences and uncertainty by family, with
the same noise twins. Check the original diagonal policies reproduce the
old calibration on old seeds before interpreting fresh results.

Before a judged run, freeze market families, nulls, seeds or commitments,
costs, budgets, failure treatment, minimum effect, power and stopping rule.
Randomize packet order and balance signal families. Score paired differences
by independent market, count misses and cost per success. Then hold the
selector fixed and vary the proposer (simple library, search, unhinted
agent). Only a new experiment can distinguish a prior from search skill.

**2. Pod E: check the observation path.** [Run the synthetic loop](../pods/README.md).
For an eligible, unprotected sample, inventory receipt delays, gaps, duplicates,
clock skew, skip reasons and coverage first. Compare 60-second mid direction
from top-of-book imbalance with a constant and a lagged-direction baseline.
Lock sampling times, stale/unchanged/missing quotes and outcome availability;
use chronological blocks with separation for overlapping labels. Stress lag,
spread, fees, size and adverse fills before interpreting forecast value as
money. The [bar adapter](../fabric/adapters/kernel2_pod.py) stages prices;
it does not replay orders. Defer execution work until a result needs it.

### Pod E replay blocker

**E1, reproduced at `5ab8a9b` on synthetic bytes.** In two fresh catalogs,
use [`pods.smoke._frame`](../pods/smoke.py) to write a single JSONL file per
run. At decision `t = 2020-01-01T12:00:00Z` use the same first frame
`(t−1s, 100, 3, 1)` and change only the second frame `(t+60s, 102, 1, 3)`
to `(t+60s, 98, 1, 3)`. Ingest each file in full, then query `SYN` at `t`
through the pinned service as in the smoke check. Both responses contained
mid 100, bid size 3, ask size 1. All three `raw_hash` values changed.
The [adapter](../fabric/adapters/hyperliquid_bridge.py) cites the whole
file. The smoke check ingests settlement separately and cannot catch this.

Keep the full artifact hash for audit. Give the decision maker a reference
to evidence available by `t` only. Require identical full decision responses
and citations when later frames change or disappear, and a different
reference when the eligible quote changes. Verify the cited bytes can be
retrieved without exposing the later frames. This is a metadata timing
defect; no prediction from the hash has been demonstrated.

**E2:** Compare paired Brier scores at nonoverlapping decisions, with
uncertainty by time block. Start with a planted imbalance effect and a
noise control. Delay quotes past the decision and verify they cannot
affect that forecast. Report counts and exclusions before scores. If only
exchange timestamps survive, label any simulated receipt lag explicitly
and stop short of a claim about real-time availability.

### Pod D feasibility

**3. Pod D: test what reading adds.** Start with one class of scheduled public
releases, a precise binary outcome (e.g. first release above the prior
published value), and a dated base rate. The [invented packet](../fabric/transition/registration.ml)
registered both arms before the deadline, abstained on late-only input,
and retrieved evidence by digest. Next measure independent events per week on a permitted
source outside the protected interval. Use a dated crowd probability only
where available and licensed. Record forecasts separately from actuals.

**D1:** Start with the BLS Employment Situation calendar for 2023–2025.
Use the [archive lead](../audit/stage8/sources-survey/opus-commodities-macro.md)
to count distinct announcements, reschedules and missing releases. For a
first-published unemployment rate above the previous first-published rate,
check that both vintages and dated pre-release documents can be identified.
The [current API](../venue/sources.toml) cannot reconstruct those vintages.
Even a complete monthly schedule supplies only about 36 releases in three
years, before exclusions or dependence. Use this to decide whether a
prospective comparison is feasible, without grading historical model picks.

Give both arms the baseline and the same deadline; give one primary documents
available by that deadline. Freeze the event roster, cutoff before release,
resolution source and first-vintage rule. Report paired Brier differences,
coverage, latency, log loss and uncertainty clustered by release. If events
are too sparse for the target effect, report feasibility only. A correlated
set of contracts about one announcement is not a large sample.

**4. Expand where the bottleneck justifies it.** A: compare revisable macro
vintages with unrevised benchmarks. B: ask whether filings and trial-status
changes improve dated regulatory-event forecasts. C: test whether transport
constraints precede sector revisions. Start each with one source, one
baseline, a plausible lag and a falsifying control. Blinding names alone
cannot remove training exposure. Historical agent studies guide discovery.

## How to iterate

- **Explore:** time-box each idea. Record the hypothesis, revision, data
  identity, metric, cost, failure and next decision. Borrow the short
  experiment loop and explicit keep/discard record from
  [pi-autoresearch](https://github.com/davebcn87/pi-autoresearch).
  Repeated improvement on a development score is selection on that score.
- **Validate:** compare with cheap baselines, offset dates, remove features,
  replay revisions, investigate missingness and test adjacent regimes.
  Count abandoned variants too. If the effect vanishes under plausible delay,
  retire the claim or narrow it to the regime actually measured.
- **Confirm:** register before exposure, lock the comparison and use fresh,
  adequately powered evidence. Distinguish an informative null result from
  a broken run or a wide interval. [Prior criteria](../audit/criteria.md)
  govern their own studies.
- **Execute:** separately justify the mapping to a tradable instrument,
  funding, liquidity, fills and risk. [Study 2](../subprojects/confirmation-wall/README.md)
  remains a proposed measurement with prerequisites, not a result.

**Source lead (checked Dec 11):** [Massive Stocks Basic](https://massive.com/stocks)
lists free individual access, 5 requests/minute, two years of history,
end-of-day availability, minute aggregates, reference data and corporate
actions. Useful for a small equity feasibility check, not live quotes.
The aggregate timestamp is the bar **start**. Preserve raw responses and
receipt time, check split adjustments and delistings, and distinguish a
backfill from a contemporary vintage. Check rights before sharing any data.
