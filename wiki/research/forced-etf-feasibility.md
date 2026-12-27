# Forced ETF trades: feasibility harness (27A, 27B, 28C)

**The machinery for [24H](wave24/24h-forced-rebalancing.md)'s first test is built, and it changes that test.** The memo's plan to divide each holding by the fund's median misses purchases made to replace capped names. The harness repairs this from the published cap alone. Everything here is synthetic: no real filing, price or return was read, and nothing is evidence about a market. Data come from the [N-PORT ledger](../systems/nport-ledger.md).

## What we learned

- **The plain median hides half the trade.** When a capped fund cuts its largest names, it spreads the money over all the others. Every other holding grows by one factor, so the median takes that growth for new investors. On synthetic funds it found none of 9,635 purchases and overstated sales by 23%.
- **The cap itself fixes it.** If cut names end at the cap `c`, that factor is `1 + c × Σ(1/r − 1)`, where `r` is each cut name's ratio to the median. No price is needed. It is exact on 500 random funds and recovers 98% of purchases at the right size. Daily share counts do the same and work for any rule.
- **So the memo's kill needs the rule book or share counts.** Without either, a failed count is reported as insufficient evidence, because purchases may be hidden.
- **The memo's pass is weak at the top.** Its rule can pass on a few very large trades, where the square-root impact formula is least believable. The harness says how many effective observations a pass rests on.
- **Quarterly reports cannot show timing.** Public history is one report a fiscal quarter. Trading over one or five sessions leaves the same reports, and a trade undone before quarter end leaves none.
- **A fixed list of cut-offs can reject too much.** The first version tried twelve sizes. It called impossible a design that passes at 48% of a day's volume, between its 37% and 50%. Every observed size is now tried.
- **Direction needs prices.** Without weights, a decision can know which holdings may trade, not which way. In the synthetic market, applying the cap to the newest public report caught 38% of trades with that report's old values and 99% with current ones. A later gate therefore needs price access or daily fund files, under its own registration.

## Two kinds of fact that never mix

| | Announced rule | Difference between reports |
|---|---|---|
| Type | `Forced_rules.notice` | `Forced_measure.difference` |
| Known from | The announcement | The clock of the whole measurement, months after the trade |
| Allowed use | Decisions | Counting afterwards. A past difference may inform a later decision through `Forced_decision.admit` |

[`forced_test`](../../subprojects/forced-etf/forced_test.ml) makes the lookahead attempts on purpose. Using the measured trade to pick names before it is refused, even one second early. Evidence slipped into an earlier decision changes nothing. Rewriting every later report, amendment and rule leaves the candidates identical. Six programs that pass one type for the other, or move a date, must fail to compile, beside an honest one that must compile.

## The memo's fixture

| Planted | Read |
|---|---|
| A 22% holding cut to a 10% cap while 30% new money arrives | The sale and all eleven purchases, exact |
| A quarter of redemptions only | No trade |
| An unlisted 3-for-1 split | Left out and counted. With a dated split file it needs no suspicion |
| A fund that closes | Counted as unmeasured, not dropped |

A split is suspected when at least half the holders show one simple ratio. With a single holder a real halving looks the same, so both are left out and counted. A name replaced by another with the same balance is treated as a changed identifier.

## Stress tests

Sales and purchases of at least 2% of a position, from 40 synthetic funds over three years. Size is measured over true.

| Market | Sales found, size | Purchases found, size |
|---|---|---|
| 5% cap, stated in the notice | 1,176 of 1,178, 1.00 | 9,451 of 9,635, 1.00 |
| Same trades, no cap stated | 1,176 of 1,178, 1.23 | 0 of 9,635 |
| Same, with daily share counts | 1,176 of 1,178, 1.00 | 9,635 of 9,635, 1.00 |
| Values move 15% between reference date and trade | 1,407 of 1,414, 1.00 | 12,715 of 12,863, 1.00 |
| Equal weights | 7,867 of 8,081, 1.13 | 8,527 of 9,562, 0.90 |
| Top 40 by size, buffer to 50 | 967 of 5,496, 1.00 | 986 of 1,509, 1.00 |

With a buffer the misses are small trades spread over the whole fund. These runs are marked as able to hide trades, and so cannot end in a kill.

**Front-running.** If others trade a share `f` of the order early, only `1 − f` of it reaches the close. A trade of 37% of daily volume that needs 22% (100 effective observations, all impact captured) can lose at most 41% this way. At half capture it already falls short.

## Counting

