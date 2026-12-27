# 28C · Metadata-only year-end 2023 ETF roster check (results)

2026-12-27 20:30 UTC (15:30 EST). **PASS for metadata identity and survivorship reconstruction.**
Executed under the [frozen scope](2026-12-27-28c-roster-scope.md) after Kevin's approval ("all three approved").
Planner: Gemini 4 Neon (High). Execution: Gemini 4 Helium (High).
Metadata and identity handling only — **no prospectuses, rules, holdings, volume, prices, NAV, returns, or tracking error.**

## Retrieval and isolation verification

- **Requests:** 3 preflight + 15 quarterly ZIPs = **18 total identified HTTPS GETs** (`<= 19` cap), all HTTP 200, $0, serial (`>= 0.55 s` spacing), zero retries or off-host redirects.
- **Period:** `2023q1_ncen.zip` through `2026q3_ncen.zip` (`2026q4` excluded; strictly `< 2026-11-01`). License tag: `sec.terms/files/dera/data/form-n-cen-data-sets@2026-12-27`.
- **Binary & tests:** `subprojects/forced-etf/mmforced.exe` (`ncen_roster_test: ok`, including forbidden-column canary isolation, protected-date refusal for both `FILING_DATE` and `TERMINATION_DATE`, and active-after-termination conflict regression).
- **Allowlist isolation verified:** `ETF.TSV` was present and **skipped 15/15**; `Nport_io.table` dropped all **99 unapproved columns** in `FUND_REPORTED_INFO.TSV` (including `RETURN_*`, `STDV_*`, `MONTHLY_AVG_NET_ASSETS`, `DAILY_AVG_NET_ASSETS`, `MARKET_PRICE_PER_SHARE`, `NAV_PER_SHARE`, `MANAGEMENT_FEE`, `NET_OPERATING_EXPENSES`, commissions), **29** in `REGISTRANT.TSV`, and **16** in `SUBMISSION.TSV`.
- **Parse integrity:** `0` malformed rows, `0` bad date rows, `0` bad termination dates, `0` unjoined fund rows, `0` unjoined termination rows, `0` duplicate submission accessions, `0` multi-CIK conflicts.

## Universe and year-end 2023 roster counts

From 15 archives: **12,521** `N-CEN`, **932** `N-CEN/A`, **0** `NT N-CEN` notices, **15,652** distinct `SERIES_ID`s seen, **5,048** `IS_ETF=Y` (`59` `IS_ETMF=Y`, `2,315` `IS_INDEX=Y`, `295` `IS_MULTI_INVERSE_INDEX=Y`).

| `roster_as_of` (`2023-12-31`) | Count | Notes |
|---|---:|---|
| `known_by_as_of` | 2,900 | Active US ETF series with `FILING_DATE <= 2023-12-31` |
| `period_ended_2023_filed_later` | 214 | `REPORT_ENDING_PERIOD` in 2023, `FILING_DATE > 2023-12-31` |
| `first_seen_post_as_of_spanning` | 19 | First seen after 2023 with `IS_FIRST_FILING <> Y` |
| **Total rows in `roster.tsv`** | **3,133** | All `N-1A` (`inv_co_type`) |
| `terminated_on_or_before_2023` (JSON total) | 147 | **24** excluded at `as_of` + **123** in `known_by_as_of` whose `<= 2023-12` exit was filed after 2023 |

| `tracking_2024_2025` (across `3,133` roster rows) | Count | Breakdown / observation |
|---|---:|---|
| `continuing_through_2025` | 2,476 | `2,290` `known_by_as_of` + `181` `filed_later` + `5` `spanning` |
| `terminated_in_2024_2025` | 260 | `233` `known_by_as_of` + `27` `filed_later` |
| `terminated_on_or_before_2023` | 123 | Reported terminated `<= 2023-12` in a post-2023 filing |
| `terminated_after_2025` | 14 | `12` `known_by_as_of` + `2` `filed_later` |
| `missing_subsequent_filing` | 244 | `40` registrants (top: American Century 41, Amplify 25, Listed Funds 21, First Trust II 18, RBB 18) |
| `conflicting_active_after_termination` | 16 | All 16 iShares (`iShares Trust`: 15, `iShares U.S. ETF Trust`: 1), `termination_month=2024-05` |

