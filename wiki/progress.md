# Current handoff · 2026-12-13

**Baseline after `d56d9b5` (Kernel2 parallel proofs/artifacts) and repo-wide wiki/code cleanup.**
All code workstreams compile and pass Nix verification; no judged model calls, no live rollout, and no original recordings deleted. Start with [coordinator notes](coordinator.md) and the [research agenda](research/agenda.md). The goal is a reproducible real-world forecast and a fair measurement of what an AI agent adds to discovery; neither a live edge nor executable profitability has been established.

## Where to resume

1. **Empirical studies ([source gates](research/sources.md)):** All five real-world studies remain in pre-spend feasibility review.
   - **[A · Payroll revisions](research/payroll-revisions/index.md):** Direct `bls.gov` endpoints returned HTTP 200 with a descriptive `User-Agent` ([Wave 10 probes](../audit/context/2026-12-13-wave10-probes.md)); record site terms in [`venue/sources.toml`](../venue/sources.toml) before scheduled HTML capture (ALFRED rejected; `bls.gov` v2 API omits publication clocks). `nix run .#payroll-probe -- --test` passes synthetic point-in-time and lookahead controls.
   - **[B · Milestone delays](research/milestone-delays/index.md):** ClinicalTrials.gov v2 (`apiVersion 2.0.5`, naive `dataTimestamp` $> 2\text{d}$ lag) and SEC EDGAR `getcurrent` Atom (`-05:00` clocks) verified; offline OCaml capture core `nix run .#capture-b` (`capture_b.ml`) is ready for deployment once placement is approved.
   - **[C · Panama Canal](research/panama-canal/index.md):** Audit 60 importers blind to equity returns before any market-data purchase; `nix run .#panama-probe` passes synthetic Go/Defer gates.
   - **[D · Weather markets](research/weather-markets/index.md):** The NBM-based design stays stopped (`06Z–06Z` CLI settlement vs. `12Z–00Z` NBM `TMAX`). AWS `noaa-gefs-pds` returned `148/148` HTTP 200 on pre-`2026-11-01` `.idx`/`.grb2` files (31-member 6h `TMAX`, open NODD reuse, `Last-Modified` ~`10:00 CST`); needs client receipt logging and calibration plan before reopening.
   - **[E · Funding dispersion](research/funding-dispersion/index.md):** OKX returned HTTP 200 on `549` live linear USDT perpetuals (`nextFundingRate=""`, `ts` ~`63–64s` behind `Date`), while Binance (`451`) and Bybit (`403`) geo-blocked direct US-host REST calls under the no-VPN/no-proxy rule, leaving 3-venue overlap and Tardis mappings open before spend.

2. **Agent selection & formula discovery ([Agent Selection](research/agent-selection/index.md) · [Learned Discovery](research/learned-discovery/index.md)):**
   - `nix run .#exact-subset` enumerated all 65,536 selection draws across 29 subsets on a 3-sign grammar and showed `Greedy + 1-swap` is not globally exact (2 counterexamples at $m=1\text{..}5$ and $4/220{,}000$ at $m=16$, max regret $0.00010245$; `Screen`/`Posterior Top-2` suboptimal on $35.14\%$ of $m=16$ draws). Extend optimality checks before training a specialist on greedy targets.
   - Before any judged S4b pilot spend: run a budgeted dry run of `agy 1.5.21` (`--output-format json`) to verify served-model and cost attestation fields, establish independent seed/digest custody, and freeze packet count ($N=120\text{–}200$), budget, and stop rule.

