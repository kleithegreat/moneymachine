# GPT-6.3 Astra · Live-Edge Frontier Search Plan

[Research agenda](agenda.md) · [Source readiness](sources.md) · [Papers and proposals](papers.md) · [Confirmation Wall findings](findings.md) · [Decisions](../../audit/decisions.md)

## 1. Mandate & Division of Labor

**Finding a real, executable live edge is the #1 goal of `moneymachine`.** All verification infrastructure (`Kernel2`, `Paired_brier`, OCaml capture/fabric, synthetic benchmarks) exists to measure candidate edges honestly and kill false positives fast—not to displace live discovery.

We reserve **GPT-6.3 Astra** for the top of the funnel where its comparative advantage lives:

- **GPT-6.3 Astra (novel discovery & impossibility pruning):** Discovering non-obvious structural mechanisms, cross-contract constraints, and equilibrium/impossibility proofs that rule out hopeless directions before engineering spend.
- **Claude Opus 5.5 / Gemini 4 Neon (verification, capture & formalization):** Primary-source verification against live APIs/terms, OCaml receipt-logged capture pipelines on `prodesk7`, Lean formalization (`Kernel2`, `Fabric/Ledger.lean`), and prospective scoring ([Coordinator notes](../coordinator.md)).

## 2. The Six Hard Constraints (Design Box)

