# Current handoff · 2026-12-26

**[28B index plan complete](../audit/context/2026-12-26-28b-index.md) · `e73f8c86`.** Desktop (GPT-6.3 Astra) verified all 69 approved indexes and 11,469 proposed filing paths. Offer count unknown. Kevin's approval ended at the manifest. [Next proposal](research/wave28.md): address [price exposure in citations](../audit/context/2026-12-26-wave28-design.md) on synthetic fixtures before seeking permission for a small filing pilot. No live edge has been confirmed.

**[Waves 26–27 merged](../audit/context/2026-12-26-duet-w27-closeout.md) · `a3fedbe8`.** Desktop verified #54–58 against integration `8ca7aa0c`. The trees match. Defer ETF data and 13F headers.

**Prior work:** [Wave 18](../audit/context/2026-12-15-wave18-local.md) · [Duet #18–47](../audit/context/2026-12-16-duet-closeout.md) · [Waves 23–25](../audit/context/2026-12-26-duet-w25-closeout.md) · [Wave 24 candidates](research/wave24/index.md). The [Alpaca support answer](research/sources.md#live-edge-source-gates) conflicts with the [Paper Only IEX limitation](https://docs.alpaca.markets/us/docs/paper-trading). Verify account rights before any request.

Start with the [coordinator notes](coordinator.md) and [research agenda](research/agenda.md). The priority is a **real, US-executable live trading edge**. Use Opus 5.5 or Gemini 4 Neon for verification and OCaml engineering; reserve Astra for mechanism search and impossibility bounds.

**Desktop review:** [Wave 26 counterexamples](../audit/context/2026-12-26-wave26-desktop.md) · [Wave 27 counterexamples](../audit/context/2026-12-26-wave27-desktop.md) · [Repairs and remaining uncertainties](systems/w27-handoff.md). The old 27H `f6e0a836` stays out of main.

## Where to resume

0. **Priority #1 — Live-edge frontier ([Astra live-edge plan](research/astra-live-edge.md)):**
   - **Hyperliquid BTC → IBIT — [H-1 verified source HOLD](../audit/context/2026-12-26-h1-source-hold.md), economics unjudged.** All 137 sessions and 154 integrity checks passed. 318 unresolved same-order-ID pairs; 58/240 S with replenished controls versus 120 required. Clock pools passed (236/240). Stopped at the unsealed report; [no target access](research/sources.md#live-edge-source-gates). The [original live IBIT/BIP claim](../audit/context/2026-12-15-astra-p2-hl-ibit-bip.md) stays on HOLD: no pre-cutoff `mmrec` overlap.
   - **F1/F2 turnkey 48-hour harness (`W13-B`, `W13-D`, `W13-F`, `W15-C`):** [Phase 1](../audit/context/2026-12-15-astra-run1-phase1.md) & [Gate 1](../audit/context/2026-12-15-astra-run1-gate1-verification.md) verified IBKR/Alpaca costs/rules; [F1](../audit/context/2026-12-15-astra-run1-phase2-f1.md) & [F2](../audit/context/2026-12-15-astra-run1-phase2-f2.md) OCaml engines (`alpaca_wire`, `f1_exhaustion`, `f2_options`), unified [`mmalpaca`](../recorder/bin/mmalpaca.ml), [`f1_f2_replay`](../fabric/ocaml/src/f1_f2_replay.ml), and [`live_eval.ml`](../fabric/transition/live_eval.ml) pass synthetic checks. **Budget gate (`2026-12-15`):** `$0` spend right now (no `$99/mo` Alpaca feed; Astra Run 4 evaluated free/HL/Kalshi workarounds).
   - **F3 leveraged-ETF reset (`W13-A`, [Phase 2 F3](../audit/context/2026-12-15-astra-run1-phase2-f3.md)):** [Hours 0–6](../audit/context/2026-12-15-f3-hours0-6-reconciliation.md) **PASSED conditionally**. [Synthetic selectors](systems/f3-selectors.md) depend heavily on a turnover proxy. [Daily share counts alone cannot settle its late-window accuracy](../audit/context/2026-12-26-wave26-desktop.md). Resolve issuer fields and the link to 15:25–15:45 flow. Capture awaits release or `2027-02-01`.
   - **GPT-6.3 Astra Run 3 — Non-Kalshi High-N ([Run 3](../audit/context/2026-12-15-astra-run3-nonkalshi.md)):** **1. `8-K 5.02` transitions** (**KILL**, `W15-A`), **2. `8-K 2.02` non-GAAP exclusions** (**KILL**, `W16-B`), **3. `13F` manager-family cascades** (conditional reserve). Desktop Astra [traced the summer gap to zero-share rows](../audit/context/2026-12-26-13f-positive-rows.md): Duet `776b3c07` and a disposable positive-row count reproduce 40/40 Wave 18 figures. Review the count convention before graph scoring. Run 3 remains unreproduced. No validation release.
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
   - **Desktop Kernel2 verification:** [Proof rebuild and Part 1 passed](../audit/context/2026-12-15-kernel2-desktop-checks.md) (16 laws; 1,425/1,425 non-window streams). [Part 2 passed](../audit/context/2026-12-15-wave18-local.md#kernel2-part-2-result): 3,120 bit-identical streams over 41,174,640 ticks against sealed v2.
   - **[Disk cleanup](operations.md#reference-restore):** Verified Stage 6 archives on desktop and `prodesk7`, then retired both originals and test restores (94.4 GiB recovered). Desktop archive, separate v2 reference and run records now live under `/mnt/shared/moneymachine/`. Restore before B4 replay. [HL archive on `prodesk7`: 19/19 checksums passed](../audit/context/2026-12-15-wave18-local.md#relocated-archive-integrity). Preserve it and all recordings.
   - **Platform ports & docs:** `W3` ported `datalayer`/`hyperliquid`/`kernel2` adapters to [`mmcatalog`](../fabric/catalog/); `W4` closed [`discovery_gen.ml`](../pods/ocaml/discovery_gen.ml) gaps; `W5` added `mmingest` `SIGKILL` tests & `mm-diskguard-failed` alarm unit; `W15-C` unified `Net.websocket` & updated [architecture](architecture.md), [recorder](systems/recorder.md), [ingest-ocaml](systems/ingest-ocaml.md), and [cluster](cluster.md). Added `Never use Gemini Hydrogen.` rule to [`AGENTS.md`](../AGENTS.md) and [`coordinator.md`](coordinator.md).
   - **Repository layout (`W16`, [ADR 0010](adrs/0010-three-layer-knowledge-layout.md)):** the wiki holds current state; `audit/` holds append-only evidence. Only [selected pilot folders](../audit/README.md) moved to `audit/archive/`. Keep `audit/stage6/` in place until reader defaults and links can move together.
   - **Project F / S4b ([Agent Selection](research/agent-selection/index.md) · [Learned Discovery](research/learned-discovery/index.md)):** Exact-subset solvers (`32^4` draws) ready; S4b judged `agy` gated on `--sandbox` sizing & external model/cost custody ([dry run](../audit/context/2026-12-14-agy-attestation.md)).
   - **[Cluster](cluster.md#publication-and-verification) · 2026-12-21 EST:** Desktop verification live (`d64b5b50`, `dotfiles` `5cf7e68`); all five volumes passed in 23.85 s. Writer `d53816dd` took 16m53s over Tailscale, longer than its 10-minute schedule. Monitor actual manifest ages. `ws` and `vault` are OCaml. `sources` and `datalayer` stay Python until `mmingest` cutover. Run `ledger-audit` on desktop `data/fabric/ledger.sqlite` before live writes.

3. **Standing gates & operating limits:**
   - **Never access without explicit human release:** `data/holdout/`, `~/embargo/`, and forward window `[2026-11-01, 2027-01-31)`. **Never push, deploy, or spend without explicit approval.**

## Evidence summary & runnable checks

- **Confirmation Wall:** [Study 1](../audit/control-1/report.md) passed on hinted synthetic plant; Kernel2 Step 5a binding-move peak RSS 452 MB ([step5a bench](../audit/context/2026-12-14-kernel2-step5a-bench.md), [binding-move](../audit/context/2026-12-14-kernel2-binding-move.md)); desktop `b4-local` Part 1 1,425/1,425 bit-identical.
- **Deterministic baseline hashes unchanged:** `readiness` (`6e36a9d5...`), `readiness --diversity` (`63098279...`), `discovery-probe` (`1dc8cf58...`). Full command index in [experiments](research/experiments.md) and [operations](operations.md).

## Earlier waves (condensed)

- **Wave 11 (`7182f67`..`d5c2b93`):** Kernel2 Step 5a + `Ref/SwagV2.lean`, `Paired_brier`/`Manifest`/`Ablation_ledger`, `exact-subset-ext`, `s4b-agy` dry run, BLS/GEFS/Tardis/Exhibit-21 gates, Gruvbox `mmwiki`.
- **Waves 4–10 (`88a2122`..`d56d9b5`):** S1–S4b dev gates, [source gaps](research/sources.md), live probes, `exact-subset`, `capture-b`, `ops/ocaml/mirror.ml`, `c64` SquashFS restore on `/mnt/shared`, `mmcatalog`, ASOF/PIT speedup.

Historical qualifications: [findings](research/findings.md) · [criteria](../audit/criteria.md) · [decisions](../audit/decisions.md).
