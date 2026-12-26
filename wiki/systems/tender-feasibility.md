# Closed-end fund tenders: count and payoff

Two programs for [24C](../research/wave24/24c-cef-shadow-nav.md), the hypothesis that dated tender offers priced off net asset value (NAV) can be traded. `mmtender` counts the offers from EDGAR files. `tenderpay` works out what one is worth. They share no code, so each can catch the other's mistakes.

**All tests use invented companies. The real count is NOT RUN, and nothing here is evidence about a market.**

## What the payoff model says

`tenderpay report` prints every table behind this section. All inputs are assumptions.

1. **The memo's example is right as stated.** It gives +81.5 bp before cost, −34.5 bp after, and breaks even at 34.2% acceptance. 200 offers could detect 43.1%.
2. **Three details move it to about +4 bp.** Accepted shares pay no selling cost. Buying stock below NAV lifts the NAV of the shares that remain, by 0.67% for a 25% offer at 98%. Money stays tied up for about 38 days, not 30. The first two help and the third hurts. Break-even moves to 30%.
3. **A contractual discount is not a profit.** In all eleven adverse scenarios the tender price is above the price paid, and all eleven lose.

| Scenario | Premium shown | Net |
|---|---:|---:|
| Everyone tenders, so 25% is accepted | 652 bp | −35 bp |
| The broker charges $40 to tender a $5,000 position | 652 bp | −76 bp |
| A 5% offer with 20% of the stock tendered | 652 bp | −76 bp |
| Extended 30 days with shares locked | 652 bp | −80 bp |
| Returned shares sell at 88% of NAV | 652 bp | −188 bp |
| NAV trails its hedge by 2% to 2.5% | 652 bp | −233 bp |
| Bought after the price had moved to 95% | 316 bp | −279 bp |
| Cancelled after three weeks | 652 bp | −315 bp |

4. **The strongest simple baseline is the fund's last participation applied to this offer's size:** `min(1, size ÷ (last size ÷ last acceptance))`. It beats the memo's last acceptance rate whenever sizes change, by 70 bp an offer in the invented population.
5. **Forecasting proration better adds little on top.** With holders as steady as assumed, a perfect forecast gains 3 to 12 bp an offer over that baseline, and confirming that takes 200 to 770 independent offers. A real forecast would gain less.

The gain grows with how much one fund's participation moves between its offers (invented population, sizes vary, in log odds):

| Movement | Most a perfect forecast adds | Independent offers to confirm it |
|---|---:|---:|
| 0.4, as assumed | 2 to 4 bp | 470 to 770 |
| 0.8 | 8 to 14 bp | 190 to 270 |
| 1.2 | 14 to 30 bp | 110 to 170 |
| 1.6 | 19 to 45 bp | 90 to 120 |

So 24C has the weakness that sank the shadow NAV: the model may collapse into its baseline. **The next price-blind test should be that movement.** `size_percent` and `accept_rate` in `events.tsv` give it for every fund with two or more offers. Under about 1, the proration thesis has no room that 200 offers could show. That number is provisional and rests on the invented population.

One rule needs no forecast. If everyone tenders, acceptance equals the size sought, so an offer that pays at that floor pays whatever holders do, unless the discount reopens. `tenderpay check` prints the highest price over NAV at which each offer would qualify.

## What the counter does

1. **Reads** EDGAR master indexes line by line, twice. An index lists every filing of its day, so dissolved and delisted funds stay in.
2. **Groups** each offer by issuer: listed closed-end fund, interval fund, unlisted fund, business development company, operating company, or a tender for preferred shares, debt, options or warrants.
3. **Joins** amendments, extensions and repeated filings to one economic event per fund and class of share.
4. **Dates** every value by when it could be used. `--at` shows what was known at an instant. A test cuts the input at many instants and gets the same answers.
5. **Abstains** when the text does not settle something, and counts each abstention by reason.

**How a fund counts as listed.** Its own offer must say that the common shares are listed on a named exchange, and that it is a closed-end fund. The index must show fund reports in the 400 days before, no 10-K or 10-Q, no interval fund notices, and no removal from an exchange since its last registration. Any contradiction makes it unresolved, not counted.

**The answer is a range.** `certain` holds offers that pass all of that. `possible_at_most` adds every unresolved offer, missing document and unplaced amendment. The verdict is one of three:

- **At or above the threshold:** certain offers reach 200.
- **Below:** even the possible ones stay under 200, and the index has no gap of three weekdays.
- **Undecided:** anything else. The reasons are listed by count.

The 200-offer threshold is the memo's and is **PROVISIONAL**. Nothing is registered.

**Clocks.** Acceptance is not publication. A filing accepted and dated on one day is usable from its acceptance time. One dated a day or more after acceptance is usable from 06:00 on its filing date. One with no acceptance time is usable from the next midnight. The first two are the earliest possible times, not proof of publication.

## Desktop commands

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
```

| Step | Expected time | Memory |
|---|---|---|
| Index, about 14 million rows | under 1 minute (4.3 million rows took 12 s) | 17 MB in the test, more with real tender filers |
| Filings | about 4 MB a second: 20 minutes for 5 GB, plus the download | 0.5 GB in the test with files of 0.6 MB |

- **`plan` can end it early.** If `originals_by_possible_funds` is under 200 and there are no gaps, the hypothesis fails before a filing is read. Interval and unlisted funds are in that number, so expect it to be large.
- **October 12 will be missing.** It is a federal holiday. One absent day is not a gap.
- **`--out` must be new or empty.** The commands refuse anything else, and refuse any row or filing dated November 1, 2026 or later before reading its body.
- **Read** `summary.md` first. Then fill the last three columns of `sample.tsv` by hand: it holds 50 offers in an order set by hashes. The memo's second test fails 24C if expiration, price and proration can't be read for 90% of them.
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
- **Exchange holidays** are not in the calendar. Weekday counts can be a day or two long.
- **Listed business development companies** are shown but not counted.
- **A second offer that opens before the first ends** is unresolved, since it may be a restatement.

## Rerun a case

```bash
nix develop .#mmingest -c bash -c 'cd ingest/ocaml && dune exec ./tender_filings/tender_test.exe -- results deduplication'
nix develop .#mmpods -c bash -c 'cd pods/ocaml && dune exec ./tender_payoff/tender_payoff_test.exe -- ledger adverse'
```

An unknown name lists the cases. `gentender DIR SEED ISSUERS` in the same directory writes an invented corpus with its answers in `truth.tsv`. The code is in [`tender_filings`](../../ingest/ocaml/tender_filings/dune) and [`tender_payoff`](../../pods/ocaml/tender_payoff/dune).
