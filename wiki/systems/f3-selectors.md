# F3 selectors, synthetic market and feasibility

F3 asks whether the structural reset score picks better stocks than the naive `L(L-1)` score in the last minutes before the close ([Phase 2](../../audit/context/2026-12-15-astra-run1-phase2-f3.md)). This page covers the code that turns published fund files into two competing books, the synthetic market that exercises it, and what the registered rules can and cannot detect. **Every number below comes from invented worlds or closed-form arithmetic. None is evidence about a market.**

## Path of one decision

| Step | Module | What it does |
|---|---|---|
| Issuer files | [`F3_issuer`](../../subprojects/leveraged-etf/issuer/f3_issuer.mli) | Typed GraniteShares and Direxion rows to point-in-time records, under stated conventions |
| Inputs at 15:25 ET | `F3_pit`, `F3_input` | Latest version known at 15:25, full 15-fund roster, or a named refusal |
| Prices, flows, borrow | [`F3_observe`](../../subprojects/leveraged-etf/observe/f3_observe.mli) | Corporate actions, 15:25 and 15:45 prices, premium-signed ETF turnover, execution answers |
| Two books | [`F3_select`](../../subprojects/leveraged-etf/select/f3_select.mli) | One rule on both scores, same sizes, borrow answers and limits |
| Certificate | `F3_stress` | Which orderings survive independent ±1% flows; needs the receipt times of the returns |
| Counts | [`F3_diagnostics`](../../subprojects/leveraged-etf/diagnostics/f3_diagnostics.mli), `F3_feasibility` | Scheduled, checked, decided and differing sessions, kept apart |
| Sample size | [`F3_power`](../../subprojects/leveraged-etf/power/f3_power.mli) | Detectable effect and collection time for counts the caller supplies |

[`F3_market`](../../subprojects/leveraged-etf/market/f3_market.mli) generates the synthetic records and [`F3_lab`](../../subprojects/leveraged-etf/lab/f3_lab.mli) runs the tables. `F3_observe` has no field for a price after 15:45, so it cannot read an outcome. Rewriting, dropping or adding any record received after its cutoff leaves every decision byte-identical (tested on decided, refused and held sessions).

## Executable disagreement

Two books disagree when their signed whole-share positions differ for at least one stock, both being allowed by the same borrow, halt and size answers. A rank reversal between stocks neither book holds, or inside one side of a book, is not a disagreement. A tie at the selection boundary, an unknown or old borrow answer or a missing price **holds** the session. Checked scores whose returns have no receipt time, or one after 15:45, never count.

A disagreement is **robust** when every structural comparison that fixes the book survives the 1% flow box of Phase 2 §2.1. `F3_select` derives that set, including the signs of the chosen scores. For a book that trades, the set survives exactly when no flow in the box changes the book (checked by brute force over 4,000 random cases).

## Repeated, corrected and cancelled trades

The flow proxy adds up ETF trades, so a trade reported twice adds flow that never happened. `F3_observe` therefore needs a normalized identity on every trade and counts each identity once. This applies when a run uses the proxy and only to reports received by 15:45.

| Report | Result |
|---|---|
| Exact repeat: same identity, time, ticker, price and size | Counted once, from its first receipt |
| Correction or cancellation in a roster fund, or naming a counted trade | Session held |
| Same identity with another time, ticker, price or size | Session held |
| No identity, or a price or size that is not positive | Session held |
| Any of these received after 15:45 | Changes nothing |

**Revisions are refused, not applied.** The registered late flow is the 15:45 proxy minus the 15:25 proxy. A cancellation that arrives between the two would enter that difference as a flow, or require rewriting the 15:25 value after the fact, and the registration chooses neither. Held sessions stay in the scheduled count. Consolidated tapes carry corrections and cancellations every day, so this rule may hold many real sessions; the share is unknown until a feed is read.

Identities are the reader's job. Trade numbers often repeat across venues or tickers, so the identity must include both where needed. **A repeat that arrives under a new identity cannot be detected and still adds flow** (tested: the same tape under new identities doubles it).

## Conventions left open

The registration tells us to freeze position selection and never defines it. Nothing here has a default; `F3_lab` states its choice in every contract name.

