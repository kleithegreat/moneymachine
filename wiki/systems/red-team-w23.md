# Wave 23 red team

An independent attack on the three programs' code: can the machinery report something when there is nothing to find? Everything runs on synthetic worlds. No result here says anything about a real market.

Two branches hold the tests. `duet/w23-redteam-work` attacks the code on main. `duet/w23-redteam-heads` merges the owners' Wave 23 branches and attacks what they added, in `redteam_f3`, `redteam_witness`, `redteam_13f_heads_test`, `redteam_13f_harness_test`, `redteam_ibit` (freeze gate, restarts, quote adapter) and `redteam_path` (the whole IBIT path).

| Folder | Attacks |
|---|---|
| [`tests/redteam_leakage`](../../tests/redteam_leakage/redteam_leakage_test.ml) | Receipt ties in the IBIT handoff, untimed F3 returns |
| [`subprojects/bitcoin-ibit/redteam_stats`](../../subprojects/bitcoin-ibit/redteam_stats/rt_null.ml) | False-positive rates of the IBIT tests, bias of matched controls |
| [`subprojects/bitcoin-ibit/redteam_perf`](../../subprojects/bitcoin-ibit/redteam_perf/redteam_perf_bench.ml) | Scaling of the per-session matching and the shadow comparison |
| [`subprojects/institutional-holdings/redteam`](../../subprojects/institutional-holdings/redteam/rt_13f.ml) | Issuer mapping, affiliates, tie credit and the three-point gate |

As in the [Wave 21C audit](../research/leakage-audit-21c.md), a `check` can fail the suite. A `gap` prints `GAP` while a defect reproduces and `fixed` afterwards. A `judgment` prints `JUDGE` for a convention that someone has to choose. Neither of the last two fails the suite.

## Confirmed defects

| Severity | Defect | Owner | Status |
|---|---|---|---|
| Medium | A CUSIP to issuer mapping had no known time, so a merger learned later created an earlier 13F decision. | 13F | Fixed at 0a54fdea, retested |
| Medium | A CUSIP listed under two issuers was settled by list order. | 13F | Fixed at 0a54fdea, retested |
| Medium | `filing_date_then_accession` on the known-at clock takes the prior report by filing date alone, so a report received after the decision sets its direction. | 13F | Fixed at 141bbec3, retested |
| Medium | An F3 leg did not say when its returns were known. A late return measured through the 15:59 exit was certified as executable, and legs were right 85% of the time instead of 50%. | F3 | Fixed at 06e5fbdc, retested |
| Medium | In the IBIT handoff, two fill blocks received in the same millisecond are ordered by file line, not event time. The last line becomes the price, which moves the B0 grid. | Source, Verdict | Fixed at 9ac38b9b, retested |
| Medium | The rehearsal's policy comparison averages only blocks where both strategies traded. The parent specification (section 6.6A) gives an abstention zero. Found by reading; no test yet. | Verdict | Fixed: the new `ibit_judge` counts every cell, and so does the 14-case rehearsal since 1a1e9cbc. Checked by reading |
| Low | `F3_select.executable_disagreement` stays true when the certificate is unresolved, for example for untimed returns. | F3 | Fixed at 95ca3a43, retested |
| Low | The F3 participation limit reads a dollar ADV that nothing compares with the checked roster. | F3 | Fixed at 95ca3a43, retested |
| Low | `Ibit_infer.plus_one_p` counts a NaN draw as beaten, so all-NaN draws give the smallest p-value. Only a diagnostic can reach it today. | Verdict | Fixed at ad450f8d, retested |
| Low | The freeze report counts the witness's unexplained disagreements but gates on its verdict word alone, so an edited handoff report can read "4, required 0, pass". A real handoff cannot write that. | Verdict | Fixed at 5dde2db5, retested |

## Calibration of the IBIT tests, one stage at a time

Percent of 1,000 worlds with no effect in which each test reports one. The nominal level is 2.5%. "Planning size" is 137 events over 29 weeks; "floor" is 75 pairs over 20 weeks, the registered minimum. Bootstrap columns use 499 draws and ten controls. [`rt_null.ml`](../../subprojects/bitcoin-ibit/redteam_stats/rt_null.ml) defines every world.

