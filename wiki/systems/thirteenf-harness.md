# 13F development reconciliation and predictive harness

Price-blind programs for the [13F disclosure cascade](../../audit/context/2026-12-15-astra-run3-nonkalshi.md) (Run 3, Rank 3). They read filings and predict the direction of later filings. No program here reads a price or a return, and share values are dropped at extraction. Everything measured on this page is synthetic. Nothing here is evidence about the hypothesis.

| Program | What it does | Code in `subprojects/institutional-holdings/` |
|---|---|---|
| `mm13fextract` | SEC bulk ZIPs to `submissions.tsv`, `holdings.tsv`, `other_managers.tsv` and `extract.json` (hashes and row counts) | [`thirteenf_extract`](../../subprojects/institutional-holdings/extract/thirteenf_extract.mli) |
| `mm13freconcile` | The waterfall between two or more named conventions, for one report period of 2025 | [`thirteenf_develop`](../../subprojects/institutional-holdings/develop/thirteenf_develop.mli) |
| `mm13fharness` | Freezes every prediction, then scores them in a second stage | [`thirteenf_predict`](../../subprojects/institutional-holdings/predict/thirteenf_harness.mli) |
| `gen13fworld` | A synthetic market in the shape of the SEC archives, with planted families and herds | [`thirteenf_world`](../../subprojects/institutional-holdings/world/thirteenf_world.mli) |

Family facts come from [`thirteenf_relations`](../../subprojects/institutional-holdings/relations/thirteenf_relations.mli), and identity across decisions from [`thirteenf_identity`](../../subprojects/institutional-holdings/identity/thirteenf_identity.mli).

`Thirteenf_data.reserved_from` refuses every report period from 2025-12-31 on, because those belong to the registered 2026 validation. It is a constant, not an option. A period with no original report is refused too, since a missing archive would otherwise read as a quiet market.

## Desktop commands for 2025

Inputs are the three archives recorded in the [2026-12-15 audit entry](../../audit/context/2026-12-15-wave18-local.md). Set `ZIPS` to the directory that holds them and `OUT` to an empty directory outside the repository.

```bash
nix build .#checks.x86_64-linux.ingest-ocaml && nix build .#mmingest
(cd "$ZIPS" && sha256sum -c - <<'SUMS'
11c6a1461051983f63839a655d4c9e4473a2ce963783f9d482af36e9b85551ea  01dec2024-28feb2025_form13f.zip
9dc2a285fb489b4d815be009f8cb94e0ff5fd12323bf976712a7e76c89e82e1d  01mar2025-31may2025_form13f.zip
9468ae5e90278e847d5035f5efe4294b104a2a25f35169f532b83cea6de19365  01jun2025-31aug2025_form13f.zip
SUMS
)
mkdir "$OUT/extract"
./result/bin/mm13fextract --out "$OUT/extract" \
  "$ZIPS/01dec2024-28feb2025_form13f.zip" \
  "$ZIPS/01mar2025-31may2025_form13f.zip" \
  "$ZIPS/01jun2025-31aug2025_form13f.zip"
```

`extract.json` must show 3,362,299, 3,440,002 and 3,360,306 information-table rows. Then the waterfall, once per window:

```bash
WALK=desktop_all,desktop_com,desktop_continuing,desktop_both,point_in_time
./result/bin/mm13freconcile --data "$OUT/extract" --period 2025-03-31 --prior 2024-12-31 \
  --walk "$WALK" --issuers cusip --out "$OUT/spring.json" --summary "$OUT/spring.md"
./result/bin/mm13freconcile --data "$OUT/extract" --period 2025-06-30 --prior 2025-03-31 \
  --walk "$WALK" --issuers cusip --out "$OUT/summer.json" --summary "$OUT/summer.md"
```

`--prior` must be the quarter end just before `--period`. Any other date is refused, because its changes would span more than one quarter.

Four of the conventions restate the desktop driver's recipe. The walk passes through a step of its own between two of them, so read the rows by their **Convention** column and not by position. These are the rows to compare:

| Step | Convention | Recorded events, spring and summer |
|---:|---|---|
| 0 | `desktop_all` | 4,796 and 4,751 |
| 1 | `desktop_com` | 3,041 and 3,000 |
| 3 | `desktop_continuing` | 3,089 and 3,020 |
| 4 | `desktop_both` | 1,870 and 1,853 |

