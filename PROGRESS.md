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
- **Verification:** Wave 6 root Nix checks on x86_64-linux, including
  Lean, OCaml, ty and 341 Python passes with one expected failure.
  [Feed preflight](ops/feed-plan.nix) passed; Wave 5 covered all 74 workload mutations.
  Kernel2's separate Wave 3 check still skips step 2 test 5 (protected-date
  admission and shared attempt/result rows).
- **Next:** [weather-only feasibility](subprojects/weather-markets/proposal.md):
  test one station and horizon with synthetic timing, then check eligible
  coverage. For search, hold selection fixed and compare proposing a missing
  predictor with a cheap library expansion. Freeze before exposure.
- **Operations:** during Dec 11 maintenance all three nodes rebooted in sequence.
  Allow for a roughly two-minute recorder interruption on `prodesk7`; pods
  recovered and subsequent mirror and vault jobs succeeded. No payload review.
  The [new capacity guard](CLUSTER.md#capacity-guard) awaits Home Manager activation.
  Keep forward data sealed, including the former Oracle VM's `~/embargo/` copy.
  Dec 12: a raw-path Nix lookup briefly filled local storage; scratch
  disappeared on interruption. See [incident](audit/decisions.md) and
  [Git-only flake rule](AGENTS.md). After the user's Docker cleanup, local
  free space is 98.7 GiB (21.6%), only 7.2 GiB above reserve. The earlier
  `mm-diskguard.service` alarm failed via `notify-send`. Verify visible
  delivery and peak space before bulk work.

## Wave 7 · literature, matched comparisons and storage

Base `be2dc3d`. Astra coordinates. The surveys can run alongside the
following independent, proposed work. Keep scoring and deployment gated.

| Scope | Owner / state | Deliverable and next decision |
|---|---|---|
| Literature | User · [six Gemini Deep Research prompts](docs/literature-prompts.md) ready | D and S first if constrained. Return each report with primary links for verification. |
| Papers | Claude Code Opus 5.5 high · Astra review | [Agent Selection](subprojects/agent-selection/README.md) restyled; Nix checks the shared preamble. Integrate each verified survey as it arrives. A–E are proposals. |
| D · weather | Proposed first implementation | One station and horizon, synthetic AFD correction, delayed guidance and late response. Require the earlier decision and citations to survive future edits. Then check coverage. |
| S4 · proposals | Design before trials | [Fixed selector](docs/future-work.md), unhinted proposer vs. fixed expansion and equal-budget search. Require cheap recovery and null controls before model calls. |
| A/B/C/E · feasibility | Four independent checks | [Briefs](subprojects/README.md): release/quote clock matrix, milestone label timelines, canal route-link validation, funding-field equivalence and delay tests. No paid inputs. |
| Fabric and kernel | Parallel engineering queue | Benchmark synthetic ingestion and repeated retrieval; fix protected-date and shared-row admission in Kernel2; work through ledger canonicalization parity before retiring Python callers. |
| Storage | Astra · [verified inventory](wiki/operations.md#local-space-review) | Prove reversible, read-only deduplication on fixtures, then restore independently off-volume. Test the capacity alarm in a graphical session. No data removed. |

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
