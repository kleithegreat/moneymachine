# Current handoff · 2026-12-13

**Objective:** measure what agents add to discovery, starting with candidate
selection and a working capture-to-score path. [Plan and priorities](research/agenda.md).

- **Evidence:** [Study 1](../audit/control-1/report.md) passed on a hinted synthetic
  plant. The [pilot](research/findings.md) was underpowered for ordinary edges;
  zero reading-agent registrations came from a broken sandbox. No live edge established.
- **Working baseline:** [Offline commands](research/experiments.md) exercise a synthetic
  recorder-to-score loop and reproduce Study 1 selection diagnostics. G100's
  best common stopping budget in hindsight earned on 8/43; 16/43 ever had
  an earning leader. Agent trajectories beyond final picks need the missing
  original ledgers. [Kernel2](research/confirmation-wall/index.md) is
  partial. No executable replay or Study 2 result.
- **Verification:** Wave 8 root Nix checks passed on x86_64-linux, including
  Lean, OCaml, ty, Python, archive recovery and seven PDF comparisons.
  Kernel2's independent checks passed Dec 13, including all 16 required
  law names, five proof fixtures, policy mutations and synthetic recovery.
  Seven step 5 cases still await steps 6/7; step 2 test 5 passed protected
  admission but skipped shared attempt/result rows pending step 9 SQLite.
- **Next:** [Milestone disclosures](research/milestone-delays/index.md)
  need receipt-bearing archives or prospective capture. For [funding](research/funding-dispersion/index.md),
  resolve the Binance mapping and check raw field age and interval changes.
  [Weather](research/weather-markets/index.md) stopped at incompatible
  guidance. [S4b](research/agent-selection/index.md) needs verifiable
  model identity, costs and sealed proposals before judged calls.
