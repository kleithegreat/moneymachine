# N-PORT holdings ledger

Fund share balances from the SEC's Form N-PORT data sets, stored with the date each became public. A question asked as of a date sees only what was public then. It holds no values, prices, flows or returns. Built and tested on synthetic archives only: **no real archive has been read**. Users: [forced ETF trades](../research/forced-etf-feasibility.md) · [shared ownership](../research/shared-ownership.md).

| Part | Code in `services/filings/nport/` |
|---|---|
| Assumed SEC layout | [`nport_schema`](../../services/filings/nport/nport_schema.ml) |
| One archive to one segment | [`nport_ingest`](../../services/filings/nport/nport_ingest.mli) |
| Holdings as of a date | [`nport_ledger`](../../services/filings/nport/nport_ledger.mli) |
| Dated side files: sponsors, issuers, splits, closures, share counts | [`nport_refs`](../../services/filings/nport/nport_refs.mli) |
| Command line · synthetic archives | `mmnport` · `gennport` |

## When a filing counts as public

A filing is usable from its **public receipt**, if a file of receipts gives one. Otherwise it is usable from the Eastern midnight after the later of its filing date and 60 days past its report date. The SEC's acceptance time is stored and never used as a public time, because these reports are submitted before they are published.

**Publication decides what is visible. It does not decide which visible version is right.** An amendment is a complete form, so the version that prevails replaces the whole report, and a name it leaves out is no longer held. If a fund files two amendments and the first one is released last, nothing we know says whether filing or release decides. The ledger then gives every reading and marks the report as in doubt.

**Historical public coverage is quarterly.** Each fund's public history is one report per fiscal quarter, so what happened inside a quarter can't be seen. Reports less than 80 days apart are counted: they mean a changed fiscal year, or an input that is not what it is taken for.

| Case | Handling |
|---|---|
| Amendment of an original filed no later | Replaces it from the amendment's own public time, never earlier |
| Later amendment, filed and released in one order | Replaces the earlier one |
| Amendments released out of filing order, or filed on one date with no acceptance times | Both readings are kept, the later filed one first, until another amendment settles it |
| Second original that differs | Both readings are kept, the first one first |
| Versions that say the same | One reading |
| Clocks that contradict each other | The filing waits for the latest of them, stays marked, and is never put before or after another version |
| No series identifier | Kept under the registrant's number |
| Missing quarter, closed fund, silent fund | Counted at every date asked about. The fund stays in the ledger |
| Changed identifier, split, merger | Applied from a dated file, only once public. Two records that disagree make the holding unclear |
| Unreadable row | Counted on its filing, so a missing holding is not taken for a sale |
| Debt, derivatives, shorts, balances not in shares | Left out and counted by reason |
| Dates from 2026-11-01 | A filing or report date refuses the archive. A filing that only becomes public then is left out and counted |

Contradictory means accepted after the filing date or more than seven days before it, or public before the acceptance or the filing date. The seven days are a margin for filings accepted after hours, taken from the 13F reader. Anything that measures or decides leaves such reports out and counts them, along with reports in doubt.

`asof` writes every reading, numbered, and `funds` says how many there are. Segments written before December 26 (`nport-segment/1`) are refused. Ingest again.

Archives are independent segments, merged while reading. Order of ingest changes no byte, and an interrupted ingest leaves nothing.

## Desktop commands

```bash
nix build .#mmingest
./result/bin/mmnport schema "$ZIPS/2024q1_nport.zip"        # header lines only. Run this first
./result/bin/mmnport ingest --ledger "$LEDGER" --series "$SERIES" "$ZIPS"/*_nport.zip
./result/bin/mmnport verify --ledger "$LEDGER"
./result/bin/mmnport funds --ledger "$LEDGER" --at 2026-06-30 --out funds-seen.tsv
```

`schema` exits 3 and names the missing columns if the real layout differs. Send that output back: the fix is a few names in one file. `SERIES` is an optional one-column list headed `series`. It must include funds that have since closed. File names above are placeholders.

## Measured, all synthetic

| Run | Peak memory | Time |
|---|---:|---:|
| 4 archives, 0.8 million rows kept in total | 37 MiB | 4 s |
| 26 archives, 4.4 million rows | 41 MiB | 27 s |
| One archive, 5.5 million rows kept of 6 million | 114 MiB | 35 s |
| One archive, 10.9 million rows kept of 12 million | 126 MiB | 75 s |
| Writing out 4 archives as of one date | 9 MiB | 1 s |
| Writing out 26 archives as of one date | 12 MiB | 8 s |

Six and a half times the history added 4 MiB to ingest and 3 MiB to reading, which is one pair of file buffers per archive. Within one archive, memory follows the sort budget (`--budget-mib`, 48) and the number of filings. Doubling the rows added 12 MiB, for buffers of the runs being merged, of which there are at most 32.

**Expected on the desktop, extrapolated:** 1 to 2 minutes, 150 MiB and 200 MB of disk per quarterly archive with every fund kept. Much less with a series list.

## Checks

`nport_test` rebuilds the ledger with everything later removed and requires identical answers, on a hand-written case at six dates and on a random nine-quarter market at four. `nport_review_test` holds the desktop review's counterexamples of December 26. The tests also cover ingest order, a sort that spills every few rows, ZIP against folder, truncated and edited files, overlapping archives, and a marker in every value column that must never reach an output. Rerun with `nix build .#checks.x86_64-linux.ingest-ocaml`.

## Awaiting outside verification

The layout is from recollection. Questions for the external research team, primary SEC sources only:

Kevin has settled two points: historical public coverage is quarterly, and an amendment requires a complete form response.

1. **Layout.** In the current Form N-PORT data sets, what are the exact member and column names for submissions, registrants, funds, holdings and identifiers? Is `HOLDING_ID` unique within a quarterly archive?
2. **Publication.** Is a report public exactly 60 days after its period? Is the data set's `FILING_DATE` the submission date or the public date? Can a filing be accepted after its filing date? Have the 2024 rule changes altered any of this, and from when?
3. **Dates.** Is `REPORT_DATE` the date of the balances and `REPORT_ENDING_PERIOD` the fiscal year end, as assumed?
4. **Which amendment prevails.** When two `NPORT-P/A` filings for one period are released out of filing order, or filed on one day, which is the fund's report of record? Does the SEC say, and does any field name the filing that an amendment replaces? Do the data sets include every amendment, or only the last?
5. **Last filing.** What does `IS_LAST_FILING` mean for a fund that merges, and which values does it take?
6. **Holdings.** Which `ASSET_CAT`, `UNIT` and `PAYOFF_PROFILE` codes mark long common stock? How often is the CUSIP blank for listed equities, and are depositary receipts `EC`?
7. **Exchange-traded funds.** Which free dated source lists them by series, closed ones included, with the sponsor? Form N-CEN is a candidate.
