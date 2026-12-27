# H-1 source-only blocker diagnosis

**Source-only diagnostic — H-1 remains on HOLD, zero target/quote exposure, no threshold changes.**

- Timestamp: `2026-12-27 20:23:54 UTC` (`2026-12-27 15:23:54 EST`)
- Model: Gemini 4 Helium High (via Antigravity subagent)
- Frozen run inspected (read-only): `~/.local/state/moneymachine/h1/20261226-34d18e69-accepted-hold/`
- Code rev: `34d18e69a58af2c5dceebb9dc5d5a5d38b63c2a4` (`.#mmpods`, `hl-archive-h1-source-only`)
- Manifest logical digest: `51299dcc4fe8a2a74acc2ca5bde2dcbc1a048fd2ac98ef531c30fbb6f2f98573`
- Scope: Zero IBIT quotes read, zero target data requested, no pre-target record created, no parameters changed, no protected dates (`>= 2026-11-01`) accessed, no code/tests/status files modified.

---

## Executive summary

Both H-1 source-gate blockers are now diagnosed with exact evidence:

1. **Blocker 1 (`pair_same_oid = 318` / `77,575,106` checked matches): completely resolved as a benign schema mismatch.**
   Read-only streaming inspection of `hl-archive/fills_by_block/20260819/15.jsonl.zst` on `prodesk7` (both compressed and decompressed SHA-256 match `source.json` exactly) accounts for **318 / 318** discrepancies across four consecutive blocks spanning **22.3 seconds** (`2026-08-19 15:27:42–15:28:04 UTC`, `11:27:42–11:28:04 EDT`). **Every single pair (318/318)** is a Hyperliquid **backstop liquidation** (`liquidation.method == "backstop"` on both legs; 227 `Liquidated Isolated Short`, 91 `Liquidated Cross Short`; `same_user = 0/318`; `same_hash = 318/318`; one shared taker hash `4e63684d88`, notional `$24,108,730.90`). These are non-CLOB liquidation transfers, not corrupt fills, wash trades, or missing legs.
2. **Blocker 2 (`emptied_at_caliper = 144` / `182` unmatched S; `58/240` matched vs. `120` required): structural support/power mismatch, not a bug.**
   `manifest.txt` does **not** record `flow`, `ratio`, `mom`, or `vol_bin` for the 12,112 unmatched retained R candidates, so an exact pairwise/triple caliper ablation cannot be computed from `manifest.txt` alone. However, the recorded funnel and S-side/pair-side features establish why same-block matching fails:
   - Per S event reaching matching (`n = 239`), the same-block/same-vol-bin/non-overlapping pool averages only **`3.05` free R candidates** (median `2`).
   - Only **`75 / 729 = 10.29%`** of free candidates pass the joint caliper check (independent uniform draws over the observed `non_overlapping` counts predict **`61.1`** matches vs. **`58`** actual).
   - Among the `202` S events reaching the caliper step (`58` matched + `144` `emptied_at_caliper`), **`flow_usd` and `|momentum_u|` strongly separate matched from failed events** (`flow >= $15M`: **`0/25 = 0.0%`** matched; `|mom_u| >= 1.5`: **`11/77 = 14.3%`** matched vs. **`47/125 = 37.6%`** for `|mom_u| < 1.5`), whereas `ratio >= 50` barely differs (`11/40 = 27.5%` vs. `47/162 = 29.0%`).
   - Even within the `58` matched pairs, **`S_flow > R_flow` in `40/58` (69.0%)** pairs, showing persistent residual covariate imbalance even under the current tight calipers.

**Recommendation:** Keep **H-1 on HOLD** and do **not** alter `34d18e69` in place. Either formally park H-1 as inconclusive/under-supported at the source gate, or draft a **fresh pre-registered H-1b** (zero target exposure) that: (a) explicitly classifies `liquidation.method == "backstop"` transfers in the witness (and audits replay handling of `Liquidated *` fills), and (b) first emits R-candidate features in a source-only diagnostic run before locking a cross-day/era-matched control pool or decoupling the primary estimand (`net_s` / `s_minus_b0_b1_common`) from same-block `s_minus_r` matching.

---

## Verification cross-checks

All local figures were reproduced directly from `manifest.txt` and cross-checked against `report.json`:

