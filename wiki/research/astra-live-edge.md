# Live-Edge Frontier Search Plan (historical · 2026-12-15)

> **Historical record.** This December 15, 2026 search plan guided Runs 1–4 and is preserved for provenance and its six design constraints. Current candidate states, holds, and reopening conditions live in the [research agenda](agenda.md#active-priorities) and [current handoff](../progress.md). Active role and model rules live in [`AGENTS.md`](../../AGENTS.md) and [coordinator procedure](../coordinator.md).

[Research agenda](agenda.md) · [Source readiness](sources.md) · [Papers and proposals](papers.md) · [Confirmation Wall findings](findings.md) · [Decisions](../../audit/decisions.md)

## 1. Historical scope

This plan structured the December 2026 frontier search for a reproducible, US-executable live trading edge across the five original study proposals (Studies A–E) and newly proposed market mechanisms, pairing structural mechanism derivation and impossibility checks with primary-source verification and receipt-logged capture.

## 2. The Six Hard Constraints (Design Box)

For current candidates and results see the [research agenda](agenda.md#active-priorities). [ADR 0009](../adrs/0009-flag-not-kill-terms-and-zero-budget.md) sets the current data budget at **$0**. Flag terms, licensing, and US-access uncertainties for human review. Hold affected access pending a decision; reject a mechanism only on substantive evidence.

Every candidate edge—whether from existing [Studies A–E](papers.md) or newly proposed—must satisfy all six constraints:

1. **US-legal execution, no VPN/proxy:** The execution leg must be legally tradable from the US (for example: US-regulated event contracts such as Kalshi, US equities/ETFs/listed options, CME/CBOE futures and options, or US-accessible regulated crypto venues). Non-US public read-only APIs (such as Hyperliquid, Polymarket, or OKX) may serve only as *informational signals* where terms allow, never as the execution leg.
2. **Net-of-cost economic mechanism:** Must specify the exact executable instrument(s), realistic all-in friction (fees, half-spread, depth/slippage, borrow/funding/margin), and the **constrained counterparty or structural friction** explaining why simple mechanical bots have not already eliminated the edge.
3. **Clears the Confirmation Wall in 90–180 days:** Must estimate effective independent sample size $N_{\text{eff}}$ per 90 days (accounting for same-event/regime clustering) and 80%-power minimum detectable effect (MDE) so prospective scoring can separate signal from noise within 3–6 months.
4. **Clear headroom over a trivial mechanical baseline:** Must explain what a structural pricing model, cross-contract constraint, or primary-document synthesis captures that a 20-line statistical screen cannot (since [Agent Selection](agent-selection/index.md) and [Learned Discovery](learned-discovery/index.md) showed cheap screening already captures ~95–99% of Bayes gain on clean numeric tables).
5. **Homelab point-in-time capture:** Public, free, or modest-cost data that can be prospectively receipt-logged (`known_at <= decision_time`) on the [homelab cluster](../cluster.md), with no exchange co-location or sub-second HFT.
6. **Protected-data isolation:** Zero access to `data/holdout/`, `~/embargo/`, or the `[2026-11-01, 2027-01-31)` forward window ([`AGENTS.md`](../../AGENTS.md)). Live tests start strictly as fresh prospective cohorts on newly verified or explicitly eligible feeds.

## 3. Three-Phase Execution Protocol (historical)

The plan proposed three stages. The descriptions below specify the intended workflow; see the [agenda](agenda.md) for completed work.

- **Phase 1 (Global Frontier Map & Portfolio Pruning):** Audited [Studies A–E](papers.md) under the six constraints, proposed candidates across five archetypes (combinatorial/settlement rules, listed derivatives/ETF mechanics, primary-document/regulatory deltas, cross-venue lead-lag, and wildcard mechanisms), and ranked them in one comparable matrix. Gate 1 tagged every unverified fee, API, liquidity, or terms claim `[UNVERIFIED]` until checked against primary documentation or read-only metadata probes.
- **Phase 2 (Verified Mechanism Derivation & Impossibility Ceiling):** Operated offline using only Gate 1 primary-verified rules, fee schedules, settlement wording, and observed spread/depth summaries to derive a formal structural rule, an explicit impossibility or cost-ceiling check, and a pre-registered prospective kill-test specification (e.g., [`paired_brier.ml`](../../fabric/transition/paired_brier.ml) or net-of-cost return). Gate 2 required human approval before capture or spend.
- **Phase 3 (prospective test):** This would require primary terms and rate limits in [`venue/sources.toml`](../../venue/sources.toml), receipt-logged OCaml capture ([cluster workloads](../cluster.md)) and locked identity manifests ([`manifest.ml`](../../fabric/transition/manifest.ml)).

## 4. Anti-Drift & Evidence Logging Rules (historical)

- **Turn limits and offline Phase 2:** Phase 1 was bounded to 1–2 turns and Phase 2 to 2–3 offline turns per finalist so verified specs could not drift into unrelated problems.
- **Fixed constraints:** The protocol prohibited relaxing the six constraints, assuming unbudgeted institutional feeds, assuming US-blocked execution, or retreating to frictionless continuous-time toy models.
- **Append-only audit trail:** Frozen specifications, served models, primary-source evidence, checks, and verdicts were recorded in dated `audit/context/` memos linked from `audit/decisions.md`. Raw prompts, transcripts, payloads, and secrets stay outside Git ([ADR 0010](../adrs/0010-three-layer-knowledge-layout.md)).
