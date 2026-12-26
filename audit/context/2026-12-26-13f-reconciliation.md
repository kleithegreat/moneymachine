# 2025 13F development counts · partial reproduction

2026-12-26 08:45 UTC (03:45 EST). Desktop, GPT-6.3 Astra. Development
reconciliation only. The question was whether the merged harness could
reproduce [Wave 18's recorded rows](2026-12-15-wave18-local.md)
before any graph comparison. No prices, returns, target quotes or 2026
filings. No graph predictions scored or research conventions selected.

Retrieved the same three public SEC Form 13F ZIPs. Each SHA-256 matched
Wave 18. No third-party identifier rights inferred. Used `.#mmingest`
at `d4a79eba`, [desktop commands](../../wiki/systems/thirteenf-harness.md#desktop-commands-for-2025),
`--issuers cusip`, adjacent quarters, no receipt file. `mm13fextract`
reported 32,169 submissions, 10,162,607 holdings, no malformed holdings or
unmatched submissions and covers. Filing day is a proxy for availability.

Compared the four named rows, not intermediate steps, on five counts
each: events, decided outcomes, adjusted and raw correct, raw ties.
Spring matched 20/20. Summer matched 10/20. Below, summer results in
that order; differences are **new minus recorded**.

| Convention | Spring events | Summer counts | Summer differences |
|---|---:|---|---|
| `desktop_all` | 4,796 | 4740, 3153, 1935, 1922, 31 | −11, 0, +1, +1, 0 |
| `desktop_com` | 3,041 | 3000, 1986, 1120, 1103, 25 | 0, 0, 0, 0, 0 |
| `desktop_continuing` | 3,089 | 3021, 1905, 1127, 1112, 37 | +1, +4, +3, +3, 0 |
| `desktop_both` | 1,870 | 1853, 1166, 640, 618, 35 | 0, −1, −1, −1, 0 |

Two post-hoc checks on the same unmodified extracts:

- Changing only `desktop_all.even_median` from `mean_of_middle` to
  `lower_middle` or `upper_middle` gave 4,745 or 4,742 summer events,
  neither the recorded 4,751.
- One June-quarter `13F-HR` filed July 7 had `ISAMENDMENT=Y` and
  `NEW HOLDINGS`. In a disposable checkout, using only the `/A` suffix
  for the amendment decision in `thirteenf.ml` increased first originals
  from 8,038 to 8,039, but changed none of the four named rows. The
  filing had 740 qualifying rows, above the 300 limit. No production edit.

None of the four definitions reproduced [Run 3](2026-12-15-astra-run3-nonkalshi.md)'s
1,787 and 1,781 signals. The known-at comparison had zero decidable
outcomes without acceptance times. Keep graph scoring on hold. Recover
the old driver if possible and compare summer eligibility, votes and
first crossings by identifier before tuning anything. The discrepancy
is unresolved; this is not evidence against the economic hypothesis.

| Artifact | SHA-256 |
|---|---|
| `extract.json` | `818eb11f4dd306486d098fe3b079e5d76b6d0c35af7860fd6bf3f973af39eafb` |
| `spring.json` | `e44c69646d4efde6c862bd3cb7044945a88a669ca9aeeb845de72c81ae8e5e6f` |
| `summer.json` | `8d13a109450cc79aa6e694598a0511d54d86005d52379d04b31c8fbb87616984` |
| `spring.md` | `eaa220a3eac46ff5f6403c18309886075218db187d0c0375441782a41c47d17e` |
| `summer.md` | `de003760620410946aef864aaee7b337470ccda2eb77742d3a6584b3075d9fd8` |
| `median.json` | `2c7f902a582871d1be8648a97820b9d6431e529ee2294b0fa9cb5ad5b6dcb245` |
| `form-summer.json` | `6e9cc8b81c1b1097bc1de34ba12cf72d3d7201c1f011033073b531e44575d714` |
