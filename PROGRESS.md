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

Base `5ab8a9b`. E1, S1, D1, L1 and O1 can start independently. E2 can develop
against fixtures in parallel; require E1 before scoring multi-frame replay.
The coordinator owns shared build wiring and the [research decisions](audit/decisions.md).

| ID · scope | State | Next action → evidence needed to close |
|---|---|---|
| E1 · fabric observations | Defect reproduced | [Future quotes change earlier citations](docs/future-work.md#pod-e-replay-blocker). Make decision packets identical across future variants and retain resolvable provenance. |
| E2 · Pod E | Replay blocked by E1 | Build a 60-second imbalance comparison in OCaml. Pass lag, missing-quote and null controls; verify eligible history and receipt times before any historical score. |
| S1 · selector | Baseline replayed | Cross the two rankings with the two entry rules on fresh synthetic markets. Report paired differences by family and matched entry rule. |
| D1 · Pod D | Source lead only | Count distinct BLS release dates with verifiable first releases and pre-deadline documents. Report exclusions and projected event rate before commissioning forecasts. |
| L1 · `fabric/transition` | One fixture matched | Compare OCaml/Python hashes, settlement and rejection across a wider [parity set](wiki/architecture.md#functional-migration-independent-work-packets). Block cutover on silent differences. |
| O1 · `ops/` | Validator complete | Replace `apply.sh`, `push.sh` and their harness with OCaml/Nix. Require all 74 mutations and stubbed deployment checks; no live rollout. |

Update each row at start, material result or blocker, and close. Include the
owner once assigned, revision, check or evidence link, and next decision.
Keep completed waves short here; preserve research outcomes in the
[plan](docs/future-work.md) and decisions in the append-only audit.

For historical qualifications see [findings](docs/findings.md),
[criteria](audit/criteria.md) and [decisions](audit/decisions.md). The previous
long handoff is at `git show ff4aa41:PROGRESS.md`.
