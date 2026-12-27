# A · Payroll revisions

[Paper](../../../subprojects/payroll-revisions/whitepaper.pdf) · [LaTeX](../../../subprojects/payroll-revisions/whitepaper.tex) · [Proposal](proposal.md) · [Clock matrix and feasibility](feasibility.md) · [Survey record](../literature-receipts.md)

**Status: Parked (2026-12-14).** Not pursued for live-edge development following [Astra Run 1 Phase 1](../../../audit/context/2026-12-15-astra-run1-phase1.md) (irreducible event scarcity: ~3 clusters/90d).

Can Bureau of Labor Statistics (`BLS`) Employment Situation revision details predict two-year Treasury futures (`ZT`) drift between `08:45` and `15:00` New York time, after accounting for the headline surprise and initial reaction?

**Current status (proposed study; zero live or historical trades scored):**
- **Source eligibility:** FRED/ALFRED is rejected due to date-only `realtime_start` stamps and AI/ML/caching restrictions ([Wave 9 review](../../../audit/context/2026-12-13-wave9-sources.md)). Direct `bls.gov` release, archive, and v2 API endpoints returned HTTP 200 with a descriptive `User-Agent` ([Wave 10 probe](../../../audit/context/2026-12-13-wave10-probes.md#4-study-a--blsgov-access-probe)); record HTML site terms in [`venue/sources.toml`](../../../venue/sources.toml) before scheduled capture (the BLS v2 API omits publication timestamps).
- **Offline timeline controls:** Exercise the synthetic point-in-time timeline and lookahead negative controls via `nix run .#payroll-probe -- --test` ([`payroll_probe.ml`](../../../subprojects/payroll-revisions/payroll_probe.ml)). Freeze contract roll, conversion, and quote tolerances before inspecting real quotes, and compare any reading arm against a deterministic parser on identical pre-lock bytes.

Build the paper PDF from the repository root with `nix build .#whitepaper-payroll-revisions`.