**Statutory N-CEN filing lag** (`period_2023_filed_later`, `n = 1,414` fund reports): median **75 days**, p90 **281 days**, max **1,029 days**.

## Frozen cross-checks (no replacement)

| Target | Series ID | CIK / Class / Ticker | Result | Timeline evidence |
|---|---|---|---|---|
| **Exit fund** (liquidated Oct 22, 2024) | `S000076615` | `0001635073` / `C000236604` / `NTZG` (`XNAS`, Nushares ETF Trust) | **PASS** (`known_by_as_of: true`, `terminated_in_2024_2025`) | `fund_report` `2023-10-11` (`2023-07-31`), `2024-10-15` (`2024-07-31`); `terminated_organization` `2025-10-10` (`2025-07-31`, `termination_month = 2024-10`, `2025q4_ncen.zip`) |
| **Continuing fund** | `S000054693` | `0001432353` / `C000171853` / `BOTZ` (`XNAS`, Global X Funds) | **PASS** (`known_by_as_of: true`, `continuing_through_2025`) | 6 `fund_report` rows from `2023-02-10` (`2022-11-30`) through `N-CEN/A` `2026-03-12` (`2025-11-30`); `0` termination rows |

## Data-quality findings and operational rules for Gate 2+

1. **Key strictly by `SERIES_ID`, never ticker:** **`74` tickers were reused across distinct `SERIES_ID`s** (for example, `S000063709` and `S000075060` both carry `SGDJ,URNM`).
2. **Never trust a single `TERMINATED_ORGANIZATION` row blindly:** All **16** `conflicting_active_after_termination` rows are continuing iShares ETFs (including `SHY`, `IEF`, `TLT`, `SHV`, `IEI`, `TLH`, `MUB`, `CMF`) flagged `2024-05` in a filing and still reported active in subsequent fiscal years. Reconcile `TERMINATED_ORGANIZATION` against subsequent active filings and `N-CEN/A` amendments.
3. **Model N-CEN's annual filing lag explicitly:** At `2023-12-31`, **214** active ETF series with 2023 fiscal periods had not yet filed N-CEN (median lag 75 days). Keep `known_by_as_of` distinct from retrospective `period_ended_2023_filed_later`.
4. **Do not drop `missing_subsequent_filing` (244 series, 40 registrants):** Anchor periods cluster in Aug/Sep 2023 (78 + 96 rows) across umbrella trusts (American Century 41, Amplify 25, Listed Funds 21, etc.), consistent with delayed filings, trust-level mergers (e.g., ETF Managers Trust), or reorganizations. Retain them in the denominator until individually resolved.
5. **Foreign mailing country & non-series rows:** `roster.tsv` shows `US: 3,125`, `CA: 8` (`roster.json` `non_us_etf_series: 0`). Spot-check confirmed all 8 `CA` anchor rows belong to **Sprott Funds Trust** (`0001728683`), which reported both `CA` and `US` across its filings. `missing_series_id_rows: 2,907` reflects non-series registrants (CEFs/UITs) outside open-end `N-1A` ETFs. `etf_flag_flips: 2` (`S000047227` inside the roster).

## Local custody and digests

`~/.local/state/moneymachine/28C-20261227-roster/` (outside Git):

| File | SHA-256 |
|---|---|
| `CHECKSUMS` | `880d36a3011d836f3653663d88beae98b3cff3015ec6286c8182f2f56d95bcb6` |
| `receipts.tsv` | `14d5beae59d8cd75635e07799b7cea69eff87382e9c88aa58a0cf9df388a98e6` |
| `out/roster.json` | `3e32788c1739e9d6d5acf7a59a4dd576103e2ad52cbe0af421416b378a22747c` |
| `out/roster.tsv` | `33e06d7a297798a8fb505a587a1b913e0c4cf06440ca232a187d1a5ce014fb5b` |
| `out/crosscheck.tsv` | `0a021e2e580d40b5d0745a5eea60b7d12c9c0f837eb19bd79096bbb5c1dcf5b9` |

## Decision

**PASS** for survivor-free metadata identity reconstruction. **Stop here:** no prospectuses, rebalance rules, holdings, volume, prices, or account actions. Next gate (requires separate approval and isolation): draw 24 active year-end 2023 rules-based thematic ETFs (retaining later exits) and examine 2024–25 prospectuses/rules for advance notice and date clustering.
