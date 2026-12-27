# Waves 26 and 27 handoff (historical · 2026-12-26)

> **Historical record.** The [merged work](../../audit/context/2026-12-26-duet-w27-closeout.md) used synthetic tests. See the [research agenda](../research/agenda.md) for later evidence and the [handoff](../progress.md) for current scope.

**H-1 remains stopped at its [verified source HOLD](../../audit/context/2026-12-26-h1-source-hold.md).** 318 trades carry one order ID on both sides, and 58 of 240 events have a replenished control where 120 are required. No replay, seal, quote fetch, target request, or release follows from anything on this page.

## Historical integration record

Pull requests `#54`–`#58` merged into `main` at `a3fedbe8` after desktop verification against integration tree `8ca7aa0c` ([Waves 26–27 closeout](../../audit/context/2026-12-26-duet-w27-closeout.md)). Scope covered:

- **#54 (26A–D):** 13F summer-gap forensics, independent rebuild, acceptance/receipt clocks, and effective sample size
- **#55 (26E–H):** H-1 matching bias and sensitivity, quote clocks, and the F3 flow proxy
- **#56 (27A–C):** N-PORT ledger, forced ETF trades, and shared ETF ownership
- **#57 (27D–G):** tender filings, preferred stock eligibility, and dividend plans
- **#58 (27H):** cross-family feasibility and power reporting

The superseded 27H development branch `duet/w27-power-hhkzfy` (`f6e0a836`) was kept out of `main` because it contained earlier pre-#56 N-PORT, forced-ETF, and shared-ownership commits that `#56` replaced; the 27H commits themselves merged via `#58`.

## What the review found, and the test that holds it

Findings: [Wave 26](../../audit/context/2026-12-26-wave26-desktop.md) · [Wave 27](../../audit/context/2026-12-26-wave27-desktop.md)

| PR | Defect | Fixed behavior | Test |
|---|---|---|---|
| #54 | `mm13fforensic` replaced reports, consumed a `.partial`, and took one path twice. `mm13fclock` consumed a `.partial` | Refused before reading. Published by hard link | `thirteenf_forensic_test`, `thirteenf_publish_test`, `thirteenf_clock_repair_test` |
| #54 | Live receipts exported against the filing date, or against both readings of an unsettled time | Not exported | `thirteenf_clock_repair_test` |
| #54 | A median change was blamed on the votes | Medians are exact fractions and named first | `rebuild_test` |
| #54 | 12.34567 shares was unreadable in one tool and counted in another | Read exactly in all three | `thirteenf_forensic_test`, `rebuild_test`, `agreement_test` |
| #55 | The nearest earlier control is chosen by later prices, which favours S | Shown by two witnesses, and a diagnostic matcher that cannot look ahead. **The registered matcher and judge are unchanged** | `h1_witness_test`, `h1_matching_test` |
| #55 | A daily proxy rejection was read as stopping F3 | Verdicts cover whole days only and say nothing about 15:25–15:45 | `f3_flow_test` |
| #56 | The amendment released last won silently, and contradictory clocks were trusted | Every reading is kept and marked. A contradictory filing waits for its latest stated time | `nport_review_test` |
| #56 | The ownership upper bound dropped one of two conflicting balances | It takes the larger, and the gate stays open | `shared_review_test` |
| #56 | A gap between tested size cut-offs gave a false "impossible" | Every observed size is tried | `forced_review_test` |
| #57 | Later index rows and terms changed past answers, and one sentence turned 200 offers into 199 | Rows, names, and terms stop at the decision. Later changes are in a file of their own | `tender_review_test` |
| #57 | Cancelled offers kept a limit, and priority holders were ignored | No limit, and a labeled floor. Acceptance stays paired with the later discount | `tender_payoff_test` |
| #57 | A plan that always buys passed as a switching plan. Zero and missing disclosures looked alike | Only switchers count. Shown apart | `plan_verdict_test` |
| #57 | Exceptions and unstated equality became "market", and buying after the exit made a row | The reader abstains. Only buying inside the hold makes a row | `plan_extract_test`, `plan_ledger_test` |
| #58 | 27H gave returned tender shares exactly zero, so it could wrongly say "impossible", and never compared a trade's date with its hold | An assumed range with its ends paired, and a warning | [`feasibility_test`](feasibility.md#after-the-desktop-review) |

