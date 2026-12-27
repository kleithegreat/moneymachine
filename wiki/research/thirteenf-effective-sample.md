# 13F effective sample size

Why one synthetic window gave [330 to 350 and also 1,010 to 1,797](../systems/thirteenf-harness.md#open-definitions) effective observations, and what each way of counting does. **Synthetic only. No convention is chosen here, and nothing on this page is evidence about real filings.** Code: [`subprojects/institutional-holdings/power`](../../subprojects/institutional-holdings/power/thirteenf_power.mli).

## Where the two readings come from

They answer different questions.

| | 330–350 | 1,010–1,797 |
|---|---|---|
| Quantity | The mean **return** of a trade | The mean **accuracy difference**, graph less raw breadth |
| Correlations | Assumed: 0.01 within a day, 0.003 within a week ([Run 3](../../audit/context/2026-12-15-astra-run3-nonkalshi.md), marked unverified) | Measured from one window |
| Why it lands there | First crossings bunch, so a decision shares its day with about 130 others and its week with about 800 | The difference is zero where both arms agree, and a shock to prices hits both arms alike |
| What it can't see | Whether those correlations exist | Anything the whole window shares |

I rebuilt that market six times: 1,500 families, 15 herds, about 1,690 decided outcomes. The formula gave 371 to 428, and the measured versions 846 to 1,703.

**Both can be right about one market.** Here one set of price shocks moves 1,700 decisions, with the two arms differing on 20% of them:

| Day correlation of prices | Share of buys | Trades, true count | Accuracy differences, true count | Measured on the differences, 10th to 90th percentile | Run 3's day and week terms |
|---|---:|---:|---:|---:|---:|
| 0.01 | 50% | 1,669 | 1,710 | 1,258–1,700 | 442 |
| 0.01 | 100% | 830 | 1,520 | 1,086–1,700 | 442 |
| 0.05 | 50% | 1,690 | 1,690 | 1,259–1,700 | 442 |
| 0.05 | 100% | 272 | 1,077 | 745–1,700 | 442 |

So a large measured count says little about the trades, and a small planned count says little about the accuracy claim.

## The arithmetic

The mean of `N` outcomes with correlation matrix `R` is worth `N² / 1'R1` independent ones. With shared shocks of correlation `ρ` this becomes `N / (1 + Σ ρ k)`, where `k` is the average number of other events that share the shock. That is Run 3's formula. Three things follow.

1. **There is a ceiling that no event count passes.** It is `1 / Σ ρ Σp²`, with `p` the share of events in each group. Under Run 3's full weights it is about 870 for evenly spread days, 460 for the synthetic market and 210 if 40% of events fall on one day. In the last case the floor of 450 is out of reach at any number of events, so the gate tests the filing calendar and not the hypothesis.
2. **Sides matter for returns.** A shock that lifts prices helps a buy and hurts a sale. If shocks act on prices, `k` should use each group's buys less sells. On the balanced synthetic market the day's `k` falls from about 130 to about 0. The formula as written assumes every pair moves together.
3. **One window can't show what the whole window shares.** Measured counts subtract the window's own mean. A correlation of only 0.003 across all events cuts 1,700 to 279, and every measured version misses it. Only more quarters show it. The spring and summer of 2025 give one degree of freedom.

## The alternatives

True counts are planted, so each version can be scored. 1,700 events on the synthetic market's calendar, 2,000 windows a row. Cells are the median, with the 10th to 90th percentile where it varies.

| Planted dependence | True | Run 3, day and week | Run 3, all terms | Run 3, signed | Harness, by day | Fitted | Fitted, never below Run 3 | Leave one day out, 95% lower bound |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| None | 1,700 | 437 | 373 | 1,696 | 1,700 (1,256–1,700) | 1,700 (558–1,700) | 356 | 841 (543–1,384) |
| Run 3's weights | 373 | 437 | 373 | 1,696 | 700 (418–1,271) | 677 (241–1,700) | 296 | 301 (175–564) |
| Run 3's weights, on prices | 1,696 | 437 | 373 | 1,696 | 1,700 (1,253–1,700) | 1,700 (557–1,700) | 357 | 835 (543–1,381) |
| Day 0.05 | 274 | 437 | 373 | 1,696 | 335 (188–632) | 497 (167–1,700) | 186 | 143 (78–277) |
| Week 0.02 | 127 | 437 | 373 | 1,696 | 1,078 (529–1,700) | 310 (92–1,676) | 225 | 471 (226–882) |
| Sector and day 0.10 | 742 | 437 | 373 | 1,696 | 879 (524–1,526) | 1,089 (361–1,700) | 291 | 379 (221–671) |
| Issuer 0.18, each seen twice | 1,441 | 437 | 373 | 1,696 | 1,700 (1,257–1,700) | 1,700 (554–1,700) | 359 | 851 (542–1,396) |
| Voting family 0.10 | 939 | 437 | 373 | 1,696 | 1,700 (1,226–1,700) | 1,067 (404–1,700) | 303 | 836 (529–1,354) |
| Common portfolio 0.05 | 92 | 437 | 373 | 1,696 | 1,700 (1,226–1,700) | 102 (62–191) | 84 | 847 (529–1,358) |
| Issuer graph 0.30 | 500 | 437 | 373 | 1,696 | 1,700 (1,229–1,700) | 1,700 (552–1,700) | 355 | 831 (532–1,337) |
| Whole window 0.003 | 279 | 437 | 373 | 1,696 | 1,700 (1,212–1,700) | 1,700 (566–1,700) | 358 | 848 (527–1,320) |

*Fitted* estimates every correlation at once from all pairs, and was given the day, week, sector-day, batch, family and portfolio groups. It was not given the issuer or graph links. *Signed* is right when shocks act on prices and badly wrong when they act on the signal itself.

**Calibration and power.** Share of windows that pass at one-sided 2.5%, with no effect and then with the 0.153σ effect that a floor of 450 is sized for:

| Planted dependence | Plain | Run 3, all terms | Harness, by day | Fitted, never below Run 3 | Flip days | Flip weeks |
|---|---:|---:|---:|---:|---:|---:|
| None | 3% / 100% | 0% / 99% | 3% / 100% | 0% / 96% | 3% / 100% | 2% / 80% |
| Run 3's weights | 18% / 98% | 3% / 85% | 8% / 93% | 1% / 75% | 5% / 91% | 2% / 57% |
| Day 0.05 | 20% / 95% | 4% / 79% | 3% / 73% | 1% / 53% | 2% / 68% | 2% / 47% |
| Week 0.02 | 29% / 89% | 12% / 72% | 23% / 85% | 5% / 57% | 19% / 85% | 2% / 37% |
| Voting family 0.10 | 7% / 100% | 0% / 94% | 6% / 100% | 0% / 86% | 6% / 100% | 4% / 78% |
| Common portfolio 0.05 | 33% / 84% | 18% / 69% | 33% / 83% | 2% / 29% | 32% / 83% | 20% / 67% |
| Issuer graph 0.30 | 13% / 99% | 1% / 86% | 12% / 99% | 1% / 82% | 13% / 99% | 6% / 75% |
| Whole window 0.003 | 23% / 97% | 5% / 81% | 22% / 96% | 4% / 78% | 21% / 96% | 12% / 73% |

Two standard errors are 0.7 points at 2.5% and at most 2.2 elsewhere. The flip tests reverse the sign of whole days or weeks and need no count at all.

**A deadline day changes the picture.** With 40% of events on one day there are about five equal days and two equal weeks. Under Run 3's own weights the true count is 192. The harness's day measure then has a median of 687 and clears 450 in 70% of windows. Its false positive rate is 12%, against 3% for flipped days. Leaving one day out catches more (median 396) but still clears 450 in 44%.

## The choice

| Option | For | Against |
|---|---|---|
| **A. Run 3's formula, unsigned, with every term** | Fixed before any outcome. Can't be gamed or drift | Assumed weights. Fails almost any bunched window, whatever the event count. Too generous if portfolios or weeks matter more than assumed |
| **B. The same, signed by side** | Also fixed in advance, and matches hedged long and short trades if shocks act on prices | Passes almost any balanced window. Blind to shocks in the signal, such as a common portfolio |
| **C. Measured on the accuracy difference, with a lower bound** | Uses the data, and speaks to the claim the harness tests | Says nothing about trades. Sees only the groups it is given. Noisy: true 373 reads 418 to 1,271 without the bound |
| **D. Measured, with every correlation at least Run 3's weight** | Fewest false passes of the counts tried | Rejects every window that A rejects, and more. Low power |
| **E. Two gates** | Accuracy judged by flipping weeks or days with no count. The trade's sample size planned by A or B | Changes the form of the registered gate, so it needs a registration. Flipping weeks costs a fifth of the power or more |

The registered words are "planning N_eff ≥ 450 after residual manager-family and date clustering". *Planning* points to A or B, and *residual* points to C. The text does not settle it.

**Two facts that bear on any choice**

- **450 is not sized for the accuracy claim.** It detects a mean of 0.153σ four times in five. To detect a 3-point accuracy gain as reliably, when the arms differ on 20% of decisions, takes about 2,300 effective decisions.
- **The 3-point gate alone passes by luck at a known rate.** With no true gain and 20% disagreement, a window reaches 3 points 0.3% of the time at 1,700 effective decisions, 8% at 450 and 25% at 100. The second gate limits the first, so this count matters most when it is small.

## Cheapest next test

Price-blind, minutes of desktop time, on the 2025 development window. It reads days, sides and families of the frozen decisions and no outcome:

```bash
nix build .#mmingest
./result/bin/mm13fpower layout --frozen "$OUT/frozen.json"
```

It prints how real decisions bunch, the signed and unsigned `k`, Run 3's count and its ceiling, and a range of day correlations. **If the ceiling is below 450, option A rejects every such window before any hypothesis is tested.** `frozen.json` comes from [`mm13fharness freeze`](../systems/thirteenf-harness.md#desktop-commands-for-2025). Graph scoring is on hold, and freezing is a step toward it, so run it only when Kevin releases that hold. **NOT RUN** on real filings.

The simulations, about 30 s in all on four cores and under 200 MB:

```bash
for b in even synthetic_market deadline; do
  ./result/bin/mm13fpower simulate --bunching $b --reps 2000
done
./result/bin/mm13fpower paired --reps 4000
```

## Sensitivity and limits

- **Bunching dominates.** Moving from even days to one deadline day takes Run 3's count from 596 to 192 with nothing else changed. The real calendar is unmeasured.
- **Sectors are a guess.** No sector map exists here, so `layout` brackets that term between 11 equal sectors and one sector a day. On the synthetic market that is 390 against 204.
- **Batch** is read as one filing's decisions, which exists only on the acceptance clock.
- The planted shocks are Gaussian, additive and constant over time. Fat tails, and correlations that rise in a crisis, would make every version look better here than it is.
- The family groups are drawn from an invented popularity curve. A hub family that votes almost everywhere would bunch more.
- The deadline calendar is my guess at a shape, not a measurement.
