# N-PORT holdings ledger

Fund share balances from the SEC's Form N-PORT data sets, stored with the date each became public. A question asked as of a date sees only what was public then. It holds no values, prices, flows or returns. Built and tested on synthetic archives only: **no real archive has been read**. Users: [forced ETF trades](../research/forced-etf-feasibility.md) · [shared ownership](../research/shared-ownership.md).

| Part | Code in `ingest/ocaml/nport/` |
|---|---|
| Assumed SEC layout | [`nport_schema`](../../ingest/ocaml/nport/nport_schema.ml) |
| One archive to one segment | [`nport_ingest`](../../ingest/ocaml/nport/nport_ingest.mli) |
| Holdings as of a date | [`nport_ledger`](../../ingest/ocaml/nport/nport_ledger.mli) |
| Dated side files: sponsors, issuers, splits, closures, share counts | [`nport_refs`](../../ingest/ocaml/nport/nport_refs.mli) |
| Command line · synthetic archives | `mmnport` · `gennport` |

## When a filing counts as public

A filing is usable from its **public receipt**, if a file of receipts gives one. Otherwise it is usable from the Eastern midnight after the later of its filing date and 60 days past its report date. The SEC's acceptance time is stored and never used as a public time, because these reports are submitted before they are published.

| Case | Handling |
|---|---|
| Amendment | Replaces the original from its own public time, never earlier |
| Second original that differs | The first stays and the report is marked as in conflict |
| Two amendments of one day that differ | The later accession is kept and marked, until another amendment settles it |
| No series identifier | Kept under the registrant's number |
| Missing quarter, closed fund, silent fund | Counted at every date asked about. The fund stays in the ledger |
| Changed identifier, split, merger | Applied from a dated file, only once public. Two records that disagree make the holding unclear |
| Unreadable row | Counted on its filing, so a missing holding is not taken for a sale |
| Debt, derivatives, shorts, balances not in shares | Left out and counted by reason |
| Dates from 2026-11-01 | A filing or report date refuses the archive. A filing that only becomes public then is left out and counted |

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

`nport_test` rebuilds the ledger with everything later removed and requires identical answers, on a hand-written case at six dates and on a random nine-quarter market at four. It also covers ingest order, a sort that spills every few rows, ZIP against folder, truncated and edited files, overlapping archives, and a marker in every value column that must never reach an output. Rerun with `nix build .#checks.x86_64-linux.ingest-ocaml`.

## Awaiting outside verification

The layout is from recollection. Questions for the external research team, primary SEC sources only:

1. **Layout.** In the current Form N-PORT data sets, what are the exact member and column names for submissions, registrants, funds, holdings and identifiers? Is `HOLDING_ID` unique within a quarterly archive?
2. **Publication.** Is a report public exactly 60 days after its period? Is the data set's `FILING_DATE` the submission date or the public date? Have the 2024 rule changes altered either, and from when?
3. **Dates.** Is `REPORT_DATE` the date of the balances and `REPORT_ENDING_PERIOD` the fiscal year end, as assumed?
4. **Amendments.** Is an `NPORT-P/A` always a complete restatement? Do the data sets include every amendment?
5. **Last filing.** What does `IS_LAST_FILING` mean for a fund that merges, and which values does it take?
6. **Holdings.** Which `ASSET_CAT`, `UNIT` and `PAYOFF_PROFILE` codes mark long common stock? How often is the CUSIP blank for listed equities, and are depositary receipts `EC`?
7. **Exchange-traded funds.** Which free dated source lists them by series, closed ones included, with the sponsor? Form N-CEN is a candidate.
