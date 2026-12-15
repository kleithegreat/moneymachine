# A · Multi-month payroll revisions and two-year Treasury futures drift

[Web proposal · provenance and shared rules](../papers.md) · Feasibility only

## Proposed experiment

Do revision streaks, changes in survey collection rates and cyclical
private-sector revision breadth predict **08:45–15:00 New York time**
front-month CME two-year Treasury note futures (`ZT`) drift on Employment
Situation days? The mechanism is slower digestion of detailed tables
after the headline and net two-month revision have already moved prices.
Serially correlated revisions alone would not show delayed pricing.

- **Unit and target.** One monthly release, a single predetermined contract
  and a mid-to-mid move expressed as a DV01-normalized yield change in
  basis points. The web design suggests 2006–2026, a ten-year initial
  training period and expanding monthly fits. It excludes benchmark
  re-estimations, March–June 2020, schedule disruptions and major Fed
  overlaps. It estimates 110–120 test decisions after exclusions.
- **Baseline.** Ridge regression on payroll, unemployment and hourly
  earnings surprises; the scalar net revision; the 08:29–08:45 reaction;
  and trailing 5/20/60-session momentum. Freeze consensus snapshots
  before release. Compare against adding first-to-second and second-to-third
  vintage streaks over three and six months, Table B-1 industry diffusion
  and agent-coded collection, strike and methodological notes.
- **Controls and score.** Match non-release Fridays by month and past
  volatility. Permute revision features while retaining reaction and
  momentum. Compare expanding-window squared losses, incremental
  out-of-sample $R^2$ and one-sided Diebold–Mariano (DM) results. Secondary:
  rank correlation, directional Brier and the subset opposing both
  headline and momentum. The suggested stops are nonpositive lift,
  DM $p > .10$, no lift after conditioning, or positive placebo IC at $p < .10$.
- **Proposed cost.** One day for a public-data screen, then an unquoted
  $1,000–3,000 for quotes and consensus and under $150 for parsing.

## First check and lab review

The web screen forecasts the next first revision from streaks after 2015
and tests next-day `DGS2` changes conditional on same-day and lagged
changes. It proposes stopping if persistence fails or the daily t-statistic
is below 1. **Neither is necessary for intraday drift.** A move completed
by 15:00 and flat thereafter would pass the target and fail the daily proxy.
Treat these as separate diagnostics. First obtain a small matched sample
or coverage report for the actual intraday interval, without buying history.

1. Inventory each archived release, first estimates, subsequent vintages,
   errata, response-rate publication times and proof of receipt. Date-only
   vintages cannot establish availability at 08:45. The [previous census](feasibility.md#calendar-inventory--uncertainty)
   identified 35 dates in 2023–25 and **zero** receipt-certified pairs.
   Missing coverage is not a failed market hypothesis.
2. Freeze the roll, delivery conversion, DV01 and sign convention (higher
   price implies lower yield). End the reaction feature **before** lock;
   evaluate from the first eligible fresh quote at or after it. Do not
   give the forecaster the target's starting quote retroactively.
3. Restrict primary exclusions to information known at lock. Later emergency
   news belongs in sensitivity analysis. Check scheduled 10:00 releases.
   Keep benchmark and pandemic variants visible. No sealed dates.
4. Add deterministic table-derived features before agent tags to identify
   the text contribution. Block uncertainty across releases; overlapping
   streaks weaken independence. Reconcile the proposed .05 power calculation
   with .10 stops and the primary loss metric. Even the simpler Fisher-z
   approximation for correlation gives $\tanh\bigl((1.645 + 0.842)/\sqrt{115 - 3}\bigr) \approx 0.231$
   at $80\%$ power under independence. That does not size a paired
   forecast-loss comparison. Use past-only placebo inputs.

## Source leads

[BLS revisions](https://www.bls.gov/web/empsit/cesnaicsrev.htm) ·
[Employment Situation archive](https://www.bls.gov/bls/news-release/empsit.htm) ·
[ALFRED PAYEMS](https://alfred.stlouisfed.org/series?seid=PAYEMS) ·
[Philadelphia Fed real-time vintages](https://www.philadelphiafed.org/surveys-and-data/real-time-data-research/real-time-data-set-full-time-series-history) ·
[FOMC calendars](https://www.federalreserve.gov/monetarypolicy/fomccalendars.htm) ·
[DGS2](https://fred.stlouisfed.org/series/DGS2) and [terms](https://fred.stlouisfed.org/docs/api/terms_of_use.html) ·
[CME DataMine](https://www.cmegroup.com/datamine.html) and [licensing](https://www.cmegroup.com/market-data/license-data.html).
Locate the specific Richmond Fed study cited in the web reply before using
its persistence claim. No timestamped consensus vendor was confirmed.
