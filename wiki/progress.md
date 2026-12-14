# Current handoff · 2026-12-14

**Baseline after Wave 11 (`7182f67` + 7 integrated workstreams).**
All code workstreams compile and pass Nix verification; no judged model calls, no live rollout, and no original recordings deleted. Start with [coordinator notes](coordinator.md) and the [research agenda](research/agenda.md). The goal is a reproducible real-world forecast and a fair measurement of what an AI agent adds to discovery; neither a live edge nor executable profitability has been established.

## Where to resume

1. **Empirical studies ([source gates](research/sources.md)):** All five real-world studies remain in pre-spend feasibility review.
   - **[A · Payroll revisions](research/payroll-revisions/index.md):** `www.bls.gov/news.release/` terms verified and certified in [`venue/sources.toml`](../venue/sources.toml) (`retrieval = false`; `/news.release/` not disallowed in `robots.txt`; [Wave 11 sources](../audit/context/2026-12-14-wave11-sources.md)). `nix run .#payroll-probe -- --test` passes synthetic point-in-time and lookahead controls.
   - **[B · Milestone delays](research/milestone-delays/index.md):** ClinicalTrials.gov v2 (`apiVersion 2.0.5`, naive `dataTimestamp` $> 2\text{d}$ lag) and SEC EDGAR `getcurrent` Atom (`-05:00` clocks) verified; offline OCaml capture core `nix run .#capture-b` (`capture_b.ml`) is ready for deployment once placement is approved.
   - **[C · Panama Canal](research/panama-canal/index.md):** SEC 10-K Exhibit 21 blind-audit schema documented ([Wave 11 sources](../audit/context/2026-12-14-wave11-sources.md)); audit 60 importers blind to equity returns before any market-data purchase; `nix run .#panama-probe` passes synthetic Go/Defer gates.
   - **[D · Weather markets](research/weather-markets/index.md):** The NBM-based design stays stopped (`06Z–06Z` CLI settlement vs. `12Z–00Z` NBM `TMAX`). `nix run .#gefs-probe -- --test` adds offline GEFS `.idx` parsing, `client_receipt_utc > s3_last_modified_utc` separation, and synthetic 31-member raw vs. EMOS calibration; real pre-`2026-11-01` `KORD` calibration and client receipt logging remain prerequisites before reopening.
   - **[E · Funding dispersion](research/funding-dispersion/index.md):** Public `docs.tardis.dev` review ([Wave 11 sources](../audit/context/2026-12-14-wave11-sources.md)) confirmed `derivative_ticker` forward-fills `funding_rate` across unrelated ticker updates and omits `fundingInterval`/`fundingCap`, and raw Binance `fundingInfo` starts `2026-03-17`; Binance (`451`) and Bybit (`403`) geo-blocks remain, leaving 3-venue overlap and pre-`2026-11-01` sample field checks open before spend.

2. **Agent selection, discovery & ablation infra ([Agent Selection](research/agent-selection/index.md) · [Learned Discovery](research/learned-discovery/index.md)):**
   - `nix run .#exact-subset-ext` extends exact analysis to a 4-sign grammar across $k \in \{2,3,4\}$ ($32^4$ draws via multiset SOS DP), finding concrete counterexamples for `Greedy + 1-swap` at $k=2,3,4$, `Greedy + 2-swap` at $k=4$ (`1/25,000`), and `Beam(4/8)`, plus large OOD prior-shift regret where skewed `Exact` loses to prior-free `Screen`/`Diverse`.
   - **S4b `agy 1.5.21` attestation ([dry run](../audit/context/2026-12-14-agy-attestation.md)):** Two trivial schema calls showed `agy` stdout JSON omits served model and USD cost (recorded only in local client `transcript.jsonl`) and persists `.db` + `brain/` state. `nix run .#s4b-agy -- --test` enforces fail-closed adapter checks; independent provider receipt and isolated-dir `--sandbox` prompt sizing remain open before judged spend.
   - **Forecast ledger writer (`fabric/transition/ledger_cli.ml`):** `fabric.ledger` now drives the OCaml writer (`forecast-ledger`) behind the unchanged `ForecastLedger` API ([ledger](systems/ledger.md)). Before writing to an existing desktop ledger, run `nix run .#ledger-audit -- data/fabric/ledger.sqlite`; it was not run on real data.
   - **Reading-ablation infra (`fabric/transition/`):** Added `Paired_brier` (weekly-clustered SE, 1/2-look Bonferroni, strict anti-selection cohort rule), `Manifest` (scientific vs. operational digest split), and read-only `Ablation_ledger` (`rationale_citations` linkage without altering `schema_sql`).

