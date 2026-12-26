# Waves 26 and 27 handoff

What the December 26 batch built, what two desktop reviews broke, how each defect was fixed, and what waits for Kevin. Every measurement made here used invented data. **None of it is evidence about a market.**

**H-1 is stopped at a [verified source HOLD](../../audit/context/2026-12-26-h1-source-hold.md).** 318 trades carry one order ID on both sides, and 58 of 240 events have a replenished control where 120 are needed. No replay, target request or release follows from anything on this page.

**Wave 28 has not started.** It waits for Kevin's approval.

## Revisions

Five draft pull requests against main at `2b7fea41`. None is merged. #56 branched from `dd39fef4` and lacks main's seven newer commits, so the guard passes on it only once main is merged in.

| Pull request | Branch | Head | Scope |
|---|---|---|---|
| #54 | `duet/w26-13f-bterml` | `b94b2294` | 13F: the summer gap, an independent rebuild, clocks, effective sample size (26A–D) |
| #55 | `duet/w26-h1-f3-mbh1xa` | `22bf835b` | H-1 matching bias and sensitivity, quote clocks, the F3 flow proxy (26E–H) |
| #56 | `duet/w27-nport-etf-yx3n9o` | `69a87497` | N-PORT ledger, forced ETF trades, shared ownership (27A–C) |
| #57 | `duet/w27-tender-pref-div-ls9iep` | `683d5d0a` | Tenders, preferred stock, dividend plans (27D–G) |
| Fifth | `duet/w27-power-handoff-8z0l6g` | in its description | Feasibility and power (27H), this page |

They merge in any order. The only conflicts are rows added to `wiki/systems/index.md`, where every row stays. The combined branch and its checks are named in the fifth pull request's description.

**Where 27H's branch went.** `duet/w27-power-hhkzfy` ends at `f6e0a836`, which is in none of the first four. All fifteen of its commits are accounted for:

| Commits | What | Now |
|---|---|---|
| `ccd845b4`, `fa57aeb6`, `068cb894`, `7bc6a3c0`, `d2068ddd` | 27H itself | Merged here from `d2068ddd` |
| `660c6598`, `c6977a01`, `afaa3a6c`, `fcb3a286`, `5151a24a` | N-PORT, forced ETF and shared ownership | Ancestors of #56, which has since fixed them |
| `e80b1bda`, `93f3669c`, `ed5f1dfc`, `082a3d20`, `f6e0a836` | Merges of those two lines | Left out. Each equals the automatic merge of its parents and holds no change of its own |

Do not merge `f6e0a836`: it carries the code that #56 replaced.

## What the review found, and the test that holds it

Findings: [Wave 26](../../audit/context/2026-12-26-wave26-desktop.md) · [Wave 27](../../audit/context/2026-12-26-wave27-desktop.md)

| PR | Defect | Now | Test |
|---|---|---|---|
| #54 | `mm13fforensic` replaced reports, consumed a `.partial` and took one path twice. `mm13fclock` consumed a `.partial` | Refused before reading. Published by hard link | `thirteenf_forensic_test`, `thirteenf_publish_test`, `thirteenf_clock_repair_test` |
| #54 | Live receipts exported against the filing date, or against both readings of an unsettled time | Not exported | `thirteenf_clock_repair_test` |
| #54 | A median change was blamed on the votes | Medians are exact fractions and named first | `rebuild_test` |
| #54 | 12.34567 shares was unreadable in one tool and counted in another | Read exactly in all three | `thirteenf_forensic_test`, `rebuild_test`, `agreement_test` |
| #55 | The nearest earlier control is chosen by later prices, which favours S | Shown by two witnesses, and a diagnostic matcher that cannot look ahead. **The registered matcher and judge are unchanged** | `h1_witness_test`, `h1_matching_test` |
| #55 | A daily proxy rejection was read as stopping F3 | Verdicts cover whole days only and say nothing about 15:25–15:45 | `f3_flow_test` |
| #56 | The amendment released last won silently, and contradictory clocks were trusted | Every reading is kept and marked. A contradictory filing waits for its latest stated time | `nport_review_test` |
| #56 | The ownership upper bound dropped one of two conflicting balances | It takes the larger, and the gate stays open | `shared_review_test` |
| #56 | A gap between tested size cut-offs gave a false "impossible" | Every observed size is tried | `forced_review_test` |
| #57 | Later index rows and terms changed past answers, and one sentence turned 200 offers into 199 | Rows, names and terms stop at the decision. Later changes are in a file of their own | `tender_review_test` |
| #57 | Cancelled offers kept a limit, and priority holders were ignored | No limit, and a labeled floor. Acceptance stays paired with the later discount | `tender_payoff_test` |
| #57 | A plan that always buys passed as a switching plan. Zero and missing disclosures looked alike | Only switchers count. Shown apart | `plan_verdict_test` |
| #57 | Exceptions and unstated equality became "market", and buying after the exit made a row | The reader abstains. Only buying inside the hold makes a row | `plan_extract_test`, `plan_ledger_test` |
| Fifth | 27H gave returned tender shares exactly zero, so it could wrongly say "impossible", and never compared a trade's date with its hold | An assumed range with its ends paired, and a warning | [`feasibility_test`](feasibility.md#after-the-desktop-review) |

