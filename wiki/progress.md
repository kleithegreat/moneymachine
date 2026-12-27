# Current handoff · 2026-12-27

**28B leads (`12/60` listed odd-lot offers verified blinded). 28C is on HOLD after Gate 2. H-1 is parked.** See the [agenda](research/agenda.md).

- **28B operating-company odd-lot buybacks · PASS on prevalence ([results](../audit/context/2026-12-27-28b-blind-review-results.md), `1d20c87a`):** Blinded review of all 60 pre-cutoff SC TO-I originals found **`5/60` listed fixed-price odd-lot** (`53.7/644`, `5.0/yr`, 95% exact HG CI `[20, 115]`) and **`7/60` listed Dutch odd-lot** (`75.1/644`, `6.9/yr`, CI `[33, 142]`) — **`12/60` (20.0%, `11.9/yr`, CI `[72, 204]`)**. Old `Clauses.read` scored `0/5` recall (`0` FP).
- **28C forced ETF rebalancing · HOLD ([Gate 1 roster PASS](../audit/context/2026-12-27-28c-roster-results.md) · [Gate 2 prospectus HOLD](../audit/context/2026-12-27-28c-prospectus-results.md)):** 24-fund 2024–25 check (19 continuing, 5 exited, 62 isolated filings) found **0/24** disclosing full advance weights, **0/24** committing to single-session closing-auction execution (`EZM` explicitly notes multi-day), **19/24** omitting exact effective/reference dates (`3/5` stated cluster on 3rd Friday), and material 2024–25 rule churn (`AIA`, `ERET`, `RNSC→FSGS`). Do not pursue volume feeds until dated index-provider rulebooks + advance weights exist.
- **H-1 (`BTC → IBIT`) · PARKED ([diagnosis](../audit/context/2026-12-27-h1-blocker-diagnosis.md), `1d20c87a`):** Archive preserved; reopen only via a fresh pre-registered H-1b.

**Next:** (1) **28B:** verify `$0` US retail broker odd-lot certification/settlement/return mechanics (Schwab/Fidelity, public docs only — no account contact) and design a frozen pre-cutoff historical price/completion screen (separating fixed USD vs. Dutch auction) for approval; (2) keep `$0` budget, Alpaca Basic delayed SIP rights, and Kalshi flags unchanged before any price/target access.

[Coordinator procedure](coordinator.md) · [Shared rules](../AGENTS.md)