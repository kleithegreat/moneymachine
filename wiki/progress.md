# Current handoff · 2026-12-15

**Baseline after Waves 12–14, Wave 15-A/C, and GPT-6.3 Astra Runs 1–3 (`main` unpushed vs. `origin/main` at `ead54357`).**
All repo Nix checks pass on synthetic inputs; zero judged model calls, zero paid market-data spend, zero cluster rollout, and protected data untouched. Start with [coordinator notes](coordinator.md) and the [research agenda](research/agenda.md). Human directive (`2026-12-14`) puts **finding a real, US-executable live trading edge** as Goal #1; routine verification/OCaml engineering stays on Opus 5.5 / Gemini models, reserving GPT-6.3 Astra for mechanism search and impossibility bounds.

## Where to resume

0. **Priority #1 — Live-edge frontier ([Astra live-edge plan](research/astra-live-edge.md)):**
   - **F1/F2 turnkey 48-hour harness (`W13-B`, `W13-D`, `W13-F`, `W15-C`):** [Phase 1](../audit/context/2026-12-15-astra-run1-phase1.md) & [Gate 1](../audit/context/2026-12-15-astra-run1-gate1-verification.md) verified IBKR/Alpaca costs and rules; [F1](../audit/context/2026-12-15-astra-run1-phase2-f1.md) & [F2](../audit/context/2026-12-15-astra-run1-phase2-f2.md) OCaml engines (`alpaca_wire`, `f1_exhaustion`, `f2_options`), unified [`Net.websocket`](../recorder/src/net.ml) [`mmalpaca`](../recorder/bin/mmalpaca.ml) collector, [`f1_f2_replay`](../fabric/ocaml/src/f1_f2_replay.ml) (`mmfabric f1-gate`/`f2-gate`), and [`live_eval.ml`](../fabric/transition/live_eval.ml) all pass synthetic suites. **Next gate:** human approval of `$99/mo` Alpaca Algo Trader Plus to run 48h live falsification.
   - **Form 4 Insider Selling (`W14-B`, [blind audit](../audit/context/2026-12-15-form4-selling-blind-audit.md) · [Phase 2](../audit/context/2026-12-15-astra-p2-form4-selling.md)):** **PASSED blind gate (`23/150` = `15.3%` vs. strong V1; `28/150` vs. naive V0) -> HOLD at `$0` structural audit.** `16/23` switches are fresh Rule 10b5-1 plans first traded `91–96d` after adoption (`Side B`). Astra Phase 2 killed standalone mechanical relief (`Side A`, `7/150`) and gated `Side B` on an immediate `$0` check: prior `10-Q Item 408(a)` adoption disclosure rate + `2026-10-26..30` off-peak week (`>= 17/150` vs. corrected V2).
   - **F3 leveraged-ETF reset (`W13-A`, [Phase 2 F3](../audit/context/2026-12-15-astra-run1-phase2-f3.md)):** [Hours 0–6 reconciliation](../audit/context/2026-12-15-f3-hours0-6-reconciliation.md) **PASSED conditionally** (`f3_reset.ml`, 62 tests). N-PORT showed opposite issuer swap encoding (`valUSD` vs. `notionalAmt`); 3 daily-file items stay inconclusive; prospective capture awaits forward-window release or `2027-02-01`.
   - **GPT-6.3 Astra Run 3 — Non-Kalshi High-N ([Run 3](../audit/context/2026-12-15-astra-run3-nonkalshi.md)):** **1. `8-K 5.02` management transitions** (**KILLED** by `W15-A` below), **2. `8-K 2.02` recurring non-GAAP exclusions** (`W15-B` dev reconciliation `93.7%`, paused at `06:23 EST` for `10:20 EST` window reset), **3. `13F` manager-family cascades** (conditional after naive breadth failed 2025 tests), plus reserves (`Dividend DRIP`, `USPTO`, `Wikimedia`).
   - **Audited BLOCKs & KILLs (do not spend without overturn test):**
     - **`8-K Item 5.02` Transitions (`W15-A`, [blind audit](../audit/context/2026-12-15-8k502-transition-blind-audit.md)):** **KILL** (`5,052` 8-Ks + `1,274` DEF 14As; manual agreement `62/100` vs. `90` floor; `13/26` vs. `13/26` baseline tie; executive directional `N_eff` `475`/`380` short of density floor).
     - **Kalshi (`W13-C`, [Gate 1](../audit/context/2026-12-15-kalshi-gate1.md)):** **BLOCK** (Developer/Data Terms bar automated polling/storage/AI without membership & written permission; fee PDF `HTTP 429`; `CHIHIGH` = Midway; tennis retirement rules diverge). Blocks Study D & Run 2 ITF Tennis/Weather until cleared.
     - **Coinbase CDE Perps (`W14-C`, [Gate 1](../audit/context/2026-12-15-coinbase-cde-gate1.md)):** **BLOCK + KILL** (CDP Terms bar automated recording/storage; CDE UDP/FIX specs confirm `open_interest` updates only daily; fixed per-contract fee hits `3,000 / notional` bp).
     - **10-Q/K vs. 8-K Cash Conversion (`W14-A`, [blind audit](../audit/context/2026-12-15-cash-conversion-blind-audit.md)):** **KILL** (`20/100` structural, ~`10%` precision-adjusted vs. `27%` floor; `63/100` 10-Q/Ks filed `<= 12h` after 8-K).
     - **Form 4 Buying (`W13-E`, [blind audit](../audit/context/2026-12-15-rank5-form4-blind-audit.md)):** **KILL** vs. 2-line V4 baseline (`2/60`).
   - **Remaining Run 2 reserves:** Rank #6 **CEF NAV** & Rank #8 **Preferred curve OAS** (available for Gate 1 / prospectus audits).

