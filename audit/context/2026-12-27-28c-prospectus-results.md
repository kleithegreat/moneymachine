# 28C · 24-fund 2024–25 prospectus/rule check: advance weights and auction execution absent

2026-12-27 20:46 UTC (15:46 EST). **HOLD / INCONCLUSIVE on free SEC filings alone.**
Executed under the [frozen scope](2026-12-27-28c-prospectus-scope.md) (`1d20c87a`), `$0`, strictly `< 2026-11-01`, with zero price/return/NAV/volume exposure.
Planner: Gemini 4 Neon (High). Execution & 2 rule-extraction subagents: Gemini 4 Helium (High).

## Retrieval and isolation

- **62 / 62** frozen `497K`/`485BPOS`/`497` filings downloaded from `www.sec.gov/Archives/edgar/` (all HTTP 200, $0, license tag `sec.terms/Archives/edgar@2026-10-26`; 0 retries, 0 embargo refusals).
- `mmforced blind-prospectus` isolated **62 / 62** files (`26,651` performance/price/NAV paragraphs stripped, `46,625` methodology/lifecycle paragraphs kept, `0` zero-kept files).
- **One isolator leak found and patched:** Subagent 1 flagged `EDIV` (`0001193125-24-019329.txt.isolated.txt`, `497K`, `2024-01-30`) containing `"Highest Quarterly Return: ...% (Q4, 2020)"` despite `leak_check=pass`. Added `highest quarterly`, `lowest quarterly`, `highest return`, `lowest return`, `best return`, and `worst return` to both `reject_cues` and `leak_check` in `subprojects/forced-etf/prospectus_blind.ml` with regression test coverage. No other leak tokens were found across all 62 isolated files.

## Exact coverage across all 24 drawn funds (`19 continuing`, `5 exited`)

Zero replacements. Every detail below comes strictly from the isolated filing text (`not_stated_in_filing` when omitted):

| Rule field | Stated | `not_stated_in_filing` | Key detail |
|---|---:|---:|---|
| `index_name` | 21 / 24 | 3 / 24 | Missing for `DBAW` (stub/wrong series), `POTX` (officer-removal 497), `DMDV` (10 kept paras) |
| `index_provider` | 20 / 24 | 4 / 24 | Also omitted for `FIDU` |
| `cadence` | 14 / 24 | 10 / 24 | Mix of quarterly, semi-annual, annual, and monthly dividend-cut checks |
| `effective_date_rule` | **5 / 24** | **19 / 24** | **3 of 5** (`SOXX`, `WBAT`, `ROKT`) cluster on the **3rd Friday**; `EDIV` = last trading day of Jul/Jan; `EZM` = 1st business day after recon |
| `reference_date_rule` | **5 / 24** | **19 / 24** | `SOXX`, `WBAT`, `EZM`, `EDIV`, `ROKT` only |
| `weighting_cap_buffer` | 18 / 24 | 6 / 24 | Only **1 / 24** (`BKSE`, ranks 511–720) states an explicit rank buffer |
| **`advance_weights_disclosed`** | **1 / 24** *(date only)* | **23 / 24** | **0 / 24 disclose full target weights** (`SOXX` names close of 1st Friday as quarterly announcement date only) |
| **`execution_timing`** | **5 / 24** | **19 / 24** | **0 / 24 commit to single-session closing-auction execution**; `EZM` explicitly states *"fund may take several business days to reflect adds/deletes"* |

## 2024–25 lifecycle and rule churn (no survivorship bias)

- **Liquidations (5 / 24 = 20.8%):** All 5 N-CEN exit flags matched filing evidence or status: `POTX` (`2024-02`, retrieved 497 was SAI officer supplement), `DMDV` (`2024-10`, closure `2024-10-18`), `LUXX` (`2024-11`, liquidation `2024-11-29`), `WBAT` (`2025-06`, liquidated `2025-06-30`), `WNDY` (`2025-08`, last Nasdaq trading `2025-08-22`).
- **Rule / index / identity changes among 19 continuing funds:**
  - `AIA`: switched underlying index `S&P Asia 50` → `S&P Asia 50 Capped Index` effective `2024-12-23` (adding `22.5%` / `4.5%` / `45%` quarterly caps).
  - `ERET`: shifted annual reconstitution month from **December** (`2024 497K`) to **September** (`2025 497K`).
  - `RNSC` → `FSGS`: renamed and re-tickered (`2025-07-30 485BPOS` exhibits; post-rename index methodology absent from umbrella body).
  - `DGRO`: `2025-12-05 497` added explicit forward-12m dividend-dollar weighting and `3%` company cap wording.
  - `FDLO`: `2025 497K` added explicit methodology summary (unclear whether disclosure expansion or rule change).

## Local custody and digests

`~/.local/state/moneymachine/28C-20261227-prospectus/` (outside Git):

| File | SHA-256 |
|---|---|
| `CHECKSUMS` | `93c2f262ca48ac26216076fbd23f744f837b6b5be72b604d45161b821bb74df9` |
| `draw.tsv` | `450735d9e2a1f567ef3c7ca3a6f0d83714c69d6c91f02279183f3bacd74c6c54` |
| `frozen_filings.tsv` | `74bf95557973afb4191a34d7207f16ea69a4bff8db694110dde6109615bb27de` |
| `receipts.tsv` | `b7c49a49f95dc1c4b55bb1b43ee2ff09610011d8cf750b1be079cc75e5752d88` |
| `rules_table.tsv` | `2e772097ab7deb1c148b5d8d932c70b282cbe2d4bd536dee81f404038b58f620` |
| `isolated/manifest.tsv` | `4f7d2171470b9456625c6f7b3c8717718ff1c25168cf38d488b8e12e23fc2a76` |

## Limitations and verdict

- **Umbrella-trust gaps:** EFTS matching missed fund-specific text for 3 filings (`DBAW`, `POTX`, and `2024 MLPX` hit trust-level supplements/wrong series), and `ROKT`'s 79,145-line multi-fund `497` was only partially scanned. Missing rules in `497K` summary prospectuses do **not** prove the universe is untradeable — they prove **SEC summary prospectuses alone cannot supply advance schedules, target weights, or auction execution commitments**.
- **Decision:** **HOLD 28C** (do not spend effort on historical volume feeds yet). Reopen 28C only if a free, dated vintage source of **index-provider rulebooks and advance weight announcements** is established for a subset of funds (plus resolving whether N-PORT bulk data supports sizing). Prioritize **28B** (broker odd-lot verification + frozen pre-cutoff historical price/completion screen) ahead of 28C.
