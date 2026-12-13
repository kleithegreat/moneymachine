# Current handoff · 2026-12-12

**Objective:** measure what agents add to discovery, starting with candidate
selection and a working capture-to-score path. [Plan and priorities](docs/future-work.md).

- **Evidence:** [Study 1](audit/control-1/report.md) passed on a hinted synthetic
  plant. The [pilot](docs/findings.md) was underpowered for ordinary edges;
  zero reading-agent registrations came from a broken sandbox. No live edge established.
- **Working baseline:** [Offline commands](pods/README.md) exercise a synthetic
  recorder-to-score loop and reproduce Study 1 selection diagnostics. G100's
  best common stopping budget in hindsight earned on 8/43; 16/43 ever had
  an earning leader. Agent trajectories beyond final picks need the missing
  original ledgers. [Kernel2](subprojects/confirmation-wall/README.md) is
  partial. No executable replay or Study 2 result.
- **Verification:** Wave 7 root Nix checks passed on x86_64-linux, including
  Lean, OCaml, ty, Python, archive recovery and seven PDF comparisons.
  Kernel2's separate Nix check also passed on x86_64-linux after two
  timeouts. Step 2 test 5 passed protected-date admission and explicitly
  skipped shared attempt/result rows pending step 9 SQLite support.
- **Next:** [Weather-only feasibility](subprojects/weather-markets/README.md):
  freeze a station, horizon and coverage gate before inventorying archives.
  [S4a](audit/context/2026-12-12-proposer-results.md) passed for S4b design only.
  Match search effort and keep proposal rounds separate from selection.
