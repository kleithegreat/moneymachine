# When H-1's matched comparisons and bounds can mislead

Wave 26E and 26F: why the registered matching favours S on a market where nothing works, what could check it, and how far a finished study's result leans on its assumptions. **Everything here is synthetic. The registered matching, thresholds and verdict are unchanged,** and a test holds 24 of their files to main `6298f579`. Background: [H-1 registration](../../audit/context/2026-12-15-hl-ibit-archive-h1.md) · [red team](red-team-w23.md#matched-controls) · [verdict](ibit-target-join.md#verdict).

## Result

1. **The bias comes from controls that are chosen by what the price did after them.** An earlier control is the nearest one only if nothing qualified between it and S. After a price rise something would have, so the ones left are those the price fell after.
2. **S minus R has it too:** +2.4 ± 0.3 bp and 6% false positives in the one world tested. The red team had measured only the baselines. R is chosen by closeness in features, among checks on both sides of S.
3. **Three comparisons are free of it here:** the registered per-block policy comparison, first controls after S, and S against *every* candidate in the same block and volatility bin. The last also finds a real 10 bp more often than the registered matching (about 83% against 73% to 90%, and the matching's rate is inflated by its bias).
4. **One real unresolved exit is enough to matter.** In a study that clears its bound with a true 10 bp, one more event at about −310 bp typically takes the bound to zero. The registered HOLD on any open exit is not overcautious.
5. **29 weeks cannot show whether weeks resemble each other.** The standard error of that correlation is about 0.19, and 0.3 is already enough to double the false positives.

## Matching bias (26E)

[`H1_worlds`](../../pods/ocaml/h1_matching/h1_worlds.mli) plants prices without drift, runs the registered grid and matcher on them, and switches on one mechanism at a time. Entries are mean S minus control in bp, with the share of 75-session studies (150 S events) whose 95% lower bound clears zero. The nominal share is 2.5%. Standard errors are 0.6 bp for 4,000 sessions, 0.45 for 8,000 and 0.37 for 12,000.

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

### The cause, leg by leg

Truth is zero for every entry. S at random, 8,000 sessions, S against B1:

| Control | Share | S pays | Control pays |
|---|---:|---:|---:|
| Earlier, under 1 min between the two holdings | 14% | −1.1 | −1.2 |
| Earlier, 1 to 5 min | 21% | −1.4 | **−7.1** |
| Earlier, over 5 min | 12% | −2.7 | **−19.1** |
| Later, under 1 min | 14% | **+9.9** | −0.4 |
| Later, over 1 min | 39% | −1.0 | +0.2 |

- **Conditioning on later information is the whole net effect.** The longer nothing qualified after an earlier control, the more it lost. A [test](../../pods/ocaml/h1_matching/h1_matching_test.ml) checks this match by match: in 160 of 160 no eligible candidate lies between the control and S. The same matches paid by an unrelated price show nothing.
- **Overlap moves S between rows and cancels.** A later control within a minute of S's exit reads a price rise inside S's own holding, so S looks good there (+9.9) and worse elsewhere. Over all rows S pays about zero. A split by side alone therefore misreads the later controls, which are unbiased as a group.
- **Timing does the same from S's side.** If S is the first rise, the minutes before it contain no rise, and earlier controls hold through them.
- **Persistence creates nothing by itself but can hide something.** Where returns do persist, the baselines truly beat a random S by 6.6 bp (B0) and 8.9 bp (B1). The registered matching reports −0.2 and +0.9, a tie.
- **S minus R:** R is the closest check in features. Among later checks, a price rise brings more candidates and so more chances of a closer one. Taking the *first* later check that passes every filter gives +0.2 ± 0.4 instead of +1.5.

### Alternatives

Isolated in [`H1_study`](../../pods/ocaml/h1_matching/h1_study.mli). None is wired into anything. Ranges are over B0 and B1 in the two 8,000-session worlds. "Finds 10 bp" is the share of studies with a bound above zero when S truly earns 10 bp more.

| Diagnostic | Bias, bp | False positives | Finds 10 bp | S events used | Cost |
|---|---|---|---|---|---|
| Registered nearest | +2.4 to +6.5 | 7% to 25% | 73% to 90%, inflated | 99% | |
| Earlier only | +12 to +20 | 61% to 96% | | 78% to 91% | Shows the cause, not a remedy |
| **First control after S** | −0.0 to +0.3 | 1.9% to 2.9% | 51% to 57% | 94% to 100% | Power |
| **Per-block policy** (registered) | −0.0 to +0.1 | 2.1% to 2.5% | 55% to 59% | all blocks | Answers a slightly different question |
| **All candidates, by block and volatility bin** | +0.1 to +0.3 | 2.5% to 3.3% | 83% to 84% | 100% | Marks at every candidate second |
| Registered, less the same for random instants of S's placebo pool | −0.7 to +2.6 | 1.5% to 5.2% | 32% to 49% | 98% | Fails when S follows a rise, over-corrects when S comes first |

"All candidates" compares S's mean with the mean pay of every qualifying second in its stratum and clusters both by day and week. No candidate is preferred, so nothing after it can choose it. For S minus R, the first later check that passes every filter gives +0.2 (2.5%), and all replenished checks −0.0 (2.6%).

**What this does not show:** the sizes on real data. S here follows price in one of three simple ways, books and quotes are ideal, and R was tested in one world with far more shocks than H-1 will have.

### What to do with it

- **Now, price-blind:** read the earlier and later control counts of B0, B1 and R in `freeze.json`. With few earlier controls the baseline bias is small. Near half, expect 2 to 6 bp in S's favour.
- **Never pay these comparisons with the archive's own Bitcoin returns.** IBIT follows Bitcoin, so that would reveal the target before its release.
- **After a judged study:** `h1_sensitivity` splits each matched mean by side, gap and leg.
- Using the pooled or first-after comparison as evidence would need its own registration, and the freeze would have to export every candidate second. Neither exists.

## Sensitivity of a finished study (26F)

[`h1_sensitivity`](../../pods/ocaml/h1_sensitivity/h1_sensitivity_cli.mli) reads a study that `ibit_judge` has finished. It copies the verdict word for word, rebuilds the outcomes from the same sealed files, stops unless they equal the judge's, and writes tipping points beside them. It has no verdict and no threshold. **A study held before its economics stays blind:** no quote is opened, and the report says why.

| Finding | What the report gives |
|---|---|
| Correlated weeks | Correlation of adjacent weeks with its error, the correlation at which the bound is zero, bounds with 2 and 4 weeks as one cluster and from seven stretches of weeks |
| Missing outcomes | The average the missing would need for the mean or the bound to be zero, how rare such an outcome is among those seen, and the bound if each equals the worst seen or mirrors the best |
| High leverage | Refits without each week and each day, the jackknife bound, how many weeks carry the estimate, how many high-leverage pairs must go |
| Heavy tails | Skewness, Johnson's adjusted `t`, how many best outcomes must go, and the loss that would stay unseen in one study of twenty and still cancel the mean |
| Unresolved exits | The outcome of one more event that takes the bound to zero |

### Where the registered result becomes unreliable

False positives of the registered 95% lower bound, nominal 2.5%. 137 events over 29 weeks at 40 bp, 2,000 studies a row (1,000 for leverage and lost best outcomes).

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
# After a judged study only. Give --out a directory of its own. Exit 3: withheld, with the reason.
./result/bin/h1_sensitivity --freeze "$FREEZE" --approval "$APPROVAL" --normalized "$NORMALIZED" \
  --audit "$AUDIT" --quotes "$EVENTS" --judge "$RESULT/judge.json" --out "$SENSITIVITY"

# The tables, synthetic. Two to eight minutes a world on four cores, under 1 GB.
nix develop .#mmpods
cd pods/ocaml && dune build --profile release ./h1_matching ./h1_sensitivity
export OCAMLRUNPARAM=s=4M
B=_build/default
$B/h1_matching/h1_matching_main.exe 4000                                  # every world, seed 1
$B/h1_matching/h1_matching_main.exe 8000 "signal linked, S at random" 2
$B/h1_matching/h1_matching_main.exe 8000 "linked, S after first rise" 2
$B/h1_matching/h1_matching_main.exe 12000 "linked, S and R by coin" 2      # and seed 3
$B/h1_sensitivity/h1_sens_sim_main.exe 2000 weeks                         # missing, tails
$B/h1_sensitivity/h1_sens_sim_main.exe 1000 leverage                      # and 400 withstands
```

`h1_sensitivity` takes seconds on the synthetic study, whose quotes are thinned. Its time on real quote files is not measured. It reads the same files as `ibit_judge`, one session at a time.

## Decisions for Kevin

1. **How much should the matched S−B0, S−B1 and S−R means count?** They stay required, and the bias can only help S pass them. Suggested: before the target is released, record that a matched pass is weak evidence unless the per-block comparison also passes.
2. **Is S−R's bias a problem for the structural claim?** Its two placebo tests and the regression use the same pairs. They were not measured in this world.
3. **May a later registration use all candidates or first-after controls?** Either needs new source outputs.