| World | Median `N_eff` | Support met | Mean bound | Regression bound | Week sign flip | Wild bootstrap | All three structural |
|---|---|---|---|---|---|---|---|
| independent normal | 129.4 | 100.0% | 1.6% | 1.8% | 1.7% | 1.7% | 1.3% |
| session share 0.3 | 112.7 | 100.0% | 1.9% | 1.7% | 2.0% | 1.8% | 1.1% |
| week share 0.1 | 97.8 | 100.0% | 2.4% | 2.7% | 2.3% | 3.0% | 1.9% |
| week share 0.3 | 61.0 | 87.0% | 2.7% | 3.2% | 2.5% | 3.8% | 2.0% |
| t3 tails | 129.8 | 100.0% | 1.5% | 1.6% | 2.4% | 1.7% | 1.2% |
| gain skew | 130.1 | 100.0% | 0.7% | 0.9% | 1.0% | 1.3% | 0.3% |
| loss skew | 130.1 | 100.0% | 4.3% | 4.1% | 4.6% | 3.9% | 2.8% |
| slow era 2x SD | 128.9 | 100.0% | 1.7% | 1.8% | 2.2% | 1.8% | 1.3% |
| high-leverage controls | 97.4 | 100.0% | 2.9% | 4.5% | 2.8% | 4.4% | 1.7% |
| week share 0.1, AR 0.6 | 101.3 | 100.0% | 7.6% | 7.9% | 7.5% | 8.5% | 6.4% |
| week share 0.3, AR 0.6 | 64.8 | 89.5% | 11.7% | 12.2% | 11.4% | 12.7% | 10.4% |
| independent normal, worst 5% lost | 124.5 | 100.0% | 21.4% | 19.7% | 22.4% | 20.1% | 16.9% |
| floor: independent normal | 69.4 | 76.7% | 1.6% | 2.3% | 2.5% | 2.6% | 1.5% |
| floor: week share 0.1 | 56.9 | 57.5% | 1.7% | 2.3% | 1.8% | 2.7% | 1.0% |
| floor: week share 0.3 | 37.7 | 13.9% | 1.9% | 2.0% | 1.3% | 2.2% | 0.9% |
| floor: loss skew | 71.0 | 78.3% | 3.7% | 4.6% | 3.4% | 4.5% | 2.0% |
| floor: high-leverage controls | 57.0 | 56.9% | 2.4% | 4.1% | 2.3% | 3.4% | 1.0% |
| floor: independent normal, worst 5% lost | 67.1 | 72.3% | 11.7% | 10.4% | 12.6% | 11.3% | 7.1% |

What the table shows:

- **Sound:** independent events, dependence within a session or a week, heavy tails, unequal variance between eras and rare large gains stay at or below about the nominal level.
- **Mildly high:** rare large losses give 4% to 5%, and so does the regression bound when a few weeks carry extreme controls. The three structural tests together stay under 3%.
- **Assumption, weeks are independent:** when a week resembles the week before it (correlation 0.6), false positives rise to about 8% with a tenth of the variance shared by the week and about 12% with a third. No gate looks for this.
- **Assumption, missing outcomes are random:** the coverage floor allows 5% of pairs to be missing. If those are the worst 5%, the lower bound clears zero in about 21% of null studies, and all three structural tests pass together in 17%. Real missing quotes come with halts and fast markets, so they need not be random.
- **Convention, effective sample size:** the measured `N_eff` is itself noisy. At the 75-pair floor, about one in four studies of fully independent events falls below 50 and is held. With a week share of 0.3, where the typical value is 38, 14% still pass.

## The whole IBIT path

The table above tests one stage at a time. `redteam_path` in the merged branch runs everything: synthetic exchange archive, source stage, frozen manifest, target join, verdict. The numbers are from the code at b46e727a. Each archive has its own seed and all 137 sessions. IBIT follows that archive's BTC price plus fresh noise, sized so that a twelve-minute return has the 40 bp standard deviation the study was planned with.

Of 25 archives, 12 were held before any quote was asked for. Every one of them failed the clock-placebo pool gate, and one also missed a support floor (see below). The other 13 were judged 20 times in each of three worlds where the hypothesis is false. The ± is one standard error, with archives as clusters.

| | Nothing to find | Same large move whether or not the book refills | A thin-book move that only pays the costs |
|---|---|---|---|
| Studies | 260 | 260 | 260 |
| **Archive pass** | **0** | **1 (0.4%)** | **1 (0.4%)** |
| Inconclusive hold | 0 | 1.5% | 22.7% |
| Archive kill | 100% | 98.1% | 76.9% |
| Net S, mean | -5.7 ± 0.4 bp | +42.8 ± 0.4 bp | -0.2 ± 0.4 bp |
| Net S bound above zero | 0% | 100% | 1.2 ± 0.8% |
| S minus B0, mean | +0.3 ± 0.6 bp | +40.6 ± 0.7 bp | +5.7 ± 0.6 bp |
| S minus B1, mean | +0.1 ± 0.5 bp | +5.1 ± 0.5 bp | +4.3 ± 0.5 bp |
| S minus B1 bound above zero | 2.7 ± 1.1% | 16.9 ± 3.3% | 15.4 ± 3.9% |
| Regression bound above zero | 1.5 ± 0.7% | 1.9 ± 0.7% | 16.9 ± 2.2% |

