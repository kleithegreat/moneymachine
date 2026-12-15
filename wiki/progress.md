# Current handoff · 2026-12-15

**Baseline after Waves 12–14, Wave 15-A/C, and GPT-6.3 Astra Runs 1–3 (`main` unpushed vs. `origin/main` at `ead54357`).**
All repo Nix checks pass on synthetic inputs; zero judged model calls, zero paid market-data spend, zero cluster rollout, and protected data untouched. Start with [coordinator notes](coordinator.md) and the [research agenda](research/agenda.md). Human directive (`2026-12-14`) puts **finding a real, US-executable live trading edge** as Goal #1; routine verification/OCaml engineering stays on Opus 5.5 / Gemini models, reserving GPT-6.3 Astra for mechanism search and impossibility bounds.

## Where to resume

0. **Priority #1 — Live-edge frontier ([Astra live-edge plan](research/astra-live-edge.md)):**
   - **`Hyperliquid BTC -> IBIT / BIP` (`W16-C`, [feasibility audit](../audit/context/2026-12-15-hl-ibit-bip-feasibility.md)):** OCaml [`hl_flow_shock.ml`](../pods/ocaml/hl_flow_shock.ml) (`79` synthetic checks) audited `212` fill / `200` book pre-cutoff days (`78.0M` taker trades, `0` embargoed; `2026-06-16` book shift `0.56s->5.4s`; `5-9` RTH buy shocks/day; `~6.4-6.9 bp` `IBIT` floor; `BIP` `~8-10 bp` IBKR / `~24 bp` CFM; 7 T&C caveats flagged). Launching offline **Astra Session #4** Phase 2 spec; Phase 3 awaits human calls on Alpaca Basic SIP, `hl-archive` reuse, and CDP §9.
   - **F1/F2 turnkey 48-hour harness (`W13-B`, `W13-D`, `W13-F`, `W15-C`):** [Phase 1](../audit/context/2026-12-15-astra-run1-phase1.md) & [Gate 1](../audit/context/2026-12-15-astra-run1-gate1-verification.md) verified IBKR/Alpaca costs/rules; [F1](../audit/context/2026-12-15-astra-run1-phase2-f1.md) & [F2](../audit/context/2026-12-15-astra-run1-phase2-f2.md) OCaml engines (`alpaca_wire`, `f1_exhaustion`, `f2_options`), unified [`mmalpaca`](../recorder/bin/mmalpaca.ml), [`f1_f2_replay`](../fabric/ocaml/src/f1_f2_replay.ml), and [`live_eval.ml`](../fabric/transition/live_eval.ml) pass synthetic checks. **Budget gate (`2026-12-15`):** `$0` spend right now (no `$99/mo` Alpaca feed; Astra Run 4 evaluated free/HL/Kalshi workarounds).
   - **Form 4 Insider Selling (`W14-B`, [blind audit](../audit/context/2026-12-15-form4-selling-blind-audit.md) · [Phase 2](../audit/context/2026-12-15-astra-p2-form4-selling.md)):** **PASS (`23/150` = `15.3%` vs. V1) -> HOLD at `$0` Gate (`W16-A` active):** `W16-A` fixing 5 parser bugs + V2 baseline and testing Sep `Item 408(a)` + `Form 144` leak + `2026-10-26..30`.
   - **F3 leveraged-ETF reset (`W13-A`, [Phase 2 F3](../audit/context/2026-12-15-astra-run1-phase2-f3.md)):** [Hours 0–6](../audit/context/2026-12-15-f3-hours0-6-reconciliation.md) **PASSED conditionally** (`f3_reset.ml`, 62 tests; `15:25 ET` IEX compatible); capture awaits forward-window release or `2027-02-01`.
   - **GPT-6.3 Astra Run 3 — Non-Kalshi High-N ([Run 3](../audit/context/2026-12-15-astra-run3-nonkalshi.md)):** **1. `8-K 5.02` transitions** (**KILL**, `W15-A`), **2. `8-K 2.02` non-GAAP exclusions** (**KILL**, `W16-B`), **3. `13F` manager-family cascades** (conditional reserve).
   - **Audited KILLs & T&C-flagged BLOCKs (`2026-12-15` rule: flag T&C caveats for human review; do not auto-rule-out purely on T&C):**
     - **`8-K Item 2.02` Non-GAAP (`W16-B`, [blind audit](../audit/context/2026-12-15-8k202-nongaap-blind-audit.md)):** **KILL** on stratified 300-issuer test (`C2` `22/32` = `68.8%` vs. `90%`; `C4` `MdAE` `1.056x` dev / `1.118x` val; `C5` `N_eff` `340`/`359`, earnings clustering caps near `434`/`467`).
     - **`8-K Item 5.02` Transitions (`W15-A`, [blind audit](../audit/context/2026-12-15-8k502-transition-blind-audit.md)):** **KILL** (`5,052` 8-Ks + `1,274` DEF 14As; manual `62/100` vs. `90`; `13/26` tie; executive directional `N_eff` short).
     - **Kalshi (`W13-C`, [Gate 1](../audit/context/2026-12-15-kalshi-gate1.md)):** **T&C FLAG** (automated polling/AI clauses; fee PDF `429`; `CHIHIGH` = Midway; tennis retirement divergence).
     - **Coinbase CDE Perps (`W14-C`, [Gate 1](../audit/context/2026-12-15-coinbase-cde-gate1.md)):** **T&C FLAG + KILL** (CDP recording block; `open_interest` daily only; fixed fees `3,000 / notional` bp).
     - **10-Q/K vs. 8-K Cash Conversion (`W14-A`, [blind audit](../audit/context/2026-12-15-cash-conversion-blind-audit.md)):** **KILL** (`20/100` structural, ~`10%` vs. `27%`; `63/100` `<= 12h`). **Form 4 Buying (`W13-E`, [blind audit](../audit/context/2026-12-15-rank5-form4-blind-audit.md)):** **KILL** (`2/60`).
   - **Remaining Run 2 reserves:** Rank #6 **CEF NAV** & Rank #8 **Preferred curve OAS**.