1. **Empirical studies & parked manuscripts ([parked README](../subprojects/parked/README.md) · [source gates](research/sources.md)):**
   - **Parked (`A`, `B`, `C`, `E`):** `payroll-revisions`, `milestone-delays`, `panama-canal`, `funding-dispersion` moved to `subprojects/parked/` (whitepaper Nix checks kept intact). Includes [Study B terms](../audit/context/2026-12-15-study-b-terms.md) (`capture-b-plan` = 0 uncertified, `robots.txt` human-review caveat) & offline Exhibit 21 parser ([`exhibit21.ml`](../pods/ocaml/exhibit21.ml)).
   - **[D · Weather markets](research/weather-markets/index.md):** Stopped on `06Z–06Z` CLI vs. NBM; Kalshi pivot blocked by `W13-C`.

2. **Kernel2, verification & platform ports (`W12-W2`, `W3`, `W4`, `W5`, `W15-C`):**
   - **Desktop Kernel2 verification ([desktop checks](../audit/context/2026-12-15-kernel2-desktop-checks.md)):** Forced `--rebuild` `engine-proofs` passed (`16/16` laws). Read-only `b4-local` Part 1 matched **1,425/1,425 non-window streams bit-identically over 18,805,725 ticks (`0` refused)**; `1,695` window streams await [v2 reference](research/confirmation-wall/b4-v2-reference.md) (~25.3 GiB, deferred until `/mnt/shared` vs. `/` placement decided). Keep `data/stage6/c64-reference*` intact.
   - **Platform ports & docs:** `W3` ported `datalayer`/`hyperliquid`/`kernel2` adapters to [`mmcatalog`](../fabric/catalog/); `W4` closed [`discovery_gen.ml`](../pods/ocaml/discovery_gen.ml) gaps; `W5` added `mmingest` `SIGKILL` tests & `mm-diskguard-failed` alarm unit; `W15-C` unified `Net.websocket` & updated [architecture](architecture.md), [recorder](systems/recorder.md), [ingest-ocaml](systems/ingest-ocaml.md), and [cluster](cluster.md).
   - **Project F / S4b ([Agent Selection](research/agent-selection/index.md) · [Learned Discovery](research/learned-discovery/index.md)):** Exact-subset solvers (`32^4` draws) ready; S4b judged `agy` gated on `--sandbox` sizing & external model/cost custody ([dry run](../audit/context/2026-12-14-agy-attestation.md)).
   - **Cluster / Git status:** OCaml `ops/ocaml/mirror.ml` **not deployed** (awaits `.#push` + `.#apply`); `main` unpushed; `ledger-audit` on live desktop `data/fabric/ledger.sqlite` pending before live writes.

3. **Standing gates & operating limits:**
   - **Never access without explicit human release:** `data/holdout/`, `~/embargo/`, and forward window `[2026-11-01, 2027-01-31)`. **Never push, deploy, or spend without explicit approval.**

## Evidence summary & runnable checks

- **Confirmation Wall:** [Study 1](../audit/control-1/report.md) passed on hinted synthetic plant; Kernel2 Step 5a binding-move peak RSS 452 MB ([step5a bench](../audit/context/2026-12-14-kernel2-step5a-bench.md), [binding-move](../audit/context/2026-12-14-kernel2-binding-move.md)); desktop `b4-local` Part 1 1,425/1,425 bit-identical.
- **Deterministic baseline hashes unchanged:** `readiness` (`6e36a9d5...`), `readiness --diversity` (`63098279...`), `discovery-probe` (`1dc8cf58...`). Full command index in [experiments](research/experiments.md) and [operations](operations.md).

## Earlier waves (condensed)

- **Wave 11 (`7182f67`..`d5c2b93`):** Kernel2 Step 5a + `Ref/SwagV2.lean`, `Paired_brier`/`Manifest`/`Ablation_ledger`, `exact-subset-ext`, `s4b-agy` dry run, BLS/GEFS/Tardis/Exhibit-21 gates, Gruvbox `mmwiki`.
- **Waves 4–10 (`88a2122`..`d56d9b5`):** S1–S4b dev gates, [source gaps](research/sources.md), live probes, `exact-subset`, `capture-b`, `ops/ocaml/mirror.ml`, `c64` SquashFS restore on `/mnt/shared`, `mmcatalog`, ASOF/PIT speedup.

Historical qualifications: [findings](research/findings.md) · [criteria](../audit/criteria.md) · [decisions](../audit/decisions.md).
