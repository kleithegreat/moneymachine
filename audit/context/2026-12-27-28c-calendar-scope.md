# 28C · Synthetic calendar checks before sampling funds

2026-12-27 05:41 UTC (00:41 EST). Desktop GPT-6.3 Astra, base `5f911607`.
The [28C proposal](../../wiki/research/wave28.md#28c--can-scheduled-etf-shares-be-compared-with-historical-volume)
needs historical funds and advance notice. This exercise uses only invented
inputs. It cannot measure actual coverage, trading direction or returns.

Use `mmforced market`'s default cap scenario (seed 1). Select generated
series 0–23 before examining outcomes; keep the same ledger, share counts,
securities and 2026-06-30 observation clock. Compare 2024 and 2025. Retain
2023 in the input to expose accidental substitution. Hold one weekday,
using the existing midnight Eastern decision and weekday approximation.

1. Run the existing `gate` and `prospects` with complete notices. Remove
   all 2024 notices, then separately all 2025 notices. Neither gap should
   allow a verdict on the two years. Also mark 20 of 24 series' notices
   per year as first available during the trade day. Excessive missing
   measurements must block a pass under the existing provisional 10% rule.
2. Delay every notice to one second after its decision. Compare retrospective
   measurement and advance prospects to baseline. A size screen can still
   find trades; no such notice should support an advance decision.
3. Check the frozen roster separately from the events. Remove six series'
   notices and record their closures during the study. They must remain in
   the denominator. Count dates and funds separately. A rule with no evidence
   of published target weights must never count as an advance weight release.
   Compare invented timely releases against releases one second too late.
4. Test cancellation, rescheduling, late corrections, unknown sessions,
   receipt boundaries and protected-date rejection. A revision after entry
   must not erase an earlier actionable date or supply missing information
   at that decision.

Report machinery failures, including any departures from this plan. No
threshold fitting. Stop before real rosters, filings, external requests,
volume, price access, evaluation, accounts, spending or trading.