3. **Storage, Kernel2, Wiki & cluster ops:**
   - **Desktop disk (~97 GiB free on 458 GiB, near the 20% alarm):** `/mnt/shared/moneymachine-c64-wave8` holds `c64.sqfs` + `restore-{a,b}`; full read-only `b4-local` replay from pre-5a `7182f67` against `restore-{b,a}` launched in background (`nice -n 15`, since `43cb42f` switched `mm2` to SWAG+Chan). Keep `data/stage6/c64-reference*` intact until full `b4-local` replay and an independent backup finish.
   - **OCaml mirror (`ops/ocaml/mirror.ml`):** Passes 63/63 parity checks against `ops/live.py`; `ops/live.py` and `ops/workloads.nix` stay live until cluster image cutover.
   - **Kernel2 (`subprojects/confirmation-wall/kernel2`):** Step 5a items 1–5 built, laws unchanged. Test 2 bullet 1 narrowed by an appended brief correction (`sum` on random input, `mean`/`std` on exact sub-blocks; `random_sums` added). Test 7 [measured on one cloud core](../audit/context/2026-12-14-kernel2-step5a-bench.md): windows 215× at 20k ticks (>75× at 100k), marks path 1.85×, pending 12×, finish 783→32 MB. The max window **fails at 802 MB > 600 MB** because `stubs.c` `lean_inc`s the state across `feed`/`finish` (a scratch move gives 437 MB). A fresh builder fixes it (Kevin, 2026-12-14). Remaining: that fix; `b4_local` accepting the v2 reference manifest, then the desktop C6.4 v2 replay (test 1); desktop `engine-proofs`. Ledger attempt/result rows are step 9 (◆).
   - **Offline wiki (`mmwiki`):** Updated with offline Gruvbox Light/Dark theme and header Dark/Light toggle (`wiki/server/src/theme.ml`, `render.ml`).

## Evidence summary & operating limits

- **Confirmation Wall:** [Study 1](../audit/control-1/report.md) passed on a hinted synthetic plant (all counted responses from Claude Opus 5.5).
- **Working offline commands:** See [runnable experiments](research/experiments.md) and [operations](operations.md). `readiness` (`6e36a9d5...`), `readiness --diversity` (`63098279...`), and `discovery-probe` (`1dc8cf58...`) deterministic stdout hashes remain unchanged.
- **Operations:** Keep [protected data](../AGENTS.md) (`data/holdout/`, `~/embargo/`, `[2026-11-01, 2027-01-31)`) sealed across copies; use Git-filtered Nix flake references (`.#target`); reserve `prodesk7` for live recording. `refs/moneymachine/x4-recipe` (`3d7992e`) is local only.

## Earlier waves (condensed)

- **Wave 10 (`8c788bd`, `d56d9b5`):** [Live metadata/CLI probes](../audit/context/2026-12-13-wave10-probes.md), `exact-subset`, `capture-b`, `payroll-probe`, `panama-probe`, `ops/ocaml/mirror.ml`, Kernel2 Step 5a (`identifier_test`, streaming `mm2 finish`, `marksArr` reuse) and parallelized proofs (`mm2-policy-tests`).
- **Wave 9 (`490e5f9`):** [Source checks](../audit/context/2026-12-13-wave9-sources.md), `funding-probe` (`5a857db`), S4b custody CLI, `ledger-audit` & `feed-health` (`91173e8`), streaming `mm2 finish` (`fb0f092`), `mmwiki` MathML/tables (`49828ee`), Project F paper & `discovery-probe` (`44911ec`).
- **Waves 4–8 (`88a2122`..`06de3d3`):** S1–S4b development gates, [Source gaps](research/sources.md), [D0/B/E checks](../audit/context/2026-12-12-wave8-results.md), SquashFS restore + [reader probe](../audit/context/2026-12-13-c64-reader.md), Kernel2 OCaml drivers, ASOF/PIT speedup, [papers](research/papers.md).

Historical qualifications: [findings](research/findings.md) · [criteria](../audit/criteria.md) · [decisions](../audit/decisions.md).
