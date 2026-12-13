# Current handoff · 2026-12-13

**Wave 9 paused after base `06de3d3`.** All code workstreams integrated and
verified via Nix; no judged model calls, no live rollout, and no originals
deleted. Start with the [coordinator notes](coordinator.md) and
[research plan](research/agenda.md). The goal is a reproducible real-world
forecast and a fair measure of what an agent added to discovery. Neither
a live edge nor executable profitability has been established.

## Where to resume

1. **Independent data.** [Wave 9 source checks](../audit/context/2026-12-13-wave9-sources.md)
   rejected FRED/ALFRED API for [A](research/payroll-revisions/index.md)
   (date-only `realtime_start` plus AI/ML/caching ban under FRED Terms).
   [D](research/weather-markets/index.md) remains stopped on NBM (`CLI`/LCD
   use fixed CST `06Z–06Z`; NBM/MOS `TMAX` covers daytime `12Z–00Z` only;
   only raw uncalibrated 31-member GEFS `12Z` `f024–f042` aligns on `06Z–06Z`).
   Launch prospective capture for [B](research/milestone-delays/index.md)
   (~150–450 MB/mo compressed) and verify raw [E](research/funding-dispersion/index.md)
   predicted-funding/interval-history coverage before any vendor spend.
2. **Agent discovery.** `nix run .#readiness -- --test` and `--power` pass
   offline; `--prepare`/`--lock`/`--grade` separate seed custody from
   locking, and the Claude JSON probe verified `session_id`/`total_cost_usd`/`modelUsage`.
   Before a judged [S4b pilot](research/agent-selection/index.md), freeze
   independent seed/digest custody, `agy`/provider model attestation, packet
   count (from `--power`, e.g. `N=120–200`), budget and stopping rule.
   **F · Learned Discovery** (Astra, base `490e5f9`): review Gemini's
   proposed ceiling on the public S4b development distribution before training.