- **Operations:** during Dec 11 maintenance all three nodes rebooted in sequence.
  Allow for a roughly two-minute recorder interruption on `prodesk7`; pods
  recovered and subsequent mirror and vault jobs succeeded. No payload review.
  The [new capacity guard](CLUSTER.md#capacity-guard) awaits Home Manager activation.
  Keep forward data sealed, including the former Oracle VM's `~/embargo/` copy.
  Dec 12: a raw-path Nix lookup briefly filled local storage; scratch
  disappeared on interruption. See [incident](audit/decisions.md) and
  [Git-only flake rule](AGENTS.md). After the user's Docker cleanup, local
  free space is 98.7 GiB (21.6%), only 7.2 GiB above reserve. The earlier
  `mm-diskguard.service` alarm failed via `notify-send`. A synthetic test
  reproduced a missing desktop notification service. Verify visible delivery
  and remeasure free space and peak needs before bulk work.

## Wave 8 · independent sources, research readiness and functional tooling

Base `7bd0a05`. Astra integrates. Opus means Claude Code Opus 5.5 high;
Neon means Gemini 4 Neon high requested via agy. Separate worktrees and
tool-free review packets. Scope is offline and historical; plan production
changes separately.

| Scope | Owner / state | Deliverable and gate |
|---|---|---|
| Independent sources | Opus + Neon · started | Diversify beyond the 607 rates/DDP feeds. Confirm provider, terms, historical schema and clock before deployment; track gaps by study. |
| Weather | Opus + Neon · started | Freeze KORD archive coverage question before checking metadata. Test no lookahead and distinguish simulated availability from actual receipt. |
| S4b | Astra + Opus and Neon design reviews · started | New tasks, matched evaluation budget, blind locks, power and stop rules. Verify the apparatus before considering agent calls. |
| Fabric | Opus · started | Reusable cutoff index vs reference, synthetic feed health including missing feeds, signed-zero ledger compatibility. |
| OCaml migration | Opus · started | Native capture-to-score smoke, replace review and Kernel2 shell drivers, keep original boundary tests. |
| Storage | Astra + Neon review · started | Stage a read-only deduplicated C6.4 image on separate ext4 storage. Verify both restores, unlisted files, modes and checksums before any change to originals. |

## Wave 7 · literature, matched comparisons and storage

Launch `96d4081`. Astra integrated all 14 worker returns. Five new
literature reviews propose studies; no market data scored or purchased.

| Scope | Owner / state | Deliverable and next decision |
|---|---|---|
| Papers | User · Gemini Deep Research; Claude Code Opus 5.5 high · Astra · `8e7c512` | [Survey receipts and checked claims](docs/literature-receipts.md); [seven papers](subprojects/README.md) built. Original PDF matches byte for byte. |
| D · weather | Opus/Astra · `5cf8b88`, `8e7c512` | [Synthetic clock](subprojects/weather-markets/README.md) passed correction, delayed guidance and fallback controls. Next measure eligible coverage. |
| S4 · proposals | Astra · `70d6c55`, `5cf8b88` | [Results](audit/context/2026-12-12-proposer-results.md): screening recovered 97.8% of Full's gain on missing pairs. Freeze new tasks before agent evaluation. |
| A/B/C/E · feasibility | Neon requested for A/C/E, Opus B · Astra review · `8e7c512` | [Plans](subprojects/README.md) for quote eligibility, route linkage and funding clocks; B passed 27 synthetic timelines. Source access and coverage unverified. |
| Fabric | Opus/Astra · `35b1fd7` | [Synthetic retrieval](wiki/operations.md#synthetic-retrieval) improved after eliminating repeated scans. Numeric fixtures passed. Keep Python until migration and unsupported inputs are resolved. |
| Kernel2 | Opus/Astra · `b6445ce` | Compiled protected windows checked before ledger replay. Step 9 SQLite storage still absent. |
| Storage | Astra · `8e7c512` | [Fixture](wiki/operations.md#local-space-review) saved one 256 KiB duplicate and restored independently. Full test needs separate storage and a working visible alarm. |

Keep `flake.nix`, shared indexes and the decision log under one integrator.
Per-project manuscripts and isolated fixtures can proceed concurrently.
Schedule recorder maintenance separately from research.

## Wave 6 · research subprojects and adapting to a shifted prior

Base `8eccf3a`. Astra coordinates. Use Git for authorship, the
[decision log](audit/decisions.md) for choices and the
[research plan](docs/future-work.md) for evidence.

| ID · scope | State | Next action → evidence needed to close |
|---|---|---|
| W1 · papers | Astra · `4b32ce3` · [project index](subprojects/README.md) | Both papers built with `.#whitepapers`. The original PDF matches byte for byte. |
| P1 · proposals | User · Gemini web session · Astra review | [Five briefs](subprojects/README.md) received and reviewed. Source access, rights, cost and power are estimates; no judged runs. |
| S3a · selector | Astra · lock `9d8cb87`, code `05e3ea4` · [results](audit/context/2026-12-12-shift.md) | Stopped. Knowing the mixture gained .00472 vs .005 required. No selector calls. |

## Wave 5 · evidence coverage and unscreened agent selection

Base `88a2122`. Astra integrates; use the [decision log](audit/decisions.md)
and [research plan](docs/future-work.md) for evidence from earlier waves.

| ID · scope | State | Next action → evidence needed to close |
|---|---|---|
| S2 · selector | Astra · protocol `7fae617`, generator `2e4f2f2`, lock `a554b87` · [scores](audit/context/2026-12-12-selector.md) | Closed. Both agents matched the posterior on 24/24 main decisions. One control rank flip, no entry flips. No incremental value shown. |
| E3 · Pod E | Opus/Astra · `c290a9e`, `3e53869` · [synthetic inventory](fabric/ocaml/test/coverage_test.ml) | Clock, conflict, multiplexing and gap checks passed. Historical scoring awaits eligible receipt-bearing captures. |
| F3 · daily feeds | Astra · `a5be721`, `91028a5` · [dated samples and mock polls](wiki/architecture.md#daily-central-bank-snapshots) | 644 configured; 642 deployed (`d8bbc35`). Plan a datalayer-only cutover at a maintenance window. Verify bank receipt coverage on released inputs. |

Wave 4 closed at `88a2122`: [factorial and book controls](docs/future-work.md),
[644 feeds and receipt attribution](wiki/architecture.md), OCaml deployment
and ledger parity. Preserve the Python ledger until unsupported canonical
inputs and migration are resolved. BLS comparison awaits prospective receipts.

Update each row at start, material result or blocker, and close. Include the
owner once assigned, revision, check or evidence link, and next decision.
Keep completed waves short here; preserve research outcomes in the
[plan](docs/future-work.md) and decisions in the append-only audit.

For historical qualifications see [findings](docs/findings.md),
[criteria](audit/criteria.md) and [decisions](audit/decisions.md). The previous
long handoff is at `git show ff4aa41:PROGRESS.md`.
