# Current handoff · 2026-12-11

**Objective:** measure what agents add to discovery, starting with candidate
selection and a working capture-to-score path. [Plan and priorities](docs/future-work.md).

- **Evidence:** [Study 1](audit/control-1/report.md) passed on a hinted synthetic
  plant. The [pilot](docs/findings.md) was underpowered for ordinary edges;
  zero reading-agent registrations came from a broken sandbox. No live edge established.
- **Working baseline:** `ff4aa41` introduced the fabric prototype. Pods A–E are
  research directions. The [execution subproject](subprojects/confirmation-wall/README.md)
  has a frozen design and partial implementation; Study 2 has no result.
- **Next:** connect a synthetic recorder frame to an as-of query, a baseline
  forecast and a resolved score. Verify capture coverage before choosing a real feed.
- **Operations:** last documented rollout `d8bbc35` on Nov 25, not a current
  health check. [Runbook](CLUSTER.md). Check recorder freshness, mirror,
  disk headroom and power recovery on `prodesk7` (Nov 22 outage, ~4 h gap).
  Keep forward data sealed. No deployment implied by a code change.

For historical qualifications see [findings](docs/findings.md),
[criteria](audit/criteria.md) and [decisions](audit/decisions.md). The previous
long handoff is at `git show ff4aa41:PROGRESS.md`.