Step 2 and every other row marked `-` is on the way to the next convention and has no recorded count. If a step differs, the summary prints both numbers. The recipe does not say how the driver took the median of an even count. `mean_of_middle` is assumed, so check that first. On the real 2025 filings these rows match in spring and differ in summer. They also count zero-share rows toward the row limits, which the record does not: [the summer gap](thirteenf-summer-gap.md) has their positive-row twins and the commands. Repeat with `--issuers cusip6` to see how much the issuer mapping moves.

To add families, pass a convention whose `families` is `supplied_families` and say which listings link:

```bash
jq .convention subprojects/institutional-holdings/predict/summer-2025-filing-day.settings.json \
  > "$OUT/families.json"
./result/bin/mm13freconcile --data "$OUT/extract" --period 2025-06-30 --prior 2025-03-31 \
  --walk desktop_all,with_families --convention with_families="$OUT/families.json" \
  --family-policy shared_crd=link,notice_manager=any_listing,included_manager=any_listing,shared_discretion=mutual_listing \
  --issuers cusip6 --out "$OUT/families-report.json" --summary "$OUT/families-report.md"
```

Here `families.json` is the `convention` object of [the filing-day settings](../../subprojects/institutional-holdings/predict/summer-2025-filing-day.settings.json).

The archives carry filing dates and no acceptance times, so the last steps toward `point_in_time` keep their events but decide no outcome. The filing-day diagnostic runs on them as they are:

```bash
S=subprojects/institutional-holdings/predict/summer-2025-filing-day.settings.json
./result/bin/mm13fharness freeze --data "$OUT/extract" --settings "$S" --frozen "$OUT/frozen.json"
./result/bin/mm13fharness score --data "$OUT/extract" --settings "$S" --frozen "$OUT/frozen.json" \
  --out "$OUT/score.json" --summary "$OUT/score.md"
```

The point-in-time run needs a file of acceptance times, which [`mm13fclock`](thirteenf-clocks.md) builds from offline SEC files (`ACCESSION_NUMBER`, `ACCEPTANCE_DATETIME` in Eastern time, `RECEIVED_AT` in UTC, tab-separated). Extract again into a new directory with `--receipts FILE` and use `summer-2025.settings.json`. Without that file every decision has an unknown acceptance time and none is scored.

Only the summer window can be run from these three archives, with one learning quarter. Two learning quarters for both windows also need the June to August 2024 and September to November 2024 archives.

Exit codes: 0 done, 2 refused or bad arguments, 3 when `score` finds that the inputs, the settings or a prediction differ from the frozen file.

## The waterfall

A walk changes one field of the convention at a time and reruns the whole screen at each step. Each row reports filers in and out, events gained, lost, moved in time and flipped, decided outcomes, both predictors' correct counts, and raw-breadth ties. A second table changes each field alone from the start, and puts each back at the end, because the order of a walk decides which step gets the credit. The JSON adds the reason counts for every excluded filer and row, and suspected splits.

| Subject | Field and values |
|---|---|
| Common shares | `share_class`: `sh_no_option`, a title that contains a text, an exact title list |
| Eligibility | `row_filter`, `row_count_basis`, `prior_rows` |
| Entries and exits | `entries_exits`: both, neither, or one alone |
| Accessions | `original_choice`: certain order, or filing date then accession. On the known-at clock, date order chooses only among reports already in hand |
| Amendments | `prior_baseline`: the original, or the report as then known |
| Duplicate rows | `duplicate_rows`: added as separate lots, or counted once |
| Direction | `even_median`, `change_rule`, `boundary`, `below_threshold` |
| Clock and outcome | `clock`: known-at or filing day; `outcome_window`: 604,800 seconds or seven Eastern days |
| Families | `families`, with the family policy |
| Ties | `tie_credit`: wrong, half or dropped |
| Issuers | `--issuers`: whole CUSIP, first six characters, or a dated table |

No split calendar exists here. A split that is not adjusted looks like every holder buying at once, so suspected splits are listed and never removed.

## Families

An other-manager entry in a 13F does not say that the manager is an affiliate. The same field names a parent, a sister filer, a joint filer or an unrelated subadviser. The family policy says which kind of listing links two filers, and it has no default.

| Case | What the tests pin |
|---|---|
| Acquisition | Two filers stay apart until a filing says otherwise, then join from that second |
| Merger mapping learned later | It joins later filings only and never creates an earlier event |
| Joint report | One family under either listing rule. A mutual rule waits for the second listing |
| Subadviser | A one-sided rule joins two unrelated clients through it. A mutual rule keeps them apart |
| Relationship ends | A later report that drops the listing ends it. A missed quarter does not |
| Amendment | Applied only from its own acceptance |
| Notice (13F-NT) | It holds no positions, so it is never the screened original |
| Duplicate report | A second original never replaces the first. One dated earlier but received later neither replaces it nor removes the filer (800 random worlds). Copied portfolios can be linked by a stated overlap |
| Late filing | Any later filing only adds facts. Families as known earlier do not change (400 random worlds) |
| Outcome window | The seventh Eastern day counts and the eighth does not, also across clock changes. A later filing never erases a vote cast inside the window |

