# The summer 2025 13F gap

The merged program gives all twenty of the desktop's recorded spring counts and ten of twenty in summer ([December 26 record](../../audit/context/2026-12-26-13f-reconciliation.md)). The program behind the [recorded counts](../../audit/context/2026-12-15-wave18-local.md) is lost. Only its SHA-256, a paragraph describing it and the counts remain.

On December 26 Kevin reported that the [independent rebuild](thirteenf-rebuild.md), `mm13frebuild` at `776b3c07`, gave all forty counts on the real filings with `cusip=upper`, `title=fold_case`, `words=fold_case` and `original_form=and_cover`. That run was on the desktop and was not repeated here. It narrows the question to **what the merged program does differently from that rebuild**.

**Zero-share rows do count toward manager eligibility in the merged program.** The record asks for positive shares first. That is one of four differences, and the filings needed to say which of them summer turns on are on the desktop. [One command](#desktop-commands) decides it.

## The four differences

| Reading that removes it | Rebuild option that adds it | Merged program | Record |
|---|---|---|---|
| `positive_rows_only` | `zero_rows=counted` | `keeps_row` never looks at the share count, so a row of zero shares counts toward 20 to 300 current rows and 1 to 1,000 prior rows. It never becomes a position or a vote | "Require positive shares", then "20–300 qualifying rows" |
| `early_report_wins` | `early_filing=reselected` | Refuses a report dated on or before its own period end, and uses the filer's next one | Silent. The earliest report by date is the original, whose votes then fall outside days 1 to 42 |
| `report_type_ignored` | `original_form=and_cover_report` | A 13F-HR whose cover says notice is never an original | Silent. The recorded run read no cover page, so an empty one could hide the filer's real report |
| `identifier_any_shape` | `cusip=well_formed` | Drops a CUSIP that is not nine letters, digits, `*`, `@` or `#` | "Nonblank CUSIP" |

These four are all of them, as far as a test can show. On a synthetic market of 1,938 passing filers, 80 odd filers or 200 odd securities of each kind were added in turn. The two programs parted on exactly these four kinds, and removing the matching difference brought all twenty counts back together. They agreed on all twenty when March reports were missing, late or filed the same day as June's, when identifiers were in small letters, and when the other-manager field said 0.

The rebuild's author reached the same four separately, by comparing the programs stage by stage and by reading. With all four added, the two agree at every stage the merged one exposes ([details](thirteenf-rebuild.md#what-the-desktop-reported)).

## How a zero-share row changes a count

The smallest case has three filers and one security all three buy: filer 1 on day 5, filer 2 on day 6, filer 3 on day 10.

| Filer 2's June report | Merged program | Record's reading |
|---|---|---|
| 31 positive rows and 290 of zero shares | Dropped at 321 rows. The crossing waits for filer 3: one event, no outcome | Kept at 31 rows. One event on day 6, decided and correct |
| 18 positive rows and 2 of zero shares | Kept at 20 rows. One event, decided and correct | Dropped at 18 rows. One event, no outcome |

So the direction depends on which limit the filer is near, and a mix of small gains and losses is what a few such filers would give. In the larger market, with 40 filers of each sort:

| Row | Merged: events, decided | Record's reading |
|---|---:|---:|
| `desktop_all` | 2,321, 1,847 | 2,325, 1,857 |
| `desktop_com` | 1,313, 1,058 | 1,323, 1,062 |
| `desktop_continuing` | 2,295, 1,803 | 2,306, 1,823 |
| `desktop_both` | 1,290, 1,016 | 1,299, 1,024 |

## The separate convention

`desktop_all`, `desktop_com`, `desktop_continuing` and `desktop_both` are unchanged. Each now has a twin, such as `desktop_all_positive_rows`, whose only difference is `row_count_basis = qualifying_positive_rows`. On synthetic filings with zero-share rows added, the twins equal an independent reading of the record in 16 of 16 runs and the older four in none. [Run 3](../../audit/context/2026-12-15-astra-run3-nonkalshi.md) and every other default are untouched.

## Every candidate from the December 26 list

The rebuild makes the merged program's choice on each row marked **not the cause**, and still gave all forty.

| Candidate | Finding |
|---|---|
| Manager eligibility | **Open.** Zero-share rows, and covers that say notice |
| Universe construction | **Open** for malformed CUSIPs. Small letters are **not the cause** |
| Date boundaries | **Open** for reports dated before their period ends. The 42-day and seven-day windows are **not the cause** |
| Same-day ordering | **Not the cause** |
| Prior filings | **Not the cause.** Both take only the quarter just before, from an earlier day |
| Omitted against zero votes | **Cannot matter** while each filer is its own family and files once. Tested: identical counts |
| Missing positions | **Not the cause.** It also cannot move the continuing-only rows, which differ |
| Threshold arithmetic, floating point | **Not the cause.** Both compare exactly |
| Duplicate aggregation | **Not the cause.** Both add repeated rows |
| Median of an even count | **Not the cause.** Both use the mean |

## Desktop commands

**Run this first.** It says which of the four are needed and what else would have matched, on the extract already made ([how](thirteenf-harness.md#desktop-commands-for-2025)):

```bash
nix build .#mmingest
./result/bin/mm13fforensic --data "$OUT/extract" --out "$OUT/gap.json" --summary "$OUT/gap.md"
```

Expect about 5 minutes, two cores and 3.5 GB: measured on 9.7 million synthetic rows with about 12,000 passing filers. It writes counts only, with no filer, accession or security. It skips periods after 2025-06-30, refuses protected dates, and opens no network connection.

1. The first two lines must say 40/40 of the merged program's reported counts and 40/40 of the recorded ones with all four differences removed. Otherwise stop: the probe does not describe these filings.
2. The first table removes the four in all sixteen combinations. The smallest set marked `all 40` is what summer turns on.
3. The second table changes each of 33 other choices in the rebuild. Every row marked `all 40` is a reading the counts cannot tell apart from the one that matched.

**Then, only if needed:**

- **Which filers, and where they first part:** the [stage comparison](thirteenf-rebuild.md#desktop-commands). Its detail files name filers, so they stay local. Its sweep has a few options the probe lacks, such as `title_step` and `float_shares`.
- **The merged program itself on positive rows,** if the probe points to `positive_rows_only`. The four `desktop_*` lines under "Recorded figures" say yes when they match. The `run3` lines will not.

```bash
WALK=desktop_all_positive_rows,desktop_com_positive_rows,desktop_continuing_positive_rows,desktop_both_positive_rows
./result/bin/mm13freconcile --data "$OUT/extract" --period 2025-03-31 --prior 2024-12-31 \
  --walk "$WALK" --issuers cusip --no-isolate --out "$OUT/spring-positive.json" --summary "$OUT/spring-positive.md"
./result/bin/mm13freconcile --data "$OUT/extract" --period 2025-06-30 --prior 2025-03-31 \
  --walk "$WALK" --issuers cusip --no-isolate --out "$OUT/summer-positive.json" --summary "$OUT/summer-positive.md"
```

## What a match does not show

Forty equal counts are strong evidence that the rebuild makes the same decisions on these filings. They do not recover the lost program:

- **Some choices were picked.** Four options were set before the match. The rebuild's plain reading leaves letter case and the cover page alone, so the match says something about those only where the filings contain such cases.
- **Others were never tested by the data.** A choice that touches no filer, such as rounding at exactly 10%, matches either way. The second table lists them.
- **A match is no reason to adopt a reading.** Which rows should count is a research decision, and so is what to do with early reports and odd CUSIPs.

## Checking this page

`dune build @thirteenf_forensic/runtest @thirteenf_develop/runtest` in `ingest/ocaml`, part of the `ingest-ocaml` check:

- the probe against the merged program on three synthetic markets, and against both the merged program and the rebuild on every small case
- 39 smallest cases, at least one for each reading: one odd filer, with both sets of counts written out
- the positive-row conventions against an independent reading of the record
- omitted against zero votes, and entries and exits alone

The older tests missed the first difference because their synthetic filings hold no row of zero shares.

## Open for Kevin

- **Which reading the 13F work should use from here.** The positive-row twins follow the record. The harness settings use neither, because they count securities.
- **Whether the other three should become named conventions too.** They are in the probe only.

## Related

[13F recipe rebuilt](thirteenf-rebuild.md) · [13F reconciliation and harness](thirteenf-harness.md) · [13F acceptance and receipt clocks](thirteenf-clocks.md) · [13F effective sample size](../research/thirteenf-effective-sample.md)
