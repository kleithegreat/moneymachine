# Current handoff · 2026-12-15

**Waves 12–16 and Astra Runs 1–4 landed through `4fce6375` on `origin/main`.** The four additional Astra sessions are complete. No live edge has been confirmed. The next research decision is whether to authorize the Hyperliquid study. The next desktop check is the six-shard Kernel2 replay.

Start with the [coordinator notes](coordinator.md) and [research agenda](research/agenda.md). The priority is a **real, US-executable live trading edge**. Use Opus 5.5 or Gemini 4 Neon for verification and OCaml engineering; reserve Astra for mechanism search and impossibility bounds.

## Where to resume

0. **Priority #1 — Live-edge frontier ([Astra live-edge plan](research/astra-live-edge.md)):**
   - **Hyperliquid BTC → IBIT / BIP — HOLD, frozen and unjudged.** [W16-C](../audit/context/2026-12-15-hl-ibit-bip-feasibility.md) measured source cadence over 212 fill / 200 book days with [`hl_flow_shock.ml`](../pods/ocaml/hl_flow_shock.ml). The [Phase 2 spec](../audit/context/2026-12-15-astra-p2-hl-ibit-bip.md) caps IBIT at two admissions per regular session. **Next:** resolve [source permissions](research/sources.md#live-edge-source-gates), then reproduce the frozen detector and controls using sources alone (Gate 1A). No target outcomes before these gates. IBIT can proceed independently of BIP.
   - **F1/F2 turnkey 48-hour harness (`W13-B`, `W13-D`, `W13-F`, `W15-C`):** [Phase 1](../audit/context/2026-12-15-astra-run1-phase1.md) & [Gate 1](../audit/context/2026-12-15-astra-run1-gate1-verification.md) verified IBKR/Alpaca costs/rules; [F1](../audit/context/2026-12-15-astra-run1-phase2-f1.md) & [F2](../audit/context/2026-12-15-astra-run1-phase2-f2.md) OCaml engines (`alpaca_wire`, `f1_exhaustion`, `f2_options`), unified [`mmalpaca`](../recorder/bin/mmalpaca.ml), [`f1_f2_replay`](../fabric/ocaml/src/f1_f2_replay.ml), and [`live_eval.ml`](../fabric/transition/live_eval.ml) pass synthetic checks. **Budget gate (`2026-12-15`):** `$0` spend right now (no `$99/mo` Alpaca feed; Astra Run 4 evaluated free/HL/Kalshi workarounds).
   - **F3 leveraged-ETF reset (`W13-A`, [Phase 2 F3](../audit/context/2026-12-15-astra-run1-phase2-f3.md)):** [Hours 0–6](../audit/context/2026-12-15-f3-hours0-6-reconciliation.md) **PASSED conditionally** (`f3_reset.ml`, 62 tests; `15:25 ET` IEX compatible); capture awaits forward-window release or `2027-02-01`.
   - **GPT-6.3 Astra Run 3 — Non-Kalshi High-N ([Run 3](../audit/context/2026-12-15-astra-run3-nonkalshi.md)):** **1. `8-K 5.02` transitions** (**KILL**, `W15-A`), **2. `8-K 2.02` non-GAAP exclusions** (**KILL**, `W16-B`), **3. `13F` manager-family cascades** (conditional reserve).
   - **Audited KILLs & terms flags** ([human review; terms alone never kill a hypothesis](adrs/0009-flag-not-kill-terms-and-zero-budget.md)):
     - **Form 4 Insider Selling (`W16-A`, [leakage audit](../audit/context/2026-12-15-form4-item408-form144-audit.md)):** **KILL** (parser bugs fixed & V2 added in [`form4_sell.ml`](../ingest/ocaml/form4_sell.ml), `122` tests, but Sep leakage hit **`17/18` = `94.4%`** via `Item 408(a)` `24/24` & **`Form 144` `26/29` median `94.4h` early**; Oct `26–30` missed breadth `14–15/150` vs. `17` with **`11/11` leaked**).
     - **`8-K Item 2.02` Non-GAAP (`W16-B`, [blind audit](../audit/context/2026-12-15-8k202-nongaap-blind-audit.md)):** **KILL** on stratified 300-issuer test (`C2` `22/32` = `68.8%` vs. `90%`; `C4` `MdAE` `1.056x` dev / `1.118x` val; `C5` `N_eff` `340`/`359`, earnings clustering caps near `434`/`467`).
     - **`8-K Item 5.02` Transitions (`W15-A`, [blind audit](../audit/context/2026-12-15-8k502-transition-blind-audit.md)):** **KILL** (`5,052` 8-Ks + `1,274` DEF 14As; manual `62/100` vs. `90`; `13/26` tie; executive directional `N_eff` short).
     - **Kalshi (`W13-C`, [Gate 1](../audit/context/2026-12-15-kalshi-gate1.md)):** **T&C FLAG** (automated polling/AI clauses; fee PDF `429`; `CHIHIGH` = Midway; tennis retirement divergence).
     - **Coinbase CDE Perps (`W14-C`, [Gate 1](../audit/context/2026-12-15-coinbase-cde-gate1.md)):** **T&C FLAG + KILL** (CDP recording block; `open_interest` daily only; fixed fees `3,000 / notional` bp).
     - **10-Q/K vs. 8-K Cash Conversion (`W14-A`, [blind audit](../audit/context/2026-12-15-cash-conversion-blind-audit.md)):** **KILL** (`20/100` structural, ~`10%` vs. `27%`; `63/100` `<= 12h`). **Form 4 Buying (`W13-E`, [blind audit](../audit/context/2026-12-15-rank5-form4-blind-audit.md)):** **KILL** (`2/60`).
   - **Remaining Run 2 reserves:** Rank #6 **CEF NAV** & Rank #8 **Preferred curve OAS**.

1. **Empirical studies & parked manuscripts ([parked README](../subprojects/parked/README.md) · [source gates](research/sources.md)):**
   - **Parked (`A`, `B`, `C`, `E`):** `payroll-revisions`, `milestone-delays`, `panama-canal`, `funding-dispersion` moved to `subprojects/parked/` (whitepaper Nix checks kept intact). Includes [Study B terms](../audit/context/2026-12-15-study-b-terms.md) (`capture-b-plan` = 0 uncertified, `robots.txt` human-review caveat) & offline Exhibit 21 parser ([`exhibit21.ml`](../pods/ocaml/exhibit21.ml)).
   - **[D · Weather markets](research/weather-markets/index.md):** Stopped on `06Z–06Z` CLI vs. daytime NBM. A Kalshi pivot needs a different station and human terms review.

2. **Kernel2, verification & platform ports (`W12-W2`, `W3`, `W4`, `W5`, `W15-C`):**
   - **Desktop Kernel2 verification:** [Proof rebuild and Part 1 passed](../audit/context/2026-12-15-kernel2-desktop-checks.md) (16 laws; 1,425/1,425 non-window streams over 18,805,725 ticks). **[Monitor the six-shard service](research/confirmation-wall/b4-v2-reference.md#desktop-service)** `mm-kernel2-v2-refreplay` on `/mnt/shared`. It merges, seals and verifies the reference. Record the hash and run `b4-local` Part 2 separately on all 3,120 streams, including the 1,695 with windows.
   - **[Disk cleanup](operations.md#local-space--reference-restore):** Keep both Stage 6 trees and the Wave 8 restores pending verification. Keep `data/hl-archive` locally until the human confirms the TeraBox transfer was verified. Preserve recordings.
   - **Platform ports & docs:** `W3` ported `datalayer`/`hyperliquid`/`kernel2` adapters to [`mmcatalog`](../fabric/catalog/); `W4` closed [`discovery_gen.ml`](../pods/ocaml/discovery_gen.ml) gaps; `W5` added `mmingest` `SIGKILL` tests & `mm-diskguard-failed` alarm unit; `W15-C` unified `Net.websocket` & updated [architecture](architecture.md), [recorder](systems/recorder.md), [ingest-ocaml](systems/ingest-ocaml.md), and [cluster](cluster.md). Added `Never use Gemini Hydrogen.` rule to [`AGENTS.md`](../AGENTS.md) and [`coordinator.md`](coordinator.md).
   - **Repository layout (`W16`, [ADR 0010](adrs/0010-three-layer-knowledge-layout.md)):** the wiki holds current state; `audit/` holds append-only evidence. Only [selected pilot folders](../audit/README.md) moved to `audit/archive/`. Keep `audit/stage6/` through verification and the Part 2 run; update reader defaults and links together when moving it.
   - **Project F / S4b ([Agent Selection](research/agent-selection/index.md) · [Learned Discovery](research/learned-discovery/index.md)):** Exact-subset solvers (`32^4` draws) ready; S4b judged `agy` gated on `--sandbox` sizing & external model/cost custody ([dry run](../audit/context/2026-12-14-agy-attestation.md)).
   - **[Cluster](adrs/0005-ocaml-first-live-ingestion.md):** OCaml `mirror` and `mirror-verify` deployed (tag `e5a6ec7`); `ws` and `vault` already OCaml. `sources` and `datalayer` stay Python until `mmingest` cutover. Run `ledger-audit` on desktop `data/fabric/ledger.sqlite` before live writes.

3. **Standing gates & operating limits:**
   - **Never access without explicit human release:** `data/holdout/`, `~/embargo/`, and forward window `[2026-11-01, 2027-01-31)`. **Never push, deploy, or spend without explicit approval.**

## Evidence summary & runnable checks

- **Confirmation Wall:** [Study 1](../audit/control-1/report.md) passed on hinted synthetic plant; Kernel2 Step 5a binding-move peak RSS 452 MB ([step5a bench](../audit/context/2026-12-14-kernel2-step5a-bench.md), [binding-move](../audit/context/2026-12-14-kernel2-binding-move.md)); desktop `b4-local` Part 1 1,425/1,425 bit-identical.
- **Deterministic baseline hashes unchanged:** `readiness` (`6e36a9d5...`), `readiness --diversity` (`63098279...`), `discovery-probe` (`1dc8cf58...`). Full command index in [experiments](research/experiments.md) and [operations](operations.md).

## Earlier waves (condensed)

- **Wave 11 (`7182f67`..`d5c2b93`):** Kernel2 Step 5a + `Ref/SwagV2.lean`, `Paired_brier`/`Manifest`/`Ablation_ledger`, `exact-subset-ext`, `s4b-agy` dry run, BLS/GEFS/Tardis/Exhibit-21 gates, Gruvbox `mmwiki`.
- **Waves 4–10 (`88a2122`..`d56d9b5`):** S1–S4b dev gates, [source gaps](research/sources.md), live probes, `exact-subset`, `capture-b`, `ops/ocaml/mirror.ml`, `c64` SquashFS restore on `/mnt/shared`, `mmcatalog`, ASOF/PIT speedup.

Historical qualifications: [findings](research/findings.md) · [criteria](../audit/criteria.md) · [decisions](../audit/decisions.md).