What it shows:

- **The whole path passes a false hypothesis rarely.** One study in 260 passes in each of the last two worlds and none in the first. The two passes share one archive and one noise path. Treating studies as independent, the 95% upper limits are about 2.1% and 1.4%. They are not quite independent, since 20 share each archive.
- **One comparison is loose, and another catches it.** When the refill of the book means nothing, S still beats its matched B1 control by 5 bp, and that bound clears zero in 17% of studies instead of 2.5%. Some of this is the matching bias described below; a real difference in entry timing may be part of it, and these runs do not separate them. The policy comparison against B1 stops 250 of the 260 studies.
- **In the last world only net S is false.** Refilled books do nothing there, so its other comparisons are true and are expected to clear zero.

**The pool gate:** at most 5% of S events may lack a pool of comparable instants, and the held archives sit at 5.1% to 6.9%. The rehearsal's own seed passes at 4.3%. A pool grid six times finer barely helps (16 events without a pool became 15, and 17 became 16), so the cause is the rule itself: some events have a volatility bin that their block never revisits outside another S holding. The real share is unknown. The source-only freeze will show it before any quote is requested.

**What this leaves out:** books come every 5.4 s in both eras instead of 0.56 s in the fast one, which cuts the archive's size and keeps the events. Quotes have no outages, halts or late arrivals. The market's parameters are invented, so the rates describe the machinery and not Hyperliquid or IBIT. For speed, a study whose lower bounds already fail is not given its 9,999 placebo draws; its verdict could only be inconclusive.

To repeat it, build `./redteam_path` and run `rt_path_main freeze SEED FILE` (3 GB and two to three minutes), then `judge SEED FILE FIRST LAST` and `summary`.

## Matched controls

[`rt_match.ml`](../../subprojects/bitcoin-ibit/redteam_stats/rt_match.ml) runs the real grid and matching on a price that has no drift, so S, B0 and B1 all earn nothing. The matched differences should be zero.

Each row has 4,000 sessions. The last column is the share of studies of 75 sessions (about 137 events) whose 95% lower bound clears zero. "Follows a price rise" means S fires at the first strong one-minute rise after a random start.

| S event | Comparison | Mean | Bound above zero |
|---|---|---|---|
| Unrelated to price | S alone | +0.2 ± 0.4 bp | 2.2% |
| | S minus B0, matched | +1.8 ± 0.6 bp | 5.1% |
| | S minus B1, matched | +3.2 ± 0.6 bp | 8.8% |
| Follows a price rise | S alone | 0.0 ± 0.5 bp | 1.7% |
| | S minus B0, matched | +4.6 ± 0.6 bp | 14.2% |
| | S minus B1, matched | +6.0 ± 0.6 bp | 22.0% |
| | S minus B0, per block | -0.5 ± 0.6 bp | 1.3% |
| | S minus B1, per block | +0.7 ± 0.6 bp | 3.2% |

S alone is calibrated. The matched differences are not, because the control nearest in time depends on what the price did next. An older control is the nearest one only if nothing qualified after it, which means the price did not rise while it was held. The registration warns that a later control can select on an intervening return. Here an earlier control does so more strongly.

The matching follows the registered text, so this is not a code defect and nothing was changed. S must also earn more than its costs on its own, so the bias does not by itself create a false discovery of a profitable S. It does make "S beats the baseline" easy to pass when S and the baseline are equally good.

## 13F conventions that change the answer

Synthetic windows of 900 filers and 1,500 issuers, about 1,240 decided decisions each, four windows a row. Trades are independent coin flips, so 50% is the honest accuracy.

| World | Adjusted | Raw | Improvement, ties wrong | Improvement, half credit |
|---|---|---|---|---|
| No filer-wide flows | 50.2% | 50.2% | 0.0 | 0.0 |
| Flows of ±15% | 50.2% | 48.4% | +1.8 | +0.1 |
| Flows of ±20% | 50.2% | 45.5% | +4.7 | +0.2 |
| Flows of ±30% | 50.2% | 43.1% | +7.1 | +0.3 |

The adjusted arm defines the decisions, so it never abstains on them. Raw breadth can tie, and a tie scored as wrong is a loss the other arm cannot suffer. With large filer-wide flows that alone clears the three-point gate.

| Affiliates | Every filer a family | Links known from each filer's own filing | Links known from the start |
|---|---|---|---|
| Groups of 2, half their trades copied | 52.7% | 53.4% | 50.5% |
| Groups of 3, half copied | 53.4% | 54.5% | 49.2% |
| Groups of 3, 90% copied | 61.1% | 65.9% | 49.3% |

