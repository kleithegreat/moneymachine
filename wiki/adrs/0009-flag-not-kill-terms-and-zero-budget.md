# ADR-0009: Flag, Don't Kill, on Terms; `$0` Data Budget

- **Status:** Accepted. Human directive 2026-12-15 14:54 UTC (09:54 EST). Refines [ADR 0003](0003-pragmatic-licensing-metadata.md).

## Context

Gate 1 audits closed Kalshi and Coinbase CDE partly on their developer and data terms. That ruled out sources for legal reasons a human had not reviewed. Paid feeds (Alpaca Algo Trader Plus, `$99/mo`) were the next step for F1/F2, and no spend was approved.

## Decision

1. **Never rule out a source or venue on terms alone.** Record every terms, legal or US-access caveat as a **FLAG** with quotes and links for human review. A KILL needs economic or empirical evidence (cost, data semantics, breadth, baseline). Terms can be noted beside a KILL but are never its basis.
2. **`$0` budget.** No paid data, subscriptions or venue fees without the human's explicit approval. Look for free routes first: existing Hyperliquid recordings (`mmrec`/`mmvault`), personal-account access, and free SEC and equity sources.
3. Tag each source's `license_class` in `venue/sources.toml` as ADR 0003 describes.

## Consequences

- Kalshi becomes FLAG, not BLOCK. Coinbase CDE stays a KILL on its daily-only open interest and fixed fees, with its terms flagged.
- The human decides on terms and spend. Agents supply the evidence.
- **Reverse:** a later human directive on spend or terms.
