# Wave 16-C · Hyperliquid BTC order-flow toxicity → `IBIT` / Coinbase CDE `BIP`: $0 pre-window feasibility and cadence audit

- **Timestamp:** `2026-12-15 15:57 UTC` (`2026-12-15 10:57 EST`)
- **Base revision:** `2bd0e498`; branch `worktree-w16-hl-ibit-bip`
- **Agent:** Claude Opus 5.5 (high, claude)
- **Lead:** Astra Run 4 Top `$0` Lead #1 (`audit/context/2026-12-15-astra-run4-free-data.md`, on `main` at `f39c612a`).
- **Policy:** `$0` budget; flag-not-kill on terms (every terms, data-rights and US-access point is in section 7 for the
  human; nothing below is ruled out on terms alone).
- **Nothing here is judged.** No `IBIT` or `BIP` price, return or quote was read. Shock counts are cadence only.

## 0. Embargo record

- **Opened:** only files under date-named paths before `20261101`: `data/hl-archive/fills_by_block/<day>/<h>.jsonl.zst`
  and `data/hl-archive/raw/<day>/<h>/BTC.lz4` for 2026-04-03 to 2026-10-31, `data/hl-archive/missing.tsv` (BTC rows
  with dates before `20261101`), `data/live/polls-20261019..29.jsonl` (first lines and per-kind counts), and
  `data/databento/manifest.jsonl` (rows filtered on `fetched` and request `end` before the window; none was excluded).
- **Seen by name only, not opened:** `data/hl-archive/fetch-2026-11-11*.log`,
  `node_fills_by_block-sizes-2026-11-16.json`, `data/live/recorder.*`, `record.*`, `restart.log`.
- **Parser guard result:** every line of every opened file passed through `Hl_flow_shock.parse_line`, which drops a
  whole line if any stamp in it (receipt, block time, exchange time, any fill of any coin) is at or after
  `2026-11-01T00:00:00Z` (sub-millisecond fractions round up). **0 of 39,685,399 parsed lines were embargoed**,
  including the 2026-10-31 hour-23 files; the downloader had already dropped stamps from 2026-11-01
  (`audit/decisions.md`, 2026-11-16 08:33 UTC (03:33 EST)).
- **Not read:** `data/holdout/`, `~/embargo/`, any cluster recording (`data/ws/` does not exist on this PC; `mmrec`
  recordings on the mirror are out of this scope), and no web page or API returning prices.
- **Correction made during the work:** a unit test first reused the Astra report's 2026-12-15 `BIP` book quote,
  which lies in the forward window. It was replaced with synthetic values before commit.

## 1. Machinery (`pods/ocaml/hl_flow_shock.{ml,mli}`, `hl_flow_shock_test.ml`)