3. **Storage, Kernel2 & cluster ops:**
   - **Desktop disk (~94 GiB free on 458 GiB, near the 20% alarm):** `/mnt/shared/moneymachine-c64-wave8` holds the 25.52 GiB SquashFS archive (`c64.sqfs`) and an application-reader probe passed ([reader probe](../audit/context/2026-12-13-c64-reader.md)), but **full read-only `b4-local` replay is not currently running and remains incomplete**. Keep both originals (`data/stage6/c64-reference*`) intact until full `b4-local` replay and an independent backup finish.
   - **OCaml mirror (`ops/ocaml/mirror.ml`):** Passes 63/63 parity checks against `ops/live.py`; `ops/live.py` and `ops/workloads.nix` stay live until cluster image cutover. The [capacity guard](cluster.md#capacity-guard) runs hourly (`ops/ocaml/diskguard.ml`); verify visible `notify-send` alarms (`nix run .#diskguard -- --test-alarm`) before large jobs.
   - **Kernel2 (`subprojects/confirmation-wall/kernel2`):** Partial (no executable replay or Study 2 result). `d56d9b5` parallelized proofs (`engine-proofs` 80.2 s, full sub-flake 87.1 s) and isolated `mm2-policy-tests`. Remaining work: `Eval.lean` sliding-window `sum`/`mean`/`std` (SWAG + Chan variance) and linear `Mach.step`, `MachineCore.lean` `quotes` FIFO / `pending` min-heap queues, ledger attempt/result persistence, and v2 reference replay.

## Evidence summary & operating limits

- **Confirmation Wall:** [Study 1](../audit/control-1/report.md) passed on a hinted synthetic plant (all counted responses from Claude Opus 5.5). The reading-agent track stayed unmeasured because six local Oct 26–28 sessions hit a write-disabled sandbox.
- **Working offline commands:** See [runnable experiments](research/experiments.md) and [operations](operations.md). `readiness` (`6e36a9d5...`), `readiness --diversity` (`63098279...`), and `discovery-probe` (`1dc8cf58...`) deterministic stdout hashes remain unchanged.
- **Operations:** Keep [protected data](../AGENTS.md) (`data/holdout/`, `~/embargo/`, `[2026-11-01, 2027-01-31)`) sealed across copies; use Git-filtered Nix flake references (`.#target`); reserve `prodesk7` for live recording. `refs/moneymachine/x4-recipe` (`3d7992e`) is local only.

## Earlier waves (condensed)

- **Wave 10 (`8c788bd`, `d56d9b5`):** [Live metadata/CLI probes](../audit/context/2026-12-13-wave10-probes.md), `exact-subset`, `capture-b`, `payroll-probe`, `panama-probe`, `ops/ocaml/mirror.ml`, Kernel2 Step 5a (`identifier_test`, streaming `mm2 finish`, `marksArr` reuse) and parallelized proofs (`mm2-policy-tests`).
- **Wave 9 (`490e5f9`):** [Source checks](../audit/context/2026-12-13-wave9-sources.md), `funding-probe` (`5a857db`), S4b custody CLI, `ledger-audit` & `feed-health` (`91173e8`), streaming `mm2 finish` (`fb0f092`), `mmwiki` MathML/tables (`49828ee`), Project F paper & `discovery-probe` (`44911ec`).
- **Wave 8 (`06de3d3`):** [Source gaps](research/sources.md), [D0 stop](../audit/context/2026-12-12-wave8-results.md#d0), [B interface stop](../audit/context/2026-12-13-milestone-sources.md), [E fields](../audit/context/2026-12-13-funding-fields.md), S4b dev gates, PIT index reuse (`4e65d16`), SquashFS restore + [reader probe](../audit/context/2026-12-13-c64-reader.md), Kernel2 OCaml drivers (`b2ba1c4`), consolidated wiki nav.
- **Waves 4–7 (`88a2122`..`d4d0fa7`):** S1 factorial (`a641060`), S2 closed (`7fae617`), S3a stopped (`05e3ea4`), S4a (`5cf8b88`), [survey receipts](research/literature-receipts.md), [papers](research/papers.md), ASOF speedup (`35b1fd7`), Kernel2 protected windows (`b6445ce`).

Historical qualifications: [findings](research/findings.md) · [criteria](../audit/criteria.md) · [decisions](../audit/decisions.md).