### The second review

The desktop reviewed the combined branch at `4fc482d3`. The first repairs held, and four issues remained (reproduced on `04b198f1` and `f0b800e9`):

| PR | Defect | Fixed behavior | Test |
|---|---|---|---|
| #58 | 27H cut every family off at 13:30 UTC, so a payment known before its 15:40 New York entry was dropped and the rest read as "impossible" | Each family has its own entry time. Only an event that was surely late is left out | `feasibility_test`, `decision_clock` |
| #57, #58 | One tender with no expiry made 27H refuse the whole file | The offer is counted with `?`. 27H never prices it, and it blocks "impossible" | `tender_review_test` and `tender_payoff_test`, `missing_expiry`. `feasibility_test`, `missing_dates` |
| #57, #58 | A small size printed as `3.07692e-06` was refused | The writers use plain decimals and never print a small number as 0. 27H reads both | `plan_ledger_test`, `tender_review_test`. `feasibility_test`, `numbers` |
| #57 | Hindsight kept the side of NAV that was settled against an older line | A side counts only for a line that implies it. Otherwise the answer is an abstention, or `issue` when the price itself is given | `plan_ledger_test` |

No verdict and no figure on Wave 27's twelve event files moved.

### The last follow-up

After desktop verification of `0cfb3961`, two follow-up requirements were implemented:

| PR | Item | Fixed behavior | Test |
|---|---|---|---|
| #57, #58 | A tender's holding period can cross into the protected window while its dates in the file do not: an October 29 expiry plus five weekdays ends in November | `mmtender` checks every day from entry to the last settlement day, keeps the offer in the count, and leaves it out of 27H's file. `mmplans` does the same for a dividend sold on November 2 (`plan_ledger_test`). 27H shows the numbers by reason and cannot say "impossible" for that family | `tender_review_test` and `tender_payoff_test`, `protected_window`. `feasibility_test`, `left_out` |
| #57 | The sample for the readability review showed later expiries and final acceptance rates | Reviewers get the terms standing at entry. Later changes and final allocations are in a file of their own. A readable proration rule and a final rate are counted apart | `tender_review_test`, `readability`. `tender_test`, `proration_rules` |

## Conclusions that were withdrawn or narrowed

- **"I would stop F3" after a bad daily proxy.** Withdrawn, along with the request for a real daily proxy test. That test informs F3 only if the proxy errs at least as much late in the day as over the whole day.
- **"A perfect proration forecast adds only 3 to 12 bp."** Withdrawn. It holds only if the later discount does not depend on how many holders joined. In an invented world where it does, the gain reaches 58 to 131 bp.
- **The dividend plan reader's 23 of 26** belongs to version 2. The reader is now version 4, with no score on unseen plans.
- **S against its nearest matched control** is weak evidence. The size of the bias on real data is unknown.

## Historical reference commands

These offline, price-blind commands document the Waves 26–27 tools and their expected resource footprints. None opens a network connection, and **none is an active run authorization** (see [current handoff](../progress.md) and [research agenda](../research/agenda.md)). Steps 2 to 5 require separately approved SEC filings.

