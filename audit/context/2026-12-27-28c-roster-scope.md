# 28C · Metadata-only year-end 2023 ETF roster check (frozen scope)

2026-12-27 20:24 UTC (15:24 EST). Coordinator after Kevin's approval ("all
three approved"). Metadata and identity handling only — **no prospectuses,
rules, holdings, volume, prices, NAV, returns, or tracking error.**

## Preflight verification (completed, 3 of 19 HTTP requests used)

Read-only identified HTTPS GETs using `SEC_USER_AGENT` (never printed/logged),
saved in `~/.local/state/moneymachine/28C-20261227-roster/preflight/`:

| File | URL | HTTP | Bytes | SHA-256 |
|---|---|---:|---:|---|
| `robots.txt` | `https://www.sec.gov/robots.txt` | 200 | 2,736 | `f83678ce2bb4a1f7603e0f7f0eac1bc7f1063f45997516a8cd6f4029f234c623` |
| `form-n-cen-data-sets.html` | `https://www.sec.gov/data-research/sec-markets-data/form-n-cen-data-sets` | 200 | 90,869 | `653cc7d3a952d294b1a6eaea05e713659ad129028868ba9293e10be8139c71df` |
| `ncen_readme.pdf` | `https://www.sec.gov/files/ncen_readme.pdf` | 200 | 1,698,735 | `91e155e5589b0076c49828fe71e8cce5f67be1e6d4c4d75b84ad648d27301324` |

- `robots.txt` does **not** disallow `/files/dera/data/form-n-cen-data-sets/`.
- `ncen_readme.pdf` (29 pages) confirms `FUND_REPORTED_INFO.tsv` contains
  unapproved performance/value fields (`RETURN_*`, `STDV_*`,
  `MONTHLY_AVG_NET_ASSETS`, `DAILY_AVG_NET_ASSETS`, `MARKET_PRICE_PER_SHARE`,
  `NAV_PER_SHARE`, `MANAGEMENT_FEE`, `NET_OPERATING_EXPENSES`, commissions),
  and `ETF.tsv` contains tracking-difference, fee, and cash-percentage fields.
  Therefore **isolation via strict column allowlisting is required**;
  `ETF.tsv` is never opened.
- Quarterly postings contain only filings received by 5:30 PM EST on the last
  business day of each quarter, so `2026q3_ncen.zip` stops strictly before
  `2026-11-01`. `mmforced roster` still hard-refuses any filing, report, or
  termination date `>= 2026-11-01`.

## Frozen bulk archive list (15 ZIPs, total cap <= 19 HTTP requests)

Serial GETs, >= 0.5 s spacing, no retries or redirects beyond same-host HTTPS,
stop immediately on any 403/429/5xx, unexpected status, or unexpected layout.
License tag: `sec.terms/files/dera/data/form-n-cen-data-sets@2026-12-27`.

1. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2023q1_ncen.zip`
2. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2023q2_ncen.zip`
3. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2023q3_ncen.zip`
4. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2023q4_ncen.zip`
5. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2024q1_ncen_0.zip`
6. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2024q2_ncen_0.zip`
7. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2024q3_ncen.zip`
8. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2024q4_ncen.zip`
9. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2025q1_ncen_0.zip`
10. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2025q2_ncen_0.zip`
11. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2025q3_ncen.zip`
12. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2025q4_ncen.zip`
13. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2026q1_ncen.zip`
14. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2026q2_ncen.zip`
15. `https://www.sec.gov/files/dera/data/form-n-cen-data-sets/2026q3_ncen.zip`

(Note: 3 preflight + 15 ZIPs = 18 total requests, <= 19 cap; `2026q4` is
excluded because it has not been published and could contain `>= 2026-11-01`
dates.)

## Strict table and column allowlist (`Ncen_roster`)

| Table | Allowlisted columns only |
|---|---|
| `SUBMISSION.TSV` | `ACCESSION_NUMBER`, `SUBMISSION_TYPE`, `CIK`, `FILING_DATE`, `REPORT_ENDING_PERIOD`, `IS_REPORT_PERIOD_LT_12MONTH` |
| `REGISTRANT.TSV` | `ACCESSION_NUMBER`, `REGISTRANT_NAME`, `CIK`, `IS_FIRST_FILING`, `IS_LAST_FILING`, `COUNTRY`, `INVESTMENT_COMPANY_TYPE` |
| `TERMINATED_ORGANIZATION.TSV` | `ACCESSION_NUMBER`, `SERIES_ID`, `SERIES_NAME`, `TERMINATION_DATE` |
| `FUND_REPORTED_INFO.TSV` | `FUND_ID`, `ACCESSION_NUMBER`, `FUND_NAME`, `SERIES_ID`, `IS_FIRST_FILING`, `IS_ETF`, `IS_ETMF`, `IS_INDEX`, `IS_MULTI_INVERSE_INDEX` |
| `SHARES_OUTSTANDING.TSV` | `FUND_ID`, `CLASS_ID`, `CLASS_NAME`, `TICKER` |
| `SECURITY_EXCHANGE.TSV` | `FUND_ID`, `FUND_EXCHANGE`, `FUND_TICKER_SYMBOL` |

All other tables (including `ETF.TSV`) are never opened. All other columns
are never read or handed out by `Nport_io.table`. Only column *names* of
dropped columns are recorded in `roster.json` for verification.

## Frozen cross-check ETFs (no replacement)

1. **Exit fund:** Nuveen Global Net Zero Transition ETF (`NTZG`), Nushares ETF
   Trust, CIK `0001635073`, Series ID `S000076615`, Class ID `C000236604`
   (expected active at year-end 2023; liquidated October 22, 2024).
2. **Continuing fund:** Global X Robotics & Artificial Intelligence ETF
   (`BOTZ`), Global X Funds, CIK `0001432353`, Series ID `S000054693`, Class ID
   `C000171853` (expected active at year-end 2023 through 2025).

## Stop conditions

- Stop before bulk download unless `ncen_roster_test` (including forbidden
  canary isolation and protected-date refusal) passes.
- Stop immediately on HTTP error, unexpected table schema, protected date, or
  if the source omits exits / only lists current survivors.
- Stop after writing `roster.json`, `roster.tsv`, `crosscheck.tsv`, and
  `CHECKSUMS`. No prospectuses, rules, holdings, volume, or prices.
