# 24D · Dividend reinvestment pressure

**Hold, narrowed.** Ordinary payers produce too little flow. Plans that switch between market purchase and new issue offer a clean test, in a smaller universe. [Wave 24 index](index.md)

**Earlier record.** [Run 3, rank 4](../../../audit/context/2026-12-15-astra-run3-nonkalshi.md), untested. The [research agenda](../agenda.md#active-priorities) keeps 24D on hold pending price-blind plan counts separating market purchases from new issuance.

## Mechanism

- **Forced counterparty:** brokers and plan agents who must turn cash dividends into shares regardless of price.
- **Why arbitrage might leave it:** each event is small. But the date and yield are public weeks ahead, so anyone can buy first. I recall published work on a price rise at the pay date that then reverses. If confirmed, the plain version is a known effect and belongs in the baseline.
- **Instrument and route:** the paying stock against a sector ETF. Run 3 enters at 15:40 on the payment date and exits at 10:30 the next session.
- **Needed at the decision:** declared payment date, plan document in force, purchase source and window, last reported participation, and for switching plans the last published NAV.

## Baseline and competing explanation

The baseline is yield × payment-date flag. Competing explanations are ordinary dividend-month demand, quarter-end effects, and buyers already positioned ahead of the plan.

**The useful contrast.** Many closed-end fund and BDC plans, as I recall their terms, buy in the open market when the share price is below NAV and issue new shares when it is above. If so, forced buying switches on at a known line. Funds just above and just below NAV with the same yield make a natural comparison, and the published effect alone does not predict the difference.

## Flow ceiling

`Q/V = quarterly yield × participation × market-purchase share ÷ daily turnover`

| Scenario (all assumed) | Yield | Particip. | Market | Turnover | Q/V | All impact | Half |
|---|---:|---:|---:|---:|---:|---:|---:|
| Low, s = 150 bp | 0.35% | 3% | 50% | 0.8% | 0.7% | 12 bp | 6 bp |
| Middle, s = 150 | 0.50% | 6% | 70% | 0.6% | 3.5% | 28 bp | 14 bp |
| High, s = 150 | 0.75% | 10% | 100% | 0.6% | 12.5% | 53 bp | 27 bp |
| High-yield fund, s = 130 | 2.25% | 12% | 100% | 0.5% | 54% | 96 bp | 48 bp |

Run 3 assumes 15–31 bp cost, σ of 100 bp and 528 effective observations, so the hurdle is **30–46 bp gross**. The middle scenario misses it even with all impact captured. The high scenario clears it only that way. High-yield funds have the flow but fewer names: at 100 effective observations and σ of 130 bp the MDE is 44 bp and the hurdle about 74 bp, which needs about 77% of the impact captured. Buying spread over a multi-week window lowers what one trade can catch.

## Count and power

Run 3 projects 1,050 payer events, 528 effective. Payment dates cluster at month and quarter ends. The switching subset might hold 100–150 funds and BDCs, an assumption to be counted.

## Hazards and leakage counterexamples

- **Payment date learned late.** A corrected payment date in a later 8-K must not move an earlier trade.
- **Current plan, old event.** Plans get amended. Today's document applied to a 2024 dividend can flip market purchase into new issue.
- **Actual purchases used as a signal.** Quarterly reports disclose reinvested shares after the fact. They can calibrate participation for later quarters only.
- **NAV side known late.** The switch depends on a NAV published after the close. Using that day's NAV before publication leaks the answer.

## Cheapest falsifier · NOT RUN

Machinery and protocol: [plan reader](../../systems/dividend-plans.md) · [100-document audit](../dividend-plan-audit.md).

Take 100 payers from EDGAR, stratified by yield, with half of them listed funds and BDCs. Read each plan and record purchase source, switching rule, window and any disclosed count of shares bought. **Kill the general version** if fewer than half of the documents identify the source. **Kill the switching version** if fewer than a third of the sampled funds and BDCs disclose market purchases worth at least 32% of a day's volume, using an assumed turnover band of 0.3–1.0% where volume is not approved. That size, `(74 ÷ 130)²`, is what 100 effective observations require with all impact captured. For ordinary payers the matching floor is 4%.

## What is known

- **Facts:** Run 3 cites IBKR's documentation of next-morning reinvestment.
- **Assumptions:** the whole flow table, σ and dependence.
- **Unknowns:** participation, purchase windows, how common the switching rule is, and how much buying happens in advance.
- **For the external team:** [questions 2, 5 and 7](index.md#questions-for-the-external-research-team).
