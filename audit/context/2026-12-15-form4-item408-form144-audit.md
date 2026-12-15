# Wave 16-A · Form 4 selling: hardened parser, Item 408(a) + Form 144 leakage audit, off-peak 150-bundle check

2026-12-15, worker W16-A (Claude Opus 5.5, high). Branch `worktree-w16-form4-item408`. Price-blind, `$0`.
Inputs: [W14 blind audit](2026-12-15-form4-selling-blind-audit.md) (§4, §5, §7),
[Astra Run 2 Phase 2](2026-12-15-astra-p2-form4-selling.md) (§1, §3A) and Astra Run 4
(`audit/context/2026-12-15-astra-run4-free-data.md` on `main`, commit `f39c612a`: the NVIDIA day-92 sale that a
Form 144 reported hours before its Form 4).

**Layout.** §1–§4 are the protocol, frozen and committed together with the parser *before* any judge run on the
September bodies, any Item 408 or Form 144 request, and any October request. Results are appended from §5 on;
the frozen sections are not edited afterwards. **The verdict is in §10.**

## 1. Parser freeze

Changes against the W14 rules (`1ec8732a`), each with a synthetic regression test in `form4_sell_test.ml`
(122 checks, up from 90):

| W14 gap | Fix |
|---|---|
| DXCM: "On June 10, 2026, Mr. X adopted a 10b5-1 Plan" (date before the verb) | When no date follows a plan verb, take the last date in the 100 characters before it, if no sentence ends in between and no sale word sits around it |
| BNTX: adoption date only in `<remarks>` | Remarks naming Rule 10b5-1 positively are read when no footnote dates the plan; they also stand in for the checkbox in `plan_row` |
| LSCC: `02-18-2026` | `MM-DD-YYYY` dates parsed |
| ZIM: net exercise budgeted at the gross option count | An exercise row whose footnote states a net exercise and the shares issued funds at most those shares |
| SPT: `\bgift` matched "Gift Trust" | Gift counts as forced only for "as/by (a) (bona fide) gift", "gifted" or "donee" |

**V2 baseline** (Astra P2 §3B, lines 01–20): V1 (the frozen strong 20-line baseline) minus `S` rows whose own
footnotes match the sell-to-cover / automatic-tax-sale regex (`Form4_sell.is_sell_to_cover`). Remarks never
suppress a sale (Astra: "require transaction-specific linkage before suppressing sales"). The baselines' plan
screen stays checkbox-or-footnote. `Form4_sell.v2`, `switch_v2`, `veto_v2`; `first_trade_fresh` marks a
fresh-plan leg aged 91–96 days.

Frozen file SHA-256 (the git SHA of the freeze commit is recorded in §5, since a commit cannot name itself):

| File | SHA-256 |
|---|---|
| `ingest/ocaml/form4_sell.ml` | `34e5ff56aec48f59b60b44d841ee6302a10958c37742d42058a73afa4a9ccb9f` |
| `ingest/ocaml/form4_sell.mli` | `21073e6ebc9c3a995f77988c92988c4583c4fa42eccb814869120e2ca7d3b6db` |
| `ingest/ocaml/form4_sell_test.ml` | `7e294835d0d96d6e96dc9c18bee5555647e0643c2ee7f21cd97ccf79b1cc01a2` |
| `ingest/ocaml/form4.ml` (unchanged since W14) | `88a97c8908450ed2dc8d5e266d8b7aa184d2049f096e8bfab75999da68481673` |
| `ingest/ocaml/form4.mli` (unchanged) | `b213845a08a581d22bec9d1cd4fb0978673aeada860521e7e52cde0f2868052d` |
| `ingest/ocaml/dune` (unchanged) | `ac55ffd8f14feb5aa011f11cb436a9eb8a62b946c50c37be85075dc39081b780` |

`nix build --builders '' --cores 1 --max-jobs 1 --no-link .#checks.x86_64-linux.ingest-ocaml` passed on these
files before the freeze commit.

**Already seen before the freeze (disclosure).** The 458 September bundle bodies were re-fetched
(`2026-12-15T15:29:54Z`–`15:35:05Z`, `10:29:54`–`10:35:05` EST; 458 × HTTP 200; every body matches its W14 hash;
manifest SHA-256 `129b1f6f0cb14ed7706985f1c32c239cc8d2c384d1833c6bb68a86694abd2018`, identical to W14 §2). To
write the fixes, the footnotes and remarks of the DXCM, BNTX, ZIM, LSCC and SPT filings named in W14 §4 were read.
No judge, baseline or driver was run on any real filing before the freeze.

## 2. Populations and units

