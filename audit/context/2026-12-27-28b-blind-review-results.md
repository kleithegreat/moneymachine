# 28B · Blinded review of 60 originals: 12 listed odd-lot offers found (automated reader found 0)

2026-12-27 20:40 UTC (15:40 EST). **PASS on opportunity prevalence; old automated reader confirmed broken (0/5 fixed-price recall, 0/14 odd-lot recall).**
Executed under the [frozen scope](2026-12-27-28b-blind-review-scope.md) with zero new SEC requests, `$0`, and zero price/return/account exposure.
Planner: Gemini 4 Neon (High). Execution & 3 independent blinded adjudicators: Gemini 4 Helium (High).

## Key finding

Independent blinded multi-exhibit review of all **60 / 60** operating-company SC TO-I originals (493 included text/HTML/SGML exhibits; 477 skipped binary exhibits; 1 empty) completely overturns the [automated 0/60 result](2026-12-26-28b-issuer-results.md):

| Offer category | Sample (`n = 60`) | Point est. / 644 pairs | Annual rate (10.83 yr) | Exact 95% hypergeometric CI |
|---|---:|---:|---:|---|
| **`common + listed + fixed_usd + odd_lots_yes`** | **5 (8.3%)** | **53.7** | **5.0 / yr** | **[20, 115]** (`1.8–10.6 / yr`) |
| **`common + listed + dutch + odd_lots_yes`** | **7 (11.7%)** | **75.1** | **6.9 / yr** | **[33, 142]** (`3.0–13.1 / yr`) |
| **Combined `common + listed + (fixed_usd | dutch) + odd_lots_yes`** | **12 (20.0%)** | **128.8** | **11.9 / yr** | **[72, 204]** (`6.6–18.8 / yr`) |
| `common + not_listed + odd_lots_yes` (excluded) | 2 (3.3%) | 21.5 | 2.0 / yr | `[4, 71]` (`0.4–6.6 / yr`) |

- **All 12 listed odd-lot positives** (`CASE-015`, `026`, `046`, `050`, `051` fixed USD; `CASE-009`, `031`, `037`, `042`, `049`, `055`, `060` Dutch auction) were independently spot-checked inside the redacted packets: every single one carried **33–64** `odd lot` references, **8–28** affirmative priority cues (`before proration` / `without proration` / `odd lot priority`), and **0** negation cues.
- **Note on Dutch vs. fixed USD:** Even though the original screen focused on fixed USD (`5 / 60`), modified Dutch auctions (`7 / 60`) also frequently grant odd-lot priority (tendering at the lowest price in the range guarantees acceptance at the final clearing price, though price-screen risk differs and must be evaluated separately).

## Automated reader (`Submission.read` → `Clauses.read`) vs. blinded adjudication

From `mmtender blind-score` (`score.json`):

| Field | Exact | Unresolved | Wrong | Notes |
|---|---:|---:|---:|---|
| `security` | 19 | 38 | 3 | 63% unresolved (mostly `conflict`) |
| `listing` | 27 | 19 | 14 | 23% wrong |
| `price` | 16 | 36 | 8 | 60% unresolved |
| `priority` | 48 | 12 | 0 | Missed **12 of 14** `odd_lots_yes` / `odd_lots_no` (0% odd-lot priority recall) |
| **Complete fixed-price candidate** | **0 / 5** | — | **0 FP** | **0.0% recall** on real filings |

Full blinded distributions across the 60 originals:
- `security`: `common` 27, `non_common` 33
- `listing`: `listed` 26, `not_listed` 29, `unknown` 5 (`common + listed` = 20)
- `price`: `fixed_usd` 22, `dutch` 10, `nav_formula` 1, `other` 27
- `priority`: `odd_lots_yes` 14, `odd_lots_no` 2, `unknown` 44

## Isolation, leak audit, and honest limitations

- **Built-in `leak_check`:** passed 60/60 packets before adjudication.
- **Extra silent leak audit:** `0` literal `$`, `0` `digit+%`, `0` years `2015–2026`, `0` date patterns, `0` accessions, `0` CIKs, `0` real company names (the 52 `index_company_name` matches were a single 8-char placeholder string in `selected.idx`; all 70 `3+`-digit matches were `CASE-###` headers and statutory codes such as `10b-18)`).
- **Redaction limitation discovered during spot-check:** one 3-character ticker/issuer acronym survived in `CASE-046` because the name redactor filters distinctive tokens of length `>= 4`. Zero prices, percentages, dates, or outcomes leaked.
- **Scope limit:** Pairs are not necessarily distinct economic offers or executable trades; no market prices, discounts, completion rates, cancellation rates, or broker odd-lot certification mechanics were checked.

## Local custody and digests

`~/.local/state/moneymachine/28B-20261227-blind/` (outside Git):

| File | SHA-256 |
|---|---|
| `CHECKSUMS` | `621d888a35ffa656ad0fb6a4296f264253de25e5bb14de2e9d4aefd3b146f0d7` |
| `adjudication.tsv` | `47cef53d02587e81de297212ad8b19d4371642d074e8c0d51d583f8658eb6d5c` |
| `score.json` | `411a898f607ed8a4eb88871c7278e8d42add755b6824afce9bf3d7c968795c29` |
| `blind_key.tsv` | `56dd555c8c7c11f64636b32113b060d2de498097afcd08a0d9b5760e0ec21c05` |
| `exhibits.tsv` | `82d23c625ac952a2dfcc6f07821fe4bcc4f739c3554283e88703ce673a643305` |

## Decision

**Advance 28B to design of a separate price-blind/broker-eligibility check:** unlike the broken automated `0/60`, listed operating-company odd-lot offers occur at a meaningful rate (~5/yr fixed USD, ~12/yr including Dutch auctions; CI `6.6–18.8/yr`). Before any price screen, verify (a) whether a `$0` US retail broker (Schwab/Fidelity) accepts street-name odd-lot certifications, settlement timing, and return timing, and (b) design a frozen pre-cutoff historical price/completion screen (separating fixed USD vs. Dutch auction) for explicit human approval. Do **not** expand automated scraping using the broken `Clauses.read` reader.
