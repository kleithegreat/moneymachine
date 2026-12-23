# 24E · Patent-family disclosure propagation

**Reject.** The event is public before it "happens", and a typical patent is too small to move a tradable stock by the amount required. [Wave 24 index](index.md)

**Earlier record.** [Run 3, rank 5](../../../audit/context/2026-12-15-astra-run3-nonkalshi.md), untested. It asked for 1,750 surviving events and at least 85% ownership precision. This memo rejects the mechanism before those counts matter.

## Mechanism as proposed

- **Slow counterparty:** analysts who follow one patent office and miss outcomes for the same invention elsewhere. Nobody is forced to trade.
- **Why arbitrage might leave it:** family links, subsidiaries and claim scope are hard to read.
- **Instrument and route:** the owner's common stock against a sector ETF, next session.
- **Needed at the decision:** dated family links, dated ownership, prior status in every office, and the first public date of each step.

## Rejection 1 · the ladder of earlier disclosure

A published application's file shows an allowance before the fee is paid, the fee before the issue notice, and the notice before the grant. Foreign relatives add search reports and grants of their own. So a grant is usually the last step of a visible sequence. This is the pattern that killed Form 4 selling, where an earlier form had already disclosed [17 of 18 bundles](../../../audit/context/2026-12-15-form4-item408-form144-audit.md). The step order is my understanding of US practice and is in the external questions.

## Rejection 2 · size

Run 3's assumptions (cost 13–25 bp, σ 175 bp) at 450 effective observations give an MDE of 28 bp and a hurdle of **41–53 bp gross**. Suppose a patent outcome is worth $10 million and half of it is a surprise. The owner's market value must then be below

`$10m × 0.5 ÷ 0.0041–0.0053 ≈ $0.9–1.2 billion`.

Larger owners cannot move enough. Below that size, listed companies with one decisive patent are mostly drug and device developers, where event liquidity costs 19–35 bp and trial news dominates. Both the value and the surprise share are assumptions, but a tenfold larger value still excludes owners above about $12 billion, including both of Run 3's own examples.

## Baseline and competing explanation

The baseline is the technology class's historical allowance rate plus months since filing. The competing explanation is plain firm news: companies announce the patents that matter.

## Count and power

Run 3 projects 1,750 events and 706 effective observations, an MDE of 22 bp. **Density was never the problem.** Most of those events belong to large owners for whom the outcome is worth a fraction of a basis point.

The one exception is a contested ruling with a dated, public, two-sided outcome, such as a validity decision on a single-product company's key patent. I would guess fewer than 60 material listed-company cases a year. With 15 a quarter and σ of 400 bp, the MDE is 352 bp. That is an occasional event study, not a program.

## Hazards and leakage counterexamples

- **Grant date treated as news.** The allowance letter was in the public file weeks earlier.
- **Later ownership.** An assignment recorded in June and backdated to January credits the wrong company in March.
- **Family closed over time.** A continuation filed later joins the family and changes how an earlier event is counted.
- **Double counting.** Ten family members granted in one year are one economic fact.

## Cheapest falsifier · NOT RUN

Take 100 grants to listed companies from 2025. Record the first public date of the allowance, fee payment, issue notice and any foreign grant. **The rejection stands if at least 70 were visible five sessions earlier. If fewer than 30 were, reopen it.** Between those counts the result is inconclusive. A verified account may be needed, which is Kevin's decision. I would not spend the day on it unless the external team answers question 9 for free.

## What is known

- **Facts:** Run 3 records that the patent portal requires a verified account.
- **Assumptions:** patent value, surprise share, σ and the ruling count.
- **Unknowns:** exact visibility dates and the true value distribution, which is probably very skewed.
- **For the external team:** [questions 7 and 9](index.md#questions-for-the-external-research-team).
