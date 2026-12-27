# 28B · Issuer screen: priority unresolved

2026-12-27 03:49 UTC (December 26, 22:49 EST). Desktop GPT-6.3 Astra,
[scope frozen](2026-12-26-28b-issuer-scope.md) at `32bc05e2`.
**No original passed all four automated checks. Hold expansion.** The
reader left too many terms unresolved to infer that the strategy is rare.

| Detections in 60 originals | Count |
|---|---:|
| Readable text, matching subject, accession, form and date | 60 |
| Security classified as common / non-common / conflicting | 14 / 10 / 36 |
| Listing stated / denied / conflicting / unknown | 26 / 11 / 8 / 15 |
| Fixed USD / Dutch auction / NAV formula | 20 / 1 / 1 |
| Conflicting / unknown formula | 19 / 19 |
| Common and listed | 5 |
| Common, listed and fixed USD | 1 |
| Explicit odd-lot preference / explicit denial / unknown | 1 / 0 / 59 |
| Fixed USD and explicit preference | 0 |
| Common, listed, fixed USD and explicit preference | 0 |

The sole listed common fixed-price detection contained odd-lot wording
with unresolved priority. The sole positive priority detection had conflicting
security and price classifications. Eligibility and economic value remain
unknown in both cases.

The second isolated check found odd-lot or small-holder wording in 15
originals: 14 with unresolved priority, four with a fixed price, 11 with a
conflicting or missing formula. Ten contained option-exchange wording;
none had an unambiguous options security classification. Mentions can refer
to exceptions, other instruments or older offers. These checks share the
same document selection and text normalization, so both can miss an exhibit.
The [illustrative probability of missing every match](2026-12-26-28b-priority.md)
assumes detectable matches and cannot establish a bound on actual trades.

## Checks and custody

03:47:08–03:48:02 UTC (22:47:08–22:48:02 EST). 60/60 identified serial
requests matched the frozen list, $0, all HTTP 200, 216,058,468 decoded
bytes, 60 distinct verified hashes, no replacements or retries. Only the
selected original submissions, no separate exhibits or amendments. Each
receipt bears `sec.terms/Archives/edgar@2026-10-26`.

Both readers ran offline in separate sandboxes. The selected index contained
only the drawn rows. The release check matched the 60 accessions, allowed
categories, header statuses and empty diagnostics, and reconstructed the
JSON and stdout byte for byte. An independent tally reproduced the joint
counts. No filing text or numeric terms were exposed. Public searches for
[execution rights](../../wiki/research/wave28.md#operating-company-buybacks)
also returned unrelated market snippets; excluded them from the analysis.
No price series, account access or trading.

`~/.local/state/moneymachine/28B-20261226-issuer/`, SHA-256:

| Evidence | Digest |
|---|---|
| `receipts.tsv` | `5376b3209fca70ded42abef6a81a6d7f4790f12eeab6b0d25ad5a8073203ff26` |
| `report/pilot.tsv` | `9366bfb794b0c43e5572a86806c20fad04707b72596c8039c3156c9e5ce6c31f` |
| `aggregates.txt` | `b18c1e9a8a5d9c82319f083fed228a38b5b9cc22aedf2d7230f31fa179392c5a` |
| `auxiliary.txt` | `f9a628febe964e5f4190656cd0e8d52d7808f5328f71e4d670facfc83530ac03` |
| `CHECKSUMS` (97 files verified) | `69c8ce6b4596dfd197aa2d83a8417a94e096bc581492ee9495bde95588baed19` |
