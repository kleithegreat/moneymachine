# Rank 2 · Blind 100-pair cash-conversion kill test (8-K Item 2.02 → 10-Q/10-K)

2026-12-15, worker W14 (Claude Opus 5.5). Spec: Astra Run 2, Rank 2
([run 2](2026-12-15-astra-run2-high-n.md), line 30): *"Kill: the 10-Q/K contains little economically material
information beyond the release and baseline. $0: blind-review 100 recent matched filing/release pairs for extraction
feasibility, without inspecting subsequent returns. Reject if fewer than **27%** contain usable, materially
incremental information."*

## 0. Pre-registered protocol (written with the rule freeze, before any EDGAR request)

Code: `pods/ocaml/cash_conv.{ml,mli}`; driver and 97 synthetic checks: `pods/ocaml/cash_conv_test.ml`
(`cash-conv run CACHE CURLRC 2026-07-01 2026-10-30 100`).

- **Sources, all point-in-time.** Daily `form.YYYYMMDD.idx` files for business days from 31 days before
  `2026-07-01` through `2026-10-30`. For each frame row, its `-index.htm` page (acceptance, SIC, primary document),
  the full-submission `.txt` of candidate 8-Ks (header items, `EX-99*` release text) and the 10-Q/10-K primary
  document (inline XBRL facts, cover `dei` fields). We don't use the live submissions JSON. It lists filings after
  `2026-11-01` and carries current, not as-of, exchange and filer-category fields. The driver refuses non-`www.sec.gov`
  URLs and aborts on a window, index row or acceptance at or after `2026-11-01`. No price, return or volume data.
- **Frame and order.** 10-Q and 10-K rows dated `2026-07-01..2026-10-30`, ascending SHA-256 of the accession; the
  first row per issuer only.
- **Pair.** SIC not in 6000-6799, 9995 or missing; an 8-K of the same CIK indexed within 22 days before, whose
  header lists Item 2.02, accepted before the filing and at most 21 days earlier (latest such 8-K wins); the cover
  lists a Nasdaq or NYSE class; not a shell; not a large accelerated filer above $10bn assets; not a non-accelerated
  filer below $50m assets. Stop at 100 judged pairs.
- **Usable.** Release found (≥1,500 characters, mentions net income/loss), and filing CFO, net income and assets
  extracted.
- **Strong 20-line baseline** (`screen`). Tagged values only: CFO/NI, accruals/assets, earnings and revenue growth,
  AR and inventory growth vs revenue growth. The announcement return is left out because this audit reads no market
  data.
- **Primary count: structural.** Usable pairs with at least one flag that neither the release nor the screen carries:
  `financing_program` (active factoring, securitisation or supplier finance; release silent; a tagged supplier-finance
  obligation must be ≥0.5 % of assets), `acquisition_distortion` (screen reads bloat; acquisitions ≥1 % of assets),
  `deferred_revenue` (release silent; change ≥ max(25 % |CFO|, 1 % assets)), `restructuring_cash` (non-GAAP release;
  cash paid ≥ max(10 % |CFO|, 0.5 % assets)), `revision` (period-aligned CFO or net income changed).
- **Secondary count: any flag.** Adds `cash_flow_reveal` and `balance_sheet_reveal`: new relative to the release
  only, since the screen reads them directly from tagged values.
- **Hand review.** The first 10 structurally flagged rows in run order, plus the first 8 usable rows without a
  structural flag. A flag is *confirmed* when the item is in the filing, absent from the release, and over the frozen
  threshold by a correct reading (no parse error, boilerplate or stale period). Misses among unflagged rows are
  reported and do not change the call.
- **Call** (`Cash_conv.call`): **PASS** only if structural ≥ 27 of the judged pairs, and structural × confirmed ÷
  inspected (rounded down) ≥ 27, with at least 10 inspected. Otherwise **KILL**.
- **Fixes after the freeze.** Parser and plumbing fixes are allowed if they leave the rules and thresholds
  untouched. Each one is logged below with its reason and with what had been seen when it was made.