| Step | Command | Page in `wiki/` | Time and memory |
|---|---|---|---|
| 1 | `mm13fforensic` and `mm13frebuild` on the 2025 extracts (already run at `6c761a3c`; stage directories from before are refused and must be written again) | `systems/thirteenf-summer-gap.md`, `systems/thirteenf-rebuild.md` | 5 min, 3.5 GB. About 30 s a quarter for stages |
| 2 | `mmtender plan`, then `count`. Fill in `sample.tsv` before opening `sample_later.tsv` | `systems/tender-feasibility.md` | 1 min for the index. 20 min and 0.5 GB for 5 GB of filings |
| 3 | `mmpreferred cover`, then `count` | `systems/preferred-eligibility.md` | 1 to 2 min, under 200 MB |
| 4 | `mmplans sample`, two readers, then `verdict` | `research/dividend-plan-audit.md` | Reading 100 plans is the cost |
| 5 | `mmnport schema` on one archive, then `ingest` | `systems/nport-ledger.md` | Seconds for `schema`. Ledgers from before are refused |
| 6 | `mmforced gate` | `research/forced-etf-feasibility.md` | 21 s, 220 MiB on 26 invented archives. Lacks a dated rule calendar |
| 7 | `feasibility report --events FILE` on what steps 2 to 6 export | [Feasibility](feasibility.md#commands) | 1 s, 38 MiB for 13,479 rows |

Steps 2, 3, and 5 rest on SEC file layouts recalled from memory; the readers stop on any other layout.

## Open decisions carried forward

These questions were open at integration. See [Wave 28](../research/wave28.md) for subsequent work.

1. **13F row rule.** Positive rows follow the Wave 18 record ([positive-row reconciliation](../../audit/context/2026-12-26-13f-positive-rows.md)), while the harness counts securities. Choose the convention and rules for early reports, notice covers, and malformed CUSIPs before any graph scoring.
2. **13F effective sample size.** Choose a formula to register ([analysis](../research/thirteenf-effective-sample.md)), and decide whether `mm13fpower layout` may run on the 2025 filings.
3. **SEC headers for 2025, by accession.** Deferred under [Wave 28A](../research/wave28.md); without them, 13F clocks have no real input.
4. **Tender document expansion (24C / 28B).** Held pending synthetic checks of conflicting instruments, earlier offers, employee options, and odd-lot priority clauses ([Wave 28B](../research/wave28.md#operating-company-buybacks)).
5. **Preferred screen (24B).** Count issuers with a comparable sibling pair, or all issuers (suggested: pairs, since the trade needs one).
6. **Dividend plan sample (24D).** Proposed mix: 35 closed-end funds, 15 BDCs, and 50 others.
7. **N-PORT amendments (24H).** Precedence when release order and filing order disagree; both readings are kept until the SEC's rule is established.
8. **Matched means in any later study.** Suggested: treat as weak evidence unless the per-block comparison passes too.

**Settled by Kevin on December 26:** tenders launched in October 2026 stay in the offer count (last expiry fitting five weekdays before cutoff: October 23; ten weekdays: October 16 per [Wave 28B](../research/wave28.md)). Tenders whose modeled holding period touches the protected window are excluded from 27H's file, with counts shown by reason. 27H's refusal of protected dates stays.

The IBIT label clock and halt records wait while H-1 remains stopped unsealed.

## Still uncertain (as of Waves 26–27 closeout)

- **Real wording and layouts.** At Waves 26–27 closeout, every new reader had met only invented filings except the desktop 13F runs. (Subsequent Wave 28B pilots ran `mmtender` on 24 fund originals and 60 operating-company originals and surfaced unresolved odd-lot priority and conflicting security classifications.)
- **The lost Wave 18 program.** Positive rows explain all 40 recorded counts, and so do six other single changes added to them.
- **Readable proration rules.** The invented sample of 50 states no rule, so its count is 0 and only the hand-written cases test that reader. The memo does not state whether its 90% means the rule or the final rate; the sample tests the rule.
- **Tenders.** How many shares priority holders take, whether crowded offers are followed by wider discounts, and how far discounts move at all. 27H's range for that is assumed.
- **Independence.** 27H's dependence weights are unverified. If they are half the truth, false alarms rise about fivefold.
- **Exchange holidays** and short days are in none of the new calendars.
- **Entry times.** The memos of 24B, 24C, 24F, and 24H set none, so 27H calls anything published during the entry session uncertain.
- **A test that failed once.** `repair_files_test` found litter after a kill once under load and passed in every run since. A source run killed between making its private directory and writing its owner line leaves an empty directory or empty lock that later runs refuse to delete. Both cases were reproduced directly; it blocks no run and loses nothing.
- **Receipts** that only one reading of an SEC time contradicts are still exported, marked as unsettled.

## NOT RUN (at Waves 26–27 closeout)

- The Kernel2 sub-flake, other architectures, and the offline `pytest -m local` set.
- Any real N-PORT, preferred, or dividend plan filing (real tender index, 24-original fund pilot, and 60-original issuer screen ran later in Wave 28B).
- The 13F tools on real filings at the merged head.
- Any price, return, quote, or graph score. Any H-1 replay.