| Question | Options implemented | Source |
|---|---|---|
| Selection rule | `Opposing_signs` · `Rank_extremes` | "Pair opposing signals" ([Phase 1](../../audit/context/2026-12-15-astra-run1-phase1.md), rank 3) · ranking language of Phase 2 §1.4, §2.1 |
| Pairs per session | any | Phase 1 plans two |
| Leg that cannot be traded | `Substitute` · `Stand_aside` | "contemporaneous eligibility", no rule |
| Structural book not robust | `Always_trade` · `Flat_unless_robust` | robust disagreement is reported separately, no rule |
| Session with refused inputs | `Excluded` · `Zero_difference` | §2.4 keeps zero-difference sessions, §3.2 forbids replacing failures |
| Corrected or cancelled ETF trade | hold the session (the only option built) | no rule |
| ADV window, quote and borrow-answer age, participation limit | required arguments | unregistered |
| Direxion `MarketValue` and `TradeDate` | `Unresolved` (refuses) or a named assumption | [Hours 0–6](../../audit/context/2026-12-15-f3-hours0-6-reconciliation.md) §1 |

Decision times also differ between documents: Phase 2 enters after 15:45 and exits by 15:59, while [Run 4](../../audit/context/2026-12-15-astra-run4-free-data.md) enters at 15:26 and exits in the closing auction. The code follows Phase 2.

## Without flows, F3 is almost the naive rule

Write a stock's naive score as `N`, its structural correction as `C` and `H = sum |L| A / ADV`. With no flow innovation,

`C = sum A L (L-1) (beta (1+R_a)/L - 1) r_late / ADV`, so `|C| <= m H` with `m = max |L-1| |beta (1+R_a)/L - 1| |r_late|`.

Exposures on the target's side leave every sign unchanged, so a different book needs some X above Y structurally with `N_X <= N_Y`. Surviving the box needs `C_X - C_Y > 0.01 (H_X + H_Y)`, hence `m > 1%` for X or Y. At target exposure, `m` is `|R_a r_late|` for a 2x fund and twice that for a −1x fund. A 5% day with a 1% late move gives 0.05% to 0.1%, ten times too small.

