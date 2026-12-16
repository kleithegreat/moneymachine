# Duet closeout · desktop checks

2026-12-16, GPT-6.3 Astra. GitHub reported #18–47 as 30 open drafts.
All 30 fetched topic heads were ancestors of `duet/closeout-integration`
`d163235416a55d7ecf1bd753864087abb9f81e84`. The last first-parent
diff changes only `numerics_audit_test.ml`. Against `a479fc17`, Git
diff checks and `nix run .#guard -- check a479fc17` passed (disposable
staged tree). No merge into main.

Both `e678551f` and `d1632354` passed desktop Nix `pod-experiments`, `ingest-ocaml`,
`fabric-proofs`, `wiki-links`, `wiki-style`, `progress-cap`, `wiki-site`,
guard and diff checks; installed `ibit_rehearsal` returned the expected
verdict for all 14 synthetic cases on each revision. Its positive case **plants** source
support. The archive witness still retains every BTC leg in memory;
the closeout supplies a plan, not a bounded implementation. No source
or target observations used for these checks.

## Alpaca Basic

Public documentation checked 2026-12-16 17:41–17:42 UTC (12:41–12:42 EST). SHA-256 of
HTTP response bodies via `curl -fsSL`:

| Page | SHA-256 |
|---|---|
| [Plans](https://docs.alpaca.markets/docs/about-market-data-api) | `b0f3e3bdc4d41c9ffce8db9750c7b4e04ca93ec8c66cb061cf5f18ed761d3ff5` |
| [FAQ](https://docs.alpaca.markets/docs/market-data-faq) | `8fca98677607d820d5690dab1a4802986d8deb0bf120092fd4c3e7c435f1794d` |
| [Paper trading](https://docs.alpaca.markets/docs/paper-trading) | `91b9c24c164f4640cfbb69a0585053cf59299b76bf1842922d3ad2a2ba4aecb7` |
| [Quotes](https://docs.alpaca.markets/us/reference/stockquotes-1.md) | `f8ff2eb30d5fd97e0a07cd5a3cdcb8404c03da3b11305a16f8dd7b243f8ef5f7` |

The human reported opening a free account. Basic is a data plan shared
by paper and live accounts. The general historical SIP `end` restriction
is ≥15 minutes old, but the paper trading page explicitly limits Paper
Only users to IEX. Simulated fills against national best prices do not
grant access to that feed. Verify account type, classification, agreements
and permission for automated historical SIP research and retention before
[H-1](2026-12-15-hl-ibit-archive-h1.md) target requests. No account login,
entitlement test, coverage claim or change in authorization.

## Follow-up · Alpaca support

2026-12-16 17:58 UTC (12:58 EST). The account holder relayed an
automated support reply specific to Paper Only on Basic. It confirms
historical US stock and ETF SIP trades and quotes older than 15 minutes
may be retrieved and stored locally for personal, non-commercial
backtesting, within plan limits. Specify `feed=sip` explicitly; IEX is
the real-time Basic feed. No redistribution or customer-facing use.
Brokerage approval or funding alone does not expand market data rights.

This supports H4 for that narrow use. It is not the signed agreement,
a technical entitlement test or evidence of historical IBIT coverage.
Verify account classification, accepted terms and any retention limits.
Keep raw quotes out of public artifacts. Check timestamp semantics,
corrections and sequencing before the blind coverage audit. H12 and
the inclusive pre-cutoff bounds still apply; no target request made.
