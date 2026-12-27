# Preferred stock ledger and eligibility count (24B)

`mmpreferred` counts independent issuers of listed preferred stock, and pairs of comparable series from one issuer, using only what was public on the count's date. It reads local files and never a price. It serves the cheapest test of [24B](../research/wave24/24b-preferred-relative-value.md). The code is in [`subprojects/preferred-stock/`](../../subprojects/preferred-stock/pref_ledger.mli).

**Everything below ran on invented data.** The real issuer count is NOT RUN. Every threshold and age limit is provisional and none is registered.

## Result

**Passing 105 issuers doesn't show that anything can be traded.** Six invented universes each hold 120 independent issuers and pass. Only the control offers a trade.

| Universe | Issuers with a pair | Fresh quoted gaps of 40 bp or more | Left after accrued dividends | Close at all | Repay 40 bp in three sessions | Fit the volume |
|---|---:|---:|---:|---:|---:|---:|
| One series each | 0 | 0 | 0 | 0 | 0 | 0 |
| Ex-dates 15 days apart | 120 | 131 | 0 | 0 | 0 | 0 |
| One sibling always cheaper | 120 | 120 | 120 | 0 | 0 | 0 |
| Gaps smaller than cost | 120 | 348 | 348 | 348 | 0 | 0 |
| $20,000 of daily volume | 120 | 282 | 282 | 282 | 282 | 0 |
| Control: wide, closing, liquid | 120 | 282 | 282 | 282 | 282 | 282 |

The last column asks whether a $5,000 leg is at most 5% of a day's volume. The gaps, costs and volumes are planted to show each way of failing. They say nothing about how common each one is. The [event files](#commands) were also read by the separately written power diagnostic of the same wave. It called the four failing files with events impossible under favourable assumptions, and the control insufficient evidence.

**It doesn't secure the sample size either.** 105 is where the issuer limit reaches 582 effective observations with *endless* events from each issuer. Under the same [planning formula](../research/wave24/index.md#shared-arithmetic), with 20 entry dates:

