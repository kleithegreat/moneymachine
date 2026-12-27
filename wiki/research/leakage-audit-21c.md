# Wave 21C point-in-time leakage audit

An independent review of the overnight draft PRs (18 to 32) for one question: can a record that becomes known strictly after a decision change that decision? Everything here runs on synthetic fixtures. Nothing reads real observations, `data/holdout/`, `~/embargo/` or the forward window.

The tests live in two folders with their own `dune` files:

- [`tests/leakage_audit/`](../../tests/leakage_audit/leakage_audit_test.ml): the HL flow-shock detector (PR 19), IBIT admission, quotes and support (PRs 24, 26, 29), and the F3 input and point-in-time adapters (PRs 18, 27). Runs in `.#checks.x86_64-linux.pod-experiments`.
- [`subprojects/institutional-holdings/leakage/`](../../subprojects/institutional-holdings/leakage/leakage_audit_13f_test.ml): the 13F chain, `Thirteenf.view_at`, `Thirteenf_pairs` (PR 23) and `Thirteenf_family` (PR 30). Runs in `.#checks.x86_64-linux.ingest-ocaml`.

Each test is one of three kinds. A `check` is an invariant the module claims; a failure fails the suite. A `gap` is a reproduced weakness; it prints `GAP` while it reproduces and `fixed` once it no longer does, and never fails the suite, so the owning worker can fix it without touching this folder. A `judgment` marks a specification question rather than a leak and prints `JUDGE` or `fixed` the same way.

## Method

Every module that takes a decision, label, admission or match at a time was given a fixture with a known answer, then a stream of later records: corrections, retractions, conflicting versions, amendments, restatements, new family links, late-documented halts, duplicate and reordered events, and records known one millisecond or one second after the decision. The decision at the original instant must not move. Boundaries were probed at equality (a record known exactly at the decision), at DST changes for 15:25 ET (outside the protected window), at UTC midnight and at year end.

## Findings

Status on 2026-12-16, on the heads merged into `duet/w21-leakage-audit` (last: PR 18 840e9e8, 19 3f71a0f, 22 5edb8af, 23 5d9dd98, 27 633763f, 30 0384fcc, 32 1deca6e). The new filing-date handling in PRs 23 and 32 refuses protected dates in either spelling and never rolls an impossible date into a real day; the audit checks both.

| # | Gap | Owning PR | Severity | Status |
|---|-----|-----------|----------|--------|
| 1 | `Thirteenf_pairs.build` took one time-free family map for every decision. A family link that becomes known after a decision, passed in through `Thirteenf_family.labels_at` at a later instant, merged two managers and moved the decision itself. | 23, 30, 32 | Medium-high | Fixed in PR 23 (1c3c65e): `build` takes `~families:(known_at:int -> string -> family_label)`, and a static list goes only through `families_known_since`, which refuses earlier instants. PR 32 (268aef5) now passes an `input.family_at` lookup for `Supplied_families`. PR 30 (1f97bdf) adds that lookup from its family graph, `Thirteenf_family_pairs.families`; the audit checks that links documented after a decision leave it unchanged through the adapter. |
| 2 | `F3_input.check` and `F3_pit.select` never tied `decision.at` to `decision.session`. A decision whose instant is a day later than its session admitted rows received after 15:25 ET. | 18, 27 | Medium | Fixed in PR 18 (1722467, now fa9ba6f) and PR 27 (2389b46, now ee10e06). |
| 3 | The F3 path built and checked a decision inside `[2026-11-01, 2027-01-31)` with no embargo refusal. | 18, 27 | Low-medium | Fixed in PR 18 (1722467); PR 27 delegates to it. |
| 4 | One `Hl_flow_shock` detector fed two UTC days confirmed a trigger raised before midnight using the previous day's book. | 19 | Low | Fixed in PR 19 (4bd1997). |
| 5 | Judgment: in `Ibit_quotes` a halt dated before a mark but documented as disseminated after it is ignored at that mark, so a fill is labelled during a halt, while the same halt with unknown availability refuses the mark. Not leakage, since using the halt would be; it is an executable-fill question. | 29 | Medium (specification) | Open specification question. |
| 6 | Judgment: `Ibit_admit` breaks equal `decision_ms` ties by input order. | 24 | Info | Open specification question. |
| 7 | Judgment: after the date-handling changes, `Thirteenf_pairs` excludes an impossible date-shaped filing date that a rolling reader would place in the protected window (`2026-10-32`) instead of refusing it, while `Thirteenf_reconcile` refuses it. Nothing reads the date, so it is not a leak; the two modules differ on refuse versus exclude. | 23 | Info | Open; found on PR 23 5d9dd98. |

Each fixed finding keeps its `gap` line, which now prints `fixed`, and gains a `check` so a regression fails the suite.

## Verified clean

These held under every mutation tried: detector decisions under 200 random future streams (late trades, reused trade ids, duplicate copies, crossed and stale books, conflicts known after the decision); `Ibit_admit` decisions under 100 random suffixes; `Ibit_quotes` marks under 200 random feeds mutated after the mark (corrections and withdrawals known 1 ms late are not backdated, known time is the later of event and availability, stale at 2,000 ms but not 2,001); `Ibit_support` strict-J boundaries; `F3_pit` selection under seven kinds of revision known one second after the decision; `Thirteenf_family` families and names under facts known one second after the instant; `Thirteenf_pairs` decisions under later originals, restatements and new filers; `Thirteenf.view_at` restatements filed one second late.

PR 32 fixed a case where a later-filed report changed an earlier decision. In PR 23 the direction is supplied by the caller, so that path does not exist inside `Thirteenf_pairs` itself; it lives in whichever caller computes the direction, which is now PR 32's reconcile module.
