# Waves 23 to 25 handoff

What the December 22 batch built, how to run it on the desktop, what it can and cannot answer, and what needs a decision. Every measurement behind this page used synthetic data. **None of it is evidence about a market.**

## What to merge

The branches stack, so merge in this order. The last one contains the other four, and its diff shrinks as they land.

| Order | Pull request | Scope |
|---|---|---|
| 1 | #51 `duet/w23-ibit-source` | Bounded witness, compressed archive reader, safe restart (23A–C) |
| 2 | #52 `duet/w23-ibit-verdict`, contains #51 | Freeze, target join, judge, quote adapter, archive rehearsal (23D–G) |
| 3 | #49 `duet/w23-f3` | F3 selectors, synthetic market, feasibility (23H–J) |
| 4 | #50 `duet/w23-13f` | 13F reconciliation, dated families, predictive harness (23K–M) |
| 5 | #53 `duet/w25-review` | Red team tests (23N–P), eight research memos (24A–H), this page |

`duet/w25-integration` is all of them merged and tested together. It has no pull request.

**December 23 and 24 repairs.** A second round fixed the defects under [repaired before the merge](#repaired-before-the-merge). No registration, threshold or open decision changed. The heads it ended on:

| Pull request | Head |
|---|---|
| #51 | `19f187df` |
| #52 | `2651a8aa` |
| #49 | `a97754c4` |
| #50 | `1d42ba9a` |

## Desktop runs that are allowed now

All of these are price-blind. Build from a clean checkout: `git status --porcelain` must print nothing.

### 1. Bitcoin source stage on the real archive

This is the most valuable next step. It decides whether H-1 has enough events to be tested at all. It reads no quote or return.

**Inputs:** the fourteen `fills_by_block` and `raw` parts and `SHA256SUMS` in [the archive directory](../operations.md#local-space--reference-restore) on `prodesk7`. The parts are read in place and nothing is extracted. `prodesk7` is also the recorder host, so run there at idle priority or mount the directory read-only elsewhere. Allow 20 GB of disk for `$WORK`, 8 GB of memory and, by extrapolation, three to four hours.

```bash
nix build .#mmpods
A=/home/kevin/terabox_upload
WORK=~/h1/work OUT=~/h1/out FREEZE=~/h1/freeze SESSIONS=~/h1/sessions.txt
TAG=hl-archive-h1-source-only          # your license tag
mkdir -p "$WORK" "$OUT" "$FREEZE"

# 146 full NYSE sessions: weekdays from April 3 to October 30 less five closures.
# No shortened session falls in the interval. Must print 146.
d=2026-04-03
while [ "$d" != 2026-10-31 ]; do
  case "$(date -ud "$d" +%u) $d" in
    [67]*|*2026-04-03|*2026-05-25|*2026-06-19|*2026-07-03|*2026-09-07) ;;
    *) echo "$d" ;;
  esac
  d=$(date -ud "$d + 1 day" +%F)
done > "$SESSIONS"
wc -l < "$SESSIONS"

FILLS=$(ls "$A"/*fills_by_block* | paste -sd,)     # check: seven parts, in order
RAW=$(ls "$A"/*raw* | paste -sd,)                  # check: seven parts, in order
echo "$FILLS"; echo "$RAW"

nix run .#heavy -- 8G ionice -c 3 nice -n 19 ./result/bin/ibit_handoff \
  --tar "$FILLS" --tar "$RAW" --sums "$A/SHA256SUMS" \
  --sessions "$SESSIONS" --out "$OUT" --work "$WORK" \
  --rev "$(git rev-parse HEAD)" --target .#mmpods --license "$TAG"
./result/bin/ibit_freeze_report --manifest "$OUT/manifest.txt" --report "$OUT/report.json" --out "$FREEZE"
```

- **Give it directories of its own.** It refuses a `$WORK` that holds anything it didn't write, an `$OUT` whose `report.json`, `manifest.txt` or `source.json` isn't wholly its own, and any freeze. It [deletes nothing](ibit-handoff.md#files-it-will-not-touch) in these cases. Don't write the freeze report into `$OUT`, or later runs refuse that directory too.
- **Expect a HOLD on the first run,** because the first file opens with blocks stamped April 2. If you accept [leaving out those legs](ibit-handoff.md#the-archives-first-file), add `--leading-legs exclude`. A HOLD still writes every count.
- **After an interruption,** repeat the same command with `--resume`. The [recovery steps](ibit-handoff.md#checkpoints-and-recovery) cover the rest.
- **Read** `$FREEZE/freeze.md` first. This command only explains the run. Nothing is sealed until the request configuration and the extra costs are given too.
- **Tested:** these commands ran as written on a small synthetic archive in split tars, and gave the expected HOLD for too few dates.
- **Send back** `report.json`, `freeze.json` and `freeze.md`. They hold counts and hashes, no archive records.

Stop there. The [later commands](ibit-target-join.md#commands) need the source freeze, human reviews H3–H5 and H12, and a decision on the label clock. Their arguments changed on December 23:

1. `ibit_freeze_report` with `--source`, `--config` and `--no-additions` or `--addition` seals one record, `pretarget.json`. Its SHA-256 is the identity.
2. A person approves that identity in `approval.json`. `ibit_sip plan`, `normalize` and `export`, and `ibit_judge`, all take `--freeze` and `--approval`, rebuild the record first, and exit 3 before reading a log, page or quote file if anything differs.
3. A person signs `audit.json` over what `normalize` wrote. Only then do `export` and `ibit_judge` handle quotes.

**Keep the identity and both signed files where the run cannot write.** The tools check what they say and cannot check who wrote them. The hash that closes each output only tells a command its own unedited file from another. Anyone can compute it, so it protects no evidence.

### 2. 13F reconciliation of 2025

**Inputs:** the three SEC archives named, with their hashes, in the [13F commands](thirteenf-harness.md#desktop-commands-for-2025). Run that page's extraction, both waterfalls and the filing-day harness as written. Compare the rows by name, not position: `desktop_all`, `desktop_com`, `desktop_continuing` and `desktop_both` are steps 0, 1, 3 and 4, and should reproduce 4,796/4,751, 3,041/3,000, 3,089/3,020 and 1,870/1,853. `--prior` must be the quarter just before `--period`. The commands were run as written on synthetic archives of the same shape.

**Send back** `spring.md`, `summer.md`, `score.md` and their JSON files.

### 3. F3 tables

`./result/bin/f3-lab report --jobs 4 --json /tmp/f3-lab.json` repeats the synthetic tables. There is no command for real files: no current issuer file has been read, and every current one is dated inside the protected window.

## Tests and measurements

All on synthetic data, on a four-core cloud machine.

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
| Nix | `nix flake check` passes whole on x86_64, along with the repository guard and `git diff --check` |

## What can be tested, and what cannot

| Question | Now? | What stands in the way |
|---|---|---|
| Does the archive pass its identity and direction checks, and hold enough S events and matches? | **Yes** | Kevin's choice on the April 2 legs |
| Why did the 2025 13F counts not reproduce? | **Yes** | Nothing |
| Does the 13F graph beat breadth in summer 2025? Development data only, by filing day | **Yes** | One learning quarter. Not a validation |
| The same by acceptance time | No | A file of acceptance times |
| Do the Wave 24 candidates have enough independent events? | **Yes**, on EDGAR counts | Desktop EDGAR access. Volume needs a decision |
| Does S earn anything in IBIT? | No | The source freeze, rights, provider answers, the label clock |
| Is any 13F result valid in 2026? | No | Registered conventions, then release of the 2026 data |
| Does F3 pick better stocks? | No | Issuer file layouts, a selection rule, dates from 2027-02-01 |
| Would any of these trade live? | No | Separate registration and live data |

## Decisions, ranked by consequence

Each has a default in code that refuses or states its choice. Nothing was settled silently.

**Blocks a test**

1. **IBIT label clock.** Is the SIP timestamp enough for a historical label, or is documented availability required? The code requires it, and our records of the provider show none, so every real session would be a HOLD. [Details](ibit-sip.md#decision-needed-the-label-clock)
2. **April 2 legs.** Leave them out of the first file, or keep the registered HOLD for the whole archive?
3. **13F effective sample size.** No formula is registered. Two readings of the same synthetic window give 330 to 350, below the floor of 450, or 1,010 to 1,797.
4. **F3 robustness rule and flow proxy.** Without fund flows the structural book almost never differs robustly from the naive one, so any robust result rests on treating signed ETF turnover as creations. Check that proxy against daily share counts before anything else. [Details](f3-selectors.md#without-flows-f3-is-almost-the-naive-rule)
5. **Clock-placebo pools.** At least 95% of S events need comparable instants in their own block. 12 of 25 fresh synthetic archives missed this by a little, with 5.1% to 6.9% of events lacking a pool, and were a HOLD before any quote. The rehearsal's own seed passes at 4.3%. Keep the gate as registered if the real archive also lands just outside it? Better settled before the first source run shows the number. [Details](red-team-w23.md#the-whole-ibit-path)

**Can change a verdict**

6. **Matched S−B0 and S−B1.** The registered nearest-in-time matching favours S by 2 to 6 bp on a market with no effect, so those bounds pass in 5% to 22% of null studies instead of 2.5%. How much weight should they carry beside the per-block comparison? [Details](red-team-w23.md#matched-controls)
7. **13F ties.** Wrong or half credit? Scoring them wrong gives every arm that always answers 0.5 to 2.1 of the 3 points required.
8. **13F families.** Which listings link two filers, and is a filer whose affiliation is not yet known independent? Undisclosed affiliates alone lifted breadth into the published 54% to 58% range.
9. **Weeks that resemble each other, and missing outcomes.** No IBIT gate looks for either. A week-to-week correlation of 0.6 gives 8% to 12% false positives. Losing the worst 5% of outcomes gives about 21%.
10. **One gap holds a lot.** One unresolved exit blocks an IBIT pass, and two different quotes at one instant hold the whole session. Keep both?
11. **Repeat triggers.** May the same Bitcoin flow trigger again after its first check fails? On the synthetic market 66 of 516 S signals followed one. [Details](ibit-multi-day.md#questions-for-a-decision)
12. **F3 selection rule,** pairs per session, observation unit and `N_eff`. The registered 138 effective observations do not fit in about 124 sessions at one a session.
13. **Direxion `MarketValue` and `TradeDate`.** The code refuses until a reading is named. A wrong one passed every input check in 132 of 908 synthetic sessions.

**Record before the freeze**

14. **Who may approve and audit, and where the records live.** The sealed record now binds the report, `source.json`, the configuration and the costs. Someone who can rewrite every file and both signed records can still make a consistent set.
15. **Smaller IBIT conventions:** a documented repeat that returns under another trade ID or time, a HOLD because H-1 doesn't settle it; a qualifying moment before 09:35 and the cooldown; coverage by full cell or by key; placebo pool spacing; ungated leverage; $3M compared in decimals; halts documented late; wrong-sign support by block or by day; equal decision times; whether every coin is witnessed.
16. **Smaller 13F conventions:** decision count, five largest families, busiest day, removals, the meaning of "survives", common stock, the outcome window, near-identical portfolios. `certain_order` can withdraw a decision when only filing dates are known: a second report filed within a week might have come first.
17. **Smaller F3 conventions:** how a trade revised between 15:25 and 15:45 enters the late flow, now a held session; abstention, sessions with refused inputs, ADV window, quote and borrow age limits, and the decision clock where Phase 2 and Run 4 differ.

**Research policy**

18. May a price-blind test read trading volume? 24D, 24F and 24H need it at their second step.
19. May a dated-event family use quote history from before November 2026 under its own registration, as H-1 does?
20. Demote 24A and drop 24E from the reserve list?

## New hypotheses and their cheapest falsifiers

From the [Wave 24 index](../research/wave24/index.md). All are NOT RUN, cost nothing and read no price. Ranks 1 to 4 are close, and rest on judgment.

| Rank | Hypothesis | Cheapest falsifier | Effort |
|---:|---|---|---|
| 1 | Rules-based thematic ETFs must trade large shares of small names' volume on announced dates ([24H](../research/wave24/24h-forced-rebalancing.md)) | Difference two quarters of N-PORT share balances. Kill if too few issuers have a scheduled trade near 22% of daily volume | 2 days |
| 2 | Closed-end fund tender offers priced off NAV ([24C](../research/wave24/24c-cef-shadow-nav.md)) | Count listed-fund tenders in the EDGAR form index since 2016. Kill below 200 | 0.75 day |
| 3 | Preferred stock siblings of one issuer ([24B](../research/wave24/24b-preferred-relative-value.md)) | Count issuers with an executable listed series. Kill below 105 | 0.5 day |
| 4 | Dividend plans that switch between market purchase and new issue ([24D](../research/wave24/24d-dividend-reinvestment.md)) | Read 100 plan documents. Kill if they do not name the share source | 1.5 days |

24F, 24G and 24E are rejected as proposed, and 24A is demoted.

## Questions for the external research team

1. **Alpaca historical quotes.** Primary documentation for: when a historical quote was available, whether a row is the consolidated quote, what `t` marks, order within a timestamp, corrections, halts and condition codes. `ibit_sip questions` prints the full list with what would settle each.
2. **N-PORT bulk data,** fields and publication dates (24H, 24F).
3. **SEC acceptance times** for 13F filings from December 2024 to August 2025, in bulk.
4. **Leveraged ETF files:** the current byte layout of Direxion and GraniteShares holdings files, what Direxion's `MarketValue` and `TradeDate` mean, and any daily history of shares outstanding.
5. **The other [Wave 24 questions](../research/wave24/index.md#questions-for-the-external-research-team),** in that page's order.

## Review findings

Reviewers who did not write the code read each branch, ran mutations against its tests and fixed what they could reproduce. No high-severity defect was found, no threshold changed, and no route was found from quotes back to events, matches or the design.

| Severity | Defect | Fixed on |
|---|---|---|
| Medium | A tar header that names its member twice could show the reader one date and other tools a protected one | #51 |
| Medium | Frozen leverages, weights and singular values were not compared with the control vectors they come from | #52 |
| Medium | Without acceptance times, the 13F graph dropped a filer from midnight of its filing day, before the filing was certainly known | #50 |
| Low | A spill file swapped for another of equal length was merged | #51 |
| Low | A quote normalization that failed left usable-looking quote files behind | #52 |
| Low | The freeze report passed on the witness's verdict without its count | #52 |
| Low | `judge.json` did not name the extra costs used | #52 |

Tests were added where a mutation survived: zero for an abstaining baseline, missed entries, S−B1, the refusal of 2026 periods, later compressed frames cut short, and copies known at one instant.

### Repaired before the merge

Each case was reproduced on `ecb62640`, on `fa6d0015` for the ownership defects, or on `5ff73937` and later heads for the December 24 ones, with tests written from the report, not from the fix. They live in [`repair_checks`](../../pods/ocaml/repair_checks/dune) and [`repair_13f`](../../ingest/ocaml/repair_13f/dune) and run with the module checks.

| Defect | Now | Fixed on | Independent test |
|---|---|---|---|
| Fills left out by `--leading-legs exclude` still reached the replay, and could raise a signal on April 3 | The run equals one where they were never written | #51 | `repair_source_test` |
| A documented copy filed two or more dates later counted as new flow | Counted once, or a HOLD | #51 | `repair_source_test` |
| Restart, a plain run and a refused `--work` each deleted files that weren't the tool's. The checkpoint went before the outputs were safely on disk | Refused with nothing changed. The directory is synced first | #51 | `repair_files_test` |
| `ibit_handoff` took any file that mentioned its schema in the first 200 bytes for its own, and replaced it. Pointed at a sealed freeze, it replaced three sealed files | Only its own whole, unedited files are replaced. A directory with any freeze file is refused before anything changes | #51 | `repair_owned_test` |
| An edited `report.json` or `source.json` that kept its field order and spacing was replaced | Both end with the SHA-256 of their own text. Any edit is refused | #51 | `repair_integrity_test` |
| A valid `manifest.txt` alone, edited or from another run, was replaced | Refused. `source.json` is published first and removed last, so no interruption leaves a manifest alone | #51 | `repair_manifest_test` |
| Files put into `--out` during a run of hours were replaced at its end | Kept. The run stops and `--resume` finishes it | #51 | `repair_owned_test` |
| `normalize` read pages under a HOLD, and the judge accepted quote files of any origin | One sealed identity, an approval and an audit, checked before any read | #52 | `repair_gate_test` |
| `normalize` could replace the sealed report when pointed at the freeze directory, and four other commands could overwrite files that weren't theirs, or that only began like theirs | Refused with nothing changed | #52 | `repair_gate_test` |
| `normalize` deleted files that arrived in `--out` while it read its log or supplement | Checked again just before cleanup. Unless the directory is as it was first seen, nothing is deleted and the run fails | #52 | `repair_arrival_test` |
| `ibit_freeze_report` sealed an edited `report.json` or `source.json` when the manifest didn't cover the edited field, such as the license or a compressed file's hash. Every later command then used that freeze | Both files' closing hashes are checked before anything is written, and again in every command that opens a sealed freeze, before any target input | #52 | `repair_seal_test` |
| With only `witness.matches` edited to 0, the planner still planned 137 requests | Every command exits 3 | #52 | `repair_gate_test` |
| The judge used a quote up to 1 ms older than 2 s | Exactly 2 s is used, and 1 ns more is not | #52 | `repair_age_test` |
| Two mutations survived: S's own abstention, and S−B coverage counting only the control | Both fail `ibit_judge_test`. A third, S−B0 coverage counting events that lack B1, fails here | #52 | `repair_pairs_test` |
| `mm13freconcile` accepted a prior period that wasn't the quarter before, and its desktop rows had no names | Refused; rows are named | #50 | `repair_13f_test` |
| A second original received later removed a decision already made | It changes nothing earlier | #50 | `repair_13f_test` |
| A repeated ETF trade added flow, and corrections and cancellations were ignored | Repeats count once; revisions hold the session | #49 | `repair_f3_test` |

**Known and left, all low:**

- An archive object already cut exactly between two compressed frames before it was stored reads as a shorter hour. Compare `frames` in `source.json`.
- Another program that writes into an output directory between a command's last check and its rename, a moment later, can still lose its file. Locks stop only other runs of the same tool.
- Outputs of `ibit_handoff`, `ibit_sip`, `ibit_judge` and `ibit_freeze_report` from before the closing hash count as somebody else's. Move them or use a new directory. An older `provenance.txt` needs `normalize` run again and a new audit.
- An older `ibit_handoff` killed while publishing can have left a `manifest.txt` alone. It is kept and refused. Move it by hand.
- A freeze sealed before this check keeps its identity and approval only if both source files end with a good closing hash. Files that `ibit_handoff` wrote before December 24 have none, so a freeze over them is refused: run `ibit_handoff` again, then seal and approve again.
- Without the sealing options, `ibit_freeze_report` explains an edited report as it stands and can print `ready`. It seals nothing.
- Publication of the source outputs is tested by the order of its steps, not by cutting the power.
- An ETF trade reported again under a new identity cannot be recognised and still adds flow. No reader for real trades exists yet.
