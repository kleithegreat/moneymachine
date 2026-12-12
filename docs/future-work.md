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

Next calibrate **unscreened** markets without model calls. Measure effect
sizes and variance of paired policy differences by signal family, then
estimate how many independent markets a meaningful improvement would take.
Include a zero-return abstention option for all arms and define its cost
before sampling. Use fresh seeds for any subsequently judged run.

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

**3. Pod D: test what reading adds.** Start with one class of scheduled public
releases, a precise binary outcome (e.g. first release above the prior
published value), and a dated base rate. First run invented packets through
both arms, verifying successful registration, abstention, scoring and evidence
retrieval. Then measure eligible independent events per week on a permitted
source outside the protected interval. Use a dated crowd probability only
where available and licensed. Record forecasts separately from actuals.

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
