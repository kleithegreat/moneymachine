## Release/Quote Clock Eligibility, PIT Timeline, and Pre-Purchase Requests

### Concrete Findings and Uncertainty
- **Coverage unknown:** The [2023–2025 calendar inventory](../../docs/future-work.md#pod-d-feasibility) found 35 announcement dates but certified no consecutive BLS release pairs. It did not inventory ZT quotes. No timestamped consensus vendor is confirmed; vendor pricing ($1,000–3,000) is unquoted.
- **Date-only archives are insufficient:** ALFRED and Philadelphia Fed real-time vintages cannot establish `08:45` ET availability for releases, Table B-1, response rates, or errata.
- **Scope:** Initial-to-final revision persistence does not establish a predictable second vintage, post-lock drift, or enough observations to detect either.

### Release / Quote Clock Eligibility Matrix (New York Time)

| Element | Eligible Window | Lock / Freshness Rule | Disqualifying / Handling Rule |
| :--- | :--- | :--- | :--- |
| Consensus | `< 08:30:00` | Frozen with pre-release receipt timestamp | Date-only stamp or post-08:30 edit |
| 5/20/60d momentum | Prior closes | Locked before release day | Same-day intraday data |
| BLS release, Table B-1, response rates, notes | `08:30:00`–`< 08:45:00` | Receipt-certified `< 08:45:00` | No receipt proof or arrival `>= 08:45:00` |
| Initial `ZT` reaction | `08:29:00`–`< 08:45:00` | Ends strictly before lock; fresh mid quotes | Includes `>= 08:45:00` target start quote |
| Target entry `t0` (`ZT`) | `>= 08:45:00` | First fresh quote at/after lock within delay cap | Backfilled into features; exceeds cap |
| Target exit `t1` (`ZT`) | `<= 15:00:00` | Last fresh quote within tolerance; pre-frozen roll, conversion, DV01, sign (higher price = lower yield) | Missing or stale past tolerance |
| Exclusions & 10:00 ET releases | Known `< 08:45:00` | Primary exclusions limited to pre-lock info | Post-lock emergency news (sensitivity only) |
| BLS errata / corrections | `>= 08:45:00` | Ineligible for point-in-time (PIT) features | Overwriting lock snapshot; sensitivity only |

### Synthetic PIT Timeline and Falsification Check
*Synthetic illustration (pre-2026-11-01; no real data):*

- **08:20:00:** Consensus snapshot frozen and receipt-stamped.
- **08:29:00–08:44:58:** Reaction window closes strictly `< 08:45:00`; last pre-lock fresh quote at `08:44:58`.
- **08:30:02:** BLS release, Table B-1, and notes receipt-logged; features lock at **08:45:00**.
- **08:45:04 (late entry quote):** No `08:45:00` quote; first fresh quote at `08:45:04` sets `t0` (never backfilled into reaction; drop only if delay exceeds pre-set cap).
- **09:12:00 (correction):** BLS posts a Table B-1 erratum. PIT regression keeps `08:30:02` locked values; erratum is logged for sensitivity only.
- **10:00:00:** Scheduled macro release flagged pre-lock for sensitivity check.
- **14:59:59:** Last eligible fresh quote sets `t1` for DV01-normalized yield drift. A 15:00:03 quote cannot fill a gap.

**PIT Regression Falsification Checks:**
1. **Post-lock masking:** Masking or perturbing all `>= 08:45:00` fields (`09:12:00` erratum, `08:45:04` quote) must yield bit-identical forecasts; any delta proves lookahead.
2. **Boundary audit:** Assert `max(feature_quote_ts) < 08:45:00 <= t0_ts` on every release.
3. **Past-only placebo:** Resample earlier revision features (holding reaction/momentum fixed) and test matched non-release Fridays; positive placebo IC (`p < .10`) flags possible leakage or misspecification.

### What to Request Before Purchase
Request coverage reports and a small matched sample—not full history—prior to `2026-11-01`:
1. **CME DataMine (`ZT`):** Coverage report plus a multi-day `08:25–15:05` ET sample checking timestamp source, 08:45/15:00 quote gaps, roll rules, delivery conversion/DV01 fields, and licensing.
2. **Consensus vendor:** Confirmed vendor, pricing, pre-08:30 snapshot timestamp spec, and 3–5 release-day samples.
3. **BLS receipt inventory:** Proof of `< 08:45:00` ET availability for archived releases, Table B-1, response-rate publication times, and errata timestamps.
4. **Pre-lock calendar:** Pre-lock dates for 10:00 ET releases, FOMC overlaps, benchmarks, and schedule disruptions.