- **September (Task 3).** The same 150 W14 bundles (filed `2026-09-14`..`18`), re-judged with the frozen rules.
- **October (Task 4).** `Form4_sell.sample ~n:150 ~first:"20261026" ~last:"20261030"`: the W14 frame and bundle
  definition, unchanged. Daily `form.2026102{6..9}.idx` and `form.20261030.idx` only. Monday's Form 4 / 4/A
  submissions are fetched in full, then each later day in full until 150 frame issuers are fixed (a later day's
  filing cannot precede an earlier day's acceptance), then the rest of the week's Form 4 / 4/A under those 150
  issuer CIKs. `Form4_sell.guard` runs on every loaded body and aborts on any acceptance `>= 2026-11-01`.
- **Leakage unit: the fresh-plan seller episode.** Within a bundle whose structural verdict is an *addition
  against V2* (`s_alert && not v2_alert`), one episode per (economic group, plan adoption date) with
  `Disc_fresh_plan` legs. For each: adoption date `A` (footnote), first fresh-plan transaction date `TX`, the
  earliest acceptance `T4` of a Form 4 in the bundle reporting one of its legs, its fresh-plan dollars.
- Vetoes against V2 are not plan executions and are outside the leakage test; they enter the October gate count.

## 3. Prior-disclosure matching (frozen before any 10-Q, 10-K or Form 144 request)

Sources: EDGAR `full-index/2026/QTR2/` and `QTR3/` `master.idx` (complete quarters, all `< 2026-10-01`), and
daily `daily-index/2026/QTR4/master.202610DD.idx` for `DD <= 30` only. The QTR4 full index and the QTR4
directory listing are never requested (they list filings `>= 2026-11-01`). Bodies come from
`https://www.sec.gov/Archives/edgar/data/…` only. Every disclosure used must have acceptance `< T4` (and so
`< 2026-11-01`).

**Item 408(a).** Candidates: every `10-Q`, `10-K`, `10-Q/A`, `10-K/A`, `10-KT` of the issuer filed after `A` and
on or before `T4`'s date. In each primary document, the Item 408(a) passage (Part II Item 5 / Item 9B, "trading
arrangements") is read. A **match** names the seller (the individual, or the person controlling the reporting
entity) and the adoption (or modification) of a Rule 10b5-1 arrangement on a date within ±7 days of `A`.
- **D**: match accepted before `TX` (00:00 ET); **I**: match accepted at or after `TX` and before `T4`;
- **U**: every candidate read, none matches (including: no candidate filed yet);
- **NA**: issuer files 20-F/40-F/6-K rather than 10-Q/10-K (no Item 408(a) duty), counted as not disclosed;
- **?**: a candidate could not be fetched or read, or the match is ambiguous.

**Form 144.** Candidates: every `144` / `144/A` listed under the issuer CIK (or, if none are listed there, under
the seller's CIK), filed from `TX − 90 days` to `T4`'s date. A **proposed-sale match** names the seller (or its
reporting entity) and gives an approximate sale date within ±7 days of one of the episode's fresh-plan
transaction dates. A **completed-sale match** is any candidate whose "securities sold during the past 3 months"
table lists a sale by the seller dated on one of those transaction dates. Either, accepted before `T4`, makes the
episode **144-leaked**. Lead time = `T4 − acceptance` in hours (both ET). Form 144 dollar fields (aggregate market
value, gross proceeds) are not recorded: only names, share counts and dates.

**Episode leaked** = Item 408 D or I, or 144-leaked. **Bundle leaked** = leaked episodes carry at least half of the
bundle's fresh-plan dollars. **Combined leakage fraction** `L` = leaked bundles / fresh-plan addition bundles.
Also reported: D/N, (D+I)/N, 144/N, U/N, NA/N, ?/N, and the any-episode and all-episodes variants.

## 4. Decision rules (frozen)

- **Leakage kill** (Task 3, pre-registered): `L_sep >= 50%` kills the *undisclosed fresh-plan execution* thesis
  (Astra Side B as novel information).
- **Off-peak gate** (W14 §7 / Astra P2 §3A, unchanged): fewer than **17** of 150 October bundles with a
  *defensible* switch against V2 kills the generalization claim. Defensible has W14's meaning: the filing's own
  text supports the structural decision; rule artifacts are excluded. One reviewer (this worker). Additions and
  vetoes reported separately. Any switch explained only by later-arriving information is an artifact.
- **HOLD** instead of a decision when the unresolved (`?`) episodes or bundles could move `L` across 50%, or the
  defensible count across 17, or when the machinery failed (unparsed filings, missing bodies, guard aborts).
- **Overall**: KILL if any kill fires; else HOLD if any hold fires; else PASS. October leakage `L_oct` is reported
  with the same matching; `L_oct >= 50%` is also a leakage kill.
- Nothing in this audit reads prices, returns, volumes or market capitalization.
