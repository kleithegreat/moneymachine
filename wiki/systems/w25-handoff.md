# Waves 23 to 25 handoff (historical · 2026-12-22)

> **Historical record.** This handoff documents the December 22–24, 2026 batch (`#49`–`#53`), which has since merged ([Waves 23–25 closeout](../../audit/context/2026-12-26-duet-w25-closeout.md)). Every measurement behind this page used synthetic data; none is evidence about a market. For current status and authorizations, see [current handoff](../progress.md) and [research agenda](../research/agenda.md).

## Historical integration record

The December 22 batch landed five pull requests covering bounded H-1 witness and verdict plumbing (`#51`, `#52`, 23A–G), F3 selectors and synthetic market (`#49`, 23H–J), 13F reconciliation and predictive harness (`#50`, 23K–M), and red-team suites plus the eight Wave 24 research memos (`#53`, 23N–P and 24A–H). A December 23–24 repair round closed the defects listed under [repaired before the merge](#repaired-before-the-merge) without changing any registration, threshold, or open decision. See the [Waves 23–25 closeout](../../audit/context/2026-12-26-duet-w25-closeout.md) and [Waves 26–27 closeout](../../audit/context/2026-12-26-duet-w27-closeout.md) for verified integration history.

## Historical reference commands (superseded)

**None of the runs below is currently authorized.** These price-blind commands are retained strictly as historical reference recipes from December 22–26, 2026.

### 1. Bitcoin source stage on the real archive (H-1 — stopped unsealed)

The December 26 replay at `34d18e69` completed and ended in a [verified source HOLD](../../audit/context/2026-12-26-h1-source-hold.md) (137 sessions and 154 integrity checks passed; 318 unresolved same-order-ID pairs; 58 of 240 events with replenished controls vs. 120 required). The [desktop acceptance procedure](ibit-handoff.md#desktop-acceptance-for-the-december-26-run) found intact files and insufficient support. H-1 stopped at the unsealed report: **no replay, seal, quote fetch, or target access is authorized.**

The [original instructions](https://github.com/kleithegreat/moneymachine/blob/013d07f84d1c947d7452b9ef754ecbd0c2d4f37e/wiki/systems/w25-handoff.md) remain in Git. The source contract covers [file protection](ibit-handoff.md#files-it-will-not-touch), [first-file exclusions](ibit-handoff.md#the-archives-first-file) and [checkpoint recovery](ibit-handoff.md#checkpoints-and-recovery). The [target contract](ibit-target-join.md#commands) describes the separate signatures required for later stages.

### 2. 13F reconciliation of 2025 (historical diagnostic)

Historical 2025 reconciliation commands live in [13F commands](thirteenf-harness.md#desktop-commands-for-2025). Compare rows by name (`desktop_all`, `desktop_com`, `desktop_continuing`, `desktop_both` correspond to steps 0, 1, 3, and 4, reproducing `4,796/4,751`, `3,041/3,000`, `3,089/3,020`, and `1,870/1,853`); `--prior` must be the quarter immediately before `--period`. Subsequent Waves 26–27 runs traced the summer 2025 gap to zero-share rows ([positive-row reconciliation](../../audit/context/2026-12-26-13f-positive-rows.md)).

### 3. F3 synthetic tables

`./result/bin/f3-lab report --jobs 4 --json /tmp/f3-lab.json` repeats the synthetic tables. No real-file command exists.

## Tests and measurements

All measurements below ran on synthetic data on a four-core cloud machine during the December 22–24 batch.

| What | Result |
|---|---|
| Archive to verdict, on the integrated code | 17 of 17 give the expected verdict, one of them ARCHIVE PASS. The slowest group took 12 min |
| The 14 planted cases | 14 of 14, 38 s |
| Whole path where the hypothesis is false | 2 passes in 780 studies over three false worlds. The studies share 13 archives, and both passes come from one archive and one noise path ([red team](red-team-w23.md#the-whole-ibit-path)) |
| Bounded witness | 371 MiB for 25.6 million legs. The old form took 3,138 MiB for 3.2 million and would need about 150 GiB for the real archive |
| Whole source stage | 507 MiB for 212 sparse days. 1,539 MiB for 4 days at the archive's average density |
| Restart | Killed at two thirds and resumed: the same bytes |
| 13F | 4.9 million rows extracted in 12 s. A 3.2 million row waterfall takes about 25 s to load and 7 to 13 s per convention |
| F3 | With no flow, 1.1% of books differ and none robustly |
| Nix | `nix flake check` passed whole on x86_64, along with the repository guard and `git diff --check` |

## Scope snapshot at handoff (historical)

This table records what was feasible at the close of Wave 25. For current dispositions and authorizations, see the [research agenda](../research/agenda.md).

| Question | Status at closeout | What stood in the way |
|---|---|---|
| Does the archive pass its identity and direction checks, and hold enough S events and matches? | **HOLD** | 318 unexplained same-order-ID pairs and 58 of 240 replenished matches |
| Why did the 2025 13F counts not reproduce? | **Resolved in W26** | Traced to zero-share rows ([positive-row reconciliation](../../audit/context/2026-12-26-13f-positive-rows.md)) |
| Does the 13F graph beat breadth in summer 2025 (development data only, by filing day)? | **Deferred** | One learning quarter; graph scoring held pending convention freeze |
| The same by acceptance time | Blocked | Requires approved SEC acceptance-time headers ([Wave 28A](../research/wave28.md)) |
| Do the Wave 24 candidates have enough independent events? | **Partially checked (28B)** | 28B index, 24-original fund pilot, and 60-original issuer screen completed; further acquisition held |
| Does S earn anything in IBIT? | Blocked | H-1 stopped unsealed; source freeze, rights, provider answers, and label clock unresolved |
| Is any 13F result valid in 2026? | Blocked | Registered conventions, then explicit release of 2026 data |
| Does F3 pick better stocks? | Blocked | Issuer file layouts, selection rule, 15:25–15:45 flow measure, dates from 2027-02-01 |
| Would any of these trade live? | Blocked | Separate registration and live data |

## Decisions, ranked by consequence

Each item below had a default in code that refused or stated its choice. See [Waves 26–27 handoff](w27-handoff.md#open-decisions-carried-forward) and [research agenda](../research/agenda.md) for current dispositions.

**Blocks a test**

1. **IBIT label clock (open; deferred while H-1 is on HOLD).** Is the SIP timestamp enough for a historical label, or is documented availability required? The code requires documented availability, and provider records show none. [Details](ibit-sip.md#decision-needed-the-label-clock)
2. **April 2 legs — settled.** Exclude eligible first-file spillover only, as [approved before counts](../../audit/decisions.md).
3. **13F effective sample size (open).** No formula is registered. Two readings of the same synthetic window give 330 to 350, below the floor of 450, or 1,010 to 1,797 ([analysis](../research/thirteenf-effective-sample.md)).
4. **F3 robustness rule and flow proxy (open).** Without fund flows the structural book almost never differs robustly from the naive one, so any robust result rests on treating signed ETF turnover as creations ([details](f3-selectors.md#without-flows-f3-is-almost-the-naive-rule)). Wave 26 later established that daily share counts alone cannot settle 15:25–15:45 accuracy ([Wave 26 review](../../audit/context/2026-12-26-wave26-desktop.md)).
5. **Clock-placebo pools — settled.** Kevin retained the registered 5% missing-pool limit before counts. In [synthetic rehearsals](red-team-w23.md#the-whole-ibit-path), 12 of 25 archives missed it with 5.1% to 6.9% lacking a pool.

**Can change a verdict**

6. **Matched S−B0 and S−B1 (open).** The registered nearest-in-time matching favours S by 2 to 6 bp on a market with no effect, so those bounds pass in 5% to 22% of null studies instead of 2.5%. How much weight should they carry beside the per-block comparison? [Details](red-team-w23.md#matched-controls)
7. **13F ties (open).** Wrong or half credit? Scoring them wrong gives every arm that always answers 0.5 to 2.1 of the 3 points required.
8. **13F families (open).** Which listings link two filers, and is a filer whose affiliation is not yet known independent? Undisclosed affiliates alone lifted breadth into the published 54% to 58% range.
9. **Weeks that resemble each other, and missing outcomes (open).** No IBIT gate looks for either. A week-to-week correlation of 0.6 gives 8% to 12% false positives. Losing the worst 5% of outcomes gives about 21%.
10. **One gap holds a lot (open).** One unresolved exit blocks an IBIT pass, and two different quotes at one instant hold the whole session.
11. **Repeat triggers (open).** May the same Bitcoin flow trigger again after its first check fails? On the synthetic market 66 of 516 S signals followed one. [Details](ibit-multi-day.md#questions-for-a-decision)
12. **F3 selection rule (open):** pairs per session, observation unit, and `N_eff`. The registered 138 effective observations do not fit in about 124 sessions at one a session.
13. **Direxion `MarketValue` and `TradeDate` (open).** The code refuses until a reading is named. A wrong one passed every input check in 132 of 908 synthetic sessions.

**Record before any future freeze**

14. **Who may approve and audit, and where the records live.** The sealed record binds the report, `source.json`, the configuration, and the costs. Someone who can rewrite every file and both signed records can still make a consistent set.
15. **Smaller IBIT conventions:** a documented repeat returning under another trade ID or time; a qualifying moment before 09:35 and the cooldown; coverage by full cell or by key; placebo pool spacing; ungated leverage; $3M compared in decimals; halts documented late; wrong-sign support by block or by day; equal decision times; whether every coin is witnessed.
16. **Smaller 13F conventions:** decision count, five largest families, busiest day, removals, the meaning of "survives", common stock, the outcome window, near-identical portfolios. `certain_order` can withdraw a decision when only filing dates are known.
17. **Smaller F3 conventions:** how a trade revised between 15:25 and 15:45 enters the late flow (now a held session); abstention, sessions with refused inputs, ADV window, quote and borrow age limits, and the decision clock where Phase 2 and Run 4 differ.

**Research policy (open)**

18. May a price-blind test read trading volume? 24D, 24F, and 24H need it at their second step.
19. May a dated-event family use quote history from before November 2026 under its own registration? H-1 proposed that step but stopped before quote access.
20. Demote 24A and drop 24E from the reserve list? (Both are recorded as demoted/rejected in [research agenda](../research/agenda.md).)

## Wave 24 candidate snapshot (historical)

From the [Wave 24 index](../research/wave24/index.md). At Wave 25 handoff, all falsifiers were NOT RUN; see [research agenda](../research/agenda.md) for subsequent Wave 28B results and current holds.

| Rank | Hypothesis | Cheapest falsifier | Effort |
|---:|---|---|---|
| 1 | Rules-based thematic ETFs must trade large shares of small names' volume on announced dates ([24H](../research/wave24/24h-forced-rebalancing.md)) | Difference two quarters of N-PORT share balances. Kill if too few issuers have a scheduled trade near 22% of daily volume | 2 days |
| 2 | Closed-end fund tender offers priced off NAV ([24C](../research/wave24/24c-cef-shadow-nav.md)) | Count listed-fund tenders in the EDGAR form index since 2016. Kill below 200 | 0.75 day |
| 3 | Preferred stock siblings of one issuer ([24B](../research/wave24/24b-preferred-relative-value.md)) | Count issuers with an executable listed series. Kill below 105 | 0.5 day |
| 4 | Dividend plans that switch between market purchase and new issue ([24D](../research/wave24/24d-dividend-reinvestment.md)) | Read 100 plan documents. Kill if they do not name the share source | 1.5 days |

24F, 24G, and 24E were rejected as proposed, and 24A was demoted.

## Questions for the external research team (historical)

1. **Alpaca historical quotes.** Primary documentation for: when a historical quote was available, whether a row is the consolidated quote, what `t` marks, order within a timestamp, corrections, halts, and condition codes. `ibit_sip questions` prints the full list with what would settle each.
2. **N-PORT bulk data,** fields and publication dates (24H, 24F).
3. **SEC acceptance times** for 13F filings from December 2024 to August 2025, in bulk.
4. **Leveraged ETF files:** the current byte layout of Direxion and GraniteShares holdings files, what Direxion's `MarketValue` and `TradeDate` mean, and any daily history of shares outstanding.
5. **The other [Wave 24 questions](../research/wave24/index.md#questions-for-the-external-research-team),** in that page's order.

## Review findings

Reviewers who did not write the code read each branch, ran mutations against its tests, and fixed what they could reproduce. No high-severity defect was found, no threshold changed, and no route was found from quotes back to events, matches, or the design.

| Severity | Defect | Fixed in |
|---|---|---|
| Medium | A tar header that names its member twice could show the reader one date and other tools a protected one | #51 |
| Medium | Frozen leverages, weights, and singular values were not compared with the control vectors they come from | #52 |
| Medium | Without acceptance times, the 13F graph dropped a filer from midnight of its filing day, before the filing was certainly known | #50 |
| Low | A spill file swapped for another of equal length was merged | #51 |
| Low | A quote normalization that failed left usable-looking quote files behind | #52 |
| Low | The freeze report passed on the witness's verdict without its count | #52 |
| Low | `judge.json` did not name the extra costs used | #52 |

Tests were added where a mutation survived: zero for an abstaining baseline, missed entries, S−B1, the refusal of 2026 periods, later compressed frames cut short, and copies known at one instant.

### Repaired before the merge

Each case was reproduced on `ecb62640`, on `fa6d0015` for the ownership defects, or on `5ff73937` and later heads for the December 24 ones, with tests written from the report rather than from the fix. They live in [`repair_checks`](../../tests/repair_checks/dune) and [`repair_13f`](../../subprojects/institutional-holdings/repairs/dune) and run with the module checks.

| Defect | Fixed behavior | Fixed in | Independent test |
|---|---|---|---|
| Fills left out by `--leading-legs exclude` still reached the replay, and could raise a signal on April 3 | The run equals one where they were never written | #51 | `repair_source_test` |
| A documented copy filed two or more dates later counted as new flow | Counted once, or a HOLD | #51 | `repair_source_test` |
| Restart, a plain run, and a refused `--work` each deleted files that were not the tool's. The checkpoint went before the outputs were safely on disk | Refused with nothing changed. The directory is synced first | #51 | `repair_files_test` |
| `ibit_handoff` took any file that mentioned its schema in the first 200 bytes for its own, and replaced it. Pointed at a sealed freeze, it replaced three sealed files | Only its own whole, unedited files are replaced. A directory with any freeze file is refused before anything changes | #51 | `repair_owned_test` |
| An edited `report.json` or `source.json` that kept its field order and spacing was replaced | Both end with the SHA-256 of their own text. Any edit is refused | #51 | `repair_integrity_test` |
| A valid `manifest.txt` alone, edited or from another run, was replaced | Refused. `source.json` is published first and removed last, so no interruption leaves a manifest alone | #51 | `repair_manifest_test` |
| Files put into `--out` during a run of hours were replaced at its end | Kept. The run stops and `--resume` finishes it | #51 | `repair_owned_test` |
| `normalize` read pages under a HOLD, and the judge accepted quote files of any origin | One sealed identity, an approval, and an audit, checked before any read | #52 | `repair_gate_test` |
| `normalize` could replace the sealed report when pointed at the freeze directory, and four other commands could overwrite files that were not theirs, or that only began like theirs | Refused with nothing changed | #52 | `repair_gate_test` |
| `normalize` deleted files that arrived in `--out` while it read its log or supplement | Checked again just before cleanup. Unless the directory is as it was first seen, nothing is deleted and the run fails | #52 | `repair_arrival_test` |
| `ibit_freeze_report` sealed an edited `report.json` or `source.json` when the manifest did not cover the edited field, such as the license or a compressed file's hash | Both files' closing hashes are checked before anything is written, and again in every command that opens a sealed freeze, before any target input | #52 | `repair_seal_test` |
| With only `witness.matches` edited to 0, the planner still planned 137 requests | Every command exits 3 | #52 | `repair_gate_test` |
| The judge used a quote up to 1 ms older than 2 s | Exactly 2 s is used, and 1 ns more is not | #52 | `repair_age_test` |
| Two mutations survived: S's own abstention, and S−B coverage counting only the control | Both fail `ibit_judge_test`. A third, S−B0 coverage counting events that lack B1, fails here | #52 | `repair_pairs_test` |
| `mm13freconcile` accepted a prior period that was not the quarter before, and its desktop rows had no names | Refused; rows are named | #50 | `repair_13f_test` |
| A second original received later removed a decision already made | It changes nothing earlier | #50 | `repair_13f_test` |
| A repeated ETF trade added flow, and corrections and cancellations were ignored | Repeats count once; revisions hold the session | #49 | `repair_f3_test` |

**Known and left, all low:**

- An archive object already cut exactly between two compressed frames before it was stored reads as a shorter hour. Compare `frames` in `source.json`.
- Another program that writes into an output directory between a command's last check and its rename, a moment later, can still lose its file. Locks stop only other runs of the same tool.
- Outputs of `ibit_handoff`, `ibit_sip`, `ibit_judge`, and `ibit_freeze_report` from before the closing hash count as foreign files. Move them or use a new directory. An older `provenance.txt` needs `normalize` run again and a new audit.
- An older `ibit_handoff` killed while publishing can have left a `manifest.txt` alone. It is kept and refused. Move it by hand.
- A freeze sealed before this check keeps its identity and approval only if both source files end with a valid closing hash. Files written before December 24 lack one, so a freeze over them is refused.
- Without the sealing options, `ibit_freeze_report` explains an edited report as it stands and can print `ready`. It seals nothing.
- Publication of the source outputs is tested by the order of its steps, not by cutting power.
- An ETF trade reported again under a new identity cannot be recognised and still adds flow. No reader for real trades exists yet.
