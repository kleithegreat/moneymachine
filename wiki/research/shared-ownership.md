# Shared ETF ownership and creation pressure (27C)

**As a strategy, 24F adds nothing beyond 24H and F3 that is worth its own test. As a measurement, it adds one thing: how many ETF baskets are really different.** Everything here is arithmetic or synthetic. No real holding, price, return or flow was read. [24F memo](wave24/24f-etf-creation-pressure.md) · [24H memo](wave24/24h-forced-rebalancing.md) · [N-PORT ledger](../../services/filings/nport/nport_ledger.mli)

## Does it add anything?

**Beyond 24H, as a trade: no.** Both ideas push the same stocks through the same funds.

| | 24F, a flow | 24H, a scheduled rebalance |
|---|---|---|
| What moves | About 2% of every position | A chosen part of a few positions, 20% in the memo |
| Ownership needed, all impact captured, 400 observations | 7.9% of the issuer | A tenth of that for a trade ten times larger |
| When it is known | After the close, when the pressure is over | Weeks before |
| What is left to trade | A fade against public price reversal | Entry before, exit into the forced trade |

At 7.9% ownership, a scheduled trade of only **2.2% of the position** already reaches 24H's 22% of a day's volume. So a stock that suits 24F also suits 24H unless every fund that owns it trades less than that on its dates. What is left over is stocks concentrated in funds with no real scheduled trade, such as plain sector funds. `--against` counts them on real files.

**Beyond F3: no.** F3 needs one day's flow into 15 leveraged funds. The ledger holds quarter-end share balances of common stock, published about two months later. It has no daily flow, and leveraged funds hold much of their exposure in swaps, which it leaves out.

**What it does add.** The ledger shows how alike two funds' holdings are, which 24H's own keys miss. Two providers with near-copies of one theme look like two events and are one. The tool gives that as a number of independent baskets. Use it to check 24H's event count, not as a signal.

**What would change this answer.** A real count of at least 100 issuers with 8% in one family's narrow funds, **and** many of them outside 24H's list. Then the question becomes whether a fade beats the stock's own reversal, which needs returns and its own registration.

## What the tool measures

- **Ownership.** For each issuer, the largest share of one security held by a single family's thematic and sector funds. Broad funds are left out, as in the memo.
- **Two ends.** The low end uses only what is known. The high end gives that family every share held by funds of unknown family or kind, by funds with old, conflicting, contradictorily dated or merged-away reports, and counts every security without an issuer or share count as one more issuer.
- **Conflicting reports.** When two versions of one report disagree and nothing orders them, the high end takes the larger balance of each stock. The low end counts neither. A fund is closed only if every version says so.
- **The gate.** 100 issuers at 8% is provisional. It is *not reached* only when the high end is below 100, no fund has unreadable rows, and the ledger placed every public filing under a fund and date. Otherwise it is *reached* or *open*.
- **Independent baskets.** `n² / Σ cos²` over all pairs of funds, comparing the fraction of each stock they hold. No price is needed. It is `n` when no two share a stock and 1 when all are copies.
- **Pressure.** The ownership at which a 2% flow pays 30 bp, and at which it clears 3.41 standard errors. These reproduce 24F's 12.9%, 7.9%, 51.6% and 31.7%.

| Dated change | Handling |
|---|---|
| Split after a report or a share count | Both are carried to the date of the question |
| New identifier | Followed. If two records disagree, the holding is unresolved |
| Closed fund, or a final report | Holds nothing |
| Renamed fund | Counted once, under the newest report |
| Fund merged into another | Raises only the high end until the successor reports |
| Report over 190 days old, or a share count over 400 | Raises only the high end, or unresolved. Both are reporting choices |
| Amendment, label or count published later | Not used before its own date |

## Synthetic results

On an invented market of 24 narrow funds from 8 families, the tool recovers planted ownership exactly at five levels. Forty issuers held at 10% fail the gate and 120 reach it. Its 24 baskets are worth 9.8 independent ones, because funds of one family hold much the same stocks. Adding later amendments, splits, closures, labels and counts leaves every earlier answer unchanged.

**On 24H's own invented market** (40 narrow funds, 686 issuers, every fund with scheduled trades), read on two dates:

| Public by | Issuers at 8% | At 7.9% | Of those, also a 24H stock at 22% of volume | Only here |
|---|---:|---:|---:|---:|
| 2024-09-10 | 32 | 33 | 33 | 0 |
| 2025-09-10 | 58 | 61 | 61 | 0 |

The answer is the same against 24H's measured past trades and against its advance estimates. It follows from the arithmetic above, since every fund there trades on a schedule. **The real count that matters is "only here"**, which needs funds without one. The 40 baskets are worth 33 independent ones, because this market picks each fund's stocks at random. Real themes overlap more, by an amount nobody here has measured.

**Resources.** 1,100 funds and 4,000 stocks over three quarters, 1.56 million holding rows: 2.3 seconds and 65 MiB for one date. Memory follows one date's narrow funds, not history.

## Commands

```bash
nix build .#mmingest
./result/bin/mmsharedetf report --ledger "$LEDGER" --refs "$REFS" \
  --at 2024-09-10 --at 2025-09-10 [--against EVENTS-24H.tsv]
./result/bin/mmsharedetf events --ledger "$LEDGER" --refs "$REFS" --at 2024-09-10 \
  --flow-days DAYS.tsv --out flows.tsv --level 0.08
./result/bin/mmsharedetf world /tmp/shared-world      # an invented ledger to try it on
```

A share count older than 400 days is unknown unless `--count-age DAYS` says otherwise. The invented market has one count from 2021, so the table above used `--count-age 2000`.

`REFS` holds the ledger's `funds.tsv`, `securities.tsv` and `shares_out.tsv`, and `actions.tsv` and `fund_events.tsv` if there are any. Build the ledger with `--series` limited to exchange-traded funds, closed ones included. Otherwise every mutual fund missing from `funds.tsv` raises the high end and the gate stays open.

`events` writes rows for an **assumed** schedule of flow days, so each is marked synthetic even on real holdings. No file says when money moved.

On the desktop, expect a few seconds and under 200 MiB for each date once the ledger exists. That is extrapolated from the synthetic run.

## Waiting for outside answers

1. Is there a dated, free list of US exchange-traded funds with sponsor and type, closed funds included? Without it, families are unknown and the gate stays open.
2. Which free source gives shares outstanding by security with a publication date? The cover page of a 10-Q or 10-K counts share classes, not CUSIPs.
3. Do thematic funds report holdings under a CUSIP in nearly every row, including foreign stocks and depositary receipts?

## Limits

- Ownership two months old misses recent purchases and share issues.
- The flow and turnover figures are Wave 24's assumptions. One turnover is used for every stock, though thin stocks trade less.
- One family's funds are assumed to receive money on the same day. That favours 24F.
- An issuer with several share classes counts by its most concentrated class.
