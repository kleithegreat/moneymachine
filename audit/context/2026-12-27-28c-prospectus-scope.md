# 28C · 24-fund 2024–25 prospectus and rule check (frozen scope)

2026-12-27 20:40 UTC (15:40 EST). Pre-retrieval freeze after Kevin approved
"commit as you go, i approve any of your suggestions".
**$0, strictly `< 2026-11-01`, isolated via `mmforced blind-prospectus` (zero performance/price/NAV exposure).**

## Survivor-free deterministic pool and draw

From `~/.local/state/moneymachine/28C-20261227-roster/out_v2/roster.tsv`:

- Total year-end 2023 ETF roster rows: **3,133**
- `availability_bucket` in `{known_by_as_of, period_ended_2023_filed_later}`: **3,114**
- `is_index == "Y"` and `is_multi_inverse != "Y"`: **1,728**
- Pre-registered equity/rules-based name filter (excluding bond, treasury,
  fixed income, municipal, muni, corporate, high yield, credit, aggregate,
  floating rate, tips, inflation, cash, money market, short-term, ultrashort,
  commodity, gold, silver, bitcoin, currency, preferred, convertible, senior
  loan, mortgage, mbs, clo, target date, ibonds, bulletshares, total stock,
  500 index, russell 1000, russell 3000, msci eafe, msci emerging, msci acwi,
  total international): **1,258 series** (`89` unique CIKs; `1,036`
  continuing, `106` terminated 2024–25, `67` missing subsequent filing, `44`
  terminated `<= 2023`, `5` terminated post-2025). **All exits retained.**
- Sorted uniformly by `SHA-256(seed + ":" + series_id)` with fresh OS seed
  `b2c9283e5cf9ac3213157ac6452098cc96e954719e66f392b6afc8dcd97d3bd6`.
- First **24 distinct `SERIES_ID`s** (`16` unique CIKs): **19 continuing**,
  **5 terminated in 2024–25** (`WBAT` 2025-06, `LUXX` 2024-11, `POTX` 2024-02,
  `WNDY` 2025-08, `DMDV` 2024-10).

## Drawn funds (no replacement)

| # | `series_id` | CIK | Ticker(s) | 2024–25 status | Exit month | Fund name |
|---:|---|---|---|---|---|---|
| 1 | `S000045648` | `0001100663` | `DGRO` | continuing | — | iShares Core Dividend Growth ETF |
| 2 | `S000004354` | `0001100663` | `SOXX` | continuing | — | iShares Semiconductor ETF |
| 3 | `S000072191` | `0001350487` | `WBAT` | terminated | `2025-06` | WisdomTree Battery Value Chain and Innovation Fund |
| 4 | `S000015506` | `0001350487` | `EZM` | continuing | — | WisdomTree U.S. MidCap Fund |
| 5 | `S000067262` | `0001493580` | `BKSE` | continuing | — | BNY Mellon US Small Cap Core Equity ETF |
| 6 | `S000015169` | `0001329377` | `QCLN` | continuing | — | First Trust NASDAQ Clean Edge Green Energy Index Fund |
| 7 | `S000054751` | `0000945908` | `FDLO` | continuing | — | Fidelity Low Volatility Factor ETF |
| 8 | `S000031174` | `0001168164` | `EDIV` | continuing | — | SPDR S&P Emerging Markets Dividend ETF |
| 9 | `S000080402` | `0001683471` | `LUXX` | terminated | `2024-11` | Roundhill S&P Global Luxury ETF |
| 10 | `S000042576` | `0000945908` | `FIDU` | continuing | — | Fidelity MSCI Industrials Index ETF |
| 11 | `S000043730` | `0001503123` | `DBAW` | continuing | — | Xtrackers MSCI All World ex US Hedged Equity ETF |
| 12 | `S000066218` | `0001432353` | `POTX` | terminated | `2024-02` | Global X Cannabis ETF |
| 13 | `S000040076` | `0001432353` | `MLPX` | continuing | — | Global X MLP & Energy Infrastructure ETF |
| 14 | `S000063361` | `0001064642` | `ROKT` | continuing | — | SPDR S&P Kensho Final Frontiers ETF |
| 15 | `S000058339` | `0001329377` | `EDOW` | continuing | — | First Trust Dow 30 Equal Weight ETF |
| 16 | `S000059509` | `0001655589` | `FLCA` | continuing | — | Franklin FTSE Canada ETF |
| 17 | `S000004246` | `0000930667` | `EWA` | continuing | — | iShares MSCI Australia ETF |
| 18 | `S000003033` | `0001209466` | `IGPT,PSJ` | continuing | — | Invesco Dynamic Software ETF |
| 19 | `S000077112` | `0001100663` | `ERET` | continuing | — | iShares Environmentally Aware Real Estate ETF |
| 20 | `S000017697` | `0001383496` | `FXG` | continuing | — | First Trust Consumer Staples AlphaDEX Fund |
| 21 | `S000017778` | `0001100663` | `AIA` | continuing | — | iShares Asia 50 ETF |
| 22 | `S000072700` | `0001432353` | `WNDY` | terminated | `2025-08` | Global X Wind Energy ETF |
| 23 | `S000063481` | `0001540305` | `DMDV` | terminated | `2024-10` | AAM S&P Developed Markets High Dividend Value ETF |
| 24 | `S000058148` | `0001552740` | `FSGS,RNSC` | continuing | — | Small Cap US Equity Select ETF |

## Retrieval cap and isolation

- Filing list frozen in `~/.local/state/moneymachine/28C-20261227-prospectus/frozen_filings.tsv`
  (SHA-256 `74bf95557973afb4191a34d7207f16ea69a4bff8db694110dde6109615bb27de`,
  **62 unique SEC filings**, `<= 72` cap, all `2024-01-01`..`2025-12-31`,
  `497K`/`485BPOS`/`497`, located via SEC EFTS JSON API matching exact CIK and
  ticker).
- Serial identified HTTPS GETs to `www.sec.gov/Archives/edgar/`, `>= 0.55 s`
  spacing, no retries, stop on any HTTP 403/429/5xx or unexpected response.
  License tag: `sec.terms/Archives/edgar@2026-10-26`.
- Every raw filing passes offline through `mmforced blind-prospectus` (hard
  embargo `< 2026-11-01`, strips binary/script/style, rejects all
  performance/return/NAV/price/fee/turnover/dollar paragraphs, enforces
  built-in `leak_check`). Reviewers read **only** isolated `.isolated.txt`
  outputs — never raw filings.
