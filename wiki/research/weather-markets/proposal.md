# D · Weather discussion updates and daily temperature markets

[Web proposal · provenance and shared rules](../papers.md) · Feasibility only

## Proposed experiment

Can a reader of National Weather Service Area Forecast Discussions (AFDs)
improve on numerical guidance and the market for a city's daily high?
Local forecasters sometimes qualify model output because of cloud cover,
marine layers or the timing of a breeze. The target is the **whole
distribution over mutually exclusive temperature brackets**, scored against
the resolved bracket, not one independent binary trial per strike.

- **Clock.** Lock 60 seconds after local receipt of a new discussion,
  amendment or correction. Record issue, receipt and supersession for the
  text, hourly National Blend of Models (NBM) forecasts, station readings,
  contract rules, trades and order books. Never backfill a late reading.
- **Scope.** New York, Chicago, Los Angeles, Miami, Austin and Denver,
  for next-day afternoon/evening and same-day morning forecasts at least
  four hours before expected peak heating. Verify each series, station,
  time zone, observation day and settlement source per expiry. Proposed
  modal-bracket filters: spread $\le .04$, $\ge \$250$ resting depth each side,
  update or trade within 15 minutes and price in $[.05, .95]$.
- **Comparison.** Normalize fresh bracket midpoints as a market forecast.
  Fit a calibrated NBM quantile and station model, then add a fixed market
  blend and simple directional flags from the AFD diff. The agent sees
  the diff, guidance and mechanical prediction, returns a probability vector
  and cites the clauses supporting changes. Score versus both baselines.
  Replacing the diff with earlier same-city seasonal text is a placebo.
- **Scoring.** Primary paired gain in log probability of the settled
  bracket; multiclass Brier secondary. A midpoint 60 minutes later is a
  diagnostic, not truth. Aggregate by target date across cities; account
  for persistence across dates. The web design suggests 90 days, a day-45
  futility check against the mechanical forecast, a 5% discrepancy limit
  and a stop on credible placebo gains. Its <$300 estimate excludes rights
  clearance. Effective sample size and forecast counts need measurement.

## First check and lab review

**Start without exchange data.** The proposed 48-hour, <$50 screen uses
100 stratified historical city-days with NBM, AFD and daily station highs.
First assess whether compatible versions exist. Historical issue times
alone support only a modeled-latency replay. Do not describe an archive
download as a live receipt or an LLM replay as prospective. Use predefined
weather bins with a locked station and observation day; never imply
these settle a contract. Compare NBM alone, NBM plus mechanical text
features and NBM plus the reader. Record unavailable cases.

1. **Allow time to respond.** A model cannot read the quote at the
   deadline and also have a forecast locked by then. Freeze a common
   earlier input snapshot, allow a bounded inference interval and log
   late outputs. Score a deadline market quote separately. Include the
   same fallback on missed calls in all eligible-date summaries.
2. **Do not select using settlement.** Choose one issuance per city-day
   and horizon by a rule known then, or weight repeats explicitly. Check
   every bracket for freshness and complete support. Freeze normalization
   and a common probability floor before scoring. Record later disputes,
   voids and source changes as resolution states, not retroactive exclusions.
3. A null weather-only result may justify stopping for cost, but cannot
   disprove conditional skill relative to a market. A positive result
   does not establish market underreaction. Prespecify sequential handling
   and dependence before any prospective test.
4. Midpoints are not executable. Retain the web proposal's written
   permission gate before exchange capture, storage or AI use. Verify
   daily-high rules directly: rules for rain or snow are not a substitute.
   Fees, spread, fill depth and adverse selection belong to another study.

**Call budget.** One real and one placebo call per city, target date
and horizon gives up to $6 \times 90 \times 2 \times 2 = 2{,}160$ calls before exclusions
if both horizons run. The web estimate of about 450 needs an explicit
sampling or eligibility assumption. Start with one horizon. Under a
one-sided 5% normal approximation, 80% power for a standardized .35
paired gain needs about 51 independent dates for one comparison. A
hundred city-days need not supply them. Size the final design for both
baselines and the planned interim look.

## Source leads

[NWS API](https://www.weather.gov/documentation/services-web-api) ·
[NOAA NBM](https://registry.opendata.aws/noaa-nbm/) ·
[NBM documentation](https://blend.mdl.nws.noaa.gov/nbm-documentation) ·
[IEM archive](https://mesonet.agron.iastate.edu/cgi-bin/afos/retrieve.py?help) ·
[Kalshi history](https://docs.kalshi.com/getting_started/historical_data) ·
[data terms](https://kalshi-public-docs.s3.amazonaws.com/kalshi-data-terms-of-service.pdf) ·
[developer agreement](https://kalshi-public-docs.s3.amazonaws.com/Kalshi-Developer-Agreement.pdf) ·
[fees](https://kalshi.com/docs/kalshi-fee-schedule.pdf).
Verify availability, permitted uses and exact contract terms before use.
Candles cannot reconstruct historical depth.
