# 28B · The reader missed every qualifying offer on two synthetic tests

2026-12-27 05:10 UTC (00:10 EST). Desktop GPT-6.3 Astra. **HOLD.**
The [60-original pilot](2026-12-26-28b-issuer-results.md) cannot tell us
how often an executable opportunity occurs. Its zero automatic matches
remain inconclusive. No rerun, retrieval, prices, broker contact or evaluation.

## Blind results

Each triple is **exact / unresolved / wrong**, out of 24. Matching a label
of absent or conflicting counts as exact. Unexpected absences or conflicts
are unresolved; other mismatches are wrong. The last column requires common
shares, an affirmative listing, fixed USD and explicit odd-lot priority.

| Set and reader | Security | Listing | Price | Priority | Detected / qualifying |
|---|---:|---:|---:|---:|---:|
| First, `439f3634` | 20/4/0 | 12/11/1 | 9/15/0 | 9/15/0 | 0/6 |
| First, `1b9984aa` | 20/4/0 | 12/11/1 | 13/11/0 | 9/15/0 | 0/6 |
| Second, `439f3634` | 15/8/1 | 7/17/0 | 8/16/0 | 8/16/0 | 0/5 |
| Second, `0b860509` | 15/8/1 | 13/11/0 | 19/5/0 | 8/16/0 | 0/5 |

Neither comparison produced an unsupported affirmative. Both revised
readers abstained on **every** priority question, including all 15 and
16 non-absent labels. In the first test a portfolio exchange displaced
the issuer's exchange. In the second, cumulative preferred stock was read
as common. The second test failed the precommitted requirement to detect
all five. Better price recognition alone cannot rescue the screen.

## Inputs and checks

Gemini 4 Helium High via `agy` wrote normalized English and labels from
the interface in separate calls. Served models checked in generation
metadata. The first attempt could not find the interface. Gemini 4 Neon
High timed out without edits. Astra implemented the readers and scorer.
The first set varied the requested invented dollar amounts; labels were
kept as written. The second specified counts by priority. Neither is a
random sample or independently adjudicated truth.

| Frozen fixture | Commit | SHA-256 |
|---|---|---|
| [First](../../subprojects/tender-offers/filings/issuer.tsv) | `9cbbc599` | `6c3495db821bb8df5251b73091ec7ad6522c4e7152454ea6b713d20bf359eaac` |
| [Second](../../subprojects/tender-offers/filings/issuer_second.tsv) | `0b860509` | `230a4327520a0514e4dcafb45329460c2ecf838fc7991058a2c0c5456597d021` |

The [scorer](../../subprojects/tender-offers/filings/issuer_test.ml) calls
`Clauses.read Original` on one normalized statement. Baseline used the
same scoring logic compiled with the original `Clock` and `Clauses`. This
does not test exhibit selection, normalization, amendments or linkage.

## Development results after exposure

Six notice, disclaimer and hypothetical cases falsely gave priority on
the baseline. During repair a suppressed denial in `g4_01` produced a
false affirmative; in `SYN19` the reader initially saw only the denial.
The regression suite now requires conflicts in both. At `930d5218` the
first set matches all 96 fields; the second matches 88 with eight unresolved
(price and priority in `SYN04`, listing in `SYN18`, priority in `SYN13`,
`15`, `16`, `18` and `21`). Complete detections after tuning: 6/6 and 4/5.
These are regression results only. Adding more templates to the same
examples cannot establish accuracy on new filings.

## How accurate would the screen need to be?

The [earlier $5,000 illustration](2026-12-26-28b-priority.md) assumed
31 opportunities among 644 pairs and perfect detection. Suppose instead
each genuine case is detected independently with probability `s` for
**all four terms together**. In 60 draws without replacement, the chance
of missing every genuine case is

`sum_k C(31,k) C(613,60-k) (1-s)^k / C(644,60)`, for `k = 0..31`.

| Assumed sensitivity | Chance of missing all 31 |
|---:|---:|
| 100% | 4.47% |
| 95% | 5.28% |
| 80% | 8.65% |
| 50% | 22.41% |

Summing the probabilities and propagating one draw at a time agreed to
`1e-10`. It takes 96.63% sensitivity to bring the miss probability down
to 5%. With 13 opportunities, even perfect detection misses every one
27.69% of the time. Shared wording can correlate errors, and pairs need
not be distinct offers. These are planning examples, not new thresholds.

**Reopen** with a way to review every selected original independently,
including automatic negatives, with identities, numbers and outcomes
shielded. Test that process on invented multi-exhibit documents first.
Any real review requires separate authorization and a prior freeze.