Trades are added per issuer and date over all funds, so two funds trading against each other cancel. A share count from before a split is carried through it. One over 400 days old counts as unknown. Impact, cost, turnover and clustering numbers are the [Wave 24 assumptions](wave24/index.md#shared-arithmetic), unchanged and provisional. The table of required sizes there is reproduced. Two counts of independent events are given: one shock per lead fund, and one shock per set of funds linked by shared names.

| Outcome | When |
|---|---|
| Impossible under favourable assumptions | No observed trade size passes as the cut-off in both of the last two complete years, on the memo's rule or on mean impact, with nearly everything measured |
| Insufficient evidence | Either required year has no scheduled events, a coverage check exceeds 10% (provisional), or the two rules disagree |
| Passes this gate only | Earns the next gate. It shows no profit, direction or fill |

Cut-offs between two observed sizes keep the same trades, so trying the observed ones covers them all. The verdict is about size cut-offs only. It does not say that no other way of choosing trades could work. The twelve sizes in `gate.json` are for reading, and no threshold changed.

Synthetic funds owning 2% of each issuer pass, those owning 0.02% are impossible, and the same without a stated cap are insufficient. In the passing market 160 fund-dates a year gave about 2,600 issuer-dates, worth 364 effective observations by lead fund and 161 by linked funds. Overlapping funds can halve the count.

## Calendar coverage

`gate` uses the two latest consecutive years whose reports had time to become public by `--at`. It checks unmeasured fund-events, fund-events with potentially hidden purchases and unsized issuer-dates separately in each year before either verdict. It can only check events in the supplied notices. The [28C synthetic comparison](../../audit/context/2026-12-27-28c-calendar-results.md) shows how the remaining funds can pass even with six entire histories missing.

`calendar` needs only the dated roster, notices and optional fund events. Supply an independently selected list of active series as of Eastern midnight starting `--from`. Each series with a row by then stays in every year's denominator, including subsequent closures and mergers. Verify earlier exits and reconcile renamed series upstream. The report counts distinct funds, fund-events, dates and the busiest date's event count. Annual rows cover only the requested interval.

- **Final schedule:** versions in force at `--at` for the roster. This can include stale notices or information received after the trade.
- **Advance schedule:** versions in force at the start of the entry weekday. Exclude decisions before roster selection, ambiguous fund records and closures or absorptions known then and effective by the trade. A reschedule can yield two decisions. Match on series, event and trade date; `final_only` can reflect exclusions as well as late publication.
- **Weight evidence:** add `weights_source` to the notice TSV. Use `?` until the weights are received, then supply a new version with the citation and actual `known_at`. Replace the citation with `?` on withdrawal. `one_session_with_dated_weights` also requires one explicit session, a stated method and a completed reference day by entry. The tool counts citations; it cannot verify their contents, prove direction or establish execution in the closing auction.

`prospects` uses the same decision clock but also needs public holdings. Retrospective measurement allows notices through the start of trade day. Keep these counts separate.

## Desktop commands

```bash
nix build .#mmingest
./result/bin/mmforced stress                          # the table above, 5 s
./result/bin/mmforced market /tmp/forced              # a synthetic market to try the rest on
D=/tmp/forced; SIDE="--ledger $D/ledger --rules $D/rules.tsv --securities $D/securities.tsv \
  --shares-out $D/shares_out.tsv --funds $D/funds.tsv --synthetic"
./result/bin/mmforced gate $SIDE --at 2026-06-30 --out /tmp/forced-gate
./result/bin/mmforced calendar --funds "$D/funds.tsv" --rules "$D/rules.tsv" \
  --from 2024-01-01 --until 2025-12-31 --at 2026-06-30 --lead 1 --synthetic
./result/bin/mmforced prospects $SIDE --from 2025-01-01 --until 2025-12-31 --out /tmp/prospects.tsv
```

For real files, build the [ledger](../systems/nport-ledger.md#desktop-commands) from the archives for 2022 Q4 to 2026 Q3, drop `--synthetic`, and add `--actions`, `--fund-events` and `--flows` where they exist. Formats are in [`nport_refs.mli`](../../services/filings/nport/nport_refs.mli) and [`forced_rules.mli`](../../subprojects/forced-etf/forced_rules.mli). On 26 synthetic archives with 4.4 million rows and 100 scheduled funds, `gate` took 21 s and 220 MiB. Its memory follows the trades found.

**What a real run still lacks:** a dated rule calendar, a list of exchange-traded funds, shares outstanding by security, and splits. See the [28C sampling proposal and access limits](wave28.md#28c--can-scheduled-etf-shares-be-compared-with-historical-volume).

## Questions for the external research team

Primary sources with effective dates. No prices.

1. For the 30 largest rules-based thematic ETFs since 2022, closed ones included: cap, buffer, reference date, announcement date, effective date, and whether trades must finish in one closing auction. Which rules changed, and when was each change announced?
2. How long before the effective date are index changes public without a licence?
3. Which of these funds publish daily holdings or share counts, with an archive?
4. Which free source gives splits and identifier changes with announcement dates?

## Limits

- The cap identity assumes cut names end at the cap and the rest are bought pro rata. Sector caps, tiered caps and partial replication break it.
- Reports with several readings or contradictory dates are left out and counted.
- Two rebalances between two reports cannot be separated. Funds that rebalance monthly are left out and counted.
- A spin-off that is not in the split file looks like a purchase by every holder.
- Session dates are weekdays. There is no holiday calendar.
- `prospects` lists every holding that may trade, at 0 to 20% of the position. Its counts are upper bounds, its low size is always 0, and many highs exceed a day's volume, where the impact formula is a guess.
