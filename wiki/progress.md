# Current handoff · 2026-12-27

**Three approved $0 workstreams complete.** No trading edge has been confirmed. See the [agenda](research/agenda.md).

- **28C historical ETF roster · PASS ([results](../audit/context/2026-12-27-28c-roster-results.md)):** 15 SEC Form N-CEN ZIPs (`2023q1`–`2026q3`, 18/19 requests HTTP 200, strictly `< 2026-11-01`, `ETF.TSV` skipped and all 99 unapproved `FUND_REPORTED_INFO.TSV` columns dropped). Reconstructed 3,133 year-end 2023 ETF roster rows (`2,900` known by `2023-12-31`, `214` 2023 FYE filed later, `19` spanning; `2,476` continuing, `260` terminated 2024–25, `244` missing subsequent, `16` iShares `2024-05` conflicts, `74` reused tickers). Both frozen cross-checks passed (`S000076615`/`NTZG` exited `2024-10`; `S000054693`/`BOTZ` continuing through `2025-11-30`).
- **28B blinded multi-exhibit review · synthetic prototype complete:** `mmtender blind-pack` / `blind-score` (`subprojects/tender-offers/filings/blind_review.{mli,ml}`) passed all 4 test executables including 12 multi-exhibit synthetic fixtures, redaction, `leak_check`, and protected-date refusal. Zero real 28B filings read.
- **H-1 (`BTC → IBIT`) · blockers diagnosed ([memo](../audit/context/2026-12-27-h1-blocker-diagnosis.md)):** Remains on **HOLD**. All 318/318 `pair_same_oid` BTC pairs are 4 Hyperliquid backstop-liquidation blocks on `2026-08-19` (`$24.1M`, `same_user = 0/318`); same-block R caliper scarcity (`3.05` free candidates/event, `0/25` matched at `flow >= $15M`, `S_flow > R_flow` in `40/58` matched pairs).

**Next decisions for Kevin:** (1) approve 28C Gate 2 (24-fund 2024–25 prospectus/rule isolation check retaining later exits); (2) approve a bounded real 28B blinded review sample using `blind-pack`; (3) decide whether to pre-register H-1b or formally park H-1. Keep the $0 data budget, Alpaca Basic delayed SIP rights, and Kalshi terms flagged before any price/target access.

[Coordinator procedure](coordinator.md) · [Shared rules](../AGENTS.md)