- **Streaming parsers for three schemas**, one line at a time, `Result`-typed rejects (`Embargoed`, `Malformed`,
  `Ignored`):
  - `mmrec` lines `{"recv","conn","msg"}` with `trades` and `l2Book` frames (receipt = our `recv`);
  - archive books `{"time","ver_num","raw":{"channel":"l2Book","data"}}` (receipt = the archiver's local `time`);
  - `node_fills_by_block` lines (receipt = the node's `local_time`). Only the `crossed = true` fill of each match is
    kept, so its `side` is the aggressor and a `tid` appears once.
- **Detector** (`step` per record in known order, constant memory per window). Known time is
  `max(event, receipt) + lag`; a missing receipt is never known; out-of-order records are dropped and counted. The
  decision rule:
  1. Trigger when the signed aggressive USD over the last 60 s (known-time window) is ≥ `min_usd`, and
     `|flow| / prior opposing top-5 USD depth` is ≥ `ratio_min`. The prior depth is the book known by `t − 60 s`, at
     most `stale_ms` old.
  2. Confirm on the first book known ≥ `refill_ms` after the trigger. That book must be fresh, opposing depth must be
     below `refill_frac × prior` (failed refill), and the imbalance must be aligned at ≥ `imbalance_min`.
  3. A confirmed shock is stamped at that book's known time, followed by a cooldown of `cooldown_ms` (15 min).
- **Sessions:** US Eastern DST rule; `Rth_equity` (09:30–16:00 ET, NYSE 2026 closures); `Weekly_24_5` (Sun 18:00 to
  Fri 17:00 ET, daily 17:00–18:00 break); `Always` (24x7). Cadence reports zero-count sessions and three `N_eff`
  bounds (independent, Astra ÷1.5, one per session).
- **Paired evaluator:** strict receipt-time causality on target quotes (event ≤ t and known by t; exit known by
  exit + settle). Entry happens at decision + latency, at the ask (or the bid when short), with exit 12 min later
  inside the same session. Long-only (`IBIT`) or long-short (`BIP`). Explicit spread, per-side bp fee, slippage and
  fixed USD per contract. Own-momentum baseline on the same opportunities, day-cluster SE, `N_eff = sd²/SE²` (at
  most N), and `MDE = 2.80·sd/√N_eff`. Verdicts keep failure types apart: `Machinery_failure` (coverage < 95%),
  `Inconclusive_insufficient_n`, `Kill_no_signal`, `Kill_cost_floor`, `Kill_baseline`,
  `Inconclusive_underpowered`, `Survives_to_review`.
- **Tests (79 checks, synthetic only):**
  - calendar, DST edges, ISO rounding to the embargo;
  - each schema, with line-wide embargo rejection (including another coin's fill), dedupe, tallies, and no leak
    past the embargo;
  - detector: planted buy and sell sweeps, refill, misalignment, thresholds, warm-up, cooldown, injected lag,
    future-mutation invariance, a late prior book, out-of-order input and bad books;
  - sessions and cadence;
  - evaluator: every verdict, coverage failure, long-only/long-short, session edges, overlap, late or missing
    receipts, stale quotes, bar quotes known only after their delay, and cost floors.

## 2. $0 pre-window data inventory

| Source | Pre-window coverage | Content | Usable for this lead? |
|---|---|---|---|
| `data/hl-archive/fills_by_block/` | **212 days, 2026-04-03 → 2026-10-31, 24/24 hours every day** | All fills of 17 coins. **78,036,923 BTC taker trades** (median 339k/day, range 86k–1.21M). Receipt − event p50 133–225 ms, p99 179 ms–4.8 s by day. 0 malformed, 0 duplicate `tid`s. | **Yes**: complete aggressive-flow history. |
| `data/hl-archive/raw/<day>/<h>/BTC.lz4` (l2Book, 20 levels) | 205 days. **200 complete.** Missing: 2026-07-08 and 07-12…07-17 (all hours), 07-11 (11 hours), single hours on 08-24, 09-04, 09-13, 09-17 (`missing.tsv`: `NotListed`). | **13,621,950 BTC snapshots.** **Cadence regime change on 2026-06-16:** 0.56 s (Apr–May, about 155k/day) → 1.0 s (June average) → **about 5.4 s from 2026-06-16** (12k–16k/day, July 7.2 s). Receipt − event p99 about 4.1 s in the fast era. | **Fast era only (74 days) supports a 5 s refill test.** The slow era needs a ≥10 s refill wait and 6 s staleness. |
| `data/live/polls-2026-10-19..29.jsonl` | 11 days | REST polls: `l2` about every 30 s, `funding`, `bar`; 11 coins incl. BTC. **No trades.** | No (no flow, 30 s books). |
| `data/databento/` | `GLBX.MDP3` `definition`, `statistics`, `ohlcv-1d`: 36 CME macro futures roots | No BTC, MBT, IBIT or equities. | No. |
| `mmrec` cluster recordings (`data/ws/` on the cluster) | Not on this PC; not inspected | `trades`, `l2Book`, `l2Book-fast` (5 levels at 0.55 s) | Future source. The `side` = aggressor reading should be cross-checked against archive `crossed` on overlapping `tid`s (open). |
| `IBIT` intraday history | **None in the repository** | — | See section 5. |
| `BIP` book or trade history | **None in the repository** | — | See section 6. |

## 3. Shock cadence (Hyperliquid BTC, pre-window)

Each day ran independently through the committed library (scratch driver outside Git: `drive.ml` sha256 prefix
`84ae6789`, `summ.ml` `ff7e08cf`; per-day JSON kept in the job scratch, not committed). The first 60 s of each UTC day
are warm-up. Cooldown is 15 min throughout, so **the hard cap is 26 shocks per RTH session and 96 per day**.

**Finding 1 — shocks as first specified are not rare: they saturate the cooldown.** With Astra's shape and the module
defaults (ratio ≥ 1, ≥ $250k, 2 s stale, 5 s refill), the fast era gives **22.1 shocks per RTH session (cap 26;
variance 2.4)** and 71 per day. Sixty seconds of BTC aggressive flow routinely exceeds top-5 opposing depth (median
ratio 2.3). The trigger must be frozen far stricter, by target frequency, before any target data is seen.

**Finding 2 — the slow-era book cadence starves a 2 s / 5 s design.** After 2026-06-16, with 2 s staleness, 97% of
candidates end as `no_check_book`. That is a measurement artefact, not evidence about flow.

Cadence for two frozen-for-audit configurations. Config **C**: ratio ≥ 4, ≥ $1M, stale 6 s, refill 10 s. Config **D**:
ratio ≥ 16, ≥ $3M, stale 6 s, refill 10 s. Both are comparable across eras.

| | Fast era (04-03 → 06-15) | Slow era (06-16 → 10-31) | **Total** |
|---|---|---|---|
| Complete UTC days / RTH sessions / 24-5 trade dates | 74 / 50 / 51 | 126 / 90 / 85 | **200 / 140 / ≈136** |
| **C**, 24x7 shocks (per day) | 3,898 (52.7) | 5,573 (44.2) | **9,471 (47.4/day)** |
| **C**, RTH all signs (per session) | 935 (18.7) | 1,536 (17.1) | **2,471 (17.6)** |
| **C**, RTH buy, 12 min exit by 16:00 (`IBIT`) | 472 (9.4) | 727 (8.1) | **1,199 (8.6)** |
| **D**, 24x7 shocks (per day) | 2,077 (28.1) | 2,507 (19.9) | **4,584 (22.9/day)** |
| **D**, 24/5 shocks (per trade date) | 1,617 (31.7) | 1,992 (23.4) | **3,609 (≈26.5)** |
| **D**, RTH all signs (per session) | 582 (11.6) | 837 (9.3) | **1,419 (10.1)** |
| **D**, RTH buy, exit by close (`IBIT`) | 287 (5.7) | 420 (4.7) | **707 (5.1)**; sessions with ≥1: 137/140 |

Fast-era sensitivity (2 s stale, 5 s refill; RTH buy-tradable per session):

| Trigger | Per session |
|---|---|
| ratio ≥ 1, $250k | 11.7 |
| ratio ≥ 8, $1M | 7.7 |
| ratio ≥ 16, $1M | 7.0 |
| ratio ≥ 16, $3M | 4.8 |
| ratio ≥ 32, $3M | 4.0 |

Buys and sells are balanced in every configuration (for example D over all 212 days: 2,394 buy vs 2,292 sell).

**Detector reject mix (fast era, defaults):** of 51,221 candidates, 20,344 refilled, 1,063 were not aligned and
24,545 had no fresh check book within the wait. The archiver's receipt lag has bursts (p99 about 4.1 s), so even
the fast era loses about half of its checks to staleness. Its book stamps are the archiver's receipts, not ours, so
our own latency is an unmodelled stress to add (`lag_ms`).

## 4. `N` and `N_eff` (planning only; σ = 40 bp paired SD, Astra's assumption, `[UNVERIFIED]`)

| Use | N (shocks) | N_eff: independent / Astra ÷1.5 / one per session | MDE (bp) at those N_eff |
|---|---|---|---|
| `IBIT` long-only, config D, 140 sessions | 707 | 707 / 471 / 137 | 4.2 / 5.2 / 9.6 |
| `IBIT` long-only, config C | 1,199 | 1,199 / 799 / 140 | 3.2 / 4.0 / 9.5 |
| `IBIT`, fast era only (5 s refill design, D-like ratio ≥ 16, $3M) | 242 | 242 / 161 / 50 | 7.2 / 8.8 / 15.8 |
| `BIP` long-short 24x7, config D, 200 days | 4,584 | 4,584 / 3,056 / 200 | 1.7 / 2.0 / 7.9 |

The truth is between the last two columns until within-session dependence of the paired outcome is measured. The
evaluator computes it (`n_eff = sd²/SE²_cluster`). Astra Run 4 assumed 50 for `IBIT` and 288 for `BIP` over 90 days.
The HL side supports more than that. **The binding constraints are the target data (sections 5–6) and costs, not
signal cadence.**

## 5. `IBIT` at $0: pre-window intraday history and spread floor

- **The only $0 source of pre-window intraday `IBIT` quotes and trades found is the Alpaca free (Basic) plan's
  historical API.** Historical SIP bars, trades and quotes are queryable once ≥15 min old; real-time is IEX only
  ([Alpaca market data docs](https://docs.alpaca.markets/docs/about-market-data-api),
  [FAQ](https://docs.alpaca.markets/us/docs/market-data-faq)). It needs a free account and API keys. None are in the
  repository and none were used. Minute-bar depth back to `IBIT`'s January 2024 listing is `[UNVERIFIED]`.
- **Yahoo-style chart endpoints are an embargo hazard, not a source.** Their 1-minute history reaches back only weeks,
  which today means only forward-window rows. Default range queries return forward-window data. Daily bars (Yahoo,
  Stooq, Nasdaq.com) cannot test a 12-minute horizon.
- **Spread floor, `[UNVERIFIED]`.** No `IBIT` quote was read. HL BTC printed about $66.6k on 2026-04-03 and about
  $82.8k on 2026-10-19 in the inspected files. At an assumed ≈0.00057 BTC per share, `IBIT` would be ≈$38–47, so one
  cent is **≈2.1–2.6 bp**. With Astra's E-key slippage (2 bp per leg) and ≈0.24 bp sell-side regulatory fees, the
  round-trip floor is **≈6.4–6.9 bp**. It is ≈2.4–2.9 bp only if fills at the touch with no slippage are
  achievable. Astra's illustrative 8.24 bp assumed a 2-cent spread on a $50 share.
- **Consequence:** a pre-window paired `IBIT` test is possible at $0 **only** if the human approves a free Alpaca
  account for historical SIP pulls dated before 2026-11-01. Otherwise the only route is prospective capture, and
  data collected from 2026-11-01 sits in the protected forward window until it is released.

## 6. `BIP` (Coinbase Derivatives nano BTC perp-style future): fee and spread floor

- **Contract:** 0.01 BTC; tick $5 index points = **$0.05 per contract**
  ([Coinbase contract specifications](https://help.coinbase.com/derivatives/perpetual-style-futures/contract-specifications)).
  Listed 2025-07-21, so a pre-window overlap exists in principle.
- **Hours: 24x7 with a one-hour Friday 17:00–18:00 ET maintenance window** (same page). A CFTC filing excerpt lists a
  different weekly schedule, unreconciled. **This is not 24/5.** The module offers `Always` (24x7) and `Weekly_24_5`.
  The Friday-hour session variant is not implemented yet, and the Phase 2 spec should name one.
- **Spread floor:** one tick at $66.6k–$82.8k BTC = **0.60–0.75 bp**. This is the only sense in which "~1–2 bp" holds.
- **All-in retail cost floor (round trip, one-tick spread, notional $666–$828):**
  - via IBKR at $0.31 per side (Astra-cited
    [IBKR schedule](https://www.interactivebrokers.com/en/accounts/fees/Coinbase.php), `[UNVERIFIED]` here):
    **≈8.1–10.1 bp**;
  - via Coinbase Financial Markets (Intro tier 0.10% taker + $0.15 per contract per side; Gate 1,
    `audit/context/2026-12-15-coinbase-cde-gate1.md`): **≈24–25 bp**.
  - **The brief's "~1–2 bp" premise is false for retail all-in cost:** at nano size, fixed per-contract fees
    dominate. Funding carry is extra and its interval is unverified (Gate 1).
- **Pre-window `BIP` market data at $0: none in hand.** Public Advanced Trade candle and book endpoints are
  technically unauthenticated, but see section 7, item 5.

## 7. Terms, data-rights and US-access caveats (flagged for human review; nothing killed)

1. **Hyperliquid archive reuse.** The `s3://hl-mainnet-node-data` certificate (`venue/sources.toml`, advisor
   2026-11-16) is scoped "for study 2's 17 coins … 2026-04-03 to 2026-10-31, **for research replay**". The book bucket
   rests on the operator decision of 2026-10-26. **Using both for this new lead is a new purpose.** Please confirm it
   is covered. The documentation states no licence either way.
2. **Hyperliquid terms.** They prohibit US persons from the hosted interface and prohibit evasion. This lead uses HL
   **as data only** (no HL execution). Whether systematic data use and storage of the live WebSocket (`mmrec`) is
   permitted is `[UNVERIFIED]`.
3. **Alpaca free plan.** It needs an account, acceptance of the market-data agreement, and nonprofessional or entity
   classification. Storage, redistribution and research-use limits for historical SIP are `[UNVERIFIED]`. IEX-only
   real-time covers ≈4–5% of volume (Astra Run 4).
4. **Yahoo, Stooq and Nasdaq.com.** Automated access and commercial-use restrictions apply, plus the embargo hazard in
   section 5.
5. **Coinbase CDP Terms §9.** They "strictly" prohibit recording API data by automated programs (Gate 1: **BLOCK**,
   flagged not killed). Market Data Terms §3.5 restrict algorithmic or AI development use (Astra Run 4). Any `BIP` book
   capture, even from public endpoints, needs the human's decision.
6. **`BIP` execution access.** It needs a CFM futures account, or IBKR with Coinbase Derivatives permissions and API
   market-data entitlement. CDE is a CFTC-regulated DCM, so US access is expected, but account approval is the
   human's call.
7. **IBKR data.** Complimentary streaming is nonconsolidated, and regulatory snapshots can be billed (Astra Run 4).

## 8. Recommendation for GPT-6.3 Astra Session #4 (offline Phase 2 specification)

**Ready for an offline Phase 2 specification: yes, with these items frozen in the spec.** It is not ready for a
judged test: no target data is in hand.

- **What is ready:** the HL side is complete, dense and embargo-clean for 212 days. 140 RTH sessions are fully
  covered. Cadence is 5–9 `IBIT`-tradable buy shocks per session even under strict triggers, and the machinery
  (parsers, causal detector, session windows, paired evaluator with cost-floor and `N_eff` kill verdicts) passes
  79 synthetic checks inside the `pod-experiments` Nix check.
- **Items the spec must freeze before any target data:**
  1. A trigger chosen by target frequency, for example ≤2 per RTH session. The current shape saturates the 15-min
     cooldown.
  2. Era handling: either a 5 s refill design on the fast era only (≈50 sessions, N_eff ≈ 50–160: underpowered), or
     a ≥10 s refill with 6 s staleness across all 200 days.
  3. The session model for `BIP` (24x7 with the Friday hour).
  4. Latency stresses (0.5, 2 and 5 s, on top of the archiver's own receipt lag).
  5. The baseline, cost model and coverage bar.
- **Blockers for Phase 3 (human):** a free Alpaca account for pre-window historical SIP `IBIT` quotes (section 7,
  item 3); reuse of the HL archive for this lead (item 1); any `BIP` capture under CDP §9 (item 5).
- **Economic prior, not a verdict:** a 12-min `IBIT` edge must beat ≈6.4–6.9 bp. A `BIP` edge must beat ≈8–10 bp via
  IBKR or ≈24 bp via CFM. With planning MDEs of 4–10 bp (`IBIT`) the test can see an edge at the cost floor only if
  within-session dependence is mild.

## 9. Checks and remaining uncertainty

- `nix build --builders '' --cores 1 --max-jobs 1 --no-link .#checks.x86_64-linux.pod-experiments`: pass (rerun
  after the final edits; see the commit). `nix run --builders '' .#guard -- check`: see the commit.
- Open:
  - `mmrec` `trades.side` = aggressor is assumed, not yet cross-checked against archive `crossed`;
  - IBIT's BTC-per-share and therefore its price are `[UNVERIFIED]`;
  - Alpaca free minute-bar depth is `[UNVERIFIED]`;
  - BIP hours conflict between the help page and the CFTC filing;
  - the IBKR fee is `[UNVERIFIED]` here;
  - per-day independent runs miss shocks in the first minute after UTC midnight (irrelevant to RTH);
  - HL book receipt stamps are the archiver's, not ours.