| Events per issuer in 90 days | How they fall | Issuers needed, issuer term only | All terms |
|---:|---|---:|---:|
| 5.2 (one pair, the memo's 26% rate) | evenly | 197 | 407 |
| | at random | 212 | 448 |
| 10.4 (the memo's design at 105 issuers) | evenly | 151 | 315 |
| | at random | 159 | 336 |
| 20 | on every entry date | 129 | 272 |

"Evenly" gives every issuer and date the same number of events, the best case and the memo's assumption. At random, some issuers and dates get more than others, and an event sees more company than the average group size suggests.

If each entry date counts as one shared rate or credit shock, the total can't pass 293 with any number of issuers. The control's 282 trades are worth 173 effective observations, or 119 on that reading. Both come from its actual events, and the wave's separate power diagnostic gets the same. The formula's weights are unverified assumptions.

## Commands

```bash
nix build .#mmpods                              # result/bin/mmpreferred
./result/bin/mmpreferred cases                  # 19 event cases, with their expected answers
./result/bin/mmpreferred case called            # one case as a ledger file
./result/bin/mmpreferred study                  # the first table
./result/bin/mmpreferred arithmetic             # the second, and the memo's tables
./result/bin/mmpreferred ledger tradable        # one universe as a ledger file
./result/bin/mmpreferred events tradable        # its events for the shared power diagnostic
```

Each takes about a second and under 100 MB.

### The desktop count

It needs the SEC's tagged report text for the first three quarters of 2026, whose [layout is unverified](#questions-for-the-external-research-team). Leave out the fourth quarter's files: they hold documents from the protected window.

```bash
W=~/w27-preferred; mkdir -p "$W"
./result/bin/mmpreferred cover \
  --sub 2026q1/sub.tsv --txt 2026q1/txt.tsv \
  --sub 2026q2/sub.tsv --txt 2026q2/txt.tsv \
  --sub 2026q3/sub.tsv --txt 2026q3/txt.tsv \
  --out "$W/cover.tsv"
./result/bin/mmpreferred count --facts "$W/cover.tsv" --at 2026-10-30 \
  --json "$W/count.json" --worklist "$W/worklist.tsv"
```

Expect under 200 MB of memory and one to two minutes. An invented 1.8 GB file of 4 million rows took 10 seconds and 13 MB. Keep the files outside the repository.

- **`BELOW`:** even the generous count is under 105. That ends 24B as a 0.10σ design, provided the files cover every issuer. Check that first, then say so with `--source-complete`.
- **`UNRESOLVED`:** the likely answer. Report covers can fail the screen and can't pass it, because they don't say whether a series is called, suspended or convertible. `worklist.tsv` lists what is unread for each series. Add those facts as a second `--facts` file, each with its document's publication time.
- **`AT_OR_ABOVE`:** read the sibling lines next. They are the real screen.

Exit 1 means an input was refused, and 2 a bad argument. No file is ever replaced.

## The ledger

One fact a line, tab-separated:

`entity  field  value  effective  known_at  source  sha256  locator`

`effective` is when the fact applies and can lie in the future. `known_at` is when it became public. A count for a day is taken at 09:00 New York and sees only facts known by then, so a later notice can't change an earlier count. A bare date in `known_at` counts as the end of that day. A fact that became public on or after 2026-11-01 is refused.

For one field, the latest effective date in force wins, and for that date the latest publication. Two documents published at the same moment that disagree are a conflict. `?` records that a document addresses the field without settling it. A document that drops a scheduled change must restate that change's date.

| Entity | Fields |
|---|---|
| `series:KEY` | `issuer`, `symbol`, `kind`, `listing`, `conversion`, `dividends`, `redemption`, `notices`, `liquidation`, `rank`, `cumulative`, `coupon`, `first_call`, `ex_dividend`, `successor`, `terms` |
| `issuer:KEY` | `parent`, `sector`, `bankruptcy` |

[`pref_ledger.mli`](../../subprojects/preferred-stock/pref_ledger.mli) gives each field's values. `liquidation` is per *listed* share, so a depositary share in a $25,000 preferred is `25.00`.

## How each event is counted

| Event | Treatment | Case |
|---|---|---|
| Full call | Out once the notice is public, not from the redemption. Still in earlier counts after it has left current lists | `called` |
| Partial, rescinded, moved or unreadable call | Stays, returns, stays out, or is undecided | `partial-and-withdrawn-calls`, `unclear-calls` |
| No call found | Counts only if the issuer's filings were searched within 30 days | `unsearched-notices` |
| Reset, floating conversion, benchmark fallback | The coupon changes on its own date. A fixed and a reset series are siblings but not comparable | `reset`, `floating-conversion` |
| Different ex-dates | Identical siblings 20 days apart look 122 bp apart from accrual alone | `ex-dates`, `same-ex-date` |
| Liquidation preference | Two counts: any par, as the memo's test says, and $25 | `liquidation-preference` |
| Suspended dividend, bankruptcy, delisting | Out until a document says otherwise | `suspended`, `bankruptcy`, `delisted` |
| Convertible | Out. Conversion only after a change of control stays in | `convertibility` |
| Successor security, issuer merger | The old series leaves and terms don't carry over. Merged issuers count once, but only from a `parent` fact of their own | `successor`, `issuer-merger` |
| Amended or old terms | Unsettled until restated. A listing or dividend status expires after 140 days | `stale-terms` |
| Contradiction, later correction | Unsettled until the correction is public | `conflict-and-correction` |

**Counts are ranges.** The low end is what the ledger proves. The high end adds everything it doesn't rule out. The screen passes only on the low end and fails only on the high end.

**An exchange of one security doesn't prove a merger of issuers.** A `successor` fact says that one series became another. It says nothing about who owns the issuer. If A exchanges one series into B's and keeps another, A and B still count as two issuers until a `parent` fact says otherwise. That fact must be captured separately, from a document about the companies and with its own publication time. The [desktop review](../../audit/context/2026-12-26-wave27-desktop.md) tried it with 103 other issuers: 105 without the fact, 104 to 105 with the parent marked unknown, 104 with it. When you read a successor for the count, look for the parent too, and mark it unknown if you can't find it. Otherwise the certain count can be one too high.

**Issuers and pairs are separate.** Issuers under one parent count once. Siblings need the same issuer key, because a subsidiary's credit isn't its parent's. Pairs come in three levels: equal rank (the memo's), comparable (also coupon type, cumulative status, par and callability), and quiet (also no ex-date that hits one leg alone during the hold). Three alike series make three pairs but only one without overlap, so the report gives both.

## What it can't tell you

- Whether a gap closes, what a real spread costs, or how much size is displayed. The study plants all three.
- How much of a closing gap the cheap leg earns. The study credits it with everything, which is the generous reading. If the rich leg does the moving, a long-only holder earns nothing.
- Which issuers the files miss. Some banks report to a bank regulator instead of the SEC, and foreign issuers may report once a year, after which their listing expires here.
- When a series ended between two reports. It stays in until the next cover omits it.
- Whether a changed symbol is the same series. Series from covers are keyed by filer and symbol.

## Checks

The [test files](../../subprojects/preferred-stock/dune) run the 19 cases, 1,500 random ledgers and the built program. On the random ledgers, later facts never change an earlier count, row order doesn't matter, and making any one fact unreadable never narrows the ranges for series, issuers or issuers with a pair. The effective sample size of actual events matches a pair-by-pair sum on 200 lopsided sets. Eighteen deliberate faults, such as ignoring publication dates or counting overlapping pairs as independent, were each caught.

`nix build .#checks.x86_64-linux.pod-experiments` runs them with the module's other tests.

## Questions for the external research team

Primary sources only, with dates. No prices or returns.

1. **Report text files.** Does the SEC publish the tagged text of 10-K and 10-Q filings, cover page included, as `sub.tsv` and `txt.tsv`? Give the exact column names, the release schedule, and whether rows can hold tabs or line breaks. The reader assumes `adsh, cik, name, sic, form, accepted` and `adsh, tag, ddate, dimh, coreg, value`, and stops on any other width.
2. **Cover tags.** Are `Security12bTitle`, `TradingSymbol` and `SecurityExchangeName` in those files, and does one `dimh` value tie them together for each security? From which filing date did every filer have to tag them? How does a subsidiary's preferred appear in a joint filing?
3. **Publication time.** Is `accepted` in New York time? When does a filing accepted after 17:30, on a weekend or on a holiday become public?
4. **Missing issuers.** Which US-listed preferred issuers don't file with the SEC, or file only once a year?
5. **Calls.** Where are full, partial and conditional redemption notices published, and what notice do the terms require?
6. **Ex-dates.** What are the usual day count and record-date rules for $25 preferreds, and does the quoted price include the accrued dividend on every exchange?
7. **Cross-check.** Can Form 8-A12B (listing) and Form 25 (removal) filings be counted by class of security, to test the cover-page list for gaps?

## Decisions for Kevin

- **What should the screen count?** I suggest issuers with a comparable pair, since the memo's trade needs one. No version is registered.
- **Which issuer target?** 105 assumes endless events. 129 to 212 follow from the issuer term alone.
- **Any par or $25?** The memo's test says any, and its instrument says $25. The tool prints both.
- **Does a symbol directory saved after October 31 count as protected?** It holds no prices, but it is dated in the window. The tool doesn't use one.