| Check | Result |
|---|---|
| `match` S IDs equal `events/admitted` `cid` set | Exact match (`240/240`) |
| `b0` matched / earlier / later / unmatched | `237 / 98 / 139`, `emptied_at_overlap=2`, `s_unbinned=1` (matches `report.json`) |
| `b1` matched / earlier / later / unmatched | `235 / 88 / 147`, `emptied_at_overlap=4`, `s_unbinned=1` (matches `report.json`) |
| `r` matched / earlier / later / unmatched | `58 / 13 / 45`, `s_unbinned=1`, `cell=1`, `bin=21`, `reuse=0`, `overlap=15`, `caliper=144` (matches `report.json`) |
| Exact ET block bounds (`AM=[09:35,12:40)`, `PM=[12:40,15:45)`) vs. `in_cell` | **`0 / 239` mismatches** |
| `design/x` feature formulas (`log_flow_u = log(flow/3e6)`, `log_ratio_u = log(ratio/16)`) | max abs error `0.00e+00` across matched S |
| `prodesk7` `fills_by_block/20260819/15.jsonl.zst` compressed SHA-256 | `41dd61cd0fdb7ea8395e3a03692eafe0b393827e0c519ad094a286090255f4af` (matches `source.json`) |
| `prodesk7` `fills_by_block/20260819/15.jsonl.zst` decompressed SHA-256 | `827a76ebcfe061a2219035412838aa77aa0202145979b05877bfc06b62ba9a75` (matches `source.json`) |
| Total `pair_same_oid` found in `20260819/15.jsonl.zst` | **`318`** (equals global count in `report.json`) |

---

## Blocker 1: `pair_same_oid = 318` (witness hold)

### What `ibit_witness.ml` and `source.json` establish locally

In [`ibit_witness.ml`](../../subprojects/bitcoin-ibit/ibit_witness/ibit_witness.ml), `pair_fault` checks paired taker (`crossed = true`) and maker (`crossed = false`) legs sharing `(coin, time, tid)` in order: `Same_side`, `Price`, `Size`, `Block_differs`, `Same_oid`. Only after `pair_fault` returns `None` does `run` call `decode_dir`, which accepts only `"Open Long"`, `"Close Short"`, `"Open Short"`, `"Close Long"` and records everything else under `other_actions`.

A `pair_same_oid` discrepancy therefore proves both legs matched on:
- `(coin, time, tid)` key,
- opposite `side` (`B` vs. `A`),
- identical `px` and `sz`,
- identical `block_number` and `block_time`,
- **and** identical `oid`.

`report.json` reports **only** `pair_same_oid: 318` across `77,575,106` checked matches (`0` other discrepancy keys; `other_actions` has `Long > Short: 227148`, `Short > Long: 234265`, `Net Child Vaults: 86`, and **no** `Liquidated *` entries because all 318 were stopped at `pair_fault`).

`source.json` records `witness.match_digest = 1fea2dac57caa17661032f1e3cd76b7033ea91f18d2c6044a0a5a1b5c592d64f` and 5 examples (note: `source.json` reports **0-indexed** line numbers within the hour file):

| Example `tid` | `time` (ms) | `source.json` line (0-idx) | 1-idx line | `pos` |
|---|---:|---:|---:|---:|
| `1012801404469137` | `1787153267184` | `16155` | `16156` | `283` |
| `1015226889962899` | `1787153267184` | `16155` | `16156` | `119` |
| `1023246459891928` | `1787153267184` | `16155` | `16156` | `55` |
| `1030265946664309` | `1787153267184` | `16155` | `16156` | `85` |
| `1029933954264475` | `1787153284701` | `16358` | `16359` | `89` |

### Read-only streaming inspection on `prodesk7`

`prodesk7` was **reachable** via non-interactive `ssh -o BatchMode=yes -o ConnectTimeout=5`. Using an in-memory read-only split-tar header scan over `/home/kevin/terabox_upload/fills_by_block.tar.part_00{0..6}` piped directly to `zstd -dc` (no archive extraction, zero disk writes), we inspected `hl-archive/fills_by_block/20260819/15.jsonl.zst` (34,308,143 bytes compressed; 291,132,531 bytes decompressed; hashes match `source.json`).

**All 318 BTC `pair_same_oid` pairs across the entire 212-day archive** occur inside four blocks of this single hour, spanning 22.3 seconds:

