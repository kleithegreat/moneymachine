# Research reading map

For the next decision see the [current handoff](../progress.md).

## Planning, gates, and runnable checks

- [Research agenda](agenda.md) — candidate decisions, evidence and reopening conditions
- [Source readiness](sources.md) — live-edge and empirical source gates, licensing metadata, and data leads
- [Runnable offline experiments](experiments.md) — synthetic probes and local replay commands
- [Data fabric architecture](../architecture.md) — point-in-time storage, replay rules, and F1/F2 pipeline
- [Wave 28 data-feasibility protocols](wave28.md) — bounded checks for 13F clocks, tender offers, operating-company buybacks, and ETF volume

## Candidate trading families

- **Closed-end fund tenders and buybacks:** [24C tender memo](wave24/24c-cef-shadow-nav.md) · [Wave 28 tender and buyback protocols](wave28.md#operating-company-buybacks) · [Tender feasibility contract](../systems/tender-feasibility.md)
- **Forced ETF rebalancing and ownership:** [24H forced rebalancing memo](wave24/24h-forced-rebalancing.md) · [Forced ETF feasibility harness](forced-etf-feasibility.md) · [24F creation pressure memo](wave24/24f-etf-creation-pressure.md) · [Shared ETF ownership](shared-ownership.md) · [N-PORT ledger contract](../systems/nport-ledger.md)
- **Leveraged-ETF reset (F3):** [F3 selectors](../systems/f3-selectors.md) · [F3 flow proxy](../systems/f3-flow-proxy.md)
- **13F manager-family cascades:** [13F effective sample size](thirteenf-effective-sample.md) · [13F reconciliation and harness](../systems/thirteenf-harness.md) · [13F acceptance and receipt clocks](../systems/thirteenf-clocks.md)
- **Hyperliquid BTC → IBIT:** [H-1 diagnostics](../systems/h1-diagnostics.md) · [IBIT desktop handoff](../systems/ibit-handoff.md) · [IBIT SIP quote evidence](../systems/ibit-sip-evidence.md)
- **Other candidate families:** [Wave 24 candidate index](wave24/index.md), covering [24B preferred relative value](wave24/24b-preferred-relative-value.md), [24D dividend reinvestment](wave24/24d-dividend-reinvestment.md), [100-document dividend plan audit](dividend-plan-audit.md), [24A Wikimedia attention](wave24/24a-wikimedia-attention.md), [24E patent families](wave24/24e-patent-families.md), and [24G cross-listed delay](wave24/24g-cross-listed-delay.md)

## Evaluation methodology, simulators, and agent benchmarks

- [Confirmation Wall](confirmation-wall/index.md) — `Kernel2` simulator, verification scope, Stage 6 reference proofs, archived v1 specs and [findings index](findings.md)
- [Study 1 positive-control report](../../audit/control-1/report.md) — synthetic search positive control
- [Agent Selection](agent-selection/index.md) — isolating selection and abstention from candidate search
- [Learned Discovery](learned-discovery/index.md) — synthetic formula-proposal benchmarks and exact subset solvers
- [Point-in-time leakage audit (Wave 21C)](leakage-audit-21c.md) — synthetic lookahead tests across candidate modules

## Working papers and empirical study proposals

- [Working papers and proposals](papers.md) — active and parked manuscripts under `subprojects/`
- Empirical proposals: [A · Payroll revisions](payroll-revisions/index.md) · [B · Milestone delays](milestone-delays/index.md) · [C · Panama Canal](panama-canal/index.md) · [D · Weather markets](weather-markets/index.md) · [E · Funding dispersion](funding-dispersion/index.md)
- [Literature survey receipts](literature-receipts.md) — provenance hashes and verification limits for supplied surveys

## Historical plans, briefs, and background surveys

Material below is historical context and never serves as active instructions:

- [Live-edge frontier search plan](astra-live-edge.md) — December 2026 search protocol and six design constraints
- [Literature survey prompts](literature-prompts.md) — archived Deep Research prompt scopes
- Historical program briefs (verify feasibility before reuse): [earlier-cutoff arm](../../audit/program/briefs/5-earlier-cutoff.md) · [unhinted search DSL](../../audit/program/briefs/6-unhinted-search-dsl.md)
- Background survey archive in [`wiki/research/library/`](library/), including [free data sources](library/2026-11-11-argon-free-data-sources-audit.md), [multi-agent strategy research](library/2026-11-13-argon-multiagent-strategy-research.md), and [harness vs. model effects](library/2026-11-18-gemini-harness-vs-model.md). Archived survey exports retain their original `start_span`/`end_span` citation markers as export artifacts.
