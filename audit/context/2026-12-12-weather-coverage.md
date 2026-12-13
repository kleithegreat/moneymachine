# D0 · weather archive feasibility, before inspection

Wave 8. No agent or market evaluation. First test whether an archive
inventory is possible. Freeze before fetching historical metadata.

- Chicago O'Hare KORD, office LOT. Target days in 2024: zero-based day
  `floor(366 * (2*i + 1) / 200)` for `i=0..99`, one midpoint per
  equal-width block. Retain every date. Four consecutive groups of 25.
- Observation day midnight to midnight fixed CST (UTC−6, no DST).
  First available nonwithdrawn LOT forecast discussion in [17:00,23:00)
  fixed CST the previous evening. Use the version then current, not the
  final corrected text. Disallow unorderable revisions and gaps in history.
  Record issue, receipt and supersession separately. Freeze inputs at
  that trigger, 60 seconds before the response deadline.
- Require a documented, compatible pre-trigger NBM cycle with next-day
  quantile support, a received prior KORD observation, a previous discussion
  for the text difference, and separately verifiable KORD daily maximum
  resolution metadata for the same observation day. Existence only; do
  not read target values or train, tune or score forecasts. If a later
  study qualifies, provisionally use 5 °F integer brackets, with tails
  below 0 and at or above 100. No exchange assumptions.
- Report actual receipts separately from archive timestamps. A replay
  with modeled delays needs its own delay specification before joining;
  object modification and model initialization cannot stand for receipt.
  Preserve source URLs, rights status and hashes. Refuse any protected
  date. Use only historical ranges with metadata-only responses.
- Initial plumbing probe: first roster day per group, HEAD or inventory
  listings only. If archive access, versions, rights or clocks cannot be
  established, stop and document the blocker rather than substituting
  sources or treating an unavailable query as missing meteorology.
  Require at least 90/100 usable days overall and 20/25 in each block
  under one timing convention before designing any reader comparison.
  This is a coverage decision, not power for a skill claim.