| `line` (0-idx / 1-idx) | `block_number` | `block_time` (UTC) | `n_events` | BTC `same_oid` | `backstop` | BTC size | Notional (USD) |
|---|---|---|---:|---:|---:|---:|---:|
| `16095` / `16096` | `1115982066` | `2026-08-19T15:27:42.403838709Z` | 198 | 55 | 55 | 153.88519 | `$10,624,730.67` |
| `16155` / `16156` | `1115982136` | `2026-08-19T15:27:47.184920972Z` | 290 | 145 | 145 | 115.85552 | `$8,016,082.10` |
| `16297` / `16298` | `1115982314` | `2026-08-19T15:27:59.277897287Z` | 508 | 112 | 112 | 76.01908 | `$5,307,990.51` |
| `16358` / `16359` | `1115982390` | `2026-08-19T15:28:04.701560874Z` | 900 | 6 | 6 | 2.28516 | `$159,927.61` |
| **Total** | | **22.3 s span** | | **318** | **318** | **348.04495** | **`$24,108,730.90`** |

Common properties (anonymized; no raw wallet addresses recorded):
- **`liquidation.method == "backstop"`:** `318 / 318` (0 non-backstop pairs).
- **Directions:** `227` `Liquidated Isolated Short` + `91` `Liquidated Cross Short` (`crossed=true, side="A"` taking over `crossed=false, side="B"`).
- **Counterparty / hash structure:** `same_user = 0 / 318`; `same_hash = 318 / 318`; single taker hash (`sha256[:10] = 4e63684d88`) across all `318 / 318` pairs (consistent with Hyperliquid's backstop liquidator / vault).
- **Detailed check on lines `16155` (145 pairs) and `16358` (6 pairs):** `fee = "0.0"`, `twapId = null`, `cloid` absent on both legs, `145` distinct `oid`s on line `16155` and `6` distinct `oid`s on line `16358` (`max tids per oid = 1`), `146` distinct users on line `16155` and `7` on line `16358`, `0` `same_user` pairs with different `oid`.
- *(Note: the same hour also contained 4 `ETH` `same_oid` pairs, ignored by the BTC-only witness.)*

**Timing relative to H-1 events on `2026-08-19`:**
- Admitted S events on `2026-08-19` were `cid=2993` (AM, `14:06:26.683 UTC` / `10:06:26.683 EDT`) and `cid=3003` (PM, `17:29:56.745 UTC` / `13:29:56.745 EDT`) — both well outside `15:27:42–15:28:04 UTC` (`11:27:42–11:28:04 EDT`), and both were `emptied_at_caliper` for R matching.
- The nearest signals were `cid=2996` (`15:24:22.881 UTC` / `11:24:22.881 EDT`, 3.3 min before) and `cid=2997` (`15:42:52.158 UTC` / `11:42:52.158 EDT`, 14.8 min after). Shadow check `26842` (`15:28:25.956–15:28:36.447 UTC` / `11:28:25.956–11:28:36.447 EDT`, `up`, `R`) began 21 s after the last backstop block.

**Interpretation:** Even if `pair_fault` exempted `liquidation.method == "backstop"`, `ibit_witness.ml`'s `decode_dir` would still route these 318 transfers to `other_actions` rather than `matches`. The witness hold fired strictly because `pair_fault` checks `t.oid = m.oid` before checking `dir` / `liquidation`.

---

## Blocker 2: `emptied_at_caliper = 144` (support hold)

### Exact `manifest.txt` schema audit

`manifest.txt` contains 9 sections (`code`: 1, `inputs`: 9,993, `config`: 19, `calendar`: 695, `events`: 4,924, `policies`: 820, `matches`: 19,292, `exclusions`: 29,978, `design`: 1,326).

| Section / row tag | Count | Fields stored |
|---|---:|---|
| `events / signal` | 4,684 | `cid, date, decision_ms, u, sign, flow_usd, ratio, opp_prior_usd, e_b0, d, e_b1, opp_now_usd, imbalance` |
| `events / admitted` | 240 | `cid, date, block, offset_ms` |
| `matches / shadow` | 18,572 | `sid, u, d, sign, S\|R` (**6,402 S**, **12,170 R**) |
| `matches / match` | 720 | `sid (== cid), cmp, status, ..., in_cell, in_bin, unused, non_overlapping, within_calipers` |
| `design / x` | 297 | `s\|r, id, momentum_u, momentum_d, log_flow_u, asinh_flow_d, imbalance_flow_d, log_ratio_u, return_u_d, log_vol_u, delay_s, check_age_s` (**239 S** + **58 matched R**; `1` `x_missing`: `sid=4588`) |
| `design / pair` | 58 | `s_sid, r_sid, date, leverage, intercept_weight` |

**Answer on per-candidate caliper decomposition:** `manifest.txt` does **NOT** store `flow`, `ratio`, `mom`, or `vol_bin` for the **`12,112` unmatched retained R candidates** (12,170 total − 58 matched). Therefore, the exact pairwise and triple failure intersections of `within_factor_2 flow`, `within_factor_2 ratio`, and `|mom_s - mom_r| <= 1.0` across the `144` `emptied_at_caliper` events **cannot** be computed from `manifest.txt`.

### Shadow pool and funnel decomposition by era and block

Inside the 137 registered sessions' exact ET blocks (`AM = [09:35, 12:40)`, `PM = [12:40, 15:45)`):
- Shadow checks total **2,158 S** (`1,106` up, `1,052` down) and **3,966 R** (`1,965` up, `2,001` down).
- **`R_up` share** of `(S_up + R_up)` is `64.0%` overall (`fast AM`: 61.3%, `fast PM`: 63.1%, `slow AM`: 63.8%, `slow PM`: 68.5%).
- **`269 / 274` (98.2%)** session blocks contain at least one `R_up` candidate.

Yet for the `240` admitted S events (`239` with features; `sid=4588` is `s_unbinned`, `sid=2073` is `emptied_at_cell`):

| Group | S | Matched | Rate | `unb` | `cell` | `bin` | `ovl` | `cal` | Sum `in_cell → in_bin → unused → free → cal` | Candidate pass rate (`cal/free`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---:|
| **ALL** | 240 | 58 | **24.2%** | 1 | 1 | 21 | 15 | 144 | `1852 → 967 (52.2%) → 967 (100%) → 729 (75.4%) → 75` | **10.3%** |
| `fast` | 93 | 28 | **30.1%** | 0 | 1 | 11 | 4 | 49 | `726 → 375 (51.7%) → 375 (100%) → 284 (75.7%) → 36` | **12.7%** |
| `slow` | 147 | 30 | **20.4%** | 1 | 0 | 10 | 11 | 95 | `1126 → 592 (52.6%) → 592 (100%) → 445 (75.2%) → 39` | **8.8%** |
| `AM` | 130 | 39 | **30.0%** | 0 | 0 | 7 | 7 | 77 | `1229 → 668 (54.4%) → 668 (100%) → 506 (75.7%) → 53` | **10.5%** |
| `PM` | 110 | 19 | **17.3%** | 1 | 1 | 14 | 8 | 67 | `623 → 299 (48.0%) → 299 (100%) → 223 (74.6%) → 22` | **9.9%** |
| `fast AM` | 49 | 17 | 34.7% | 0 | 0 | 4 | 1 | 27 | `461 → 252 → 252 → 194 → 22` | 11.3% |
| `fast PM` | 44 | 11 | 25.0% | 0 | 1 | 7 | 3 | 22 | `265 → 123 → 123 → 90 → 14` | 15.6% |
| `slow AM` | 81 | 22 | 27.2% | 0 | 0 | 3 | 6 | 50 | `768 → 416 → 416 → 312 → 31` | 9.9% |
| `slow PM` | 66 | 8 | **12.1%** | 1 | 0 | 7 | 5 | 45 | `358 → 176 → 176 → 133 → 8` | **6.0%** |

Per-event funnel quantiles (`n = 239`):
- `in_cell`: min `0`, p25 `4`, median `7`, p75 `10`, p90 `13`, max `25`, mean **`7.75`** (`AM` mean `9.45`, `PM` mean `5.72`)
- `in_bin`: min `0`, p25 `2`, median `4`, p75 `6`, p90 `8`, max `14`, mean **`4.05`**
- `unused`: identical to `in_bin` (**zero reuse attrition**; max R reuse across the 58 pairs is `1`)
- `non_overlapping`: min `0`, p25 `1`, median `2`, p75 `5`, p90 `7`, max `12`, mean **`3.05`** (`AM` mean `3.89`, `PM` mean `2.05`)
- `within_calipers`: min `0`, p75 `0`, p90 `1`, max `4`, mean **`0.314`**

**Why two different mechanisms drive the AM→PM and fast→slow drops:**
- **AM → PM (`30.0% → 17.3%`):** driven by **47% fewer free candidates** (`2.05` vs. `3.89` per S), with nearly identical caliper pass rates (`9.9%` vs. `10.5%`).
- **Fast → Slow (`30.1% → 20.4%`):** candidate supply is unchanged (`in_cell` mean `7.81` vs. `7.71`; `free` mean `3.05` vs. `3.05`), but the **caliper pass rate drops from `12.7%` to `8.8%`** (and down to **`6.0%`** in `slow PM`). Consistent with that, slow-era S events have larger median flow (`$6.40M` vs. `$5.45M`) and larger median `|momentum_u|` (`1.197` vs. `0.901`).

**Small-pool probability check:**
Among the `202` S events with `non_overlapping >= 1`, a uniform per-candidate caliper pass rate `q = 75/729 = 10.29%` predicts **`61.1`** total matches (actual: **`58`**):
- `free = 1`: `4/45 = 8.9%` matched
- `free = 2`: `7/39 = 17.9%` matched
- `free = 3–5`: `25/77 = 32.5%` matched
- `free = 6–10`: `20/39 = 51.3%` matched
- `free >= 11`: `2/2 = 100.0%` matched

For the `144` `emptied_at_caliper` events specifically, `non_overlapping` has median `2`, mean `3.1` (`1`: `41` [28.5%], `2`: `32` [22.2%], `3–5`: `52` [36.1%], `6–10`: `19` [13.2%], `11+`: `0`).

**Monthly match rate:** `2026-04`: 10/36 (27.8%); `2026-05`: 10/35 (28.6%); `2026-06`: 12/37 (32.4%); `2026-07`: 4/27 (14.8%); `2026-08`: 7/30 (23.3%); `2026-09`: 6/35 (17.1%); `2026-10`: 9/40 (22.5%).

**Comparison to baselines (`b0`, `b1`) and matched-pair distance/timing:**
- `b0`: matched `237/240` (`98` earlier, `139` later), `|dt|` median `13.1 min`, `free` mean `655`.
- `b1`: matched `235/240` (`88` earlier, `147` later), `|dt|` median `18.2 min`, `free` mean `348`.
- `r`: matched `58/240` (`13` earlier, `45` later), `|dt|` median **`64.8 min`** (p25 `38.3`, p75 `110`, max `169 min`), distance median `0.893` (mean `1.23`, max `9.26`), `within_calipers` median `1` (max `4`).

*(Note on `earlier=13` vs. `later=45`: the 1-per-block first-S admission rule admits the earliest S in each block, biasing remaining block time toward later controls; `b0` and `b1` show the same `later > earlier` tilt.)*

### S-side asymmetry and residual imbalance in matched pairs

Comparing the `58` matched S events against the `144` `emptied_at_caliper` S events (the `202` S events that reached the caliper step):

| Feature / threshold | Matched S (`n=58`) | `emptied_at_caliper` S (`n=144`) | Match rate given reaching calipers |
|---|---:|---:|---:|
| `flow_usd` median / mean / max | `$5.23M` / `$6.02M` / `$14.7M` | `$6.82M` / `$8.65M` / `$32.2M` | — |
| `flow_usd >= $6M` | `20/58` (34.5%) | `79/144` (54.9%) | `20/99` (**20.2%**) vs. `38/103` (**36.9%**) |
| `flow_usd >= $10M` | `6/58` (10.3%) | `41/144` (28.5%) | `6/47` (**12.8%**) vs. `52/155` (**33.5%**) |
| `flow_usd >= $15M` | `0/58` (0.0%) | `25/144` (17.4%) | `0/25` (**0.0%**) vs. `58/177` (**32.8%**) |
| `ratio` median / mean | `29.6` / `68.6` | `24.2` / `68.1` | — |
| `ratio >= 50` | `11/58` (19.0%) | `29/144` (20.1%) | `11/40` (**27.5%**) vs. `47/162` (**29.0%**) |
| `momentum_u` median / IQR | `0.822` (`0.427–1.26`) | `1.13` (`0.0004–2.00`) | — |
| `|momentum_u| >= 1.5` | `11/58` (19.0%) | `66/144` (45.8%) | `11/77` (**14.3%**) vs. `47/125` (**37.6%**) |
| `|momentum_u| >= 2.0` | `4/58` (6.9%) | `38/144` (26.4%) | `4/42` (**9.5%**) vs. `54/160` (**33.8%**) |
| `momentum_u < 0` | `7/58` (12.1%) | `36/144` (25.0%) | `7/43` (**16.3%**) vs. `51/159` (**32.1%**) |

Within the **`58` matched `(S, R)` pairs**, caliper saturation is roughly symmetric across all three rules (fraction exceeding 80% of caliper width: `log_flow_u` **`7/58`**, `log_ratio_u` **`8/58`**, `momentum_u` **`9/58`**), **but directional balance is skewed**:
- **`S_flow > R_flow` in `40/58` (69.0%)** pairs (`S` median `$5.27M` vs. `R` median `$4.47M`; mean `log_flow_u(S) - log_flow_u(R) = +0.122`).
- **`S_ratio > R_ratio` in only `20/58` (34.5%)** pairs (`S` median `30.1` vs. `R` median `31.4`; mean `log_ratio_u(S) - log_ratio_u(R) = -0.089`). Together with higher flow, this implies **`S` had larger implied `opp_prior = flow / ratio` than `R` in `39/58` (67.2%)** matched pairs (median `$188K` vs. `$131K`).
- **`S_mom > R_mom` in `29/58` (50.0%)** pairs (median difference `+0.0024`), indicating centering among matches even though extreme/negative `momentum_u` S events rarely find twins.

*(Caveat: because the 12,112 unmatched R candidates lack recorded features in `manifest.txt`, the table above is S-side conditional evidence rather than a direct ablation of R candidates.)*

---

## Remaining unknowns

1. **Exact caliper ablation over the 12,112 unmatched R candidates:** Not recoverable from `manifest.txt`; requires either a source-only manifest extension logging `(flow, ratio, mom, vol_bin)` for all retained R candidates or a targeted read-only replay.
2. **Replay behavior on `Liquidated *` fills:** `hl_flow_shock` has no `decode_dir`/`Liquidated` branch; verify explicitly in any H-1b code audit whether `Liquidated *` fills should be excluded from flow/volume windows or treated as ordinary trades.
3. **Other coins:** Only BTC was audited by H-1; `20260819/15.jsonl.zst` also showed `4` ETH `pair_same_oid` pairs (likely the same backstop mechanism, uninspected).

---

## Recommendation: H-1b vs. formal parking

**Do not modify `34d18e69` or lower H-1's `50%` / `75`-pair gates after seeing these counts.** Zero target data has been exposed, so H-1's failure is strictly **inconclusive / under-supported at the source gate**, not evidence against an IBIT relationship.

- **Option A — New pre-registered H-1b (recommended *only* if the study remains a priority):**
  1. **Fix Blocker 1 cleanly** in the witness by explicitly classifying `liquidation.method == "backstop"` transfers under a dedicated audited counter (still requiring zero unexplained discrepancies) and documenting replay's treatment of `Liquidated *` fills.
  2. **First emit R-candidate features** in a source-only diagnostic run (zero target exposure) to measure exact single-caliper and pairwise failure rates among the `12,112` unmatched R candidates.
  3. **Re-register the matching/support design honestly before touching quotes:** the same-block pool (`mean 3.05` free candidates) cannot reach `120/240` at `q ≈ 10.3%` without either **(i) pooling R candidates across days within the same era/block/vol-bin** (e.g., rolling or full-era pool with block-time matching, keeping tight calipers so balance improves instead of degrading — note that loosening calipers alone risks worsening the `40/58` flow imbalance), or **(ii) decoupling primary gating** so `net_s` / `s_minus_b0_b1_common` (already `235/240 = 97.9%` on 134 dates / 29 weeks) carries the primary test and `s_minus_r` is reported as a secondary covariate-matched diagnostic with its actual achievable support.
- **Option B — Formally park H-1** if the team prefers to allocate compute/attention to higher-yield studies rather than running another source-only replay and pre-registration cycle for BTC/IBIT.
