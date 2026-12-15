# ADR-0008: Price-Blind, Zero-Cost, Pre-Registered Kill Tests; Embargo Protection

- **Status:** Accepted 2026-12-15. Records the practice used since Wave 13 (decision log, 2026-12-15 05:43 UTC (00:43 EST) onward).

## Context

Live-edge candidates ([ADR 0007](0007-live-edge-pivot-and-parking.md)) arrive faster than they can be confirmed. Looking at returns before a rule is frozen invites selection. Reading the forward window would spend the only clean out-of-sample period.

## Decision

1. **Freeze, then fetch.** Commit the classifier, sample, baseline and pass/kill thresholds before fetching the evaluation sample (for example, `9e87c30b` froze the `8-K 5.02` classifier before the 2026 fetch).
2. **Price-blind and `$0` first.** The first test of a mechanism reads filings, rules and metadata, never prices or returns, and spends nothing ([ADR 0009](0009-flag-not-kill-terms-and-zero-budget.md)). Each test names a cheap baseline it must beat.
3. **Record the verdict.** Each test gets one memo in `audit/context/` (PASS, KILL or HOLD, with counts) and a short pointer in `audit/decisions.md`. Say whether a failure was broken machinery, inconclusive evidence or evidence against the hypothesis.
4. **Embargo.** No research access to `data/holdout/`, `~/embargo/` or anything dated in the forward window `[2026-11-01, 2027-01-31)` without the human's explicit release, in copies and derivatives too. Touch window URLs only with metadata checks (`HEAD`), use synthetic fixtures in tests, and log any access as an "access record" entry in `audit/decisions.md`. [`audit/holdout.json`](../../audit/holdout.json) holds the hashes of the sealed holdout files.

## Consequences

- A KILL is cheap and final for its frozen rule. It is reopened only through a new frozen rule on a fresh sample, as each memo's reopening trigger states.
- A PASS earns only the next gate, never a trading claim.
- Prospective capture that needs the forward window waits for release or for 2027-02-01.
