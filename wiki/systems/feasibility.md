# Feasibility and power across the Wave 24 families

One tool reads a list of events and says how many of them are independent, whether any could pay for itself, and what a study could detect. It covers preferred siblings (24B), closed-end fund tenders (24C), dividend plans (24D), ETF creation pressure (24F) and forced ETF rebalancing (24H). **Every number on this page is synthetic. None is evidence about a market.** Code: [`pods/ocaml/feasibility`](../../pods/ocaml/feasibility/dune). [Wave 24 arithmetic](../research/wave24/index.md#shared-arithmetic)

## Three verdicts

| Verdict | When | What it does not say |
|---|---|---|
| **Impossible under favorable assumptions** | With every assumption and range at its best end and all events independent, no event in the file pays its own cost, or confirmation needs more events than somebody has shown can exist | Nothing about events outside the file, or about assumptions wider than the printed ones |
| **Insufficient evidence** | Everything else, always with reasons. A design that looks fine lands here too, because no outcome has been measured | Not a pass |
| **Empirically rejected** | A real measurement missed a gate that was frozen on an earlier date | |

Synthetic input cannot give the third. `Fz_evidence.admit` is the only way to build a rejection, and one synthetic row in the events or the evidence is enough for it to refuse. It also needs a named registration, a hashed source, dates in order, and a measurement that misses the gate with every unresolved unit counted in the idea's favour. **The program cannot tell an honest label from a false one.**

Too few events is never "impossible". A file is a sample, and more events may exist, so that result needs a `max_events` row in the assumptions file.

## What is kept separate

Each family has its own section, assumptions, baseline and provisional gate in [`fz_profile.ml`](../../pods/ocaml/feasibility/fz_profile.ml). There is no shared pass mark, no ranking and no combined score. None of the gates is registered.

| Family | Payoff | Volatility, bp a day | Provisional gate |
|---|---|---|---|
| 24B | Stated ceiling | 30–60 | 105 issuers |
| 24C | Stated ceiling times accepted share | 45–90 | 200 offers |
| 24D | Impact of the forced purchase | 100–150 | A third of a day's volume |
| 24F | Impact of the flow | 150–250 | 100 issuers with 8% in one family |
| 24H | Impact of the rebalance | 150–250 | 100 effective observations at 22% of volume |

The volatility ranges are mine, placed around each memo's single assumed number. Impact is `Y s √(Q/V)` with `Y = 1`, and between half and all of it is captured, as in Wave 24.

An event earns `fill × gross − cost`. The cost falls on the whole position, because shares a tender returns were still bought and sold.

## Dependence

Two events get a correlation that adds one weight for each key they share. The weights are Run 3's unverified ones: 0.18 issuer, 0.05 shared shock, 0.01 day, 0.04 sector and day, 0.003 week. The tool computes the exact variance under that rule, so uneven groups count in full; on a balanced layout it equals Run 3's formula. The adverse case doubles the weights and adds 0.05 for a shared sponsor. An unknown key is its own group in the best case and one shared group in the others.

The report also shows, for each key, how many observations the file is worth **if events that share it were a single one**. That needs no weights. Sponsor and date are often the harsh ones.

Simulated on an invented file of 300 events over ten dates, 20,000 draws. A test should pass 1.7% of the time with no effect:

| True dependence | Test assumes independence | Test assumes planning weights | Test assumes adverse weights |
|---|---:|---:|---:|
| None | 1.8% | 0.1% | 0.0% |
| Planning | **7.8%** | 1.7% | 0.0% |
| Adverse | **18.8%** | **9.2%** | 1.6% |

So the planning weights are not a safe default. If they are half the truth, false alarms rise about fivefold.

## On Wave 27's invented outputs

Each worker planted its own numbers, so these rows check the machinery and show which assumption decides. They say nothing about which idea is better.

| File | Rows | Verdict | Effective observations, planning weights | Power: favourable | One shock a day | All adverse |
|---|---:|---|---:|---:|---:|---:|
| 24B control: wide, closing, liquid | 282 | Insufficient evidence | 117 of 271 used | 100% | 100% | 0% |
| 24B ex-dates, permanent gaps, small gaps, illiquid | 120–348 each | **Impossible** four times | – | – | – | – |
| 24C payoff model | 240 | Insufficient evidence | 77 of 91 used | 100% | 100% | 0% |
| 24C filing counter | 408 | Insufficient evidence: no payoff known | – | – | – | – |
| 24D plan set | 785 | Insufficient evidence | 253 of 785 used | 100% | 98% | 0% |
| 24F on 24H's market | 8,918 | Insufficient evidence | 303 of 2,153 used | 100% | **47%** | 0% |
| 24H advance estimates | 13,479 | Insufficient evidence | 660 of 4,436 used | 100% | 100% | 0% |
| 24H measured holdings | 8,898 | Insufficient evidence: **none public before the trade** | – | – | – | – |

A high power here only means that the planted payoffs are large. Every family with a priced event runs from 100% to 0% between favourable and adverse assumptions, so **no family's feasibility is settled by its event count.** In 24D, 24F and 24H the size of the trade decides. In 24C it is the accepted share.


- **24H.** Measured holdings were all published after the trade, so none of the 8,898 rows may be traded, and the tool leaves them all out. In the advance estimates the low end of every trade size is zero, because the direction is not known, and that alone takes power from 100% to 0%. Three quarters of those rows could exceed a full day's volume, where the square-root form is a guess.
- **24D.** Trade sizes run from 0.2% to 75% of a day's volume for one and the same fund. That range alone takes power from 100% to 0%, so participation and turnover are what to measure, not more plans.
- **24F.** The rows assume 13 weekly flow days. With one shared shock a day, thirteen days give 47% power even with everything else favourable.
- **24C.** The filing counter finds events but no payoff, so it cannot say more than how many there are. In the payoff model, the whole adverse case fails while each assumption alone leaves at least 90%. It takes several bad assumptions together, with the accepted share the worst of them.
- **24B.** Six universes of 120 issuers all pass the 105 screen. Four cannot pay their cost and one has no pair at all.

## Reading the power rows

- **Everything favourable, independent.** Used only for the "impossible" verdict.
- **Favourable, planning dependence.** The best a study could hope for.
- **One shock a day.** Everything favourable, but events of one day count once. It needs no weights.
- **Everything adverse.** Low ends, high costs, unknowns resolved against the idea, no choice of events.

The favourable rows keep the best-paying set of events, chosen with hindsight. The last block moves one assumption at a time to its bad end, which shows what is worth measuring first. **Payoffs are ceilings,** so high power means a study could be run. It does not mean that it would find anything, or anything beyond the family's baseline.

## Commands

```bash
nix build .#mmpods
./result/bin/feasibility format                       # header rows of the three files
./result/bin/feasibility fixtures /tmp/fz             # invented event files
./result/bin/feasibility report --events EVENTS.tsv [--events MORE.tsv] \
  [--assume ASSUMPTIONS.tsv] [--evidence EVIDENCE.tsv] [--json OUT.json]
./result/bin/feasibility calibrate --events EVENTS.tsv
```

The program opens only the files named and refuses to overwrite one. On a four-core cloud machine, 13,479 rows took 1 second and 38 MiB, and 107,832 rows 7 seconds and 250 MiB. Expect the same or better on the desktop.

## Event file

Tab-separated with a fixed header, one **economic** event per line after deduplication. `?` means unknown; blanks are refused. No price, return or measured volatility has a column.

| Column | Meaning |
|---|---|
| `event_id`, `hypothesis` | Unique id. One of 24B, 24C, 24D, 24F, 24H |
| `issuer_key` | The company or fund traded, one key for all its securities |
| `family_key` | Who decides or runs the event: sponsor, plan agent, index provider |
| `sector`, `batch_key` | Sector. The one shock that several events share |
| `known_at` | When the terms were public. A bare date is usable the next day; a UTC time must fall before 13:30 on the entry date |
| `entry_date`, `event_date`, `hold_sessions` | First session held, day of the forced trade or payment, sessions held |
| `size_over_volume_low`, `_high` | Forced trade over one normal day's volume, as a fraction |
| `ceiling_bp_low`, `_high` | Most the event could pay before costs, for payoffs that are not price impact. It wins over size when both are given |
| `fill_low`, `_high` | Share of the position that executes or is accepted, 0 to 1 |
| `cost_bp_low`, `_high` | Round trip, all legs, whole hold |
| `executable` | Whether a US retail account could trade it: yes, no or ? |
| `synthetic` | yes or no. One family cannot mix them |

Dates from 2026-11-01 to 2027-01-30 are refused, as are repeated ids and reversed ranges.

## Limits

- Noise is Gaussian with an assumed volatility. Fat tails, and volatility that rises on event days, would lower power.
- Correlation is constant within a key. A market-wide shock across weeks has no term.
- The square-root impact form is recalled, not checked, and the report flags trades above a full day's volume. It says nothing about who trades early.
- The effective counts depend on the keys a worker writes. Two issuers that are one company under two keys count twice.
- A price-blind file cannot show the size of a retail order against dollar volume.
