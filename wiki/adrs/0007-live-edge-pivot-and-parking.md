# ADR-0007: Live Edge as Goal 1; Parking Unpursued Subprojects

- **Status:** Accepted. Human directive 2026-12-15 03:11 UTC (2026-12-14 22:11 EST); parking approved 2026-12-15 04:59 UTC (2026-12-14 23:59 EST).

## Context

No prospective real-world hypothesis had been scored. Studies A–E were still in pre-spend feasibility review. Synthetic benchmarks (S1–S4b, Project F) showed simple statistical screening captures about 95–99% of Bayes gain on clean tables.

## Decision

1. **Goal 1 is a real, US-executable live trading edge.** Verification and benchmark machinery serve that goal. Candidates are ranked by the six constraints in the [Astra live-edge plan](../research/astra-live-edge.md): US-legal execution, all-in friction, the 90–180-day confirmation wall, baseline headroom, point-in-time capture on `prodesk7`, and protected data.
2. **Park Studies A, B, C and E** (`payroll-revisions`, `milestone-delays`, `panama-canal`, `funding-dispersion`) under [`subprojects/parked/`](../../subprojects/parked/README.md). Their whitepaper Nix checks stay. Study D (`weather-markets`) stays in `subprojects/` only as a conditional pivot.
3. Candidates go through Gate 1 (primary-source checks), Phase 2 (offline mechanism and impossibility bounds), then a pre-registered kill test ([ADR 0008](0008-price-blind-kill-tests-and-embargo.md)).

## Consequences

- Current candidates and verdicts live in [progress](../progress.md) and the [research agenda](../research/agenda.md).
- Parked work is kept intact but not extended.
- **Reverse:** `git mv` a parked subproject back only if a new structural pivot clears all six constraints. Supersede this ADR if Phases 1–2 yield no verified survivor or the human reprioritizes scientific benchmarking.
