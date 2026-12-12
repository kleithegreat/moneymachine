# Gemini Deep Research · six literature surveys

All six [reports received and reviewed](literature-receipts.md).
The original prompts below document the scope.

Run **one code block per new Gemini Deep Research chat**. Each is
self-contained. Start with [D](#d-weather-markets) and [S](#s-agent-selection)
if runs are limited. The other four can run independently. The research
cutoff is deliberate: keep the lab's forward period out of the review.
Return the reports with inline citations and source lists intact, one at
a time if convenient. No repository access or uploads needed.

[A · Payroll](#a-payroll-revisions) · [B · Milestones](#b-milestone-delays) ·
[C · Panama](#c-panama-canal) · [D · Weather](#d-weather-markets) ·
[E · Funding](#e-funding-dispersion) · [S · Selection](#s-agent-selection)

## A Payroll revisions

```text
Use Deep Research to write a critical state-of-the-art survey for a
quantitative finance paper. Are revisions to US nonfarm payrolls slow
to enter short-rate prices AFTER the first 15 minutes? The target is the
08:45–15:00 New York midquote move in front-month CME two-year Treasury
note futures (ZT) on Employment Situation days, signed as a yield change.
Can three- or six-month revision streaks, industry breadth or collection
notes add to payroll, earnings and unemployment surprises, the net two-
month revision, the initial price jump and pre-release momentum?

Trace three separate literatures: real-time CES vintage persistence;
high-frequency Treasury responses to simultaneous announcements; and
post-announcement continuation versus reversal. Find the alleged Richmond
Fed evidence for serially correlated payroll revisions or flag it as
unverified. Distinguish monthly changes from levels, first-to-second from
second-to-third revisions, benchmark revisions from normal ones, and
daily constant-maturity yields from intraday futures. Which papers actually
condition on the initial reaction? What happens after 2015?

Audit BLS archives, ALFRED and Philadelphia Fed vintages, response-rate
release lags, consensus timestamps, ZT roll/DV01 conventions and quote
access against primary documentation. Separate publication from receipt.
Can an agent reading release notes beat a deterministic table parser?
Give the strongest matched-information baseline, a falsification test,
and a coverage check before buying quotes. Explain whether a next-day
daily-yield null can rule out same-day drift. Address small monthly samples,
overlapping features, later news and uncertainty on paired forecast losses.

Use only sources and evidence through 2026-10-31. Search foundational work,
recent working papers, replications and null results, including forward
and backward citations. Return Markdown: a concise verdict, critical
synthesis, and a table of closest studies with population, sample dates,
independent event count, information cutoff, horizon, comparator, effect
in original units, uncertainty and limitation. Pin each major claim to a
DOI or stable primary URL and page/table/section. Identify preprints,
abstract-only access and missing values; never invent references. End
with search terms, a deduplicated bibliography, and the narrowest open
question. Separate published evidence, conjecture and trading profitability.
```

## B Milestone delays

```text
Use Deep Research for a critical finance and disclosure literature review.
Can changes in public ClinicalTrials.gov administrative metadata and
changes in SEC 8-K, 10-Q and 10-K milestone language improve 90-day
forecasts of PUBLICLY REPORTED timetable slippage by US-listed clinical-
stage biopharma firms over calendar, prior-delay and market expectations?
Stay within public corporate disclosures and administrative metadata.
Focus on reporting behavior, not medical efficacy or experimental protocols.

Search finance/accounting research on strategic disclosure, guidance
withdrawals, investor attention, late reporting and market anticipation;
registry research on posting delays, stale fields, discrepancies and
version histories; and empirical work linking dated sponsors to issuers.
Separate direct evidence on milestone timing from work on firm returns,
trial outcomes or regulatory decisions. Does any study show registry
edits consistently leading issuer news rather than following it? Look for
contrary results, denominator choice and rates of false alarms.

Use official NLM, AACT and SEC sources to check what can be reconstructed
as of a decision: submitted vs posted vs received, corrections, deleted
filings, sponsor transfers, delistings, acquisitions and missing coverage.
Compare explicit delays, discontinuations, no report by deadline plus
45 days, and unknown follow-up. A deadline 120 days away cannot silently
lapse in 90 days. Recommend a coherent risk set, competing-event and
censoring rules, an issuer/time split, and uncertainty for repeated weekly
forecasts. Compare a rules-based text diff to an agent with the same
documents. What does entity blinding fail to exclude? Design a cheap
lead-time audit including on-time controls and no hindsight selection.

Use only sources and observations through 2026-10-31. Follow references
and citing papers, covering foundational studies, recent work and nulls.
Write Markdown with a verdict, critical synthesis, and evidence table:
source, cohort and dates, distinct issuers/events, actual timestamp used,
label/horizon, baseline, result and uncertainty, and bias. For every
important claim give a primary DOI or stable URL and page/table/section.
Mark abstract-only, preprint, inaccessible and unknown items; do not guess.
End with search terms, deduplicated references, the strongest counterexample
and the smallest unresolved question. Distinguish forecasting a disclosure
from forecasting returns or making a profit.
```

## C Panama Canal

```text
Use Deep Research to review the state of the art on supply-chain disruption
and stock-price adjustment. Do unanticipated Panama Canal capacity cuts
predict a negative 20-trading-day matched return spread for US small- and
mid-cap goods importers shipping from East Asia to the East/Gulf Coasts
versus similar West Coast importers? Consider a Tuesday 16:30 New York
forecast starting at the next trading day's close. Exposure would use
trailing 12-month waterborne import weights and dated subsidiary links.

Find the closest direct studies first. Then compare canal droughts and
lock restrictions, other chokepoints, port strikes and exogenous freight
shocks. Trace the chain from physical delay through inventory or freight
costs to earnings expectations and stock returns. Specify exactly where
the evidence ends. Seek evidence on immediate pricing, diversion, hedging
and spillovers into supposedly unaffected peer firms. Contrast causal event
studies with genuine out-of-sample return forecasts.

Check primary ACP notices and wait series, IMF PortWatch revisions, AIS
coverage, CBP manifest rules including 19 CFR 103.31, SEC Exhibit 21 and
delisting-adjusted prices. What do port pairs establish about actual
transit via Panama rather than Suez, transshipment or rail? How do
confidentiality, intermediaries, missing tonnage and lagged ownership
affect identification? Propose a cheap blinded validation of route and
entity precision, not just name-match rates. Compare deterministic links
and agent extraction from identical dated documents. Examine Europe–East
Coast placebo firms, seasonality, demand shocks, overlapping weekly labels
and inference with very few independent episodes.

Use only literature and evidence through 2026-10-31. Follow citation chains
for seminal, current, contradictory and null findings. Return Markdown:
verdict, critical synthesis and closest-study matrix with dates, independent
shock count vs firm count, route evidence, time available, identifying
assumption, comparator, effect units, uncertainty and limitation. Give a
primary DOI or stable URL plus page/table/section for each central claim.
Identify working papers, abstract-only access and unverified coverage or
rights; never invent values. End with search terms, deduplicated references,
the strongest alternative explanation and a defensible novelty statement.
Do not infer tradability from a return spread.
```

## D Weather markets

```text
Use Deep Research to answer two distinct questions for a critical survey:
(1) Does prose in US National Weather Service Area Forecast Discussions
(AFDs) improve daily maximum-temperature probabilities beyond the National
Blend of Models (NBM), station observations and a simple text-diff rule?
(2) Does that information improve forecasts beyond contemporaneous Kalshi
daily-high bracket probabilities? A forecast must be locked within 60
seconds of local AFD receipt. Start with one station and one lead time.

Search operational meteorology for measured human forecast added value,
local overrides, postprocessing and probabilistic calibration; NLP for AFD
or forecast-rationale extraction, including non-LLM methods; and economics
for weather prediction markets, price discovery and information arrival.
Find actual head-to-head comparisons. Distinguish gains over raw model
output from gains over a calibrated blend, point forecasts from distributions,
and physical station truth from exchange settlement. Include strong null
results and cases where human changes degrade skill. Could a text model
merely recover an already published numerical forecast?

Audit official NWS, NOAA NBM, archive and exchange documentation. Check
issue vs actual receipt, model cycle and delivery lag, amendments, station
IDs, observation-day boundaries, units, rounding and the binding daily-high
rules by expiry. Do not extrapolate from rain or snow contracts. Identify
whether storage, research and model use are separately permitted, quoting
the precise terms/version if accessible. Consult public documentation only;
do not collect exchange data. Recommend one station/horizon for a weather-
only feasibility check. Specify simultaneous inputs and inference time,
missing-call fallback, calibrated baseline, prior-text placebo, multiclass
log and Brier scores, and uncertainty by target date across correlated
cities and repeated issuances. Explain what this check cannot establish.

Use only sources and evidence through 2026-10-31. Trace citations from
foundational to recent studies. Return Markdown: separate verdicts for
(1) and (2), synthesis, and evidence matrix with station counts, dates,
independent days, lead time, input cutoff, benchmark, score improvement,
uncertainty and limitations. Give a DOI or stable primary URL and page,
table or section for each key claim. Flag preprints, abstract-only and
unverified items. Never fabricate citations or fee schedules. End with
search terms, deduplicated references and the smallest credible new test.
Keep forecasting, market underreaction and net profitability separate.
```

## E Funding dispersion

```text
Use Deep Research for a state-of-the-art review of cryptocurrency perpetual
futures price discovery. Does a 15-minute increase in Binance predicted
funding relative to OKX and Bybit, normalized per hour and weighted by
freshness and past volume, forecast higher NEXT 15-minute cross-sectionally
demeaned, volatility-scaled Binance mid returns? The proposed universe is
20 liquid co-listed USDT linear perpetuals selected monthly on past volume.

Search for direct cross-venue predictive tests, contrary signs, premium
mean reversion, price leadership, fragmented collateral, settlement timing
and funding arbitrage. Separate predicted from realized funding, changes
from levels, directional return forecasts from carry, and cross-sectional
rank IC from pooled correlation. Identify the best study conditioning on
contemporaneous premium, index and mark differences, cross-venue returns,
order-book imbalance, volatility, momentum and time to funding. Could
the feature just reconstruct an exchange formula or stale spot move?

Audit dated official venue and Tardis schema documentation: interval and
cap revisions, next settlement vs publication, actual field meaning, nulls,
exchange vs vendor receipt vs local receipt, outage records, historical
depth and permitted use. Distinguish raw channels from normalized CSVs.
Do not download trading data. Assess whether scattered first-of-month
samples could support 30-day selection, volatility warm-up and lag controls.
Recommend deterministic normalization before agent reconciliation, a
matched-coverage latency stress, a past-only placebo and a negative control.
Discuss whether delaying all feeds two seconds with a two-second freshness
cap makes evaluation impossible. Size paired daily IC tests for .008 over
baseline and .003 over raw; distinguish measurable SD from assumptions.

Use only sources and evidence through 2026-10-31. Trace seminal and recent
citations, replications and negative findings. Return Markdown: verdict,
synthesis, a field-equivalence table by venue and closest-study matrix
with dates, coins, independent periods, observation clock, comparator,
effect units and uncertainty. For each core claim give a primary DOI or
stable URL plus page/table/section. Mark working papers, abstract-only
access and unknown history or terms. No invented evidence. End with search
terms, deduplicated references and the most decisive low-cost falsification.
Keep forecasting skill distinct from net executable returns.
```

## S Agent selection

```text
Use Deep Research for a critical survey of what language-model agents add
to quantitative discovery. Organize around three distinct tasks: proposing
candidate predictors, ranking a fixed library, and deciding whether to
abstain after costs. Which papers isolate these contributions under equal
information and equal search budgets? Which only compare full systems?

Our motivating synthetic design, not an external finding to cite: three
independent fair signs and their majority vote are the four candidates.
A hidden driver is one sign, the vote or noise. With a signal, the return
copies the driver with probability .30 and is otherwise fair. Selectors
receive 96 training-round win counts, the mechanism and prior, and pay .01
per active round. In a small pilot two agents' main decisions matched a
posterior rule in 24/24 markets. A separate simulation varied mixture
weights by packet. We now want to hold selection fixed and ask who can
propose a predictor missing from the library. Do not treat this as evidence
about other agents or real markets.

Trace Bayesian decision theory, empirical Bayes under prior shift, selective
prediction with rejection, complexity penalties, model selection bias and
adaptive backtesting. Connect these to controlled LLM algorithm discovery,
symbolic regression, program synthesis, genetic search, automated feature
engineering and alpha mining. Seek the best non-agent baselines and failed
replications, not just recent leaderboards. Identify studies separating
learned priors, example leakage, test-time compute and candidate quality.
How should one count failed proposals, evaluator feedback, tokens, repeated
prompts, rank ties and both-abstain cases? Recommend a falsifiable comparison
against fixed expansion and equal-budget search with fresh hidden generators,
null families, a common selector and packet-level paired uncertainty.

Use only sources and evidence through 2026-10-31. Follow citations both
ways. Return Markdown: verdict, critical synthesis and a closest-study
matrix with task, data, unit of replication, information each arm saw,
budget, split, strongest comparator, measured effect, uncertainty and
threat to validity. Pin major claims to primary DOI or stable URL and
page/table/section. Distinguish peer-reviewed work, preprints, abstract-only
and unverifiable claims. Never invent citations. End with search terms,
deduplicated references and a narrow novelty claim that would survive an
adversarial reviewer. Separate synthetic recovery from real profitability.
```

## Handoff to Claude Code

For each returned survey, pair the report with its [brief or current
paper](../subprojects/README.md). Verify the central claims against the
original sources before sending a scoped manuscript packet to Claude
Opus 5.5 high via `nix run --builders '' .#session -- opus`. Record
verification gaps, versions and source locations in the project README.
Use the survey to locate evidence; cite original sources. Omit unsupported
numbers and novelty claims. Preserve disagreements and any consequential
omissions. Keep the raw chat outside Git.

Ask Claude to integrate the literature into the motivation, related work,
choice of baseline and limitations, with a short comparison table for the
closest precedents. Use the [original paper style](../subprojects/README.md)
and retain the underlying proposal. For Agent Selection, preserve the
locked methods, full tables and stopping decision. For A–E distinguish
published findings from the proposed design and its unanswered questions.
Review citations and results against the evidence, then build and inspect
each paper before adding it to the collection.