- **Operations:** during Dec 11 maintenance all three nodes rebooted in sequence.
  Allow for a roughly two-minute recorder interruption on `prodesk7`; pods
  recovered and subsequent mirror and vault jobs succeeded. No payload review.
  The [new capacity guard](cluster.md#capacity-guard) awaits Home Manager activation.
  Keep forward data sealed, including the former Oracle VM's `~/embargo/` copy.
  Dec 12: a raw-path Nix lookup briefly filled local storage; scratch
  disappeared on interruption. See [incident](../audit/decisions.md) and
  [Git-only flake rule](../AGENTS.md). After the user's Docker cleanup, local
  free space is 98.7 GiB (21.6%), only 7.2 GiB above reserve. The earlier
  `mm-diskguard.service` alarm failed via `notify-send`. The desktop service
  now accepts a synthetic alarm. Verify visible delivery
  and remeasure free space and peak needs before bulk work.

## Wave 8 · independent sources, research readiness and functional tooling

Base `7bd0a05`. Astra integrates. Opus means Claude Code Opus 5.5 high;
Neon means Gemini 4 Neon high requested via agy. Separate worktrees and
tool-free review packets. Scope is offline and historical; plan production
changes separately.

| Scope | Owner / state | Deliverable and gate |
|---|---|---|
| Independent sources | Opus + Neon · Astra | [Five project gaps](research/sources.md). OECD lists future editions. [B](../audit/context/2026-12-13-milestone-sources.md) cannot establish Monday receipt. [E](../audit/context/2026-12-13-funding-fields.md) has partial OKX/Bybit field definitions; Binance docs returned no body. Still 644 configured, 642 deployed. |
| Weather | Opus + Neon · Astra | [D0](../audit/context/2026-12-12-wave8-results.md#d0): four KORD inventory probes; 12-hour maximum, no full-day quantiles. Stop before scoring. |
| S4b | Astra + Opus + Neon | [Development gates passed](../audit/context/2026-12-12-wave8-results.md#s4b), `05b7a83`. [Three-host replay](operations.md#desktop-and-homelab-measurements) identical at `8731208`. [Dummy lock](research/agent-selection/index.md#offline-proposal-lock) `e832c03` covers 80 attempts. No judged seed or proposals. |
| Fabric | Opus · Astra · `4e65d16` | [Index benchmark](operations.md#synthetic-retrieval), [poll coverage](operations.md#poll-coverage), [ledger parity](systems/ledger.md), native capture-to-score smoke passed. Production coverage unknown. |
| Tooling | Opus · Astra · `b2ba1c4` | [Wiki](index.md) now leads with daily links and projects; browse or search the audit archive by folder. Papers in subprojects. Removed launchers and all 12 Kernel2 shell scripts. [Proof reuse](operations.md#compute-placement) and [native drivers](research/confirmation-wall/index.md#local-checks) checked. Full two-host X4 and archived-day gates not run. |
| Storage | Astra + Neon review | [Full restore](operations.md#reference-restore) on `/mnt/shared`. Checksums and metadata match after sidecar replay. [Reader sample](../audit/context/2026-12-13-c64-reader.md): 3 streams, 39,591 ticks. Keep originals pending independent backup and full application replay. |

## Wave 7 · literature, matched comparisons and storage

Launch `96d4081`. Astra integrated all 14 worker returns. Five new
literature reviews propose studies; no market data scored or purchased.

| Scope | Owner / state | Deliverable and next decision |
|---|---|---|
| Papers | User · Gemini Deep Research; Claude Code Opus 5.5 high · Astra · `8e7c512` | [Survey receipts and checked claims](research/literature-receipts.md); [seven papers](research/papers.md) built. Original PDF matches byte for byte. |
| D · weather | Opus/Astra · `5cf8b88`, `8e7c512` | [Synthetic clock](research/weather-markets/index.md) passed correction, delayed guidance and fallback controls. Next measure eligible coverage. |
| S4 · proposals | Astra · `70d6c55`, `5cf8b88` | [Results](../audit/context/2026-12-12-proposer-results.md): screening recovered 97.8% of Full's gain on missing pairs. Freeze new tasks before agent evaluation. |
| A/B/C/E · feasibility | Neon requested for A/C/E, Opus B · Astra review · `8e7c512` | [Plans](research/papers.md) for quote eligibility, route linkage and funding clocks; B passed 27 synthetic timelines. Source access and coverage unverified. |
| Fabric | Opus/Astra · `35b1fd7` | [Synthetic retrieval](operations.md#synthetic-retrieval) improved after eliminating repeated scans. Numeric fixtures passed. Keep Python until migration and unsupported inputs are resolved. |
| Kernel2 | Opus/Astra · `b6445ce` | Compiled protected windows checked before ledger replay. Step 9 SQLite storage still absent. |
| Storage | Astra · `8e7c512` | [Fixture](operations.md#local-space-review) saved one 256 KiB duplicate and restored independently. Full test needs separate storage and a working visible alarm. |

Keep `flake.nix`, shared indexes and the decision log under one integrator.
Per-project manuscripts and isolated fixtures can proceed concurrently.
Schedule recorder maintenance separately from research.

## Wave 6 · research subprojects and adapting to a shifted prior

Base `8eccf3a`. Astra coordinates. Use Git for authorship, the
[decision log](../audit/decisions.md) for choices and the
[research plan](research/agenda.md) for evidence.

| ID · scope | State | Next action → evidence needed to close |
|---|---|---|
| W1 · papers | Astra · `4b32ce3` · [project index](research/papers.md) | Both papers built with `.#whitepapers`. The original PDF matches byte for byte. |
| P1 · proposals | User · Gemini web session · Astra review | [Five briefs](research/papers.md) received and reviewed. Source access, rights, cost and power are estimates; no judged runs. |
| S3a · selector | Astra · lock `9d8cb87`, code `05e3ea4` · [results](../audit/context/2026-12-12-shift.md) | Stopped. Knowing the mixture gained .00472 vs .005 required. No selector calls. |

## Wave 5 · evidence coverage and unscreened agent selection

Base `88a2122`. Astra integrates; use the [decision log](../audit/decisions.md)
and [research plan](research/agenda.md) for evidence from earlier waves.

| ID · scope | State | Next action → evidence needed to close |
|---|---|---|
| S2 · selector | Astra · protocol `7fae617`, generator `2e4f2f2`, lock `a554b87` · [scores](../audit/context/2026-12-12-selector.md) | Closed. Both agents matched the posterior on 24/24 main decisions. One control rank flip, no entry flips. No incremental value shown. |
| E3 · Pod E | Opus/Astra · `c290a9e`, `3e53869` · [synthetic inventory](../fabric/ocaml/test/coverage_test.ml) | Clock, conflict, multiplexing and gap checks passed. Historical scoring awaits eligible receipt-bearing captures. |
| F3 · daily feeds | Astra · `a5be721`, `91028a5` · [dated samples and mock polls](architecture.md#daily-central-bank-snapshots) | 644 configured; 642 deployed (`d8bbc35`). Plan a datalayer-only cutover at a maintenance window. Verify bank receipt coverage on released inputs. |

Wave 4 closed at `88a2122`: [factorial and book controls](research/agenda.md),
[644 feeds and receipt attribution](architecture.md), OCaml deployment
and ledger parity. Preserve the Python ledger until unsupported canonical
inputs and migration are resolved. BLS comparison awaits prospective receipts.

Update each row at start, material result or blocker, and close. Include the
owner once assigned, revision, check or evidence link, and next decision.
Keep completed waves short here; preserve research outcomes in the
[plan](research/agenda.md) and decisions in the append-only audit.

For historical qualifications see [findings](research/findings.md),
[criteria](../audit/criteria.md) and [decisions](../audit/decisions.md). The previous
long handoff is at `git show ff4aa41:PROGRESS.md`.