A family's label can change when a merger becomes known. Counting by label would then split one family or mix two, so the concentration gate holds with `family_identity` until an identity is chosen: `label_at_decision`, `lineage`, or one lookup on a stated date.

## The harness

1. **Learn:** for each pair of filers with enough shared holdings, how often they moved the same way in earlier quarters, less how often they moved opposite. Only reports certainly known before the window opens are read. Reporting order comes from the same quarters.
2. **Freeze:** at each first ±2 crossing, every arm's prediction. Later filings cannot change a decision: the test cuts the data at four instants, and also reverses every later filing, and every earlier decision stays identical in 940 comparisons.
3. **Score:** computes the predictions again from the inputs and settings, and refuses if anything differs from the frozen file.

There are thirteen arms on identical events: raw breadth (the registered baseline), adjusted breadth, always up, always down, past majority, the issuer's last direction, the waiting filers' own last directions, the graph, and the graph without reporting order, with uniform weights, with permuted weights, with filers in place of families, and without copied portfolios.

Every field of the settings is required. The six gate definitions and the sample-size formula may be `null`, and each gate that reads one then holds. The report still prints a grid of every combination and how often each choice alone changes a gate.

The graph's form (`min_shared`, `shrink`, `lag_slack`) is a candidate written for this harness. The registration describes a graph but fixes no formula.

## Measured on synthetic markets

| Market | Result |
|---|---|
| 150 families in 4 herds, 12 seeds in threes, half credit for ties | Graph 1.9 to 4.4 points above raw breadth and 4.8 to 6.7 above its permuted copy |
| Same, nothing planted | Every arm within 5 points of one half |
| 1,500 families in 15 herds, about 1,780 decided outcomes a window | Graph 3.8 to 5.8 points **below** raw breadth, also with three other parameter settings |
| 4.9M rows | Extracted in 12 s. `mm13freconcile` loads 3.2M rows in about 25 s, then 7 to 13 s per convention, 2 GB |
| 0.9M rows | Harness 21 to 24 s per stage, 0.8 GB |

In the larger market a median of three families have reported at the first crossing and they nearly always agree. The graph can then gain only by overruling breadth. This is a synthetic result about headroom, not evidence against the hypothesis on real filings.

## Open definitions

The programs take each of these as a stated input and recommend none.

- **Credit for a tie or abstention:** wrong or half. Raw breadth abstains on ties, so scoring them as wrong gives every arm that always answers a free gain of half the tie share. From the recorded 2025 counts that is 0.5 to 2.1 of the 3 points required.
- **Effective sample size:** no formula is registered. At about 1,780 decided synthetic outcomes, Run 3's planning formula without its sector terms gives 330 to 350, below the floor of 450. Clustering on measured differences gives 1,010 to 1,797. They [measure different things](../research/thirteenf-effective-sample.md).
- **Family membership:** which listings link, and whether a filer whose family is ambiguous is set aside or stands alone. An affiliate not yet known counts as independent confirmation.
- **The five largest families:** by decisions, voting filers, rows or pivotal decisions, and under which identity.
- **Removals:** the five families and the busiest day separately, together, or both.
- **Survives:** a positive improvement, or the full 3 points.
- **Decision count:** every event, those with a certain outcome, or decided ones only.
- **Busiest filing day:** by decisions or by filings.
- **Common stock:** no field in a 13F certifies it. A title that contains `COM` is not a security master.
- **Known-at outcome window:** 604,800 seconds or seven Eastern days.
- **Near-identical portfolios:** the overlap and whether share counts must match.

## Limits

- The column names of the other-manager tables come from general knowledge of the SEC files and were not checked against a real archive. They are matched by header, and an unknown layout is refused.
- An amendment that adds holdings is never read as a full report.
- `certain_order` leaves out a filer whose first two reports cannot be put in order. When only filing dates are known, each report may have been known on any of eight days, so a second report filed within a week can remove a decision that the first had made. This is the convention's stated caution, and it does not arise with acceptance times.
- Names never link filers. Only a CIK, a file number or a CRD number does.
- The real 2025 inputs have not been run through these programs.
