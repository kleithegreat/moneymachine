# 13F acceptance, dissemination and receipt

`mm13fclock` joins offline SEC files to the 13F filings that [`mm13fextract`](thirteenf-harness.md) wrote, and says when each filing was accepted, when it could have been public and when we had it. The code is in [`subprojects/institutional-holdings/clock`](../../subprojects/institutional-holdings/clock/thirteenf_clock.mli). It has read invented files only. **Every SEC layout below is assumed and awaits verification.**

## Three clocks, three types

| Clock | Meaning | What supports it |
|---|---|---|
| Acceptance | The second EDGAR says it accepted the filing | A filing header, or the submissions API once its time zone is settled |
| Dissemination | When the public could first have it | Never recorded in any file read here, so it is a pair of bounds, each with its basis |
| Receipt | When this project had the bytes | Our own log. *Live* and *backfill* are separate, and a backfill is never a receipt at the time |

The types are abstract and share no operation. The only ways across are named for what they assume:

| Conversion | Gives |
|---|---|
| `acceptance_bounds_dissemination_below` | Not public before acceptance |
| `receipt_bounds_dissemination_above` | Public by the time we had it, live or backfilled |
| `assume_dissemination` | Bounds under a stated release rule, marked `assumed:NAME` wherever they are printed |

Every question names its clock: `On_live_receipt`, `On_observed_dissemination`, `On_assumed_dissemination` or `On_acceptance_as_if_public`. There is no default. The answer is known, maybe, not yet, or no evidence.

## What it does with awkward cases

| Case | Result |
|---|---|
| Two sources give different acceptance times | `acceptance_conflict`. Neither is preferred, and no clock answers for that filing |
| No acceptance time | Missing. It is never filled from the filing date or from another filing |
| API time, zone not settled | Supports nothing alone. Where a header exists, the report counts which reading of `Z` matches it, and a header that neither matches is `api_time_disagrees` |
| Receipt or listing before an unsettled API time | A contradiction only if it holds in **both** readings. A 20:00 UTC receipt can't belong to a 21:30 API time in either zone. One reading alone proves nothing, so that receipt stays |
| Anything more than seven dates before the filing date | Refused as a clock for acceptance, receipts, backfills and listings alike. The window opens at the same Eastern midnight as in `mm13fextract`'s reader |
| Amendment | Its own clocks only. One accepted before the original, or with a repeated number, is marked |
| Two originals | The first on the chosen clock, or *unordered*. Two Friday evening filings are ordered by acceptance and not by a Monday release |
| Published late | A filing dated after its acceptance waits for the release time on its filing date, under a policy |
| Filing that breaks the policy | No assumed bounds. The other clocks still answer |
| Listing polls | The last absence before the first presence is the lower bound. A filing that later rolls off the list changes nothing |
| Accession join | By the whole number, with or without dashes. The first ten digits can be an agent, so they never identify the filer. Filer, form, period and date must agree |
| Protected window | Any filing date, period, acceptance, listing or live receipt from 2026-11-01 on refuses the file. A backfill time may fall there, since it dates our own download |

## Desktop commands

The [2025 extract](thirteenf-harness.md#desktop-commands-for-2025) must exist in `$OUT/extract`. Put one header per filing in `$HEADERS`, and use a new empty directory for each output.

```bash
nix build .#mmingest
./result/bin/mm13fclock questions > "$OUT/sec-questions.md"
mkdir "$OUT/clocks"
./result/bin/mm13fclock build --submissions "$OUT/extract/submissions.tsv" \
  --headers "$HEADERS" --out "$OUT/clocks" \
  --assume name=evening,cutoff=17:30,release=06:00,delay=600
```

The policy above is an example of the syntax. Its times are recalled, not verified. `report.json` gives coverage, conflicts, the API zone check, the histories whose first original cannot be ordered, and how many filings acceptance alone would call public on an earlier day.

To feed the [point-in-time harness](thirteenf-harness.md#desktop-commands-for-2025), add one of these. Both write `receipts.tsv` for `mm13fextract --receipts`:

| `--export` | Contains |
|---|---|
| `live-receipts` | Filings we received live, and no others. For 2025 that is none |
| `acceptance-as-if-public` | Every settled acceptance. Early by however long release took |

`mm13fextract` falls back from a receipt to an acceptance on its own. So each export leaves out every filing it cannot serve, and an assumed release cannot be exported: writing it as a receipt would be false. An acceptance in the hour that daylight time repeats has no unambiguous Eastern text, so it isn't exported either.

**Existing files:** `mm13fclock` refuses before it reads anything if `clocks.tsv`, `histories.tsv`, `receipts.tsv`, `report.json` or the `.partial` of one is already in `--out`, a dangling link included. Files are published by hard link, so one that appears during the run is kept too. A refused run leaves nothing behind.

**Resources:** 11,165 synthetic headers joined in 0.4 s. The three real archives hold far fewer rows here than in the holdings table, so expect seconds. Getting the headers is the cost: about one small request per filing unless the SEC has a bulk route.

## Questions for the external research team

`mm13fclock questions` prints all ten, each with what is assumed and what breaks if it is wrong. In order of effect:

1. **Bulk route:** the smallest permitted way to get acceptance times for all 13F-HR and 13F-HR/A filings from December 2024 to August 2025, with size, request limits and terms.
2. **API time zone:** for five accessions, `acceptanceDateTime` in the JSON beside `ACCEPTANCE-DATETIME` in the header. Is the `Z` UTC, or Eastern time marked Z? Did it ever change?
3. **Evening rule:** the cutoff for a same-day filing date on a 13F-HR, and when a later one becomes public, with the rule's text and dates.
4. **Daytime lag:** does the SEC bound the delay from acceptance to public access, and does it grow near the 45-day deadline?
5. **Header time and fields:** the document that defines `ACCEPTANCE-DATETIME`, its zone, and one winter and one summer example.
6. **Corrections:** can a header, filing date or acceptance time change after acceptance?
7. **Data set population:** does the 13F data set leave out late, removed or confidential filings?

The rest cover the API columns, the index layout and header labels.

## Limits and one decision

- **Submissions JSON downloaded now is refused.** One company file holds its filings of November 2026 beside those of 2025, and the reader refuses any protected date. Headers fetched by 2025 accession avoid this. Kevin decides whether a separate step may strip protected rows.
- The existing harness has no field for an assumed release time. Adding one changes `Thirteenf.basis`, which is another worker's code, so it was left alone.
- An absence in a listing counts only if that listing would have shown the filing. The log is trusted on this.
- When only one reading of an unsettled API time contradicts a receipt, the receipt is exported with `acceptance_zone_undecided` beside it. Whether it is wrong depends on the zone question above.
- A first receipt of different bytes under one accession is flagged and not resolved.
- Real headers, API files and indexes: **NOT RUN**.
