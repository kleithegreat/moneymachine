# When H-1's matched comparisons and bounds can mislead

Wave 26E and 26F: why the registered matching favours S on a market where nothing works, what could check it, and how far a finished study's result leans on its assumptions. **Everything here is synthetic. The registered matching, thresholds and verdict are unchanged,** and a test holds 24 of their files to main `6298f579`. Background: [H-1 registration](../../audit/context/2026-12-15-hl-ibit-archive-h1.md) · [red team](red-team-w23.md#matched-controls) · [verdict](ibit-target-join.md#verdict).

> **H-1 is stopped.** Its real Bitcoin side ran on 2026-12-26 and ended in a [verified source HOLD](../../audit/context/2026-12-26-h1-source-hold.md), before any IBIT price. No target release, replay or registration change follows from this page. [What the hold means here](#h-1-is-on-hold).

**How to read the shares.** "Clears zero" is the share of resampled 75-session studies in which *one* comparison's 95% lower bound is above zero, in one invented world where nothing works. It is **not the false-positive rate of the full judge**, which requires every comparison, placebo, falsifier and support gate to pass together. That rate was not measured. "No bias found" means none was visible in the worlds tried, within about half a basis point. It does not mean a method is unbiased.

## Result

1. **The bias comes from controls that are chosen by what the price did after them.** An earlier control is the nearest one only if nothing qualified between it and S. After a price rise something would have, so the ones left are those the price fell after.
2. **S minus R has it too:** +2.4 ± 0.3 bp, and its bound clears zero in about 6% of studies, in the one world tested. The red team had measured only the baselines. R is chosen by closeness in features, among checks on both sides of S.
3. **Three comparisons showed no bias in these worlds:** the registered per-block policy comparison, the first control after S chosen without looking ahead, and S against *every* candidate in the same block and volatility bin. The last also finds a real 10 bp more often than the registered matching (about 83% against 73% to 90%, and the matching's rate is inflated by its bias).
4. **One real unresolved exit is enough to matter.** In a study that clears its bound with a true 10 bp, one more event at about −310 bp typically takes the bound to zero. The registered HOLD on any open exit is not overcautious.
5. **29 weeks cannot show whether weeks resemble each other.** The standard error of that correlation is about 0.19, and 0.3 is already enough to double how often one mean's bound clears zero by luck.

## H-1 is on HOLD

The source run failed on two separate counts, neither about returns:

- **Identity.** 318 of 77,575,106 matched trades carried the same order ID on both sides (`pair_same_oid`). None may be unexplained.
- **Support.** Only 58 of 240 S events had a replenished control R. The rule needs half of them and at least 75 pairs, so 120: 62 short.

What this page adds to that is small. Of the 58 R controls, 13 were decided before S and 45 after. For R the bias can come from either side, so that split does not say how large it would have been. 235 of 240 S events had both baselines. The sizes below are for invented markets, and should not be read as a correction to H-1.

## Matching bias (26E)

[`H1_worlds`](../../subprojects/bitcoin-ibit/h1_matching/h1_worlds.mli) plants prices without drift, runs the registered grid and matcher on them, and switches on one mechanism at a time. Entries are mean S minus control in bp, with the share of 75-session studies (150 S events) in which that bound clears zero. The nominal share is 2.5%. Standard errors are 0.6 bp for 4,000 sessions, 0.45 for 8,000 and 0.37 for 12,000.

First, the red team's own program again, 4,000 sessions: S minus B0 +2.9 bp (7%) and S minus B1 +3.5 (9%) with S unrelated to price; +3.8 (11%) and +6.3 (23%) with S after a price rise. Reproduced.

| What is switched on | Sessions | S − B0 | S − B1 |
|---|---:|---|---|
| Nothing: baselines read another price | 4,000 | +0.5 (2.5%) | −0.1 (2.2%) |
| **Persistence** of drift and volatility, in that other price only | 4,000 | +1.0 (3.2%) | 0.0 (2.6%) |
| **Timing:** S is the first rise after a random start. Baselines still read another price | 4,000 | +3.4 (8.5%) | +3.4 (9.2%) |
| **Selection:** baselines read the paying price, S at random | 8,000 | +2.4 (7.0%) | +4.2 (13.2%) |
| The same, volatility clusters | 4,000 | +1.5 (3.8%) | +2.9 (7.8%) |
| Selection and timing | 8,000 | +4.4 (13.0%) | +6.5 (25.1%) |
| The same, S always the first rise of its block | 4,000 | +0.4 (3.0%) | +0.4 (2.2%) |

The last row looks safe for a plain reason: S comes so early that 99% of controls come after it. **So the bias depends on how many controls were decided before S,** which the freeze report shows without any price.

### Two witnesses

The desktop review reproduced the bias independently. Both of its cases are now tests that run with `nix flake check`.

**Eight steps, every path.** The price moves +1 or −1 at each of eight steps, S is decided at step 4, and a trade earns the next step. A control needs a rise just before it and may not overlap S, which leaves steps 1, 2, 6 and 7. Over all 256 equally likely paths:

| Rule | S minus control |
|---|---|
| Nearest first, as registered: 2, 6, 1, 7 | **+32 over 240 matches**, so +0.13 a match |
| First later: 6, else 7 | 0 over 192 matches |

The nearest rule takes step 1 only when step 2 was not a rise. Step 2 is exactly what a trade at step 1 earns, so that control always loses. Nothing else is biased.

**The registered matcher.** 6,000 sessions, seed 731, S and R told apart by a coin, 40 bp of noise, standard errors about 0.5 bp:

| | S − B0 | S − B1 | S − R |
|---|---:|---:|---:|
| Nearest, as registered | **+1.75** | **+1.22** | **+1.79** |
| First later, chosen without looking ahead | +0.15 | −0.32 | −0.16 |

S alone earned −0.36 ± 0.37. The review's 2,000 resampled studies put the registered S − R bound above zero 4.8% of the time.

### The cause, leg by leg

Truth is zero for every entry. S at random, 8,000 sessions, S against B1:

| Control | Share | S pays | Control pays |
|---|---:|---:|---:|
| Earlier, under 1 min between the two holdings | 14% | −1.1 | −1.2 |
| Earlier, 1 to 5 min | 21% | −1.4 | **−7.1** |
| Earlier, over 5 min | 12% | −2.7 | **−19.1** |
| Later, under 1 min | 14% | **+9.9** | −0.4 |
| Later, over 1 min | 39% | −1.0 | +0.2 |

- **Conditioning on later information is the whole net effect.** The longer nothing qualified after an earlier control, the more it lost. A [test](../../subprojects/bitcoin-ibit/h1_matching/h1_matching_test.ml) checks this match by match: in 160 of 160 no eligible candidate lies between the control and S. The same matches paid by an unrelated price show nothing.
- **Overlap moves S between rows and cancels.** A later control within a minute of S's exit reads a price rise inside S's own holding, so S looks good there (+9.9) and worse elsewhere. Over all rows S pays about zero. A split by side alone therefore misreads the later controls, which are unbiased as a group.
- **Timing does the same from S's side.** If S is the first rise, the minutes before it contain no rise, and earlier controls hold through them.
- **Persistence creates nothing by itself but can hide something.** Where returns do persist, the baselines truly beat a random S by 6.6 bp (B0) and 8.9 bp (B1). The registered matching reports −0.2 and +0.9, a tie.
- **S minus R:** R is the closest check in features. Among later checks, a price rise brings more candidates and so more chances of a closer one. Taking the *first* later check that passes every filter gives 0.0 and +0.2 (± 0.4, two seeds). The closest later check gives +1.9 and +1.5.

### A rule that cannot look ahead

[`H1_causal`](../../subprojects/bitcoin-ibit/h1_matching/h1_causal.mli) matches in time order. Each candidate, at the moment it appears, goes to the earliest S event that is still waiting and that it suits. It is skipped if it falls inside a holding already open. Nothing decided later can change that choice, not even a later S.

A [test](../../subprojects/bitcoin-ibit/h1_matching/h1_matching_test.ml) checks it directly: redraw every price after a control was chosen, and match again. The first later control stood in 35 of 35 cases. The nearest one changed in 3 of 35.

**What it leaves open.** Whether S gets a control at all still depends on prices after S, within its block. An S without one drops out, so S's own pay can still be selected a little. No bias was visible from that here. S's decision and the control's are also at different times of the block, which matters if returns drift within it.

### Alternatives

Isolated in [`H1_study`](../../subprojects/bitcoin-ibit/h1_matching/h1_study.mli). None is wired into anything. Ranges are over B0 and B1 in the two 8,000-session worlds. "Finds 10 bp" is the share of studies with a bound above zero when S truly earns 10 bp more.

| Diagnostic | Bias, bp | Clears zero | Finds 10 bp | S events used | Cost |
|---|---|---|---|---|---|
| Registered nearest | +2.4 to +6.5 | 7% to 25% | 73% to 90%, inflated | 99% | |
| Earlier only | +12 to +20 | 61% to 96% | | 78% to 91% | Shows the cause, not a remedy |
| **First control after S** | −0.0 to +0.3 | 1.9% to 2.8% | 51% to 57% | 94% to 100% | Power |
| **Per-block policy** (registered) | −0.0 to +0.1 | 2.1% to 2.5% | 55% to 59% | all blocks | Answers a slightly different question |
| **All candidates, by block and volatility bin** | +0.1 to +0.3 | 2.5% to 3.3% | 83% to 84% | 100% | Marks at every candidate second |
| Registered, less the same for random instants of S's placebo pool | −0.7 to +2.6 | 1.5% to 5.2% | 32% to 49% | 98% | Fails when S follows a rise, over-corrects when S comes first |

"All candidates" compares S's mean with the mean pay of every qualifying second in its stratum and clusters both by day and week. No candidate is preferred, so nothing after it can choose it. For S minus R, the first later check that passes every filter gives 0.0 and +0.2 (2.2% and 2.5%), and all replenished checks −0.1 and −0.0 (2.5% and 2.6%).

**What this does not show:** the sizes on real data. S here follows price in one of three simple ways, books and quotes are ideal, and R was tested in one world with far more shocks than H-1 had.

### If a later study matches controls

H-1 needs none of this while it is on HOLD. For a new registration:

- Choose controls in time order, or compare per block or against all candidates. Do not take the nearest in time or in features.
- Any of these needs its own registration before outcomes are seen. The pooled comparison would also need the source run to export every candidate second.
- **Never pay such a comparison with the archive's own Bitcoin returns.** IBIT follows Bitcoin, so that would reveal the target before its release.
- `h1_sensitivity` prints a caution on the three matched means, puts the judge's own per-block comparisons beside them, and splits each mean by side, gap and leg.

## Sensitivity of a finished study (26F)

[`h1_sensitivity`](../../subprojects/bitcoin-ibit/h1_sensitivity/h1_sensitivity_cli.mli) reads a study that `ibit_judge` has finished. It copies the verdict word for word, rebuilds the outcomes from the same sealed files, stops unless they equal the judge's, and writes tipping points beside them. It has no verdict and no threshold. **A study held before its economics stays blind:** no quote is opened, and the report says why.

| Finding | What the report gives |
|---|---|
| Correlated weeks | Correlation of adjacent weeks with its error, the correlation at which the bound is zero, bounds with 2 and 4 weeks as one cluster and from seven stretches of weeks |
| Missing outcomes | The average the missing would need for the mean or the bound to be zero, how rare such an outcome is among those seen, and the bound if each equals the worst seen or mirrors the best |
| High leverage | Refits without each week and each day, the jackknife bound, how many weeks carry the estimate, how many high-leverage pairs must go |
| Heavy tails | Skewness, Johnson's adjusted `t`, how many best outcomes must go, and the loss that would stay unseen in one study of twenty and still cancel the mean |
| Unresolved exits | The outcome of one more event that takes the bound to zero |

### Where the registered result becomes unreliable

How often the 95% lower bound of one mean clears zero when the truth is zero, nominal 2.5%. Again one bound, not the whole judge. 137 events over 29 weeks at 40 bp, 2,000 studies a row (1,000 for leverage and lost best outcomes).

| Assumption | Fine until | Then | A check that helps, and its price |
|---|---|---|---|
| Weeks are independent | Correlation 0 | 4.5% to 6.0% at 0.3, 7.8% to 12.2% at 0.6, 20% to 30% at 0.9, with 10% to 30% of the variance shared by the week | Four-week clusters: 2.3% to 5.6% up to 0.6. Finds 10 bp in 71% instead of 78%. At 0.9 every check still gives 13% or more |
| Missing outcomes are random | Any random loss up to the 5% allowed | 5% lost: 5.7% if a quarter are the worst ones, 8.4% if half, 19.4% if all. Losing the worst 2.5% gives 8.6% | Setting them to the mirrored best: at most 3.0%. Finds 10 bp in 35% instead of 77% |
| No few weeks carry the regression | Ordinary controls: 3.0% | 4.6% to 5.8% with extreme controls shared within weeks | Jackknife: 1.0% to 1.4%. Finds 10 bp in 35% instead of 57% |
| Tails are visible | t3 tails, large gains | Loss skew 3.4%, or 4.5% at 75 pairs. A loss of 800 bp once in 200 events 8.6%, 1,000 bp once in 100 18.6% | Johnson's `t`: 2.3% and 2.9% for skew, at no cost in power. **Nothing in the sample reveals the rare loss** |

**A KILL can be wrong as well.** It rests on a point estimate at or below zero. With a true 5 bp, one mean lands there in 8% of studies with nothing missing, 22% if the best 2.5% of outcomes are lost and 38% if the best 5% are. H-1 has nine such economic tests, so the chance that some one fails is higher. The report gives the upper bound: effects below it were not excluded.

What a study that clears its bound typically withstands, by quartiles, 5% missing at random:

| | True 10 bp | True 15 bp |
|---|---|---|
| Week-to-week correlation of week totals | 0.29 · **0.44** · 0.59 | 0.57 · **0.68** · 0.76 |
| Average of the missing 5%, bp | −103 · **−70** · −39 | −167 · **−137** · −98 |
| One more event, bp | −416 · **−311** · −176 | −652 · **−539** · −411 |
| Loss unseen in one study of twenty, bp | −570 · **−494** · −406 | −775 · **−683** · −568 |

### Limits

- Each row bends one assumption at a time. Real studies can bend several.
- The seven-stretch bound and the correlation tipping point treat weeks as equally variable.
- "Mirrored" assumes a symmetric distribution. Losses larger than any gain seen defeat it.
- The rebuilt outcomes use the judge's label and cost code, so they are a check on the reading and not a second opinion on those.

## Commands

```bash
nix build .#mmpods
# For a study the judge has finished. H-1 has none: it stopped at its source HOLD. Give --out a directory of its own. Exit 3: withheld, with the reason.
./result/bin/h1_sensitivity --freeze "$FREEZE" --approval "$APPROVAL" --normalized "$NORMALIZED" \
  --audit "$AUDIT" --quotes "$EVENTS" --judge "$RESULT/judge.json" --out "$SENSITIVITY"

# The tables, synthetic. Two to eight minutes a world on four cores, under 1 GB.
nix develop .#mmpods
dune build --profile release ./subprojects/bitcoin-ibit/h1_matching ./subprojects/bitcoin-ibit/h1_sensitivity
export OCAMLRUNPARAM=s=4M
B=_build/default/subprojects/bitcoin-ibit
$B/h1_matching/h1_matching_main.exe 4000                                  # every world, seed 1
$B/h1_matching/h1_matching_main.exe 8000 "signal linked, S at random" 2
$B/h1_matching/h1_matching_main.exe 8000 "linked, S after first rise" 2
$B/h1_matching/h1_matching_main.exe 12000 "linked, S and R by coin" 2      # and seed 3
$B/h1_sensitivity/h1_sens_sim_main.exe 2000 weeks                         # missing, tails
$B/h1_sensitivity/h1_sens_sim_main.exe 1000 leverage                      # and 400 withstands
```

`h1_sensitivity` takes seconds on the synthetic study, whose quotes are thinned. Its time on real quote files is not measured. It reads the same files as `ibit_judge`, one session at a time.

## Decisions for Kevin

None is needed while H-1 is on HOLD. If H-1 is ever registered again, or another study matches controls:

1. **Should a matched mean count as more than weak evidence?** I suggest not, unless the per-block comparison passes too.
2. **Is S−R's bias a problem for the structural claim?** Its two placebo tests and the regression would use the same pairs. They were not measured.