**Any robust disagreement therefore has to come from the flow proxy**, and that proxy counts all premium-signed ETF turnover as creations. Tested on 20,000 random markets; not proved in Lean. [A comparison with daily share counts](f3-flow-proxy.md) shows when that is worse than assuming no flow over whole days. It [cannot settle](f3-flow-proxy.md#why-a-daily-verdict-does-not-reach-f3) the flow from 15:25 to 15:45.

## Measured on synthetic worlds

Four worlds of 250 sessions, 908 scheduled observations a row, `Opposing_signs`, two pairs, `Always_trade`, 20-session ADV. Fund sizes are round planning values.

| World | Rank pairs reversed | Books differ | Robust |
|---|---:|---:|---:|
| No flow | 0.3% | 1.1% | 0 |
| ETF turnover 2% of assets a day | 0.9% | 5.1% | 0 |
| 5% | 2.1% | 14.3% | 0 |
| 15% | 6.5% | 36.6% | 0 |
| 40% | 15.3% | 67.6% | 0 |
| 40%, every trade on one side of NAV | 43.1% | 95.8% | 11.1% |

- **Frequency is not information.** No creation is real in the first five worlds, yet books differ often enough to pass the registered 7.77% screen from 5% turnover up. With price impact planted on the true reset, the structural book gained no measurable P&L over the naive one (−2.0 to +2.3 bp of one leg per session, |z| ≤ 1.03 over 908 sessions).
- **The proxy's real share decides it.** At 15% turnover, using 10% of the proxy leaves 4.4% of books different.
- **The 1% box is wider than an ordinary late move.** At planning volatility 0 of 908 two-pair books survive it, naive disagreement or not, and 4% of one-pair books at three times that volatility. The 48-hour rule asks for one robust disagreement in two sessions.
- **Abstaining manufactures disagreement.** `Flat_unless_robust` makes 82% of books differ with no flow at all. `f3-lab` counts those in their own column.
- **Exposure error matters little.** An error of 1% of net assets, three times the 0.3% seen in N-PORT, leaves 96% to 99% of books unchanged in either direction.
- **Reading a file wrongly matters a lot.** Fair value taken as notional passes every input check in 132 of 908 sessions, and 89% of those books differ. `F3_input` checks only the sign of an exposure.
- **One missing fund stops the session.** A 1% failure rate per file refuses 13% of sessions, a 5% rate 52%.

## Sample size

`F3_power` adds variance to the best case of §2.4: with a fraction `q` of sessions differing, mean `mu` and standard deviation `sigma` on those, the wall needs `N_eff >= 3.41² (sigma²/mu² + 1 - q) / q`. `N_eff` is always supplied; no formula for it is registered.

Smallest `mu` in bp of one leg, at the registration's 40 bp planning deviation:

| N_eff | q 10% | q 15% | q 25% | q 50% | q 100% |
|---:|---:|---:|---:|---:|---:|
| 35 | none | none | 802 | 40 | 23 |
| 70 | none | 174 | 46 | 25 | 16 |
| 138 | 75 | 41 | 27 | 17 | 12 |

Sessions needed, one independent observation each, all inputs checked:

| mu | q 10% | q 15% | q 25% | q 50% |
|---:|---:|---:|---:|---:|
| 20 bp | 570 | 376 | 221 | 105 |
| 40 bp | 221 | 143 | 81 | 35 |

- **138 effective observations do not fit in 180 calendar days at one a session.** There are about 124 sessions, so the best-case frequency floor is 8.56%, not 7.77%. The registered figure needs a pair as the unit (Phase 1 plans two a session), and two pairs of the same session are unlikely to be independent.
- **The six-week screen is weak in both directions.** Three differences in 30 sessions reach 7.77%. A true 5% passes 19% of the time and a true 10% fails 41% of the time.
- 38 straight agreeing sessions are needed to reject a true 7.77% at the 5% level.

## Commands

The executable is synthetic and takes no input file.

```bash
nix build --no-link .#checks.x86_64-linux.pod-experiments   # builds and runs every F3 test
nix build .#mmpods
./result/bin/f3-lab power                                   # closed-form tables, instant
./result/bin/f3-lab report --jobs 4 --json /tmp/f3-lab.json # all six tables, about 100 s on four cores
./result/bin/f3-lab report --table D                        # one table (A to F)
./result/bin/f3-lab session 1 0                             # every input, score and position of one session
```

**There is no command for real files yet, by design.** No current issuer file has been read, so its byte layout is unknown, and every current file is dated inside the protected window. The first permitted capture is 2027-02-01 unless Kevin releases F3 earlier. A desktop reader then needs, per session:

| Input | Where it comes from | Becomes |
|---|---|---|
| 12 Direxion files | `https://www.direxion.com/holdings/{TICKER}.csv`, overwritten in place, plus NAV from the product page | `F3_issuer.dx_file` |
| 3 GraniteShares files | dated `.xls` linked from each product page | `F3_issuer.gs_file` |
| Closes and dollar volume | consolidated daily bars, all sessions in the ADV window | `F3_observe.bar` |
| Corporate actions | a complete list for the session, empty if none | `F3_observe.actions` |
| Stock quotes and ETF trades, 9:30 to 15:45 | one feed for both, with receipt times, trade identities and every correction or cancellation | `F3_observe.quote`, `trade` |
| Borrow and halts at 15:45 | broker | `F3_observe.execution` |

Start with `F3_issuer.dx_evidence` on one Direxion file per fund: it prints the exposure ratio each reading implies beside the target. The right reading shows about 2 or −1.

## Limits

- Net assets are a float product of shares and NAV, whose rounding the `F3_guard` bound does not include. It is about 1e-16 relative and matters only for exact ties.
- A fund with no ETF trades counts as zero flow; only a feed with no trades at all holds the session.
- An ETF trade reported after 15:25 counts in the late flow even if it happened earlier, because each observation uses what was known at its own time.
- Late flows enter as `dF`. The code sets `dM` and `dK` to zero because no public source shows them.
- Synthetic sessions are independent apart from fund books, so the tables say nothing about dependence between real sessions.