### The second review

The desktop then reviewed the combined branch at `4fc482d3`. The first repairs held, and four issues were left. The cases fail on `04b198f1` and `f0b800e9`.

| PR | Defect | Now | Test |
|---|---|---|---|
| Fifth | 27H cut every family off at 13:30 UTC, so a payment known before its 15:40 New York entry was dropped and the rest read as "impossible" | Each family has its own entry time. Only an event that was surely late is left out | `feasibility_test`, `decision_clock` |
| #57, fifth | One tender with no expiry made 27H refuse the whole file | The offer is counted with `?`. 27H never prices it, and it blocks "impossible" | `tender_review_test` and `tender_payoff_test`, `missing_expiry`. `feasibility_test`, `missing_dates` |
| #57, fifth | A small size printed as `3.07692e-06` was refused | The writers use plain decimals and never print a small number as 0. 27H reads both | `plan_ledger_test`, `tender_review_test`. `feasibility_test`, `numbers` |
| #57 | Hindsight kept the side of NAV that was settled against an older line | A side counts only for a line that implies it. Otherwise the answer is an abstention, or `issue` when the price itself is given | `plan_ledger_test` |

No verdict and no figure on Wave 27's twelve event files moved.

### The last follow-up

The desktop verified `0cfb3961`. Kevin then asked for two more things.

| PR | Item | Now | Test |
|---|---|---|---|
| #57, fifth | A tender's holding period can cross into the protected window while its dates in the file do not: an October 29 expiry plus five weekdays ends in November | `mmtender` checks every day from entry to the last settlement day, keeps the offer in the count and leaves it out of 27H's file. `mmplans` does the same for a dividend sold on November 2 (`plan_ledger_test`). 27H shows the numbers by reason and cannot say "impossible" for that family | `tender_review_test` and `tender_payoff_test`, `protected_window`. `feasibility_test`, `left_out` |
| #57 | The sample for the readability review showed later expiries and final acceptance rates | Reviewers get the terms standing at entry. Later changes and final allocations are in a file of their own. A readable proration rule and a final rate are counted apart | `tender_review_test`, `readability`. `tender_test`, `proration_rules` |

## Conclusions that were withdrawn or narrowed

- **"I would stop F3" after a bad daily proxy.** Withdrawn, and with it the request for a real daily proxy test. That test informs F3 only if the proxy errs at least as much late in the day as over the whole day.
- **"A perfect proration forecast adds only 3 to 12 bp."** Withdrawn. It holds only if the later discount does not depend on how many holders joined. In an invented world where it does, the gain reaches 58 to 131 bp.
- **The dividend plan reader's 23 of 26** belongs to version 2. The reader is now version 4, with no score on unseen plans.
- **S against its nearest matched control** is weak evidence. The size of the bias on real data is unknown.

## Desktop commands

Build from a clean checkout. Each page named here exists on its own pull request and holds the exact inputs and expected output. All are price-blind, and none of the programs opens a network connection. **Steps 2 to 5 read SEC files that nobody has fetched. Fetching them needs Kevin's word first.**