1. **Empirical studies & parked manuscripts ([parked README](../subprojects/parked/README.md) · [source gates](research/sources.md)):**
   - **Parked (`A`, `B`, `C`, `E`):** `payroll-revisions`, `milestone-delays`, `panama-canal`, `funding-dispersion` moved to `subprojects/parked/` (whitepaper Nix checks kept intact). Includes [Study B terms](../audit/context/2026-12-15-study-b-terms.md) (`capture-b-plan` = 0 uncertified, `robots.txt` human-review caveat) & offline Exhibit 21 parser ([`exhibit21.ml`](../pods/ocaml/exhibit21.ml)).
   - **[D · Weather markets](research/weather-markets/index.md):** Stopped on `06Z–06Z` CLI vs. NBM; Kalshi pivot blocked by `W13-C`.

2. **Kernel2, verification & platform ports (`W12-W2`, `W3`, `W4`, `W5`, `W15-C`):**
   - **Desktop Kernel2 verification ([desktop checks](../audit/context/2026-12-15-kernel2-desktop-checks.md)):** Forced `--rebuild` `engine-proofs` passed (`16/16` laws). Read-only `b4-local` Part 1 matched **1,425/1,425 non-window streams bit-identically over 18,805,725 ticks (`0` refused)**; `refreplay run` for the [v2 reference](research/confirmation-wall/b4-v2-reference.md) (`1,695` window streams) is **running quietly onto `/mnt/shared/c64-reference-v2`** (191 GiB free). Keep `data/stage6/c64-reference*` intact.
   - **Disk cleanup plan ([decisions](../audit/decisions.md)):** User is migrating `data/hl-archive` (`64G`) to TeraBox (keep local until verified, then log in `audit/data-deletions.json`). Keep `data/stage6` (`48G`) until `/mnt/shared/c64-reference-v2` passes `refreplay verify` and `c64.sqfs` (`26G`) passes `SHA256SUMS`; `data/{preview,crossmachine,tmp*}` are scratch-eligible; `holdout`, `databento`, and live recordings stay intact.
   - **Platform ports & docs:** `W3` ported `datalayer`/`hyperliquid`/`kernel2` adapters to [`mmcatalog`](../fabric/catalog/); `W4` closed [`discovery_gen.ml`](../pods/ocaml/discovery_gen.ml) gaps; `W5` added `mmingest` `SIGKILL` tests & `mm-diskguard-failed` alarm unit; `W15-C` unified `Net.websocket` & updated [architecture](architecture.md), [recorder](systems/recorder.md), [ingest-ocaml](systems/ingest-ocaml.md), and [cluster](cluster.md). Added `Never use Gemini Hydrogen.` rule to [`AGENTS.md`](../AGENTS.md) and [`coordinator.md`](coordinator.md).
   - **Repository layout (`W16`, [ADR 0010](adrs/0010-three-layer-knowledge-layout.md)):** the wiki holds current state, and `audit/` holds append-only evidence. The pilot folders moved to `audit/archive/`, `audit/stage6/` follows after `refreplay verify` finishes, and the ADRs now run to [0010](adrs/index.md).
   - **Project F / S4b ([Agent Selection](research/agent-selection/index.md) · [Learned Discovery](research/learned-discovery/index.md)):** Exact-subset solvers (`32^4` draws) ready; S4b judged `agy` gated on `--sandbox` sizing & external model/cost custody ([dry run](../audit/context/2026-12-14-agy-attestation.md)).
   - **Cluster / Git status:** OCaml `mirror` & `mirror-verify` **deployed** (`sha256:4054df87982c91054942fd42147f8039f3607da559ba7a709372210fc43e1c10`, tag `e5a6ec7`; `ws` & `vault` already OCaml; `sources` & `datalayer` stay Python until `mmingest` cutover); `main` unpushed; `ledger-audit` on live desktop `data/fabric/ledger.sqlite` pending before live writes.

