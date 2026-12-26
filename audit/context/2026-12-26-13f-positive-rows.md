# Zero-share rows explain the Wave 18 reproduction gap

2026-12-26 09:58 UTC (04:58 EST). Desktop GPT-6.3 Astra. Follow-up to
[the partial reproduction](2026-12-26-13f-reconciliation.md). Same 2025
development extracts, all three TSV hashes checked against `extract.json`.
No prices, validation, graph scoring or production changes.

[Wave 18](2026-12-15-wave18-local.md) required **positive shares**.
On `d4a79eba`, `Qualifying_rows` counts rows before summing by CUSIP,
including zeros. Filtering out zero positions afterward cannot undo a
manager exclusion at the 300-row cap. Two different summer managers
cross that cap:

| Current report screen | Positive | Zero | Count including zeros |
|---|---:|---:|---:|
| All qualifying shares | 300 | 2 | 302 |
| Titles containing `COM` | 281 | 23 | 304 |

Each screen gained one eligible manager when counting only positive
rows: 4,103 → 4,104 and 3,514 → 3,515 respectively. Counting positive
rows and counting distinct positive CUSIPs are different operations.

## Two checks

1. Built Duet's independent `mm13frebuild` at `776b3c0709de57a42c02f11955356aad566fa3cb`
   (Opus 5.6 per commit) via `nix develop .#mmingest`, including
   `@thirteenf_rebuild/runtest`. Ran `stages` for `2025-03-31` and
   `2025-06-30`. Its literal, case-sensitive defaults did not reproduce
   Wave 18 (4,872 and 4,845 broad events). Matched the merged parser's
   documented behavior with `--set cusip=upper --set title=fold_case
   --set words=fold_case --set original_form=and_cover`. All four rows
   then agreed with Wave 18 in each quarter.
2. In an isolated `d4a79eba` checkout, changed **only** the
   `Qualifying_rows` count in `thirteenf_reconcile.ml` to require
   `keeps_row c h && not (N.is_zero (qty_of_shares h.shares).mant)`.
   Reran `mm13freconcile --issuers cusip` on adjacent quarters, walking
   `desktop_all,desktop_com,desktop_continuing,desktop_both`. **40/40**
   recorded aggregate counts matched. An OCaml comparator joined each
   screen's events to check security, filing date, adjusted net breadth
   and next-seven-day net outcome against the independent reconstruction.
   Zero differences across 12,796 spring and 12,624 summer rows. These
   overlap across conventions; they are not independent observations.

Negative control: unmodified summer had 11 broad events missing and one
extra continuing-only event. Even the `COM` row with all five aggregate
counts matching had a changed outcome magnitude. The original Wave 18
scratch driver was unavailable; event-level agreement is between the two
new runs. This resolves the recorded Wave 18 figures, not the distinct
Run 3 totals or any economic claim. Review the positive-row interpretation
separately from existing conventions before any graph study.

| Artifact | SHA-256 |
|---|---|
| Rebuild aligned spring summary | `fc750d51a11a26048ce2a72efe50e1eb265e315e19544ff6da7e0915ff0c9565` |
| Rebuild aligned summer summary | `3c62737ff06c2942cc99060513fdfcb26e3133b73ccacff8aa56dec5292c6c02` |
| Disposable `git diff` | `b378cd8e7da45b7d273b2eb0ba141e73d766a299c0693a35131ed9a7d0040e93` |
| Positive spring JSON | `88672146ea4972a96c499c31d868c98445c81db99627ecf314ea13879a1dac65` |
| Positive summer JSON | `d903fedba1db24d49f408b77e62009f25f3215ae25881c786488516395123a57` |
| `compare_events.ml` | `e487b6534821fcb7a52ffc425efce2bedf972c46f84cc67ac2688b30f0b2c93c` |
