# B · Forecasting public clinical milestone delays

[Web proposal · provenance and shared rules](../papers.md) · Feasibility only

## Proposed experiment

Can changes in public registry metadata and SEC disclosures forecast a
delay sooner than a calendar and market-expectations model? Investor
guidance and administrative records may change on different schedules.
The target is the timing of public disclosures, not a medical outcome.

- **At risk.** Every Monday at 10:00 New York time, identify U.S. SEC
  reporting biopharma issuers (SIC 2833–2836) with an explicit Phase 2/3
  milestone window ending in 30–120 days. The proposal excludes imprecise
  guidance, already known delays, out-of-scope studies and diversified
  issuers above $15B. Reconstruct the roster historically, retaining
  later delistings, sponsor transfers and acquired firms.
- **Target.** The web design proposes a 90-day probability of an explicit
  extension, discontinuation or silent miss, with a 45-day post-deadline
  grace period. Confirm on-time delivery from a dated disclosure. Record
  acquisitions and bankruptcies separately.
- **Comparison.** Calendar, prior issuer delays, structured study metadata,
  30/90-day sector-relative returns, abnormal volume and, if available,
  options term structure. Compare regularized logistic and shallow tree
  baselines with dated registry changes and an agent linking sponsor
  aliases and extracting added, hedged or missing timetable language
  across 8-K, 10-Q and 10-K documents. Require timestamped citations.
- **Controls.** Swap metadata changes across comparable unrelated records
  in the same quarter, test formatting-only updates, and compare blinded
  with unblinded readings. Masking can reveal reliance on identity but
  cannot rule out memorized outcomes or distinctive fingerprints.
- **Evaluation.** Walk forward with paired Brier skill and log loss;
  calibration error is secondary. Cluster by issuer and calendar period.
  The proposal targets 250 distinct milestones, 120 issuers and three
  test years, with a suggested .03 Brier skill gain. Budget estimate:
  $4,500 including labor, excluding commercial market data.

## First check and lab review

The suggested one-week, $< \$500$ check samples 100 known delays, at least
20 from delisted issuers. Ask whether an eligible registry update preceded
the first public delay disclosure by $\ge 14$ days in at least $20\%$ of cases.
Measure prior repricing separately. **Cases alone cannot estimate false
alarms.** Include a comparison cohort sampled from the same at-risk roster
before reading outcomes. Keep ambiguous links and missing histories in
coverage counts. Do not infer a relationship from lead time alone.

1. **Repair the label clock.** A deadline 120 days away cannot silently
   lapse within 90 days. For a single 90-day endpoint with a 45-day grace
   period, restrict initial windows to 30–45 days from decision, or register
   explicit delays and post-deadline misses as separate outcomes. A silent
   miss means *no public delivery report* with documented monitoring;
   incomplete monitoring is unknown. Never label it proof of noncompletion.
2. Use actual posted, disseminated and received versions, including SEC
   corrections, withdrawals and historical sponsor links. Submission time
   and a typical refresh schedule are insufficient. Audit lead-time bounds
   for snapshots with interval-censored posting dates.
3. Separate mechanical registry diffs from agent readings. Avoid counting
   repeated Mondays as independent outcomes; lock one origin per milestone
   or weight accordingly. Purge unresolved labels across fit boundaries.
4. The suggested stops include no Brier gain, a log-loss interval spanning
   zero, placebo gains or a $> 50\%$ loss of lift under masking without prospective
   recovery. Distinguish low precision from harm. Estimate power from
   clustered paired losses rather than assuming the event count suffices.

## Source leads

[EDGAR access](https://www.sec.gov/search-filings/edgar-search-assistance/accessing-edgar-data) ·
[SEC APIs](https://www.sec.gov/search-filings/edgar-application-programming-interfaces) ·
[ClinicalTrials.gov API](https://clinicaltrials.gov/data-api/api), [glossary](https://clinicaltrials.gov/study-basics/glossary)
and [terms](https://clinicaltrials.gov/about-site/terms-conditions) ·
[AACT snapshots](https://aact.ctti-clinicaltrials.org/) ·
[42 CFR Part 11](https://www.ecfr.gov/current/title-42/chapter-I/subchapter-A/part-11).
Check version history, snapshot cadence and gaps, post-acceptance deletions
and market-data rights before considering a cohort.