3. **Standing gates & operating limits:**
   - **Never access without explicit human release:** `data/holdout/`, `~/embargo/`, and forward window `[2026-11-01, 2027-01-31)`. **Never push, deploy, or spend without explicit approval.**

## Evidence summary & runnable checks

- **Confirmation Wall:** [Study 1](../audit/control-1/report.md) passed on hinted synthetic plant; Kernel2 Step 5a binding-move peak RSS 452 MB ([step5a bench](../audit/context/2026-12-14-kernel2-step5a-bench.md), [binding-move](../audit/context/2026-12-14-kernel2-binding-move.md)); desktop `b4-local` Part 1 1,425/1,425 bit-identical.
- **Deterministic baseline hashes unchanged:** `readiness` (`6e36a9d5...`), `readiness --diversity` (`63098279...`), `discovery-probe` (`1dc8cf58...`). Full command index in [experiments](research/experiments.md) and [operations](operations.md).

## Earlier waves (condensed)

- **Wave 11 (`7182f67`..`d5c2b93`):** Kernel2 Step 5a + `Ref/SwagV2.lean`, `Paired_brier`/`Manifest`/`Ablation_ledger`, `exact-subset-ext`, `s4b-agy` dry run, BLS/GEFS/Tardis/Exhibit-21 gates, Gruvbox `mmwiki`.
- **Waves 4–10 (`88a2122`..`d56d9b5`):** S1–S4b dev gates, [source gaps](research/sources.md), live probes, `exact-subset`, `capture-b`, `ops/ocaml/mirror.ml`, `c64` SquashFS restore on `/mnt/shared`, `mmcatalog`, ASOF/PIT speedup.

Historical qualifications: [findings](research/findings.md) · [criteria](../audit/criteria.md) · [decisions](../audit/decisions.md).
