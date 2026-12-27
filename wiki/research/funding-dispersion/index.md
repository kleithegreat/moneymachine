# E · Funding dispersion

[Paper](../../../subprojects/funding-dispersion/whitepaper.pdf) · [LaTeX](../../../subprojects/funding-dispersion/whitepaper.tex) · [Proposal](proposal.md) · [Field and timing checks](feasibility.md) · [Survey record](../literature-receipts.md)

**Status: Parked (2026-12-14).** Not pursued for live-edge development following [Astra Run 1 Phase 1](../../../audit/context/2026-12-15-astra-run1-phase1.md) (no lawful US replication leg without VPN/proxy).

Does a change in predicted perpetual funding relative to peer venues forecast the next 15-minute relative return? Testing this requires three comparable venues, continuous warm-up history, and a monthly symbol roster fixed before observing returns.

**Current status (pre-spend feasibility only; no scored return claims):**
- **Synthetic counterexamples pass:** `nix run .#funding-probe` ([`funding.ml`](../../../subprojects/funding-dispersion/funding.ml)) runs 23 gate checks demonstrating how stale peer feeds or forward-filled CSVs create spurious 15-minute funding dispersion (`+1.0 bp/h` when true dispersion change is zero), and enforces decoupled quote/funding stress tests and zero-lookahead outage recovery.
- **3-venue equivalence and overlap remain unresolved:** See [field and timing qualification](feasibility.md) for exchange-specific field definitions, Wave 9 documentation checks, and Wave 10 live REST probe results (OKX HTTP 200 across `549` live linear USDT perpetuals vs. Binance `451` and Bybit `403` US-host geo-blocks). Resolve 3-venue symbol overlap and Tardis vendor mappings before any paid data purchase.

Build the paper PDF from the repository root with `nix build .#whitepaper-funding-dispersion`.
