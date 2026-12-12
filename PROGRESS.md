# Current handoff · 2026-12-11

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
- **Last verified wave:** `386048b` calibrated 6,000 synthetic markets;
  `cc10d69` exercised paired registration on an invented release. `44e9bd0`
  and `24cd3cc` unified storage, `5e2c2e7` checked 74 manifest mutations.
  Root and Kernel2 checks passed on x86_64-linux; Kernel2 still skips step 2
  test 5 (protected-date admission and shared attempt/result rows).
- **Operations:** during Dec 11 maintenance all three nodes rebooted in sequence.
  Allow for a roughly two-minute recorder interruption on `prodesk7`; pods
  recovered and subsequent mirror and vault jobs succeeded. No payload review.
  The [new capacity guard](CLUSTER.md#capacity-guard) awaits Home Manager activation.
  Keep forward data sealed, including the former Oracle VM's `~/embargo/` copy.

## Wave 4 · from synthetic checks to a feasible comparison

Plan `e00d823`. Astra owns E1, D1 and F1; Opus owns E2, S1, L1 and O1
implementations in progress. Require E1 before scoring multi-frame replay.
The coordinator owns shared build wiring and the [research decisions](audit/decisions.md).

| ID · scope | State | Next action → evidence needed to close |
|---|---|---|
| E1 · fabric observations | Astra · `69628b6` | [Future mutation/removal](fabric/tests/test_adapters.py) preserves full packets. Rebuild legacy catalogs and isolate histories; benchmark per-frame CAS before scaling. |
| E2 · Pod E | Opus/Astra · [3,553 matched](docs/future-work.md#pod-e-replay-blocker) on 32 synthetic days | Plant beats both controls; noise loses. Verify eligible history and receipt times before any historical score. |
| S1 · selector | `a641060` · 6,000 fresh markets | [Factorial](docs/future-work.md): abstention saves costs on noise; ranking effect flips by plant. Keep both decisions separate. |
| D1 · Pod D | Astra · [35 calendar dates](docs/future-work.md#pod-d-feasibility), two delays, one cancellation | Prior archive pair found; direct BLS 403, zero certified receipts. Defer judged study pending prospective capture. |
| F1 · feed expansion | Astra · [644 feeds configured](wiki/architecture.md#daily-central-bank-snapshots), up from 642 | Historical parser checks passed for three series, fixtures verify delayed revisions and exclusions. Pending deployment and capture verification. |
| L1 · `fabric/transition` | Opus/Astra · [4 submissions, 3 settlements](fabric/tests/test_views_and_ledger.py) matched | Keep Python callers until unsupported inputs and cutover are resolved. |
| O1 · `ops/` | Validator complete | Replace `apply.sh`, `push.sh` and their harness with OCaml/Nix. Require all 74 mutations and stubbed deployment checks; no live rollout. |

Update each row at start, material result or blocker, and close. Include the
owner once assigned, revision, check or evidence link, and next decision.
Keep completed waves short here; preserve research outcomes in the
[plan](docs/future-work.md) and decisions in the append-only audit.

For historical qualifications see [findings](docs/findings.md),
[criteria](audit/criteria.md) and [decisions](audit/decisions.md). The previous
long handoff is at `git show ff4aa41:PROGRESS.md`.
