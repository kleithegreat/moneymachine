# Research agenda

We want a repeatable strategy for a $5,000 US account. Compare it with a simple mechanical alternative after costs, using only information available at each decision. Estimate whether [90–180 days of fresh evidence](../adrs/0007-live-edge-pivot-and-parking.md) could distinguish them.

The [handoff](../progress.md) identifies the current task. The conditions below explain what could change our minds. They grant no access or spending authority. Keep the [$0 data budget](../adrs/0009-flag-not-kill-terms-and-zero-budget.md) and [price-blind evaluation rules](../adrs/0008-price-blind-kill-tests-and-embargo.md).

## Active priorities

| Candidate | Evidence | What would change the decision? |
|---|---|---|
| [Operating-company buybacks](wave28.md#operating-company-buybacks) · **top priority, prevalence PASS** | [Blinded review of 60 originals](../../audit/context/2026-12-27-28b-blind-review-results.md) found **5/60** listed fixed-price odd-lot (`5.0/yr`, CI `[20,115]/644`) and **7/60** listed Dutch odd-lot (`6.9/yr`, CI `[33,142]/644`) — **12/60 combined (`11.9/yr`)**. Old `Clauses.read` got 0/5 recall. | Verify US retail broker odd-lot certification/settlement/return timing (no account action yet) and design a frozen pre-cutoff historical price/completion screen. |
| [Forced ETF rebalancing](forced-etf-feasibility.md) · **on hold** | [N-CEN roster PASS](../../audit/context/2026-12-27-28c-roster-results.md) (3,133 ETFs). [Gate 2 24-fund check](../../audit/context/2026-12-27-28c-prospectus-results.md): **0/24** advance weights, **0/24** closing-auction commitments, **19/24** omit effective/reference dates, churn in `AIA`/`ERET`/`RNSC→FSGS`. | Establish dated index-provider rulebooks + advance weight announcements before pursuing volume feeds or N-PORT sizing. |
| [Closed-end fund tenders](../systems/tender-feasibility.md) · on hold | Of [24 originals](../../audit/context/2026-12-26-28b-layout.md), two had listed common shares and one of those had all three entry terms detected. | Resolve date and size conflicts before estimating how many offers qualify. The provisional fund thresholds apply only to this study. |

## Deferred studies

| Candidate | Why it stopped | Reopening condition |
|---|---|---|
| [BTC → IBIT](sources.md#live-edge-source-gates) · **parked** | [Verified source hold](../../audit/context/2026-12-26-h1-source-hold.md) + [blocker diagnosis](../../audit/context/2026-12-27-h1-blocker-diagnosis.md): 318/318 `pair_same_oid` are 2026-08-19 backstop liquidations; same-block R pool averages 3.05 free candidates (58/240 matched vs 120 required). No economic test. | Parked 2026-12-27 (archive preserved). Reopen only via a fresh pre-registered H-1b (backstop handling, R-feature emission, cross-day pool or decoupled gate). No replay, sealing, quotes or target requests. |
| [13F disclosures](../systems/thirteenf-harness.md) | [Positive-share rows](../../audit/context/2026-12-26-13f-positive-rows.md) reproduce all 40 Wave 18 figures. Run 3 remains unreproduced. | Settle counting, family, tie and [sample-size](thirteenf-effective-sample.md) rules. Revisit clocks only if disclosure order changes a decision. No graph scoring or validation release. |
| [Leveraged ETF reset](../systems/f3-flow-proxy.md) | [Daily shares](../../audit/context/2026-12-26-wave26-desktop.md) cannot establish flows between 15:25 and 15:45. | Reconcile issuer swap fields and validate the late-window proxy directly. |
| [Sell programs and options demand](../architecture.md) | Synthetic checks passed. [Free feeds](../../audit/context/2026-12-15-astra-run4-free-data.md) lack the required live coverage. | Establish permitted equivalent coverage within budget. |
| [Preferred shares](../systems/preferred-eligibility.md) and [dividend plans](../systems/dividend-plans.md) | Eligible issuer counts and the [source of purchased shares](wave24/24d-dividend-reinvestment.md) remain uncertain. | Demonstrate adequate independent events and identifiable market purchases. |

## What failed

| Design | Evidence against the tested version |
|---|---|
| Form 4 signals | [Sales](../../audit/context/2026-12-15-form4-item408-form144-audit.md) were often disclosed earlier. [Purchases](../../audit/context/2026-12-15-rank5-form4-blind-audit.md) lost to a simple baseline. |
| 8-K signals | [Non-GAAP exclusions](../../audit/context/2026-12-15-8k202-nongaap-blind-audit.md) and [management changes](../../audit/context/2026-12-15-8k502-transition-blind-audit.md) missed accuracy and sample-size requirements. [Cash conversion](../../audit/context/2026-12-15-cash-conversion-blind-audit.md) lacked timely, usable cases. |
| [Coinbase CDE perpetuals](../../audit/context/2026-12-15-coinbase-cde-gate1.md) | Daily open interest and fixed fees undermined the design. |
| [Weather markets](weather-markets/index.md) | The station's reporting interval differed from the forecast period. |

Reopen a failed design only if new evidence addresses the specific failure. Track access questions separately: [Kalshi terms](../../audit/context/2026-12-15-kalshi-gate1.md), [Alpaca account rights](sources.md#live-edge-source-gates) and [Study B collection terms](../../audit/context/2026-12-15-study-b-terms.md) require human review before affected access.

## Earlier work

[Other candidate designs](wave24/index.md) · [Parked manuscripts](papers.md) · [Synthetic benchmarks](agent-selection/index.md) · [Simulation checks](confirmation-wall/index.md) · [Earlier reviews](../systems/index.md#earlier-reviews) · [Latest study protocols](wave28.md)
