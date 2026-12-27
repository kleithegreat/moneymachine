# 28B · Broker-independent issuer screen

2026-12-27 03:46 UTC (December 26, 22:46 EST). Desktop GPT-6.3 Astra,
`df6b9398`. Kevin approved the [proposed pilot](2026-12-26-28b-priority.md).
This is a screen for clause combinations. All inputs below were fixed before
retrieving any of these originals.

- Two OCaml scans of the [69 verified indexes](2026-12-26-28b-index.md)
  agreed on all 644 operating-company issuer/accession pairs, 640 accessions,
  463 issuers, January 2016 through October 2026. One used the original
  budget logic, one used `Tender_events.clearly_operating`.
- Uniform draw without replacement by sorting SHA-256 of the ASCII string
  `28B-issuer:SEED:CIK:ACCESSION`, unpadded decimal CIK, dashed accession.
  Seed `2f5942ca3d48b800accea691ab86f14e0704696e6fb1c829befbae4e68c9dbf2`
  drawn once from the OS. First 60 pairs: 60 distinct accessions, 58 issuers,
  all 11 calendar years, no overlap with the [fund pilot](2026-12-26-28b-layout.md).
  Count pairs; do not treat them as independent economic offers.
- At most 60 identified serial GETs, at least 0.6 seconds between requests,
  no retries, redirects, replacements, amendments or separate exhibit requests.
  Check dated paths, status, form, dates and accession. Stop on a block,
  transfer failure, unexpected header or failed isolation. Keep private
  hashes and [source tags](../../venue/sources.toml#L776).
- Run `mmtender pilot` with the selected index for identity only. Require
  subject CIK match. Measure **common security + listed + fixed USD + explicit
  odd-lot preference** in the same original. Count expiry separately.
  Keep conflicts, auctions and unresolved fields visible. A second isolated
  diagnostic counts odd-lot wording and option-exchange wording in readable
  documents, plus the reader's options classification. Mentions alone
  cannot qualify. No claim of listing from historical issuer reports.
- The [prior sandbox](2026-12-26-28b-layout.md) and strict output checks
  apply. Changed invented names and prices yielded identical files and logs;
  a protected acceptance was refused, malformed output withheld and an
  invented option exchange identified. Withhold text, numeric terms and raw
  errors. Stop after aggregates. A zero result can reflect missed wording.

Local directory `~/.local/state/moneymachine/28B-20261226-issuer/`, SHA-256:

| Input | Digest |
|---|---|
| `pool.tsv` | `7a4aaff13b387f8f18a2317c0656933edf633549fa3e99e473cc85f648028827` |
| `draw.tsv` | `b55c688c1ebb74edabca3ce7e4a1886681cf1f4f03e5e27f9bc37ae684f315fd` |
| `selected.idx` | `a0781ca851851fab7ab3f8ce027140081e7d411a89af824a36b324a9a8b57d38` |
| `scope.tsv` | `e63bce442cc04dd6a5d2e8066e3b197793f8fcad50bafd650a9dc188f6c6c794` |
| `acquire.ml` | `82f408fbe650ab4c27444ba4a20a4fa4591117842133aa9529d5e52a888f2e6c` |
| `mmtender` | `2be965ca7df5ff5d102d66e61b244d36ebfacf413cbba0245b2ce703007ff079` |
| `auxcheck` | `4f1cb32f6b80745aed8c4547a24a9e431363ae34bf23fa560aeff44a96156d8a` |
| `release.ml` | `b8b97e446e9ae63a812fe94263f2c0dc441c3a4ea08f9dd05cc57122ba7ddb34` |