A filer whose affiliation is disclosed only in its own later report still counts as an independent confirmation. This raises the accuracy of both arms equally, so it affects accuracy levels such as the published 54% to 58%, not the improvement.

The two-stage 13F harness (2a4fc0c2) was run the same way: 20 worlds of 300 families that trade independently, some of them behind several filers. A silent arm scores half. Two standard errors are about 1.3 points.

| Families as the screen sees them | Decisions | Raw | Adjusted | Graph | Graph, weights shuffled |
|---|---|---|---|---|---|
| Every filer a family | 6,845 | 57.6% | 58.5% | 54.3% | 50.1% |
| Disclosed links only | 6,510 | 54.3% | 54.7% | 51.5% | 50.8% |
| Disclosed links, near-identical portfolios joined | 6,253 | 50.9% | 50.9% | 50.3% | 50.7% |

So hidden affiliates alone can lift breadth into the published 54% to 58% range. The registered near-identical step removes nearly all of it in these worlds, where affiliates hold copies of one portfolio. Affiliates whose portfolios differ would escape it.

Noise alone rarely passes the three-point gate in both windows. With 1,150 independent decisions the chance is at most 0.6%, and with 450 it is at most 3.4%, when the arms differ on half the decisions.

## F3 selectors

On 400 random sessions, the naive and structural books differ in 18 when both always trade. With `flat_unless_robust` they differed in 362, because abstaining counted as a different position. None of the differences is robust in either case. Since 95ca3a43 the selector counts disagreement that comes only from abstaining apart.

## Performance

Measured on this container, one process at a time. "After" is the same work with the change, checked to give the same matches.

| Path in `ibit_handoff.ml` | Size | Before | After |
|---|---|---|---|
| Every session matches against all days' replenished checks | 5,000 checks | 0.30 s per session | 0.002 s |
| | 20,000 checks | 1.16 s per session, 159 s for 137 sessions | 0.009 s, 1.2 s |
| | 40,000 checks | 2.44 s per session | 0.017 s |
| The shadow comparison looks up each check in a list, both ways | 5,000 checks | 0.29 s | 0.002 s |
| | 20,000 checks | 4.9 s | 0.013 s |

The detector's conflict list was also rebuilt for each conflict: 0.06 s at 5,000 conflicts and 17 s at 40,000. Since 1a1e9cbc it takes 0.08 s at 40,000. One session's B0 grid takes 0.07 s.

The source branch fixed both paths the same way at 036981d5. The 13F harness grows linearly: one window with three settings takes 8, 16 and 33 s at 400, 800 and 1,600 families, extraction included.

Duplicated rules, left alone on purpose or fixed by their owner:

- The exact 0.80 depletion rule is written out in both `Hl_flow_shock` and `Ibit_match`. The [oracle suite](../../tests/oracles/oracle_diff.ml) checks each against its own reference.
- B1 summed the same 60-second flow as the detector with ordinary floating-point addition, so the two could disagree by one unit in the last place at exactly $3 million. The verdict branch now uses the exact sum in both (94e11a13).

## Held up

- The bounded witness equals the in-memory one on 3,000 worlds built so that keys, blocks and order pairs collide, with random order, run size and fan-in and a restart in the middle.
- A dated issuer mapping moves only the filings made after it.
- `certain_order` refuses a prior report received later.
- The 13F harness gives the same decisions and predictions up to an instant when every filing after that instant is removed first. Fifteen instants over three irregular worlds, 1,249 comparisons, none moved.
- Its scoring stage refuses a prediction, setting, gate convention or input changed after the freeze.

- The interrupted source run at 3de98810 gives the bytes of an uninterrupted one. Eight runs were killed 144 times at random steps, up to 34 times each. It refuses 600 flipped bits and 600 cuts of its checkpoint, exchanged spill files and another archive's checkpoint. An input edited while the run is down is refused if already read, and otherwise read as if edited before the start.
- The SIP quote adapter at b46e727a gives the label of a second reading of the registered text, written in nanoseconds, on 40,000 random cases with late quotes, corrections, halts and withdrawals. The way rows are paged does not matter, and repricing quotes not yet known at the exit moves no label. Fifteen kinds of disguised row are held.
- The freeze report and the gate in front of the quote request agree on 60 random designs. None of 400 random edits of the frozen text was cleared under the recorded digest.

## Limits

These are planted worlds with round numbers. They show that a mechanism can produce a false positive and how large it is there, not how large it is in real filings or prices. Real sizes depend on flows, affiliations and week-to-week dependence that nobody has measured here.
