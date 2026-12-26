# Wave 28 · Which data can support a decision?

Kevin approved planning on December 26. [Waves 26–27](../../audit/context/2026-12-26-duet-w27-closeout.md) supplied the readers and synthetic checks. The proposals below are independent. Start with **28A**. Stop after its report and decide whether the evidence warrants another step.

No real-data run, contact, new account, spending, registration, graph scoring, target access or trading is authorized. H-1 stays at its [unsealed HOLD](../../audit/context/2026-12-26-h1-source-hold.md). F3 still needs issuer clarification and a measure of late-window flow.

## 28A · Can we order 13F disclosures?

**First approval to request:** $0, up to 240 archived SEC headers and 240 matching filing detail pages, December 2024 through August 2025. Cap all HTTP attempts including failures at 480. Use only accessions from the existing development extract. No holdings documents, current bulk archives, feeds, access logs, prices or labels. Identify the client and respect [SEC fair access](https://www.sec.gov/search-filings/edgar-search-assistance/accessing-edgar-data); stop on throttling or an unexpected response.

1. Before any request, freeze the list and a deterministic order based on accession. Aim for 60 distinct records in each of four groups: amendments or repeated originals, notices, remaining winter filings and remaining summer filings, in that order. Use filing dates to assign standard or daylight time. Prefer dates near weekends or filing deadlines within each group. Report short groups; never replace a failed download. These diagnostics cannot estimate population frequencies.
2. Compare `.hdr.sgml` with the filing detail page and extract. Join on the whole accession; verify filer, form, period and filing date separately. A filing agent may own the accession prefix. Record raw hashes, terms, retrieval time, exclusions, correction evidence and timezone conflicts. First try a small batch covering each group. Stop on an incompatible layout before spending the remaining requests.
3. [Report](../systems/thirteenf-clocks.md) agreement, missing records, duplicates, disputed dates and ambiguous order. Both pages can repeat the same SEC record. [Rule 13](https://www.law.cornell.edu/cfr/text/17/232.13) uses the start of transmission for the ordinary deadline. The [SEC FAQ](https://www.sec.gov/about/webmaster-frequently-asked-questions#timestamps) rules out reconstructing first web publication from a timestamp. Historical client receipt remains unknown.

**Decision:** if joins and time interpretation are defensible, propose a separate full-coverage budget. Otherwise report the conflicting cases and stop. Keep guessed publication delays out of receipt fields. In a later authorized study, compare seven-day eligibility under acceptance, delayed publication and next-session assumptions before judging a forecast. A partial sample cannot establish cascade order across the universe. Freeze row, family, tie and dependence conventions before scoring. Separate prediction accuracy from power to detect net trading returns.

## 28B · Are there enough listed closed-end fund tenders?

**First approval to request:** index files only, $0. The [counter](../systems/tender-feasibility.md) needs 48 quarters, 2014 Q4 through 2026 Q3, plus at most 22 October 2026 weekday indexes. The early history supplies issuer evidence. Count launches from January 2016. Exclude the entire 2026 Q4 quarterly archive at the source.

- Run the offline planning step only. Return coverage gaps, candidate counts, a deduplicated filing manifest and proposed document budget. Check the dates and classification evidence manually on a small deterministic subset before requesting document access. A filing count includes amendments and cannot establish the number of offers.
- A second approval would cover bounded filings and exhibits. They may contain incidental market prices. Agree on isolation and redaction before any retrieval. Join by issuer, class and offer; separate extensions, cancellations, later results and withdrawals. Check exposure to priority holders, broker deadlines, fees, settlement and ordinary retail eligibility separately.
- Keep **200 offers** and **45 of 50** provisional. Report lower and upper counts and index gaps. For the same 50 IDs check all three entry terms together: expiry, price formula and stated allocation rule. Report final allocations separately. Resolve missing outcomes and coverage before interpreting a shortfall. Count eligible October launches; exclude modeled holds reaching the protected window from feasibility. A later extension can censor an outcome without changing entry.

**Decision:** credible complete coverage below the provisional count would argue against scale. A broken reader, missing filings or uncertain classification leave the question open. If supported, compare predicted participation with the fund's previous participation scaled to the current offer. Pair acceptance with the residual discount in any later economic analysis.

## 28C · Can scheduled ETF shares be compared with historical volume?

**First approval to request:** permission to ask Twelve Data about its documented interface and terms. No account or API access in this step. Its [Basic SMA endpoint](https://twelvedata.com/docs/llms/overlap-studies/sma.md) documents `interval=1day`, `series_type=volume`, `time_period=1`, `include_ohlc=false`, `previous_close=false`, `adjust=none`. A one-period average equals the input. The adjustment description refers to prices. Verify share units directly.

Ask whether the response contains only metadata, status, date and the volume indicator; whether US volume includes off-exchange trades, auctions, odd lots, corrections and delisted names; and how splits, reused tickers, historical revisions and release times are handled. Confirm retention, deletion and permitted internal research use under [Basic](https://twelvedata.com/pricing) and [terms §§2 and 16](https://twelvedata.com/terms). Treat one-period output as vendor data. [Historical coverage](https://support.twelvedata.com/en/articles/9935903-us-stock-market-data) alone cannot establish what was available on a past date.

**Only after separate approval:** test a bounded set of completed pre-July 2026 sessions, including a split, stable control, halt, early close and inactive or reused symbol. Require an independent permitted volume comparison. Refuse unexpected fields, ambiguous identity or unverified adjustment. Missing volume stays unknown. Convert prior sessions to decision-date shares using effective splits known then: 100,000 old shares become 200,000 after a 2-for-1 split; a scheduled 20,000 new shares would be 10% of that volume.

**Decision:** resolve rights, units, timing and coverage before scaling. A 0.3–2% turnover scenario cannot exclude a trade size. Even measured volume leaves the [ETF rule, direction and execution timing](forced-etf-feasibility.md) to establish.

## Common stop conditions

Freeze source URLs, date ranges, request caps and permitted fields before each approved run. Reject sources that can mix in protected records before retrieval. Preserve hashes, license tags and revision times under permitted retention. No current all-period archive, protected observations or subsequent backfill. Report machinery failures, unresolved evidence and evidence against a hypothesis separately. No step automatically unlocks the next.
