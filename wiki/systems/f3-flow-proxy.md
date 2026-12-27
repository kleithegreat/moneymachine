# Does premium-signed ETF turnover measure creations?

F3's structural score needs the money that enters or leaves each fund late in the day. Nobody publishes that, so [Phase 2 §1.3](../../audit/context/2026-12-15-astra-run1-phase2-f3.md) counts every ETF trade above the fund's indicative value as a creation and every trade below it as a redemption. [Any robust F3 disagreement rests on this proxy](f3-selectors.md#without-flows-f3-is-almost-the-naive-rule). This page tests it on whole days (assignment 26H, corrected after the [desktop review](../../audit/context/2026-12-26-wave26-desktop.md#55--synthetic-controls-and-flows)). **Every number comes from invented funds. None is evidence about a market.**

## Result

- **A daily result decides nothing about F3 by itself.** F3 uses the flow from 15:25 to 15:45, whose true value no daily count shows. A late proxy that removes 96% of the error can sit inside a day that [gets rejected](#why-a-daily-verdict-does-not-reach-f3), and a useless one inside a day that survives.
- **At face value the daily proxy is usually worse than assuming no flow at all.** That happens in 6 of the 10 fault-free worlds below, and it breaks about even in 2 more. The cause is size, not direction: two-way trading adds large signed amounts that no creation follows.
- **A good sign is not enough.** With 15% two-way turnover and 2% net buying a day, the sign is right on 90% of days, and the proxy still removes only 4% of the squared error.
- **It moves the book often and seldom to the right one.** In the worlds where creations have nothing to do with turnover, 87% to 90% of books differ from the naive one, and 2% to 3% of those are the book the true flow gives. 64% to 69% of them left a naive book that was already right.
- **Three funds over 120 sessions are enough to reject the daily proxy** when it fails this way, and a daily proxy that works is not rejected.

## What the comparison measures

[`F3_flow`](../../subprojects/leveraged-etf/flow/f3_flow.mli) reads one row per fund and session: published shares outstanding, publication date, split, distribution, NAV, the NAV the proxy started from, the stock's return, ETF volume and the proxy's signed volume. Everything is a share of the fund's size before the session.

| Measure | Meaning |
|---|---|
| **Sign** | Mean of the accuracy on creation days and on redemption days. Always answering "creation" scores 50% |
| **Size** | Median proxy over median true flow, and shares created per signed share |
| **Face value** | Share of the true flow's squared size that the proxy removes. **Below zero, assuming no flow is better** |
| **Beyond the baseline** | Extra squared error removed by a rescaled proxy, after a constant, the naive `L(L-1)r`, the fund's own return and the previous change |
| **Within 1%** | Days when the error stays inside F3's registered 1% flow box |
| **Executable disagreement** | Books of [`F3_select`](f3-selectors.md#executable-disagreement) under the naive score, the proxy and the true late flow. Synthetic only, since the last is never published |

Sessions are cut in half by date. The date lag, the scale and the regressions come from the first half and are judged on the second. Bounds are one-sided 95%, clustered by week. A count may be dated the day of the orders or the day after, and the first half chooses. Creations that arrive later are shown but don't help, because F3 resets on the same day's flow.

**A faulty file is held, not repaired:** a split that the NAV shows and the file doesn't declare, a proxy measured from another day's NAV, a repeated NAV, a changed leverage. A missing count is a gap. A revised count replaces the earlier one and is reported. Dates inside the protected window refuse the whole file.

## Synthetic worlds

[`F3_flow_sim`](../../subprojects/leveraged-etf/flow/f3_flow_sim.mli) plants investors, market makers and authorized participants separately. Trades print at the bid and the offer, and the registered [`F3_reset.ap_proxy`](../../subprojects/leveraged-etf/f3_reset.ml) signs them. The proxy never sees a creation (tested). 15 funds, 250 sessions, one seed; the last 125 sessions are judged.

| World | Sign | Face value | Beyond baseline | Verdict |
|---|---:|---:|---:|---|
| All turnover is net buying, created the same day | 100% | +96% | 96% | Survives |
| The same until 15:25, then noise | 80% | +47% | 60% | Survives |
| 15% two-way turnover, premium follows net buying | 90% | +4% | 81% | Inconclusive |
| The same, counts dated a day later | 90% | +1% | 80% | Inconclusive |
| The same, a fifth of the backlog created each day | 74% | −1,967% | 36% | Reject at face value |
| The same, three quarters of net buying never created | 65% | −602% | 14% | Reject at face value |
| Premium is an old quote, creations chase returns | 85% | −98% | 4% | Reject at face value |
| Premium follows net buying, creations unrelated | 49% | −333% | 0% | Reject |
| Market making only, creations unrelated | 51% | −221% | 0% | Reject |
| The same, both persisting from day to day | 51% | −1,892% | 0% | Reject |
| Proxy started from the NAV of two closes ago | 49% | −18,526% | 0% | Held. Measured with the checks off |
| Splits missing from the file | 86% | +1% | 1% | Held. Measured with the checks off |

Three of these are traps that a plain correlation would miss:

- **Chasing.** The sign is right 85% of the time, but only because both follow the stock. Beyond returns the proxy adds 4%.
- **Old NAV.** A day-old NAV puts every trade on one side. It also gives the only robust disagreements in the table: 17 of 250 sessions, of which one matched the true book. [`F3_pit`](f3-selectors.md#path-of-one-decision) refuses a file it can see is old, so this needs an issuer that misdates one.
- **Noise after 15:25.** The daily test passes and the late proxy is worse than nothing. See [below](#why-a-daily-verdict-does-not-reach-f3).

### Turnover against net buying

The world where the premium does follow net buying and all of it is created the same day:

| Net buying a day | Two-way turnover | Sign | Face value | Books the proxy moves | of these, to the true book |
|---:|---:|---:|---:|---:|---:|
| 0.5% | 2% | 95% | +47% | 40% | 60% |
| 0.5% | 5% | 91% | −43% | 55% | 31% |
| 0.5% | 15% | 84% | −873% | 81% | 11% |
| 1% | 5% | 94% | +48% | 74% | 48% |
| 1% | 15% | 87% | −240% | 83% | 24% |
| 1% | 40% | 82% | −2,165% | 94% | 7% |
| 2% | 15% | 90% | +4% | 91% | 39% |
| 2% | 40% | 83% | −521% | 94% | 17% |

Even in this friendly world the proxy stops helping once two-way turnover is roughly eight times a typical day's net buying. Real ratios are unknown here. For scale, the Investment Company Institute puts 81% of 2024 ETF activity in the secondary market and 19% in creations and redemptions ([research paper, September 2025](https://www.ici.org/system/files/2025-09/per31-07.pdf)). That covers all ETFs, not leveraged ones.

## Why a daily verdict does not reach F3

Three invented files of five funds and 120 sessions, from the desktop's review. Creations from 15:25 to 15:45 are `L`, 1% of the fund in standard deviation. The late proxy is `P`, which is `L` plus 0.2% noise. The day's creations are `L` plus an independent 1%. Every column except signed volume is identical.

| Signed turnover in the rest of the day | Late error removed | Daily face value | Daily verdict |
|---|---:|---:|---|
| None | 96% | +48% | Survives |
| Independent noise, 15% standard deviation | 96% | −11,205% | Reject |
| `P` reversed, plus 3% noise | 96% | −450% | Reject |

The late window is the same, and equally good, in all three. The first file survives and the other two are rejected. The opposite also happens: in the "until 15:25, then noise" world above, the daily test passes in 100 of 100 studies, while the late proxy carries four times the squared error of assuming nothing.

**The missing assumption.** The daily error is the late error plus the error of the rest of the day, and the two can hide or cancel each other. To stop F3 on a daily rejection, someone must also assume that **relative to the true flow, the proxy's squared error from 15:25 to 15:45 is at least as large as over the whole day.** To rely on a survival, assume at most as large. A daily count tests neither directly. That would take the time of real creation orders, which no source found publishes.

## The cheapest real test of the daily proxy

**Compare daily share counts of three leveraged funds with the proxy over at least 120 sessions that all end before 2026-11-01. NOT RUN and not authorized.** It needs your approval, because it reads historical ETF trades and stock quotes. It costs $0 and doesn't use up any F3 test date, since F3 can only be judged from 2027-02-01.

**I no longer recommend running it to decide F3.** Without the assumption above, no outcome stops F3 or clears it. If you accept that assumption, write it down before any trade is read.

| Input | Source | State |
|---|---|---|
| Daily shares outstanding, NAV, splits | For F3's own 15 funds: **no free history found.** Both issuers [keep no archive](../../audit/context/2026-12-15-f3-hours0-6-reconciliation.md). ProShares offers [Historical NAVs and Split History](https://proshares.com/resources/data-downloads) for its own leveraged funds | Its page doesn't list the columns. I recall that the file includes shares outstanding; **check first** |
| ETF trades, stock or index-fund quotes, 09:30 to 16:00 | Alpaca delayed SIP history | Rights and [timestamp questions](ibit-sip-evidence.md) are open. Millisecond doubts hardly matter here |
| Distributions | The fund sponsor | Free |

**Don't download the current ProShares file.** It would hold rows from inside the protected window. Use a copy archived before 2026-11-01 if one exists, or wait for the release.

**Procedure:**

1. Before any trade is read, record the three funds, the dates, the file hashes and the commit. Choose the funds by a rule that ignores the result, for example the three single-stock or index funds with the highest dollar volume in the quarter before.
2. Build the table that `f3-flow format` describes. The reader for real trades doesn't exist yet. `F3_observe` already defines how repeats, corrections and cancellations are treated.
3. Run `f3-flow compare` once.

**Provisional rejection rule,** on the judged half, for your approval before use:

| Outcome | Rule | What it would mean |
|---|---|---|
| **Reject the daily proxy** | Upper bound at face value below 0, and upper bound beyond the baseline below 10% | Over whole days, turnover says nothing useful about creations. **F3 stays open.** Only with the assumption above does it lose its source of robust disagreement and become [almost the naive rule](f3-selectors.md#without-flows-f3-is-almost-the-naive-rule) |
| **Reject the daily proxy at face value** | Only the first | Over whole days the proxy is wrong in size. The late window stays open here too. A rescaled proxy would need its own registration |
| **Survives the daily test** | Lower bounds: face value above 0, sign above 50%, beyond the baseline above 0 | Whole-day turnover tracks creations. **It confirms neither F3 nor the late flow** |
| **Inconclusive** | Anything else, or fewer than 10 judged weeks or 20 days of either kind | Nothing. No second try on the same dates |

The 10% line, the 10 weeks and the 20 days are my proposals. A proxy that removes less than 10% of the squared error shrinks the typical error by about 5%.

**Error rates of this rule,** 100 synthetic studies a cell:

| World | 3 funds × 120 | 5 × 120 | 5 × 250 | 15 × 120 |
|---|---:|---:|---:|---:|
| Creations unrelated (three worlds): any rejection | 100% | 100% | 100% | 100% |
| Slow or partly netted creation: any rejection | 100% | 100% | 100% | 100% |
| Creations chase returns: any rejection | 1% | 37% | 59% | 100% |
| Creations chase returns: **survives** | 20% | 0% | 0% | 0% |
| One-way turnover: any rejection | 0% | 0% | 0% | 0% |
| Two-way, right sign, no gain at face value: any rejection | 3% | 3% | 1% | 6% |

Three funds are enough unless flows chase returns. Five remove that false pass, so **take five if the data allows.**

**A result on ProShares funds is evidence about the method, not about F3's funds.** A rejection there would not carry over to other funds by itself. For F3's own funds the first possible test ends in late July 2027: 120 sessions of captured files from 2027-02-01.

**A cheaper first look, which cannot reject:** N-PORT reports carry each fund's monthly sales and redemptions. Set beside monthly share volume, they place F3's 15 funds on the turnover table above. This needs no price, but reading volume is [still your decision](w25-handoff.md#decisions-ranked-by-consequence) (18).

## Commands

```bash
nix build --no-link .#checks.x86_64-linux.pod-experiments  # all checks, including these
nix build .#mmpods
./result/bin/f3-flow report                                # the world tables, about 1 s
./result/bin/f3-flow late                                  # one late window, three daily verdicts
./result/bin/f3-flow sweep                                 # turnover against net buying, about 1 s
./result/bin/f3-flow power --studies 100                   # error rates, about 50 s on four cores
./result/bin/f3-flow format                                # columns of the input table
./result/bin/f3-flow example "partly netted" 1 250 > /tmp/example.tsv
./result/bin/f3-flow compare /tmp/example.tsv --json /tmp/example.json
```

`compare` exits 0 with a verdict, 3 when the file has faults, 1 when it can't be read and 2 on bad arguments or an existing report. Peak memory was about 50 MB.

## Limits

- **The worlds are mine.** Net buying, turnover, spreads and premium noise are round numbers. They show how the proxy can fail and how the test behaves, not how often either happens.
- Net buying is independent from day to day. Only premiums and unrelated creations persist, in one world.
- The baseline has four terms. A stronger one would lower the proxy's gain, never raise the face-value result.
- The 15:25 to 15:45 flow is unobservable from any public count, so no daily result, good or bad, [carries over](#why-a-daily-verdict-does-not-reach-f3) without an assumption.
- The book tables compare the proxy with the true late flow of each invented world. They describe those worlds only.
- The naive and true books use synthetic fund sizes, two pairs and `Opposing_signs`, [one of several open conventions](f3-selectors.md#conventions-left-open).
- Published evidence on how fast real creations follow trading was not reviewed beyond the one industry figure above.
