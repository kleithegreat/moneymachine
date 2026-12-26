# 13F recipe rebuilt from its record

`mm13frebuild` is a second program for the desktop's Wave 18 development recipe, written from [its record](../../audit/context/2026-12-15-wave18-local.md#13f-preliminary-reproduction--2206-utc-1706-est) and [Run 3](../../audit/context/2026-12-15-astra-run3-nonkalshi.md) without opening the [merged reconciliation](thirteenf-harness.md). It writes every stage of the computation to plain files, so that two programs can be compared stage by stage and the first disagreement named. It reads filings only: no price, no return, no share value, and no period from 2025-12-31 on. Matching a recorded count shows how a past driver read its recipe. It does not show that the reading is right, and it is not evidence about the hypothesis.

| Program | What it does | Code in `ingest/ocaml/` |
|---|---|---|
| `mm13frebuild` | The recipe, its options, the comparison, the synthetic cases | [`thirteenf_rebuild`](../../ingest/ocaml/thirteenf_rebuild/core.mli) |
| `mm13fstages` | The merged program's stages in the same files | [`thirteenf_rebuild_export`](../../ingest/ocaml/thirteenf_rebuild_export/reconcile_stages.mli) |

The reconstruction links no other 13F library. Commit `776b3c07` is the version pushed before the merged program was opened. Every option it had still gives the same counts: 224 of 224 sweep rows on a random market of 1,200 managers, two periods. It now pads short CIKs to ten digits and reads decimal share counts, which that commit did not.

## What the desktop reported

Kevin reported on 2026-12-26 that `776b3c07` gave all 40 recorded figures on the real extracts with `cusip=upper`, `title=fold_case`, `words=fold_case` and `original_form=and_cover`. That run is the desktop's, not reproduced here. These options are not the default. How many other sets were tried, and which others match as well, is not known here. The desktop review below found some that do, and the sweep lists every single change.

That set keeps the recipe's plain reading where the merged program departs from it. The merged program

1. counts rows of zero shares toward the 20–300 and 1–1,000 limits, though the record requires positive shares (`zero_rows=counted`);
2. sets aside every report dated on or before its own quarter end, so a later original takes its place (`early_filing=reselected`);
3. drops rows whose CUSIP is not nine letters or digits, where the record asks only for a nonblank one (`cusip=well_formed`);
4. requires a holdings or combination report on the cover page (`original_form=and_cover_report`).