3. **Storage & fabric.** Complete the full read-only `b4-local` replay on
   `/mnt/shared` (progressed past `N1/gen-173` with zero mismatches during
   Wave 9) and establish an independent backup before touching
   `data/stage6/c64-reference*`. Run `nix run .#ledger-audit` read-only on
   any existing SQLite ledgers before cutover; measure [poll coverage](operations.md#poll-coverage)
   on released inputs and plan the two bank feeds separately.

## Verified state and operating limits

- **Evidence:** [Study 1](../audit/control-1/report.md) passed on a hinted synthetic
  plant. The [pilot](research/findings.md) was underpowered for ordinary edges;
  zero reading-agent registrations came from a broken sandbox.
- **Working baseline:** [Offline commands](research/experiments.md) exercise
  synthetic loops (`readiness`, `funding-probe`, `weather`, `milestones`).
  `Kernel2` is partial (no executable replay or Study 2 result); step 5a item 4
  streaming `mm2 finish` with private spools is now integrated.
- **Verification:** Wave 9 root Nix checks (`pod-experiments`, `mmfabric-tests`,
  `fabric-ocaml-style`, `ledger-transitions`, `fabric`, `style`, `mmwiki-tests`,
  `wiki-style`, `progress-cap`, `guard`) and `kernel2` checks (cached
  `engine-proofs`, `mm2-tests`, `mm2-style`) passed on x86_64-linux.
  `readiness` and `--diversity` stdout hashes remain identical (`6e36a9d5...`
  and `63098279...`). Seven step 5 cases and step 2 test 5 shared rows await
  steps 6/7/9. `refs/moneymachine/x4-recipe` (`3d7992e`) is local only.
- **Operations:** keep [protected data](../AGENTS.md) sealed across copies;
  use Git-filtered Nix references. Reserve `prodesk7` for capture. Dec 13
  desktop snapshot: ~96 GiB available (~4 GiB above 20% reserve). The
  [timer](cluster.md#capacity-guard) is active on Python pending Home Manager
  activation and visible alarm confirmation.

## Wave 9 · empirical gates, S4b custody CLI, fabric audit, Kernel2 streaming & wiki

Base `06de3d3`. Gemini 4 Neon (High) coordinates. Claude Opus 5.5 (High) via
`claude -p` / `agy` and Gemini 4 Neon (High) via `agy` after both Anthropic
and `agy` third-party Opus 5h limits were reached.

| Scope | Owner / state | Deliverable and gate |
|---|---|---|
| Empirical sources | Neon (`agy`) | [Wave 9 review](../audit/context/2026-12-13-wave9-sources.md): ALFRED No-Go (date-only + ToS), KORD `06Z–06Z` vs daytime NBM/MOS, B prospective capture spec, E Binance predicted vs settled endpoints. |
| Study E probe | Opus (`claude -p`) | `nix run .#funding-probe`: 23 gate reports, 77 checks, 0 failures (`pods/ocaml/funding.ml`); §3 counterexamples, decoupled delays, zero-lookahead causal outages. |
| S4b CLI & power | Opus (`claude -p`) | `pods/ocaml/s4b_cli.ml`: `--prepare`/`--lock`/`--grade`/`--power`, attestation hash, round-trip & negative controls in `--test`; default/`--diversity` hashes unchanged. |
| Data fabric | Opus + Neon (`agy`) | `nix run .#ledger-audit` read-only cutover verifier (`ledger.ml`), `feed_health.ml` `empty_200_rows`/`payload_200_coverage`, 644-feed & synthetic poll-coverage tests. |
| Kernel2 streaming | Opus (`claude -p`) | `mm2.ml` streaming `finish` with table-driven `unhex` and `O_EXCL` `.spool` cleanup (`finish_stream_test.ml`). Lean `engine-proofs` cached and untouched. |
| Wiki rendering | Neon (`agy`) | `wiki/server/src/mathml.ml` + `render.ml`: offline LaTeX-to-MathML Core and `.table-wrap` (`word-break: normal`); fixes narrow crushed columns and raw `\(...\)`. |
| Storage B4 replay | Local Nix | `b4-local` on `/mnt/shared` ran cleanly past `N1/gen-173` in background (zero mismatches); full completion & independent backup still open. |

## Earlier waves (condensed)

- **Wave 8 (`06de3d3`):** [Source gaps](research/sources.md), [D0 stop](../audit/context/2026-12-12-wave8-results.md#d0), [B interface stop](../audit/context/2026-12-13-milestone-sources.md), [E fields](../audit/context/2026-12-13-funding-fields.md), S4b dev gates + `e832c03` dummy lock, `4e65d16` PIT index reuse & `feed-health`, SquashFS restore on `/mnt/shared` + [reader probe](../audit/context/2026-12-13-c64-reader.md), Kernel2 shell retirement & `b2ba1c4` proof reuse, single wiki navigation.
- **Wave 7 (`d4d0fa7`):** [Survey receipts](research/literature-receipts.md), [seven papers](research/papers.md), S4a pairs (`70d6c55`, `5cf8b88`), ASOF speedup (`35b1fd7`), Kernel2 protected windows (`b6445ce`), SquashFS fixture.
- **Wave 6 (`8e7c512`):** S3a stopped (`.00472 < .005` threshold, `05e3ea4`).
- **Wave 5 (`8eccf3a`):** S2 closed (24/24 matched posterior, `7fae617`), E3 inventory (`c290a9e`), F3 644 configured / 642 deployed feeds (`d8bbc35`).
- **Wave 4 (`88a2122`):** S1 factorial (`a641060`), 644 feeds, OCaml deployment & ledger parity (`ledger.md`).

For historical qualifications see [findings](research/findings.md),
[criteria](../audit/criteria.md) and [decisions](../audit/decisions.md). Previous
long handoff: `git show ff4aa41:PROGRESS.md`.
