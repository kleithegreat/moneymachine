# 28C · What survived the ETF calendar checks?

2026-12-27 19:58 UTC (14:58 EST). Desktop GPT-6.3 Astra ran the
[frozen exercise](2026-12-27-28c-calendar-scope.md) (`c9cf57d0`). Gemini 4
Helium High identified counterexamples before the freeze. The comparisons
below are deterministic software checks. No independent market validation.

## Replay

Built `.#mmingest` at `5f911607` and `43bbe447`. Used the original
`mmforced market` cap scenario, seed 1, original ledger, security file and
share counts, with funds and notices restricted to S900000000–S900000023.
Roster SHA-256 `74be982253c617dfb0515de0af3f9ed2e4dc8d26af9768173004fa842502a027`;
complete notice file `2f6b6266f1ae239d15ccb4dad73c09fa8a6b111c92fd0f693b79297f59a46061`.
No flow or action files. `gate` saw 2023–25 at end of June 30, 2026.
`prospects` and the new `calendar` covered January 1, 2024 through
December 31, 2025 with one weekday of lead. All runs were synthetic.

The original temporary directory was unavailable after resumption. Regenerated
the inputs and ran both builds on the same files. The freeze left the six
exits unspecified. Removing 0–5 gave 5,120 prospective issuer-dates; as an
additional check removing 18–23 reproduced the earlier 5,144. Retain both.
In each case remove their notices for all years and record closures effective
June 30, 2024, known May 1. The exercise removes histories; it does not
simulate liquidation of the ledger. For the 20 late series use 0–19, with
notice at 15:00 UTC (10:00 EST or 11:00 EDT) on trade day. The delayed case moves each notice
to one second after Eastern midnight starting the preceding weekday.

## Results

Counts below cover **2024–25 only**. The original size screen passed every
row. The two builds produced byte-identical measured differences and prospect
TSVs for every matched scenario.

| Change | Measured / scheduled fund-events | Revised size screen | Funds at entry / roster | Entry events / distinct dates | Prospective issuer-dates |
|---|---:|---|---:|---:|---:|
| None | 192 / 192 | Pass | 24 / 24 | 192 / 24 | 6,496 |
| Remove 2024 | 96 / 96 | Insufficient | 24 / 24 | 96 / 12 | 3,248 |
| Remove 2025 | 96 / 96 | Insufficient | 24 / 24 | 96 / 12 | 3,248 |
| 20 series late | 32 / 192 | Insufficient | 4 / 24 | 32 / 24 | 1,264 |
| Delay every notice | 192 / 192 | Pass | 0 / 24 | 0 / 0 | 0 |
| Remove 0–5 | 144 / 144 | Pass | 18 / 24 | 144 / 24 | 5,120 |
| Remove 18–23 | 144 / 144 | Pass | 18 / 24 | 144 / 24 | 5,144 |

- **Three false passes repaired.** The original used 2023 in place of a
  missing year and allowed a pass despite 80 of 96 events unmeasured each
  year. The revised verdict requires both clock-selected years and applies
  each existing provisional 10% limit before either conclusion. Annual
  calendar rows show all 24 funds absent in the deleted year.
- **A size pass is conditional on supplied notices.** In both exit cases
  the calendar retained 24 series, recorded six exits and showed six
  unrepresented each year. The size screen alone still passed. It cannot
  tell whether the other funds should have had notices. Even the full
  sample clusters eight fund-events on each date.
- **A one-second delay erased every prospect** (7,680 positions) while
  leaving all measured differences identical. The complete and delayed
  cases had 1,667 and 2,415 measured issuer-dates in 2024 and 2025,
  respectively. Retrospective measurement permits notices through the
  start of trade day. The entry decision comes earlier.
- **Weights require their own evidence.** The complete schedule gave zero
  weight citations. In two extra revised-build runs, kept each original
  notice and added a version citing invented weights. At decision time,
  192 of 192 met the single-session, method and reference-day conditions;
  one second later, zero did. Both had 192 citations at review and 6,496
  prospective issuer-dates. The late case showed 192 subsequent versions.
  These are assertions about publication, with no actual weight vectors.

ETF and N-PORT tests passed, including cancellation before and after entry,
rescheduling, weight withdrawal, unknown sessions, future references,
protected dates and the exact coverage boundary. The calendar uses weekdays
and supplied identities. It cannot verify the roster, resolve successor
histories, establish actual release times or infer auction participation.

**Decision:** stop before real inputs. Historical coverage, volume, costs
and profitability remain unknown. The next useful question is whether a
[dated roster](../../wiki/research/wave28.md#28c--can-scheduled-etf-shares-be-compared-with-historical-volume)
can be reconstructed without selecting survivors. No thresholds changed.
