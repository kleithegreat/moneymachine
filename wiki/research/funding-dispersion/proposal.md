# E · Cross-venue funding dispersion and relative perpetual returns

[Web proposal · provenance and shared rules](../papers.md) · Feasibility only

## Proposed experiment

Does a 15-minute increase in Binance predicted funding relative to
OKX and Bybit forecast a higher **next 15-minute relative Binance mid
return**, beyond order-book imbalance and momentum? Collateral constraints
and asynchronous funding rules might let positioning diverge. Slow feeds
can create the same appearance without predictive information.

- **Roster.** Each month select the top 20 co-listed USDT linear perpetuals
  by trailing 30-day Binance volume as known then. Require 14 days listed,
  normal trading and a valid instrument crosswalk. Exclude auctions,
  suspensions and Binance outages; require Binance and $\ge 1$ valid peer.
- **Decision.** Use UTC quarter-hours. Convert each *predicted interval*
  rate to a fraction per hour using its then-known interval. Subtract a
  freshness- and volume-weighted peer average from Binance, then difference
  versus 15 minutes earlier. Never substitute final funding. Log cap,
  interval and instrument rule changes. Define peer weights, volume window
  and treatment of changing peer sets before evaluating.
- **Target.** On a roster fixed at decision, compute forward mid log
  returns, subtract the cross-sectional mean and scale by prior 24-hour
  volatility. Lock the missing-outcome rule; never rebuild the universe
  from survivors. Use only resolved labels to fit subsequent forecasts.
- **Comparison.** Expanding ridge and shallow tree models using top and
  five-level imbalance across venues, 1/5/15/60-minute momentum, realized
  volatility and time to settlement. Compare raw dispersion, deterministic
  reconciliation and agent-assisted metadata reconciliation. Restrict
  offline agent research to training folds and at most five frozen
  interaction variants, with Holm adjustment.
- **Clock.** Retain exchange and capture times separately, flag fallback
  timestamps and distinguish vendor capture from laboratory receipt.
  Reject quote age $\ge 2$ seconds and funding age $\ge 120$ seconds. A disconnect,
  consecutive errors, active suspension or five seconds of venue-wide
  quote silence triggers outage. Require 60 seconds of continuous sequenced
  recovery. Historical outage knowledge cannot be applied in advance.
- **Stress.** Delay funding inputs by 0.5, 2 and 10 seconds and one peer
  by 5 seconds. Compare under a stricter one-second quote cap. Controls:
  unrelated volume-matched symbols and time-displaced peer funding.
- **Score.** Paired change in cross-sectional Spearman rank IC per
  quarter-hour, summarized by day, plus out-of-sample $R^2$, paired squared
  losses with dependence adjustment and a gross quintile spread. Proposed
  60 train/validation and 60 test days. Neither 5,760 time blocks nor
  20 symbols per block establish independence.

## First check and lab review

The web screen proposes 12 free first-of-month samples, a $150 compute
cap and a .005 minimum IC lift under filtering and a two-second delay.
**The proposed November 1, 2026 sample is sealed.** Do not request it.
Check field definitions and synthetic fixtures first. Freeze a wholly
eligible roster before any sample access. Scattered days cannot provide
30-day selection volume, continuous 24-hour volatility, recovery history
or an adjacent 48-hour placebo. Obtain separate eligible warm-up coverage
or explicitly narrow the check to schema, clocks and common coverage.

1. Verify that predicted funding fields mean the same thing and carry the
   then-applicable interval. A future settlement time is not a publication
   time. Keep a missing prediction missing. Check the availability of rule
   messages, outage indicators and sizes in the exact purchased format.
2. Do not make a two-second receipt shift disqualify every quote under a
   two-second cap by construction. Stress funding separately, then report
   full-feed attrition, both matched and available samples. An empty
   intersection is machinery or coverage failure, not zero IC.
3. A 48-hour shift does not preserve weekday. Use a predeclared past-only
   whole-week lag with eligible history or name the 48-hour test correctly.
   Compare to deterministic normalization so agent credit cannot come
   from fixing units alone.
4. At the proposed daily paired SD .035 and one-sided 1% level, the
   normal planning approximation needs about 193 independent days for
   .008 lift at 80% power, before multiplicity. Sixty days target about
   .0143. The calculation is $\lceil ((2.32635 + 0.84162) \times 0.035 / 0.008)^2 \rceil$.
   Measure the SD of **paired differences**, not standalone daily IC.
   Size the smaller agent-versus-raw contrast separately.

## Proposed promotion criteria, not authorization

Stage 1 adds a subscription of unknown price and an estimated $300 compute.
The web design stops at lift $\le .005$, adjusted loss-test $p \ge .05$, failure
to beat controls or loss of more than half the lift at $+2$ seconds.
Advancing to an execution study is stricter: $\ge .008$ over baseline and
$\ge .003$ over raw, corrected loss-test $p \le .01$, both controls $p \le .005$,
$\ge 75\%$ retention under symmetric and asymmetric stress, gross spread
$> 2.5$ times estimated round-trip friction, gains in at least four of six
ten-day blocks, and seven days of read-only clock parity within 5%.
Specify the parity statistic, predefine the intermediate inconclusive
region and establish power for each primary contrast. These are forecasts,
not evidence of fills or net profitability.

## Source leads

[Tardis schemas](https://docs.tardis.dev/downloadable-csv-files/data-types) ·
[Binance](https://docs.tardis.dev/historical-data-details/binance-futures) ·
[OKX](https://docs.tardis.dev/historical-data-details/okex-swap) ·
[Bybit](https://docs.tardis.dev/historical-data-details/bybit) ·
[billing](https://docs.tardis.dev/faq/billing-and-subscriptions) ·
[terms](https://docs.tardis.dev/legal/terms-of-service) ·
[Binance API](https://developers.binance.com/docs/derivatives/usds-margined-futures/market-data/rest-api/Get-Funding-Rate-Info) ·
[Bybit tickers](https://bybit-exchange.github.io/docs/v5/market/tickers) ·
[OKX API](https://www.okx.com/docs-v5/en/).
The existing [synthetic book probe](../../../subprojects/order-book/imbalance.ml) is a
single-venue timing control. It supplies none of these three-venue inputs.
