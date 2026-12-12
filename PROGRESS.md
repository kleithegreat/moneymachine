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
- **Verification:** Wave 5 root Nix checks on x86_64-linux, including
  Lean, OCaml, ty and 341 Python passes with one expected failure.
  [Feed preflight](ops/feed-plan.nix) and all 74 workload mutations passed.
  Kernel2's separate Wave 3 check still skips step 2 test 5 (protected-date
  admission and shared attempt/result rows).
- **Next:** design a comparison with unknown or misspecified signal structure,
  matched-information baselines and independent packets. Freeze the budget,
  uncertainty and stopping rules before exposure. Measure end-to-end
  ingestion and search cost before scaling.
- **Operations:** during Dec 11 maintenance all three nodes rebooted in sequence.
  Allow for a roughly two-minute recorder interruption on `prodesk7`; pods
  recovered and subsequent mirror and vault jobs succeeded. No payload review.
  The [new capacity guard](CLUSTER.md#capacity-guard) awaits Home Manager activation.
  Keep forward data sealed, including the former Oracle VM's `~/embargo/` copy.

## Wave 6 · research subprojects and adapting to a shifted prior

Base `8eccf3a`. Astra coordinates. Use Git for authorship, the
[decision log](audit/decisions.md) for choices and the
[research plan](docs/future-work.md) for evidence.

| ID · scope | State | Next action → evidence needed to close |
|---|---|---|
| W1 · papers | Astra · in progress | Give each research subproject its own paper and build target. Verify the original paper survives byte for byte. |
| P1 · proposals | Astra · recovered `ff4aa41:docs/future-work.md` | Request Neon drafts for the five exploratory pods. Distinguish the recovered agenda from the original web conversation. |
| S3 · selector | Astra · design review | Measure the value of adapting to an unknown mixture before spending calls on a judged run. |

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
