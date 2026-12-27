# 28B · Blinded multi-exhibit review of the 60 originals (frozen scope)

2026-12-27 20:35 UTC (15:35 EST). Pre-exposure freeze after Kevin approved
"commit as you go, i approve any of your suggestions" (`268834bb`).
**$0, zero new SEC requests, zero price/return/account access.**

## Inputs (custody verified)

- Source directory: `~/.local/state/moneymachine/28B-20261226-issuer/docs/`
  (60 original SC TO-I submissions from the [prior draw](2026-12-26-28b-issuer-scope.md),
  all `< 2026-11-01`). `sha256sum --strict -c CHECKSUMS` exited 0 on all 97 files.
- Output directory: `~/.local/state/moneymachine/28B-20261227-blind/` (outside Git).
- Fresh OS permutation seed (32 bytes hex):
  `2d7aed9965d513b5e2bcc5daf6c9107f291731f514410cea794b5623b497ea79`
- Tool: `mmtender blind-pack` / `blind-score` from `268834bb`.

## Isolation and pre-exposure leak audit

1. Run `mmtender blind-pack` offline across all 60 originals (all non-binary
   exhibits, including exhibits skipped by `Submission.wanted`).
2. Before any adjudicator sees any packet, verify `cases == 60`, built-in
   `leak_check` passed, and run a silent automated verifier over all
   `packets/CASE-*.txt` checking for:
   - zero literal `$` characters;
   - zero `digit+%` patterns;
   - zero 4-digit years `2015..2026`, `MM/DD/YYYY`, or `YYYY-MM-DD`;
   - zero `SUBJECT COMPANY` / `FILED BY` names or CIKs from `selected.idx` / `blind_key.tsv`;
   - counts of any remaining `>= 3`-digit bare numbers outside statutory references.
3. If any leak occurs, withhold all packets, inspect **category counts only**
   (no raw names/prices), harden `blind_review.ml` with synthetic regressions,
   and re-pack into a fresh directory before any adjudication.

## Adjudication protocol

- Split all 60 leak-verified redacted packets into 3 disjoint batches of 20
  (`CASE-001..020`, `CASE-021..040`, `CASE-041..060`), each read by a separate
  `Gemini 4 Helium (High)` subagent given **only** its 20 redacted packets
  (never `docs/`, `blind_key.tsv`, `selected.idx`, or `report/pilot.tsv`).
- Every packet is adjudicated including automatic negatives, using the closed
  vocabulary (`security`: `common|non_common|unknown|conflict`; `listing`:
  `listed|not_listed|unknown|conflict`; `price`:
  `fixed_usd|dutch|nav_formula|other|unknown|conflict`; `priority`:
  `odd_lots_yes|odd_lots_no|unknown|conflict`), with categorical notes only.
- Coordinator re-checks every `CASE-*` marked `odd_lots_yes` directly inside
  its redacted packet before scoring.
- Score against `Submission.read` → `Clauses.read` via `mmtender blind-score`
  and compute exact hypergeometric 95% confidence bounds over the 644
  operating-company pairs for both `common+listed+fixed_usd+odd_lots_yes` and
  `common+listed+dutch+odd_lots_yes`.
- Stop before prices, broker contact, account actions, or additional downloads.