| Step | Command | Page in `wiki/` | Time and memory |
|---|---|---|---|
| 1 | `mm13fforensic` and `mm13frebuild` on the 2025 extracts. **Already run at `6c761a3c`.** Stage directories from before are refused and must be written again | `systems/thirteenf-summer-gap.md`, `systems/thirteenf-rebuild.md` | 5 min, 3.5 GB. About 30 s a quarter for stages |
| 2 | `mmtender plan`, which can end 24C before a filing is read, then `count`. Fill in `sample.tsv` before opening `sample_later.tsv` | `systems/tender-feasibility.md` | 1 min for the index. 20 min and 0.5 GB for 5 GB of filings |
| 3 | `mmpreferred cover`, then `count` | `systems/preferred-eligibility.md` | 1 to 2 min, under 200 MB |
| 4 | `mmplans sample`, two readers, then `verdict` | `research/dividend-plan-audit.md` | Reading 100 plans is the cost |
| 5 | `mmnport schema` on one archive, then `ingest` | `systems/nport-ledger.md` | Seconds for `schema`. Ledgers from before are refused |
| 6 | `mmforced gate` | `research/forced-etf-feasibility.md` | 21 s, 220 MiB on 26 invented archives. Lacks a dated rule calendar |
| 7 | `feasibility report --events FILE` on what steps 2 to 6 export | [Feasibility](feasibility.md#commands) | 1 s, 38 MiB for 13,479 rows |

Steps 2, 3 and 5 rest on SEC file layouts recalled from memory. The readers stop on any other layout. The questions that would settle them are on the same pages.

## Decisions that wait for Kevin

Nothing was settled silently, and each has a default in code.

1. **Merge the five drafts?** And separately, start Wave 28?
2. **13F row rule.** Positive rows follow the record. The harness counts securities. Which one from here, and what of early reports, notice covers and malformed CUSIPs?
3. **13F effective sample size.** Which formula, if any, to register? May `mm13fpower layout` run on the 2025 filings?
4. **SEC headers for 2025, by accession.** Without them the 13F clocks have no input.
5. **EDGAR downloads for the tender count.** It is the cheapest test that can end an idea outright.
6. **Preferred screen.** Count issuers with a comparable sibling pair, or all of them? Suggested: pairs, since the trade needs one.
7. **Dividend plan sample.** Drawn by issuer type, 35 closed-end funds, 15 BDCs and 50 others, as the desktop's cases assumed?
8. **N-PORT amendments.** Which one prevails when release order and filing order disagree? Both are kept until the SEC's rule is known.
9. **Matched means in any later study.** Suggested: weak evidence unless the per-block comparison passes too.

**Settled by Kevin on December 26:** tenders launched in October 2026 stay in the offer count. The last expiry that fits is October 23. Those whose modeled holding period touches the protected window are left out of 27H's file, with their number shown by reason. 27H's refusal of protected dates stays.

The IBIT label clock and halt records can wait while H-1 is on HOLD.

## Still uncertain

- **Real wording and layouts.** Every reader here has met only invented filings. The desktop's 13F runs are the exception.
- **The lost Wave 18 program.** Positive rows explain all 40 recorded counts, and so do six other single changes added to them.
- **Readable proration rules.** The invented sample of 50 states no rule, so its count is 0 and only the hand-written cases test that reader. The memo doesn't say whether its 90% means the rule or the final rate. The sample tests the rule.
- **Tenders.** How many shares priority holders take, whether crowded offers are followed by wider discounts, and how far discounts move at all. 27H's range for that is assumed.
- **Independence.** 27H's dependence weights are unverified. If they are half the truth, false alarms rise about fivefold.
- **Exchange holidays** and short days are in none of the new calendars.
- **Entry times.** The memos of 24B, 24C, 24F and 24H set none, so 27H calls anything published during the entry session uncertain.
- **A test that failed once.** `repair_files_test` found litter after a kill, once under load, and passed in every run since. On main, a source run killed between making its private directory and writing its owner line leaves an empty directory or an empty lock that later runs refuse to delete. Both cases were reproduced directly. That this was the failure is inferred. It blocks no run and loses nothing.
- **Receipts** that only one reading of an SEC time contradicts are still exported, marked as unsettled.

## NOT RUN

- The Kernel2 sub-flake, other architectures and the offline `pytest -m local` set.
- Any real N-PORT, tender, preferred or dividend plan filing.
- The 13F tools on real filings at the new head.
- Any price, return, quote or graph score. Any H-1 replay.