For current candidates and results see the [research agenda](agenda.md#active-priorities). [ADR 0009](../adrs/0009-flag-not-kill-terms-and-zero-budget.md) sets the current data budget at **$0**. Flag terms, licensing and US-access uncertainties for human review. Hold affected access pending a decision; reject a mechanism only on substantive evidence.

Every candidate edge—whether from existing [Studies A–E](papers.md) or newly proposed—must satisfy all six constraints:

1. **US-legal execution, no VPN/proxy:** The execution leg must be legally tradable from the US (for example: US-regulated event contracts such as Kalshi, US equities/ETFs/listed options, CME/CBOE futures and options, or US-accessible regulated crypto venues). Non-US public read-only APIs (such as Hyperliquid, Polymarket, or OKX) may serve only as *informational signals* where terms allow, never as the execution leg.
2. **Net-of-cost economic mechanism:** Must specify the exact executable instrument(s), realistic all-in friction (fees, half-spread, depth/slippage, borrow/funding/margin), and the **constrained counterparty or structural friction** explaining why simple mechanical bots have not already eliminated the edge.
3. **Clears the Confirmation Wall in 90–180 days:** Must estimate effective independent sample size $N_{\text{eff}}$ per 90 days (accounting for same-event/regime clustering) and 80%-power minimum detectable effect (MDE) so prospective scoring can separate signal from noise within 3–6 months.
4. **Clear headroom over a trivial mechanical baseline:** Must explain what a structural pricing model, cross-contract constraint, or primary-document synthesis captures that a 20-line statistical screen cannot (since [Agent Selection](agent-selection/index.md) and [Learned Discovery](learned-discovery/index.md) showed cheap screening already captures ~95–99% of Bayes gain on clean numeric tables).
5. **Homelab point-in-time capture:** Public, free, or modest-cost data that can be prospectively receipt-logged (`known_at <= decision_time`) on `prodesk7` ([Cluster workloads](../cluster.md)), with no exchange co-location or sub-second HFT.
6. **Protected-data isolation:** Zero access to `data/holdout/`, `~/embargo/`, or the `[2026-11-01, 2027-01-31)` forward window ([`AGENTS.md`](../../AGENTS.md)). Live tests start strictly as fresh prospective cohorts on newly verified or explicitly eligible feeds.

## 3. Three-Phase Execution Protocol

### Phase 1 · Global Frontier Map & Portfolio Pruning (1–2 turns, GPT-6.3 Astra)

- **1A. Kill-audit of existing Studies A–E:** Evaluate [A · Payroll revisions](payroll-revisions/index.md), [B · Milestone delays](milestone-delays/index.md), [C · Panama Canal](panama-canal/index.md), [D · Weather markets](weather-markets/index.md), and [E · Funding dispersion](funding-dispersion/index.md) under the six constraints. For each, either produce a crisp impossibility / noise-floor / crowding / baseline-dominance kill argument, or identify its single sharpest US-executable live-edge pivot.
- **1B. Broad search across five orthogonal archetypes (8–10 new candidates total):**
  1. *Combinatorial, cross-contract & settlement-rule mispricings* (US-regulated event contracts: conditional/multi-bracket/calendar inconsistencies, contract-wording edges).
  2. *Listed derivatives, volatility surface & corporate-action / ETF mechanics* (US equities/ETFs/options/futures: discrete dividends, early-exercise/borrow quirks, ETF creation-redemption/rebalance/leveraged-decay dislocations).
  3. *Primary-document, registry & regulatory-delta catalysts* (SEC filings, ClinicalTrials.gov protocol diffs, FDA/FERC/FCC/court/patent dockets where structured synthesis beats keyword parsers).
  4. *Cross-venue price discovery & basis/lead-lag* (global public feeds -> US-executable futures, ETFs, or event contracts at minute-to-hour horizons).
  5. *Wildcard structural mechanism* outside archetypes 1–4.
- **1C. Unified EVOI Scoring Matrix:** Require one comparable table covering A–E plus all new candidates with: Candidate & Archetype, US-Executable Venue, Counterparty / Why It Persists, Est. 90-Day $N_{\text{eff}}$ & MDE, Strongest 20-Line Baseline + Structural Headroom, `prodesk7` PIT Capture Feasibility, and Single Deadliest Kill Assumption + Cheapest 48-Hour Falsification Test.
- **Gate 1 (Primary-Source Verification — Opus 5.5 / Gemini 4 Neon):** Tag every Astra claim about fees, APIs, terms, liquidity, and US availability `[UNVERIFIED]` until checked against primary docs or read-only live metadata probes. Human + coordinator select **2–3 finalists** for Phase 2.

### Phase 2 · Verified Mechanism Derivation & Impossibility Ceiling (2–3 turns max per finalist, offline)

Run one dedicated Astra session per finalist **with web/arXiv search disabled**, supplying only primary-verified venue rules, fee schedules, settlement wording, API schemas, and observed spread/depth summaries (never holdout data). Require three outputs:

1. **Formal structural model / pricing constraint / update rule** (ready to translate into OCaml).
2. **Explicit impossibility / ceiling check:** Explicitly reward Astra for proving a finalist cannot clear all-in costs or the 90–180d Confirmation Wall before any capture code is written.
3. **Pre-registered prospective kill-test specification:** Decision clock, universe, dumb baseline, challenger, primary scoring metric (e.g. [`paired_brier.ml`](../../fabric/transition/paired_brier.ml) or net-of-cost mark-to-market return), minimum $N$, and stop/promote rules.

**Gate 2 (Human decision):** Approve **1–2 surviving finalists** for prospective capture and shadow scoring (plus any modest vendor/feed spend).

### Phase 3 · Engineering & Prospective Shadow Kill-Test (Opus 5.5 / Gemini 4 Neon)

- Record primary source terms and rate limits in [`venue/sources.toml`](../../venue/sources.toml).
- Implement receipt-logged OCaml capture on `prodesk7` ([Cluster workloads](../cluster.md)) and lock the scientific vs. operational identity manifest ([`manifest.ml`](../../fabric/transition/manifest.ml)).
- Run a **2–6 week prospective shadow kill-test** measuring real spreads, receipt latency, and baseline-vs-challenger lift. Advance to small-size live execution validation only if lift survives realistic costs.

## 4. Anti-Drift & Evidence Logging Rules

- **Hard turn budget:** 1–2 turns for Phase 1, 2–3 turns per finalist in Phase 2. Never follow up with open-ended `"amazing, complete this"` prompts.
- **No web search in Phase 2:** Self-contained verified specs prevent Astra from wandering onto unrelated arXiv problems.
- **Explicit negative constraints:** Never relax the six constraints, never assume institutional feeds (`CME`/`OPRA`/Bloomberg) unless explicitly budgeted, never assume US-blocked execution, and never retreat to frictionless continuous-time toy models.
- **Append-only audit trail:** Record frozen specifications, served model, primary-source evidence, checks and verdicts in dated `audit/context/` memos. Link decisions from `audit/decisions.md`. Keep raw prompts, transcripts, payloads and secrets outside Git ([ADR 0010](../adrs/0010-three-layer-knowledge-layout.md)).

## 5. Prompt Templates

### Phase 1 Prompt Template (Global Frontier Map & Pruning)

```text
You are advising a small quantitative trading & AI research lab whose #1 goal is finding a real, US-executable live trading edge. Do not invent code, and do not drift onto unrelated academic problems.

HARD CONSTRAINTS (fixed; do not relax):
1. US-legal execution without VPNs or proxies (e.g., US-regulated event contracts, US equities/ETFs/listed options, CME/CBOE futures/options, US-accessible regulated crypto). Non-US public APIs may be used only as read-only informational signals if terms permit.
2. Must name the executable instrument(s), realistic all-in costs (fees, spread, slippage, funding/borrow), and the constrained counterparty or structural friction explaining why simple bots have not closed it.
3. Must produce enough independent observations (N_eff per 90 days) to clear statistical confirmation within 90-180 days.
4. Must have genuine structural headroom over a 20-line statistical baseline (screening/simple regression).
5. Find a $0 route with prospective receipt logging on one homelab node (minute-to-day horizons, no co-location/HFT). Flag terms and access uncertainties for human review; do not reject on terms alone.
6. No lookahead and no reliance on unavailable historical tick/quote reconstructions; evaluate prospectively from timestamped receipts.

TASK:
Part A — Audit our 5 existing proposals under these 6 constraints:
  A: BLS Employment Situation revision details -> 2Y Treasury futures (ZT) 08:45-15:00 ET drift (~12 events/yr).
  B: ClinicalTrials.gov v2 + SEC EDGAR diffs -> biotech milestone delay forecasts (Monday clock, 90d horizon).
  C: Panama Canal congestion/disruptions -> exposed US importer equity spreads.
  D: NWS Chicago AFD text + 31-member GEFS 06Z-06Z -> KORD next-day TMAX bracket markets.
  E: Cross-venue perp predicted funding dispersion (Binance/OKX/Bybit) -> 15m relative returns (note: Binance/Bybit geo-blocked from US; Tardis raw gaps).
For each of A-E, give either a sharp kill argument (impossibility, noise floor, crowding, baseline dominance, or US-execution block) OR its single highest-EVOI pivot.

Part B — Propose 8-10 genuinely distinct new candidates spanning 5 archetypes:
  1. Combinatorial / cross-contract / settlement-rule mispricings (e.g. US-regulated event contracts).
  2. Listed derivatives, vol-surface, corporate-action, or ETF/leveraged-product mechanics.
  3. Primary-document / registry / regulatory-delta catalysts where structural synthesis beats keyword regex.
  4. Cross-venue price discovery / basis / lead-lag into US-executable instruments.
  5. One wildcard structural mechanism outside 1-4.

Part C — Output ONE unified ranking table covering A-E + your new candidates with columns:
  Rank | Candidate & Archetype | US-Executable Leg & Venue | Constrained Counterparty / Why It Persists | Est. 90d N_eff & Confirmable MDE | Strongest 20-Line Baseline & Structural Headroom | Homelab PIT Capture Feasibility | Single Deadliest Kill Assumption & Cheapest 48h Falsification Test

Mark any fee schedule, API field, or contract rule you have not directly seen in this prompt as [UNVERIFIED]. Stop after the table and top-3 selection recommendation.
```

### Phase 2 Prompt Template (Per-Finalist Mechanism & Impossibility Check)

```text
Run offline (no web search). Treat ONLY the verified venue rules, fee schedules, settlement wording, API schemas, and observed liquidity/spread summaries below as ground truth. Do NOT change the problem statement, do NOT add extra features, and do NOT invent unverified data fields.

FINALIST: <name>
VERIFIED SPEC & OBSERVED QUOTES/FEES:
<paste Gate 1 verified primary docs, contract wording, fee schedule, and sample book/volume stats>

DELIVERABLES (3 parts only, then stop):
1. Structural Model: Derive the exact pricing constraint, arbitrage/hedging bounds, or probabilistic update rule from the verified mechanics above.
2. Impossibility / Ceiling Check: Attempt to DISPROVE profitability. Bound the maximum theoretical edge after fees, spread, borrow/margin, and latency, and compare it against the 90-180 day 80%-power MDE given realistic N_eff. If the math says it dies, state the kill proof clearly.
3. Prospective Kill-Test Spec: If not killed in (2), specify the exact decision clock, eligible universe, 20-line dumb baseline, challenger rule, primary metric, minimum independent N, and pre-registered stop/promote criteria for a 2-6 week prospective shadow run.
```
