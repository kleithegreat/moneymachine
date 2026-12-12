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
- **Verification:** Wave 4 root Nix checks on x86_64-linux, including
  Lean, OCaml, ty and 340 Python passes with one expected failure.
  Kernel2's separate Wave 3 check still skips step 2 test 5 (protected-date
  admission and shared attempt/result rows).
- **Next:** establish receipt, clock and gap coverage on explicitly eligible
  inputs. Freeze the next comparison before scoring. Measure end-to-end
  ingestion and search cost before scaling.
- **Operations:** during Dec 11 maintenance all three nodes rebooted in sequence.
  Allow for a roughly two-minute recorder interruption on `prodesk7`; pods
  recovered and subsequent mirror and vault jobs succeeded. No payload review.
  The [new capacity guard](CLUSTER.md#capacity-guard) awaits Home Manager activation.
  Keep forward data sealed, including the former Oracle VM's `~/embargo/` copy.

## Wave 5 · evidence coverage and unscreened agent selection

Base `88a2122`. Astra integrates; use the [decision log](audit/decisions.md)
and [research plan](docs/future-work.md) for evidence from earlier waves.

| ID · scope | State | Next action → evidence needed to close |
|---|---|---|
| S2 · selector | Astra · protocol `7fae617`, generator `2e4f2f2` · [locked decisions](audit/context/2026-12-12-selector.md) | Both main vectors agree. Grade after commit; compare entry, ranking and control stability. |
| E3 · Pod E | Opus/Astra · `c290a9e` · [synthetic inventory](fabric/ocaml/test/coverage_test.ml) | Clock, conflict and gap probes passed. Need eligible receipts before historical replay. |
| F3 · daily feeds | Astra · `a5be721` · May 1–7 2024 requests decoded 5+5 FX and 4 Selic dates | Synthetic recorder → CAS → PIT passed. Deployed digest maps to `d8bbc35`, before the new feeds; no live bank capture established. |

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
