# Wave 28 · Which data can support a decision?

Kevin approved the **28B index stage, limited layout pilot and issuer screen** after the [design review](../../audit/context/2026-12-26-wave28-design.md). [Waves 26–27](../../audit/context/2026-12-26-duet-w27-closeout.md) supplied the readers and synthetic checks. Plan around $5,000 starting capital. Keep screening independent of broker choice. Verify actual election support before relying on a route.

No other real-data run, contact, new account, financial data spending, registration, graph scoring, target access or trading is authorized. H-1 stays at its [unsealed HOLD](../../audit/context/2026-12-26-h1-source-hold.md). F3 still needs issuer clarification and a measure of late-window flow.

## 28A · Can we order 13F disclosures?

**Deferred.** The next-session 10:00 to following-session 10:00 trade misses much of the seven-calendar-day label. Reopen if a timing study could change an economic decision or the prediction itself becomes the research objective. The following is a contingency plan.

**Scope if reopened:** $0, up to 240 archived SEC headers and 240 matching filing detail pages, December 2024 through August 2025. Cap all HTTP attempts including failures at 480. Use only accessions from the existing development extract. No holdings documents, current bulk archives, feeds, access logs, prices or labels. Identify the client and respect [SEC fair access](https://www.sec.gov/search-filings/edgar-search-assistance/accessing-edgar-data); stop on throttling or an unexpected response.

1. Before any request, freeze the list and a deterministic order based on accession. Aim for 60 distinct records in each of four groups: amendments or repeated originals, notices, remaining winter filings and remaining summer filings, in that order. Use filing dates to assign standard or daylight time. Prefer dates near weekends or filing deadlines within each group. Report short groups; never replace a failed download. These diagnostics cannot estimate population frequencies.
2. Compare `.hdr.sgml` with the filing detail page and extract. Join on the whole accession; verify filer, form, period and filing date separately. A filing agent may own the accession prefix. Record raw hashes, terms, retrieval time, exclusions, correction evidence and timezone conflicts. First try a small batch covering each group. Stop on an incompatible layout before spending the remaining requests.
3. [Report](../systems/thirteenf-clocks.md) agreement, missing records, duplicates, disputed dates and ambiguous order. Both pages can repeat the same SEC record. [Rule 13](https://www.law.cornell.edu/cfr/text/17/232.13) uses the start of transmission for the ordinary deadline. The [SEC FAQ](https://www.sec.gov/about/webmaster-frequently-asked-questions#timestamps) rules out reconstructing first web publication from a timestamp. Historical client receipt remains unknown.

**Decision:** if joins and time interpretation are defensible, propose a separate full-coverage budget. Otherwise report the conflicting cases and stop. Keep guessed publication delays out of receipt fields. In a later authorized study, compare seven-day eligibility under acceptance, delayed publication and next-session assumptions before judging a forecast. A partial sample cannot establish cascade order across the universe. Freeze row, family, tie and dependence conventions before scoring. Separate prediction accuracy from power to detect net trading returns.

## 28B · Are there enough listed closed-end fund tenders?

**[Index stage complete](../../audit/context/2026-12-26-28b-index.md), $0.** The [counter](../systems/tender-feasibility.md) read 48 quarters from 2014 Q4 through 2026 Q3 and 21 October daily indexes. Earlier history supplies issuer evidence for launches starting January 2016. The manifest has 11,469 paths.

- **[Layout pilot complete](../../audit/context/2026-12-26-28b-layout.md), $0.** The reader matched all [24 selected originals](../../audit/context/2026-12-26-28b-pilot.md) and detected all three entry terms in five. Both listed common-share fund candidates were in the proxy group. One had conflicting expiry evidence. No odd-lot rule was resolved. Hold expansion pending synthetic checks of wording, dates and size. This purposive pilot cannot estimate offer prevalence or replace the later 50-offer sample.
- **Full document stage deferred:** a filing can include historical prices in free text. Allow only automated processing in the isolated pilot. Any larger request needs separate permission. Join by issuer, class and offer; separate extensions, cancellations, later results and withdrawals. Treat `announced_et` as a candidate notice requiring linkage to the offer.
- Model broker-specific election, withdrawal, cash and returned-share dates. Show five, seven and ten business days as scenarios. October 16 is the last expiry fitting ten weekdays before the cutoff. No modeled date proves the actual outcome was available. Unknown or late outcomes remain censored.
- Show cumulative size counts at 10%, 15%, 20% and 25%, including uncertainty for unparsed sizes, repeat issuers, sponsor and expiry clusters, prior announcements and priority. The 47 and 105 figures illustrate power under assumed risk and independent offers. No new stopping rule.
- Keep **200 offers** and **45 of 50** provisional. Report lower and upper counts and index gaps. For the same 50 IDs check all three entry terms together: expiry, price formula and stated allocation rule. Report final allocations separately. Resolve missing outcomes and coverage before interpreting a shortfall. Count eligible October launches; exclude modeled holds reaching the protected window from feasibility. A later extension can censor an outcome without changing entry.

**Decision:** credible complete coverage below the provisional count would argue against scale. A broken reader, missing filings or uncertain classification leave the question open. If supported, propose a separately authorized check of the price before announcement and the price and last known NAV at entry. Freeze that screen before exposure. Compare entering every offer, staying out, and using the last participation and pre-announcement discount. Pair acceptance with the residual discount in any later economic analysis.

### Operating-company buybacks

**[Issuer screen complete](../../audit/context/2026-12-26-28b-issuer-results.md).** Keep the fund study on hold.
[Rule 13e-4(f)(3)(i)](https://www.law.cornell.edu/cfr/text/17/240.13e-4#f_3_i)
permits a preference for holders who tender all their shares and whose
aggregate holdings fall within the specified limit below 100. The issuer
chooses whether to offer it. Count holdings across brokers when checking
eligibility. A 99-share purchase alone proves nothing.

[Schwab's brokerage agreement](https://www.schwab.com/legal/schwab-brokerage-account-agreement)
§§10 and 27 require election before Schwab's cutoff and exclude fractional
shares from tender offers. The [published retail fee](../../audit/context/2026-12-26-wave28-design.md)
is $0. Before relying on this route, verify how Schwab transmits an
individual beneficial owner's odd-lot certification for shares held in
street name, whether the shares must already be settled and when cash
and returned shares become available. A fractional remainder could
complicate a tender-all requirement. No account contact or action.

The [$0 draw](../../audit/context/2026-12-26-28b-issuer-scope.md) covered
60 of 644 issuer/accession pairs. One listed common-share fixed-price
candidate mentioned odd lots. The reader could not determine priority.
It found 36 conflicting security classifications. Hold further downloads.

**[Blinded review of 60 originals: PASS](../../audit/context/2026-12-27-28b-blind-review-results.md).**
Independent multi-exhibit adjudication (`mmtender blind-pack` / `blind-score`)
overturned the broken automated `0/60`: **5/60** `common+listed+fixed_usd+odd_lots_yes`
(`53.7/644`, `5.0/yr`, 95% exact HG CI `[20, 115]`) and **7/60**
`common+listed+dutch+odd_lots_yes` (`75.1/644`, `6.9/yr`, CI `[33, 142]`), for
**12/60 (20.0%) combined listed odd-lot offers** (`11.9/yr`). `Clauses.read`
scored 0/5 complete fixed-price recall (0 false positives). No prices,
completion rates, or broker actions checked yet. Next: verify retail broker
odd-lot certification/settlement rules and design a frozen pre-cutoff price
screen. [Sizing assumptions](../../audit/context/2026-12-26-28b-priority.md)
remain illustrative.

**Where the broker matters.** Screen the offer terms, dates and conditions
first. Model a range of fees, settlement lags and advance election deadlines.
Keep eligibility unknown until a US-accessible custodian confirms the
beneficial owner's ability to tender, certify and withdraw. A product
tracking a share price cannot substitute for those rights.
[HIP-3](https://hyperliquid.gitbook.io/hyperliquid-docs/hyperliquid-improvement-proposals-hips/hip-3-builder-deployed-perpetuals)
defines perpetuals. [TradeXYZ's disclosures](https://docs.trade.xyz/legal-and-disclaimers/perpetuals-risks-and-disclaimers)
exclude ownership and delivery rights and discuss tender adjustments.
[Hyperliquid interface terms §1.6](https://app.hyperliquid.xyz/terms) exclude
US residents and persons located in the US. A separately issued token
would need its own rights and access review, even with full asset backing.

## 28C · Can scheduled ETF shares be compared with historical volume?

**Synthetic check complete.** The [replay](../../audit/context/2026-12-27-28c-calendar-results.md) fixed three false size passes. Six missing series still let the remaining notices pass, and a one-second delay erased every prospect. Run the [calendar diagnostic](forced-etf-feasibility.md#calendar-coverage) separately from the size screen.

**Historical roster pilot complete (PASS).** The [N-CEN roster check](../../audit/context/2026-12-27-28c-roster-results.md) reconstructed 3,133 year-end 2023 ETF series from 15 strictly allowlisted pre-`2026-11-01` quarterly ZIPs (`2023q1`–`2026q3`), skipping `ETF.TSV` and all 99 unapproved `FUND_REPORTED_INFO.TSV` columns. Both frozen cross-checks passed (`S000076615`/`NTZG` exited `2024-10`; `S000054693`/`BOTZ` continuing through `2025-11-30`). Key identity rules for later stages: key strictly by `SERIES_ID` (74 reused tickers), model the ~75-day statutory N-CEN lag, reconcile `TERMINATED_ORGANIZATION` against later active filings (16 iShares `2024-05` conflicts), and retain `missing_subsequent_filing` rows (244 series). The prior [synthetic replay](../../audit/context/2026-12-27-28c-calendar-results.md) remains valid.

**Gate 2 prospectus/rule check complete (HOLD).** The [24-fund 2024–25 check](../../audit/context/2026-12-27-28c-prospectus-results.md) (19 continuing, 5 exited, 62 isolated pre-`2026-11-01` filings) found **0/24** disclosing full advance target weights (`SOXX` names announcement date only), **0/24** committing to single-session closing-auction execution (`EZM` explicitly notes multi-day implementation), **19/24** omitting exact effective/reference dates (`3/5` stated cluster on 3rd Friday), and material 2024–25 churn (`AIA`, `ERET`, `RNSC→FSGS`). Hold volume work until dated index-provider rulebooks and advance weights are established.

**Deferred vendor question:** the [Basic SMA endpoint](https://twelvedata.com/docs/llms/overlap-studies/sma.md) documents `interval=1day`, `series_type=volume`, `time_period=1`, `include_ohlc=false`, `previous_close=false`, `adjust=none`. These are field choices only. Never issue an undated or open-ended request. Require both `start_date` and `end_date` and enforce an approved pre-July 2026 range before sending. An ignored series selector could return closing prices. No live canary is approved. A one-period average equals the input. The adjustment description refers to prices. Verify share units directly.

The [SEC individual-security files](https://www.sec.gov/data-research/sec-markets-data/marketstructuredata-security) contain price-derived ranks. [MIDAS coverage](https://www.sec.gov/securities-topics/market-structure-analytics/midas-feedback) generally omits auctions and off-exchange trades. Where units and sessions match and the volume is a true subset, dividing by it gives an optimistic upper estimate of trade size relative to full volume. Preserve the denominator label. Event-day volume is an outcome.

Ask whether the response contains only metadata, status, date and the volume indicator; whether US volume includes off-exchange trades, auctions, odd lots, corrections and delisted names; and how splits, reused tickers, historical revisions and release times are handled. Confirm retention, deletion and permitted internal research use under [Basic](https://twelvedata.com/pricing) and [terms §§2 and 16](https://twelvedata.com/terms). Treat one-period output as vendor data. [Historical coverage](https://support.twelvedata.com/en/articles/9935903-us-stock-market-data) alone cannot establish what was available on a past date.

**Only after separate approval:** test a bounded set of completed pre-July 2026 sessions, including a split, stable control, halt, early close and inactive or reused symbol. Require an independent permitted volume comparison. Refuse unexpected fields, ambiguous identity or unverified adjustment. Missing volume stays unknown. Convert prior sessions to decision-date shares using effective splits known then: 100,000 old shares become 200,000 after a 2-for-1 split; a scheduled 20,000 new shares would be 10% of that volume.

**Decision:** resolve rights, units, timing and coverage before scaling. A 0.3–2% turnover scenario cannot exclude a trade size. Even measured volume leaves the [ETF rule, direction and execution timing](forced-etf-feasibility.md) to establish.

## Common stop conditions

Freeze source URLs, date ranges, request caps and permitted fields before each approved run. Reject sources that can mix in protected records before retrieval. Preserve hashes, license tags and revision times under permitted retention. No current all-period archive, protected observations or subsequent backfill. Report machinery failures, unresolved evidence and evidence against a hypothesis separately. No step automatically unlocks the next.
