# Closed-end fund tenders: count and payoff

Two programs for [24C](../research/wave24/24c-cef-shadow-nav.md), the hypothesis that dated tender offers priced off net asset value (NAV) can be traded. `mmtender` counts the offers from EDGAR files. `tenderpay` works out what one is worth. They share no code, so each can catch the other's mistakes.

The payoff examples and tests use invented companies. The [two filing pilots](../research/wave28.md) checked the reader. The full count and economic study remain unrun. The [desktop review](../../audit/context/2026-12-26-wave27-desktop.md) broke the first draft in five places. [What changed](#after-the-desktop-review).

## What the payoff model says

`tenderpay report` prints every table behind this section. All inputs are assumptions.

1. **The memo's example is right as stated.** It gives +81.5 bp before cost, −34.5 bp after, and breaks even at 34.2% acceptance. 200 offers could detect 43.1%.
2. **Three details move it to about +4 bp.** Accepted shares pay no selling cost. Buying stock below NAV lifts the NAV of the shares that remain, by 0.67% for a 25% offer at 98%. Money stays tied up for about 38 days, not 30. The first two help and the third hurts. Break-even moves to 30%.
3. **A contractual discount is not a profit.** In all eleven adverse scenarios the tender price is above the price paid, and all eleven lose.

| Scenario | Premium shown | Net |
|---|---:|---:|
| Everyone tenders and all are treated alike, so 25% is accepted | 652 bp | −35 bp |
| The broker charges $40 to tender a $5,000 position | 652 bp | −76 bp |
| A 5% offer with 20% of the stock tendered | 652 bp | −76 bp |
| Extended 30 days with shares locked | 652 bp | −80 bp |
| Returned shares sell at 88% of NAV | 652 bp | −188 bp |
| NAV trails its hedge by 2% to 2.5% | 652 bp | −233 bp |
| Bought after the price had moved to 95% | 316 bp | −279 bp |
| Cancelled after three weeks | 652 bp | −315 bp |

4. **The strongest simple baseline is the fund's last participation applied to this offer's size:** `min(1, size ÷ (last size ÷ last acceptance))`. It beats the memo's last acceptance rate whenever sizes change, by 70 bp an offer in the invented population.
5. **How much a better proration forecast adds depends on something nobody has measured:** whether the discount opens wider after an offer that many holders joined. The table shows the most a perfect forecast adds over that baseline, in invented populations with varying sizes. In brackets, the independent offers needed to confirm it.

| How much a fund's participation moves between offers, log odds | Later discount independent | Later discount 2 points wider per unit of log odds |
|---|---:|---:|
| 0.4 | 2 to 4 bp (470 to 770) | 7 to 14 bp (140 to 220) |
| 0.8 | 8 to 14 bp (190 to 270) | 23 to 48 bp (70 to 110) |
| 1.2 | 14 to 30 bp (110 to 170) | 42 to 93 bp (40 to 80) |
| 1.6 | 19 to 45 bp (90 to 120) | 58 to 131 bp (40 to 70) |

A real forecast would gain less than a perfect one. If the two are independent and holders are steady, 24C has the weakness that sank the shadow NAV: it collapses into its baseline. If they are linked, it need not.

**Acceptance and the later discount must stay paired.** Buy at 92% of NAV, tender at 98%, and take two equally likely endings at the memo's cost:

| Endings | Average of whole endings | From separate averages |
|---|---:|---:|
| 25% taken with a 4% discount, or 75% with 16% | +264.4 bp | +101.4 bp |
| 25% taken with a 16% discount, or 75% with 4% | −61.7 bp | +101.4 bp |

`Payoff.mean_net` averages whole endings. No single acceptance rate and single discount can stand in for them.

**The next price-blind test is the movement of participation.** `size_percent` in `entry.tsv` and `accept_rate` in `outcomes.tsv` give it for every fund with two or more offers. At 0.4 or below, 200 offers could barely show even a perfect forecast in either case. Above that the answer waits on the link, which needs prices and Kevin's approval. These numbers are provisional and rest on invented populations.

**The floor is conditional.** If the offer is completed, every holder tenders and all are treated alike, acceptance equals the size sought. Two things break it:

- **Cancellation:** nothing is accepted. So before an offer ends, its lowest fill is zero.
- **Priority:** if odd lots are bought first and hold 10% of the stock, a 25% offer takes 16.7% from everyone else. The filing gives the clause and not the quantity.

`tenderpay limits` prints the highest price over NAV that this floor supports, from what stood at entry, with the priority clause beside it.

## What the counter does

1. **Reads** EDGAR master indexes line by line, twice. An index lists every filing of its day, so dissolved and delisted funds stay in.
2. **Groups** each offer by issuer: listed closed-end fund, interval fund, unlisted fund, business development company, operating company, or a tender for preferred shares, debt, options or warrants.
3. **Joins** amendments, extensions and repeated filings to one economic event per fund and class of share.
4. **Dates** every value by when it could be used. `--at` shows what was known at an instant, and nothing filed later changes it: not a document, an index row, a company's later reports or its new name.
5. **Keeps entry apart from hindsight.** `entry.tsv` and `events-27h.tsv` hold the terms at 09:29:59 New York time on the first weekday after the statement, with `known_at` moved to the last change before it. `outcomes.tsv` holds what came later: extensions, new terms, cancellation, acceptance. `events.tsv` is the final state, for audit only.
6. **Abstains** when the text does not settle something, and counts each abstention by reason.

**How a fund counts as listed.** Its own offer must say that the common shares are listed on a named exchange, and that it is a closed-end fund. The index must show fund reports in the 400 days before, no 10-K or 10-Q, no interval fund notices, and no removal from an exchange since its last registration. Any contradiction makes it unresolved, not counted.

**The answer is a range.** `certain` holds offers that pass all of that. `possible_at_most` adds every unresolved offer, missing document and unplaced amendment, unless the filer had 10-K or 10-Q reports and no sign of a fund in the index before that filing. A statement that only says an offer has expired joins an earlier one if it names it. Otherwise it stays possible. The verdict is one of three:

- **At or above the threshold:** certain offers reach 200.
- **Below:** even the possible ones stay under 200, and the index has no gap of three weekdays.
- **Undecided:** anything else. The reasons are listed by count.

The 200-offer threshold is the memo's and is **PROVISIONAL**. Nothing is registered.

**Clocks.** Acceptance is not publication. A filing accepted and dated on one day is usable from its acceptance time. One dated a day or more after acceptance is usable from 06:00 on its filing date. One with no acceptance time is usable from the next midnight. The first two are the earliest possible times, not proof of publication.

## Checking the reader without revealing prices

**Invented offers.** Run `nix develop -c dune build @subprojects/tender-offers/runtest`.
The [first](../../subprojects/tender-offers/filings/issuer.tsv) and
[second](../../subprojects/tender-offers/filings/issuer_second.tsv) sets give
an ID, security, listing, price, priority and normalized text, in that order.
`?` means unstated or indeterminate; `!` means conflicting current terms.
The [scorer](../../subprojects/tender-offers/filings/issuer_test.ml) compares
the four terms separately. An unexpected `?` or `!` is unresolved. A different
definite answer is wrong. A positive priority clause says nothing about an
individual holder's eligibility. This check bypasses document selection and
HTML normalization. Both sets are now regressions. See the
[blind results](../../audit/context/2026-12-27-28b-issuer-reader.md) before
interpreting their scores.

**Real originals, only with approval.**
The [28B layout pilot](../../audit/context/2026-12-26-28b-pilot.md) uses
`mmtender pilot --docs SELECTED --out EMPTY INDEX...` offline. Supply a
private directory containing only the approved originals. The reader scans
all accession-named files there. The indexes supply issuer history; a list of
originals alone omits the prior fund reports used to classify a listing.

`pilot.tsv` gives accession identifiers and categories. `pilot.json` and
stdout give counts. Capture both streams privately, refuse unexpected errors,
and validate file membership, identifiers, field vocabularies and totals
against the frozen selection before releasing aggregates. A recognized clause
still needs a separate check for correctness. `unknown` means the reader
found no recognized wording.

The full `count` command suppresses clause snippets by default, but still
exports terms, names and later outcomes. `count --synthetic` includes raw
snippets and is for invented documents only. Neither is permitted on the
28B pilot filings. Keep the source bodies out of review sheets and logs.

## Desktop commands

The full workflow below requires separate approval for acquisition, review
and analysis. See the [current limits](../research/wave28.md).

About 48 index files, 2 GB. The second command prints how many filings to fetch before you fetch any. SEC asks automated clients to identify themselves, so set `SEC_UA` yourself.

```bash
nix build .#mmingest --out-link result-ingest
nix build .#mmpods --out-link result-pods
W=~/tenders; mkdir -p "$W/index" "$W/docs"
export SEC_UA='your name and contact'
get() { [ -s "$2" ] || { curl -sfL --compressed -A "$SEC_UA" -o "$2.part" "https://www.sec.gov/Archives/edgar/$1" && mv "$2.part" "$2" || echo "missing $1"; sleep 0.15; }; }

# Whole quarters from late 2014, for evidence that a filer was a fund before its first offer.
for y in $(seq 2014 2026); do for q in 1 2 3 4; do
  case $y$q in 2014[123]|20264) continue ;; esac
  get "full-index/$y/QTR$q/master.idx" "$W/index/master-${y}Q$q.idx"
done; done
# October 2026 by day. The quarterly file holds protected dates and is refused.
for d in $(seq -w 1 30); do
  [ "$(date -d "2026-10-$d" +%u)" -le 5 ] && get "daily-index/2026/QTR4/master.202610$d.idx" "$W/index/master-202610$d.idx"
done

./result-ingest/bin/mmtender plan --out "$W/plan" "$W/index"

tail -n +2 "$W/plan/fetch.tsv" | while IFS=$'\t' read -r accession _ _ path; do
  get "${path#edgar/}" "$W/docs/$accession.txt"
done

nix run .#heavy -- 4G ./result-ingest/bin/mmtender count --docs "$W/docs" --out "$W/count" "$W/index"
./result-pods/bin/tenderpay check "$W/count/events.tsv" > "$W/count/check.txt"
./result-pods/bin/tenderpay limits "$W/count/entry.tsv" > "$W/count/limits.txt"
```

| Step | Expected time | Memory |
|---|---|---|
| Index, about 14 million rows | under 1 minute (4.3 million rows took 12 s) | 17 MB in the test, more with real tender filers |
| Filings | about 4 MB a second: 20 minutes for 5 GB, plus the download | 0.5 GB in the test with files of 0.6 MB |

- **`plan` can end it early.** If `originals_by_possible_funds` is under 200 and there are no gaps, the hypothesis fails before a filing is read. Interval and unlisted funds are in that number, so expect it to be large.
- **October 12 will be missing.** It is a federal holiday. One absent day is not a gap.
- **`--out` must be new or empty.** The commands refuse anything else, and refuse any row or filing dated November 1, 2026 or later before reading its body.
- **Read** `summary.md` first. Then fill the last three columns of `sample.tsv` by hand: it holds 50 offers in an order set by hashes, with the expiration, price and proration rule that stood at entry and the place of each in its filing. A `?` means that the reader found none, so look in the filing. **Open `sample_later.tsv` only afterwards.** It holds the same offers' amendments, cancellations and final acceptance.
- **The memo's second test** fails 24C if expiration, price and proration can't be read for 90% of the 50. Here proration means the *rule* in the offer, such as "pro rata if more shares are tendered". The final acceptance rate is a result, isn't known at entry and has a count of its own. The memo doesn't say which it meant. The 90% is unchanged and provisional.
- **Send back** `summary.json`, `summary.md` and the last lines of `check.txt`. The tables hold short clauses from filings, so keep them out of Git.

## Assumptions to verify outside

Each rests on memory of how EDGAR works. Questions for the external research team:

1. **Forms.** Since 2016, did a listed closed-end fund ever file an issuer tender under anything but `SC TO-I`? Was the form renamed `SCHEDULE TO-I` in EDGAR, as happened to 13D and 13G, and when?
2. **Index.** Do quarterly master indexes print the company name at filing or the current one? Are withdrawn filings removed later? Are daily indexes pipe-separated with `YYYYMMDD` dates?
3. **Header.** Is `ACCEPTANCE-DATETIME` Eastern time in full-submission files, in all years? Do registered funds ever carry an industry code there?
4. **Publication.** When does a filing accepted before 17:30 Eastern reach the public, and one accepted later? Does `SC TO-I` follow the general rule?
5. **Mechanics.** For ten listed-fund offers of different sponsors: exact wording of the price, the date of the pricing NAV, the expiration, any repurchase fee, the odd-lot rule and the final proration notice. Real wording is the largest risk here.
6. **Results.** Is final proration always filed as an amendment, or sometimes only in a press release or shareholder report?
7. **Costs.** What do Alpaca and IBKR charge to submit a voluntary tender, how early is their cutoff, and when do returned shares unlock?
8. **Rules.** Confirm the 20-business-day minimum and the 2% allowance for listed closed-end funds.

## Known limits

- **Wording.** The reader knows forms of words written for the tests. Real filings will use others, which should raise abstentions, not wrong values. The sample exists to check that.
- **Press releases and shareholder reports** are not read. An offer announced elsewhere before its `SC TO-C` is dated late.
- **Exchange holidays** are not in the calendar. Weekday counts can be a day or two long, and an entry date can fall on a holiday.
- **Odd-lot priority** is read as a clause. Its quantity is not.
- **Listed business development companies** are shown but not counted.
- **A second offer that opens before the first ends** is unresolved, since it may be a restatement.
- **A bare amendment** that follows an original nobody could read is left unplaced, since it may belong to that one.

## After the desktop review

Each case is a test in [`tender_review_test`](../../subprojects/tender-offers/filings/tender_review_test.ml), which runs the installed command, or in [`tender_payoff_test`](../../subprojects/tender-offers/payoff/tender_payoff_test.ml). The command cases fail on `6189b1a8`.

| Finding | Now | Case |
|---|---|---|
| A December 10-K or N-CSR changed April's count | A filer is judged on rows dated before each filing | `lookahead` |
| Also a later company name, malformed row, or the days indexed after the cutoff | None changes an earlier answer | `lookahead` |
| One sentence about a past offer turned 200 offers into 199 | An original with its own live expiration is its own offer | `counting` |
| Later extensions and sizes stood in the export with the launch's `known_at` | The export holds what stood at entry | `entry_terms`, `entry_population` |
| Offers cancelled later had a positive lowest fill | It is zero for every offer. The later cancelled ones keep their rows, unmarked, because at entry nobody knew | `entry_terms` |
| A cancelled offer still had an entry limit | None | `audit`, `priority` |
| The floor ignored holders with priority | Labeled, and `ordinary_acceptance` takes a priority share | `priority` |
| Acceptance and later discount | Kept paired, with the review's three figures | `paired` |

Found on the way: a count of shares tendered so far, in an extension filed on the old last day, was read as the final result. It no longer is.

### The second review

| Finding | Now | Case |
|---|---|---|
| An offer that doesn't say when it ends is counted, and its `event_date` and `hold_sessions` are `?`. The [27H diagnostic](https://github.com/kleithegreat/moneymachine/pull/58) refused the whole file | The count and the `?` stay. 27H has to accept the row as incomplete. [`missing_expiry/`](../../subprojects/tender-offers/fixtures/missing_expiry/events-27h.tsv) holds the command's own output for three such offers, for readers to test on | `missing_expiry`, in both test programs |
| Numbers with an exponent: a cost of 0.00001 was written `1e-05`, and 1234567.5 as `1.23457e+06` | Plain decimals with 12 significant digits. A value above zero never prints as 0 | `plain_numbers`, `decimals` |

Three mistakes of the same kind turned up:

- With no known end, a count of shares tendered so far was read as the final result. Now it is one only if the filing says that the offer has expired, and otherwise an abstention, `no_known_expiry`.
- "As of February 9, 2016, 1,200,000 shares had been tendered" was read as 2,016 shares.
- `--cost` took infinite, hexadecimal and underscored numbers. It refuses them.

### The third review

Kevin decided that October 2026 launches stay in the count and that anything touching the protected window stays out of 27H's file.

| Finding | Now | Case |
|---|---|---|
| Only the dates in the columns were compared with the protected window. An offer that expires on October 29 is settled on November 5 | The whole modeled hold counts: entry, expiry and five weekdays of settlement, as known at entry. If a day of it is protected, the offer stays in every count and in `entry.tsv`, and leaves `events-27h.tsv` | `protected_window` |
| `sample.tsv` showed 7 later expirations and 41 later acceptance rates among its 50 offers | It holds terms at entry only. What came later is in `sample_later.tsv`. The 50 ids and their order are the same | `readability` |
| "Proration read" meant that a final acceptance rate was found | The rule and the rate are two fields with two counts | `readability`, `proration_rules` |

**What is left out is counted by its first reason:** `entry_protected`, `expiry_protected` (also an expiration after the window, since the hold then runs through it) or `settlement_protected`. The last expiration that fits is October 23, 2026. The counts are in `summary.md` and in the file itself, as lines under the header such as `#excluded`, `24C`, `settlement_protected`, `2`, separated by tabs. [`protected_window/`](../../subprojects/tender-offers/fixtures/protected_window/events-27h.tsv) holds an example.

**Two kinds of offer stay in the file and are counted apart:**

- Those with no known expiration. Nobody can say whether they cross. `summary.md` also gives how many were launched late enough to.
- Those that a later extension carries into the window. At entry nobody knew.

## Rerun a case

```bash
nix develop -c dune build @subprojects/tender-offers/runtest
nix develop -c dune exec ./subprojects/tender-offers/filings/tender_test.exe -- results deduplication
nix develop -c dune exec ./subprojects/tender-offers/filings/tender_review_test.exe -- counting
nix develop -c dune exec ./subprojects/tender-offers/payoff/tender_payoff_test.exe -- ledger adverse
```

An unknown name lists the cases. `gentender DIR SEED ISSUERS` in the same directory writes an invented corpus with its answers in `truth.tsv`. The code is in [`tender_filings`](../../subprojects/tender-offers/filings/dune) and [`tender_payoff`](../../subprojects/tender-offers/payoff/dune).