The first was found by the stage comparison, the others by reading. With all four and folded letter case, the two programs agree at every stage the merged one exposes, for all four conventions, on a random market of 10.85 million rows and on the four small ones in the tests. The [desktop review](https://github.com/kleithegreat/moneymachine/blob/main/audit/context/2026-12-26-wave26-desktop.md) tried all sixteen subsets of the four on the real 2025 extracts: the eight without the first departure gave all 40 recorded figures, the eight with it gave 30. It also found other single changes that keep all 40, so the counts do not identify the whole lost program.

## The recipe and its open points

`mm13frebuild options` prints this list with the record's words. The first value is the reference, the plain reading. *Departure* marks a value the record contradicts, kept as a probe.

| Option | Reference | Other values |
|---|---|---|
| `archives` | `all` | `window_pair`: only the two archives of the window |
| `original_form` | `submission_type` | `and_cover`, `and_cover_report`, `cover_flag` |
| `early_filing` | `dropped`: a report dated by its quarter end is the original and casts no vote | `carried`, `reselected` |
| `original_pick` | `earliest` | `latest` (departure) |
| `prior_order` | `earlier_day` | `day_then_accession`, `any` (departure) |
| `words` | `exact` | `fold_case`: `SH` and `SOLE` in any letter case |
| `other_manager` | `blank` | `zero_is_blank` |
| `cusip` | `as_written` | `upper`, `upper_pad9`, `well_formed` (departure) |
| `title` | `exact` | `fold_case`: `COM` in any letter case |
| `title_step` | `rows`: before the counts and the median | `votes` |
| `zero_rows` | `not_counted` | `counted` (departure) |
| `count_unit` | `rows` | `cusips` (departure) |
| `repeated_rows` | `summed` | `once` (departure) |
| `presence` | `qualifying`: an entry is absent from the prior qualifying rows | `any_row` |
| `median` | `mean` of the middle two | `lower`, `upper` |
| `arithmetic` | `exact` | `float_product`, `float_quotient`, `float_shares` |
| `cuts` | `strict` | `inclusive` (departure) |
| `day_one` | `after_quarter_end` | `second_day_after` |
| `crossing` | `end_of_day` | `within_day` (departure) |
| `outcome` | `next_seven` | `with_crossing_day`, `to_day_42` (departures) |

`zero_rows`, `well_formed` and `and_cover_report` were added after reading the merged program. When a manager's median is exactly 1, `float_product` and `float_quotient` cannot differ from exact arithmetic, because the correctly rounded quotient of a ratio of exactly 1.1 is the double `1.1`.

Each value has [a market of three or four managers](../../ingest/ocaml/thirteenf_rebuild/examples.ml) with counts worked out by hand and the first stage at which it shows. `mm13frebuild examples --out DIR` writes them as extracts.

## Stage files

One directory per period and convention. `0-about.tsv` holds the format (`13f-stages/2`), producer, options and a hash of the inputs. It is written last, so a directory without it is unfinished, and `compare` refuses it. Every other file has a header, then rows with ascending keys.

| File | Key | Values | From `mm13freconcile` |
|---|---|---|---|
| `1-managers` | CIK | status, both accessions and dates, row counts | status; accession and date of eligible managers |
| `2-holdings` | CIK, side, CUSIP | shares | not exposed |
| `3-positions` | CIK | continuing, entries, exits | eligible managers |
| `4-medians` | CIK | median, as an exact fraction `n/d` | not exposed |
| `5-votes` | CUSIP, date, CIK | kind, adjusted, raw | yes |
| `6-breadth` | CUSIP, date | cumulative adjusted, raw | not exposed |
| `7-crossings` | CUSIP | date, day, adjusted, raw | not the raw breadth |
| `8-outcomes` | CUSIP | imbalance, right or wrong, tie | yes |
| `9-totals` | name | counts, managers by reason, rows by reason | the five counts |

Every value is compared exactly. Format 1 wrote the median as a rounded decimal and allowed one part in 10⁹, so a smaller change passed the median stage and was blamed on the votes, which are exact. Directories in format 1 are refused and have to be written again.

`-`, or a missing file, means the producer does not expose it, and `compare` counts it apart from agreement. For each stage the report gives rows on one side, changed values by column and `rows_not_traced_to_an_earlier_stage`: differences whose manager or CUSIP agreed until then. A nonzero value after the first disagreement is a second, separate cause. `earlier_stages_not_fully_exposed` names the stages before the first disagreement that one side leaves out, where it may really have begun. Against the merged program that always includes the medians.

## Share counts and outputs

A share count is digits with an optional point and more digits, of any length. It is read whole: `12.34567` is 1234567/100000, a positive row that counts toward the limits, and sums and ratios stay exact. `12.000` equals `12`, and `0.000` is a zero row. Anything else, a sign or `.5` included, is unreadable, holds nothing and counts nowhere. The merged program reads counts the same way, and the agreement test covers it.

No command replaces a file. Before any work it refuses an output that exists in any form, two outputs with one path (however spelled, links included), and an output inside an input folder. It neither reads nor writes `.partial` files. The sweep table and the detail file end with `# complete`, and one without that line was cut short.

## Desktop commands

`X` is the directory with the three archives' [existing extract](thirteenf-harness.md#desktop-commands-for-2025), and `OUT` a new directory outside the repository.

```bash
nix build .#mmingest && mkdir "$OUT"
RECORDED="--set cusip=upper --set title=fold_case --set words=fold_case --set original_form=and_cover"
for P in 2025-03-31 2025-06-30; do
  ./result/bin/mm13frebuild sweep  --data "$X" --period $P $RECORDED --out "$OUT/sweep-$P.tsv" > /dev/null
  ./result/bin/mm13frebuild stages --data "$X" --period $P $RECORDED --out "$OUT/rebuilt-$P"
  ./result/bin/mm13fstages         --data "$X" --period $P --out "$OUT/merged-$P" | tee "$OUT/merged-$P.json"
  for C in all com continuing both; do
    ./result/bin/mm13frebuild compare --left "$OUT/merged-$P/$C" --right "$OUT/rebuilt-$P/$C" \
      --out "$OUT/compare-$P-$C.json" --detail "$OUT/LOCAL-detail-$P-$C.tsv" > /dev/null
  done
done
```

- **Other matching sets:** in the sweep, a row whose three `events_` columns are zero cannot be told from the base in that window. The rows that put one of the four options back to its reference show which are needed. Pairs of changes are not tried.
- **What moved summer:** in the comparison, `first_disagreement` and the untraced rows. To isolate one of the merged program's four departures, add it with `--set` (a later `--set` of the same key wins) and run `stages` and `compare` again.

Measured on 10.85 million synthetic rows on a 4-core cloud machine:

| Command, one period | Time | Peak memory |
|---|---:|---:|
| `stages` | 28 s | 0.6 GB, 0.2 GB of files |
| `sweep` | under 3 min | 0.7 GB |
| `mm13fstages` | under 3 min | 3.0 GB |
| `compare`, one convention | about 1 s | under 0.1 GB |

**Safe to send back:** `sweep-*.tsv`, `compare-*.json`, `merged-*.json`, `rebuilt-*/summary.json` and any `9-totals.tsv`. They hold counts and whole-file hashes. **Local only:** every other stage file and `LOCAL-detail-*`, which hold CIKs, accessions and CUSIPs. None of it goes into Git.

## Limits

- The Wave 18 driver itself is known only by its hash, `bb1632bc…973f`. If the file is still in desktop scratch, reading it settles every open point.
- `mm13fextract` trims each field, so a driver that compared untrimmed text cannot be told from these extracts.
- Options are tried one at a time around a base. Two that cancel would not show.
- Agreement between the programs is tested on random markets. It does not cover whatever real filings do that the generator does not.
