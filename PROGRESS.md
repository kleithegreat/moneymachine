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
- **Next:** [two synthetic packets](audit/context/2026-12-11-selector.md)
  gave identical correct picks across all selectors. Run `nix develop -c
  python -m pods.selector_trial --calibrate`; design a harder disagreement
  case and balance single, composite and null markets before judging agents.
  Pod D's next probe is successful on-time registration with and without documents.
- **Operations:** last documented rollout `d8bbc35` on Nov 25, not a current
  health check. [Runbook](CLUSTER.md). Check recorder freshness, mirror,
  disk headroom and power recovery on `prodesk7` (Nov 22 outage, ~4 h gap).
  Keep forward data sealed. No deployment implied by a code change.

For historical qualifications see [findings](docs/findings.md),
[criteria](audit/criteria.md) and [decisions](audit/decisions.md). The previous
long handoff is at `git show ff4aa41:PROGRESS.md`.
