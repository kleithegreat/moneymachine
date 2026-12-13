# What would count as progress?

Find a relationship that survives new evidence, and measure what an agent
contributed to finding it. A reliable forecast can be useful before anyone
can trade it. A simulation with a planted answer tests the apparatus.

## Next experiments, in order

**Wave 8.** The [five papers and feasibility reviews](papers.md)
give each pod a specific target. For the first data check, prioritize
[D's weather-only screen](weather-markets/proposal.md).
It tests whether reading adds to a numerical forecast without buying or
handling exchange quotes. The [one-station synthetic check](weather-markets/index.md)
passed receipt, correction and late-response cases. The historical metadata
probe stopped at incompatible guidance. The [milestone source check](milestone-delays/index.md)
found no way to certify historical receipt from the public interfaces alone.
Seek dated version archives before collecting outcomes.
Historical replay cannot establish a live market advantage.

This is distinct from the earlier monthly BLS feasibility check below.
The new [funding proposal](funding-dispersion/proposal.md)
also needs a different universe and clocks from the single-venue book
probe. [Current field definitions](funding-dispersion/feasibility.md) rule
out using OKX `nextFundingRate` or treating Bybit's ticker cadence as the
funding clock. Comparable rates across all three venues remain unverified.

**1. Separate proposing from choosing.** [Study 1](findings.md) gave the
agent a guide illustrating the shape of the plant. The [follow-up](../../pods/ocaml/selection.ml)
shows that G100 sometimes replaced an earning leader, but a single earlier
stopping budget recovers at most one additional market in that sample.
Do not tune on these labels again. The published records do not include
the full candidate pools; the original agent ledgers were not at the paths
in the [review](../../audit/reviews/2026-11-22-opus-study1-evidence.md) on Dec 11.

In [two disposable trials](../../audit/context/2026-12-11-selector.md), the
training leader, a simplicity penalty and both agents chose the planted
signal. The [second probe](../../audit/context/2026-12-11-disagreement.md)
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

`nix run .#factorial` (`a641060`) passed the old diagonal checks; markets
2000–3999 per family had zero diagonal mismatches. Each contrast below is
adjusted minus raw net **per market-round**, including abstentions, ± one
paired SE over markets. Columns fix the other decision at raw / adjusted.

| Family | Entry coverage raw → adjusted | Change rank (raw / adjusted entry) | Change entry (raw / adjusted rank) |
|---|---:|---:|---:|
| Majority | 99.95 → 97.15% | −.04817±.00157 / −.04523±.00154 | −.00717±.00097 / −.00423±.00059 |
| None | 85.35 → 34.15% | −.00006±.00011 / −.00015±.00007 | +.00547±.00027 / +.00537±.00027 |
| Single | 99.80 → 98.10% | +.00534±.00074 / +.00495±.00072 | −.00368±.00071 / −.00406±.00077 |

The penalty saves costs on noise by skipping markets. Its ranking hurts the
majority signal but helps the single signal, where abstention offsets much
of the gain. On the planted families' noise twins, absolute rank effects
were ≤.00022 and entry saved .00010–.00033. Preserve separate decisions
and family-level reporting in agent comparisons; no universal winner.

**S2, [frozen pilot and replay](../../audit/context/2026-12-12-selector.md).**
With the signal model supplied, both selectors matched a simple posterior
rule on all 24 new unscreened markets. Their +.01406 ± .00790 paired
advantage over the training leader was mostly ranking, with no advantage
over the posterior. On reordered, relabeled packets, one of 48 ranks
changed and no entry changed. Four calls are not 48 independent trials.

**S3a, [shifted mixture](../../audit/context/2026-12-12-shift.md).**
Across 3,000 packets of 16 synthetic markets, knowing the packet's true
mix of drivers improved expected net per market-round by .00472 ± .00018
over the equal prior. Estimating it from the training counts alone gained
.00409 ± .00015. The known mix changed 2.715 decisions per packet but
missed the .005 spending threshold. Stop this design before selector calls.
The [Agent Selection paper](../../subprojects/agent-selection/whitepaper.pdf)
connects the selection experiments to the proposal check.

**S4a, [missing pairs](../../audit/context/2026-12-12-proposer-results.md).**
Across 2,000 synthetic markets per family, expanding the library on
missing pairs gained .21776 ± .00287. Screening all pairs on separate
discovery rounds and keeping four beat a fixed four by .18056 ± .00328.
The screen cost .002395 on existing drivers and .000735 on noise versus
base. All four design gates passed. No agent proposed candidates.

**S4b · [development gate](agent-selection/index.md).** A cheap screen beat
four fixed additions by .12513 per synthetic round and still trailed an
oracle by .09900. This warrants building a blind pilot. Match discovery
scores and proposal slots; freeze before exposing any judged packet.

Before a judged run, freeze market families, nulls, seeds or commitments,
costs, budgets, failure treatment, minimum effect, power and stopping rule.
Randomize packet order and balance signal families. Score paired differences
by independent packet when markets share a prompt, count misses and cost
per success. Only a new experiment can distinguish a prior from search skill.

**2. Pod E: check the observation path.** [Run the synthetic loop](experiments.md).
For an eligible, unprotected sample, inventory receipt delays, gaps, duplicates,
clock skew, skip reasons and coverage first. Compare 60-second mid direction
from top-of-book imbalance with a constant and a lagged-direction baseline.
Lock sampling times, stale/unchanged/missing quotes and outcome availability;
use chronological blocks with separation for overlapping labels. Stress lag,
spread, fees, size and adverse fills before interpreting forecast value as
money. The [bar adapter](../../fabric/adapters/kernel2_pod.py) stages prices;
it does not replay orders. Defer execution work until a result needs it.

### Pod E replay blocker

**E1, reproduced at `5ab8a9b` on synthetic bytes.** In two fresh catalogs,
use [the adapter fixture](../../fabric/tests/test_smoke.py) to write a single JSONL file per
run. At decision `t = 2020-01-01T12:00:00Z` use the same first frame
`(t−1s, 100, 3, 1)` and change only the second frame `(t+60s, 102, 1, 3)`
to `(t+60s, 98, 1, 3)`. Ingest each file in full, then query `SYN` at `t`
through the pinned service as in the smoke check. Both responses contained
mid 100, bid size 3, ask size 1. All three `raw_hash` values changed.
The [adapter](../../fabric/adapters/hyperliquid_bridge.py) cites the whole
file. The smoke check ingests settlement separately and cannot catch this.

Keep the full artifact hash for audit. Give the decision maker a reference
to evidence available by `t` only. Require identical full decision responses
and citations when later frames change or disappear, and a different
reference when the eligible quote changes. Verify the cited bytes can be
retrieved without exposing the later frames. This is a metadata timing
defect; no prediction from the hash has been demonstrated.

**Wave 4 repair:** [regression](../../fabric/tests/test_adapters.py) passes for
both changes and omission, with a positive control changing the eligible frame.
WS evidence is one exact decompressed line, including its terminator; `recv`
is required. Archive evidence is a typed projection of a single row, not
original bytes; absent archive receipt still means modeled timing. Audit
`core.book_lineage` maps each sampled occurrence (one-based, including skipped
lines in the numbering) to its evidence, payload and original file CAS objects.
Keep containers, lineage and raw CAS access outside the pod. Rebuild old catalogs
from recordings; conflicting citations fail on reimport. Use a fresh catalog
per history: importing a shorter history cannot undo previously ingested facts.

**E2:** Compare paired Brier scores at nonoverlapping decisions, with
uncertainty by time block. Start with a planted imbalance effect and a
noise control. Delay quotes past the decision and verify they cannot
affect that forecast. Report counts and exclusions before scores. If only
exchange timestamps survive, label any simulated receipt lag explicitly
and stop short of a claim about real-time availability.

**Synthetic apparatus result.** The first eight days (`--days 8`, seed 1)
matched 893/952; imbalance minus constant was −.01496 ± .00619, missing the
three-SE planted-control check. Expanded to 32 days with the same seed and
rules, including those eight. This is test development, not confirmation.
`nix run .#book-probe` saw 451,594 quotes, 851 missing receipts, 2,306
duplicates and 4,572 out-of-order arrivals. Of 3,808 decisions, 94 had stale
features, 32 stale outcomes and 129 unchanged mids. Among 3,553 matched
decisions, imbalance Brier was .23515 versus .25000 constant and .24481
lagged; paired differences −.01485 ± .00273 and −.00966 ± .00272 (day-block
SE). The size-noise twin lost to both (.28186). At +2s, 3,554 matched with
.23668 imbalance Brier; +6s left zero matches. The lag changes the eligible
sample. No historical capture or execution claim.

**E3, `c290a9e`.** The [inventory command](../operations.md#3-data-fabric-cli-python--m-fabric--mmfabric)
measures event and availability gaps separately. The synthetic probe now
applies stress lag *after* clamping negative skew, as the bridge does.
At +2s the same 3,554 decisions matched (Brier .23668). A timestamped
archive without receipts cannot establish real-time eligibility.

### Pod D feasibility

**3. Pod D: test what reading adds.** Start with one class of scheduled public
releases, a precise binary outcome (e.g. first release above the prior
published value), and a dated base rate. The [invented packet](../../fabric/transition/registration.ml)
registered both arms before the deadline, abstained on late-only input,
and retrieved evidence by digest. Next measure independent events per week on a permitted
source outside the protected interval. Use a dated crowd probability only
where available and licensed. Record forecasts separately from actuals.

**D1:** Start with the BLS Employment Situation calendar for 2023–2025.
Use the [archive lead](../../audit/stage8/sources-survey/opus-commodities-macro.md)
to count distinct announcements, reschedules and missing releases. For a
first-published unemployment rate above the previous first-published rate,
check that both vintages and dated pre-release documents can be identified.
The [current API](../../venue/sources.toml) cannot reconstruct those vintages.
Even a complete monthly schedule supplies only about 36 releases in three
years, before exclusions or dependence. Use this to decide whether a
prospective comparison is feasible, without grading historical model picks.

**D1 inventory (announcement year, 08:30 Eastern).** The [BLS archive](https://www.bls.gov/bls/news-release/empsit.htm)
and calendars for [2023](https://www.bls.gov/schedule/2023/),
[2024](https://www.bls.gov/schedule/2024/) and [2025](https://www.bls.gov/schedule/2025/)
give 12 + 12 + 11 = **35 announcement dates**, about 0.22/week. Each
has an indexed preceding release as a candidate pre-deadline document
(start with November 2022 data). Use the preceding *published* rate, not
the revised prior month in a new report. [BLS](https://www.bls.gov/bls/2025-lapse-revised-release-dates.htm)
moved Oct 3 to Nov 20 and Dec 5 to Dec 16 in 2025, canceled Nov 7 and
never collected October household data. Requiring consecutive reference
months would exclude Dec 16 too (34 candidates).

One verified archive pair: [Nov 20](https://www.bls.gov/news.release/archives/empsit_11202025.htm)
states September's 4.4%, explains the missing month and announces Dec 16;
[Dec 16](https://www.bls.gov/news.release/archives/empsit_12162025.htm)
reports November's 4.6%. The [Jan 2024 report](https://www.bls.gov/news.release/archives/empsit_01052024.htm)
separates original and revised rates; the [April 2025 correction](https://www.bls.gov/bls/errata/cps-corrections-april-2025.htm)
illustrates why archived pages alone cannot certify exact earlier bytes.
Direct recorder-style archive pulls returned HTTP 403 here. **Zero
receipt-certified pairs** in this review; 35 is a calendar ceiling, not a
verified corpus. Defer a standalone judged monthly study. First demonstrate
prospective capture of notices, dated independent inputs and initial releases.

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
  a broken run or a wide interval. [Prior criteria](../../audit/criteria.md)
  govern their own studies.
- **Execute:** separately justify the mapping to a tradable instrument,
  funding, liquidity, fills and risk. [Study 2](confirmation-wall/index.md)
  remains a proposed measurement with prerequisites, not a result.

**Source lead (checked Dec 11):** [Massive Stocks Basic](https://massive.com/stocks)
lists free individual access, 5 requests/minute, two years of history,
end-of-day availability, minute aggregates, reference data and corporate
actions. Useful for a small equity feasibility check, not live quotes.
The aggregate timestamp is the bar **start**. Preserve raw responses and
receipt time, check split adjustments and delistings, and distinguish a
backfill from a contemporary vintage. Check rights before sharing any data.
