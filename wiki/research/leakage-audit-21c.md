# Wave 21C point-in-time leakage audit

An independent review of the overnight draft PRs (18 to 32) for one question: can a record that becomes known strictly after a decision change that decision? Everything here runs on synthetic fixtures. Nothing reads real observations, `data/holdout/`, `~/embargo/` or the forward window.

The tests live in two folders with their own `dune` files:

- [`pods/ocaml/leakage_audit/`](../../pods/ocaml/leakage_audit/leakage_audit_test.ml): the HL flow-shock detector (PR 19), IBIT admission, quotes and support (PRs 24, 26, 29), and the F3 input and point-in-time adapters (PRs 18, 27). Runs in `.#checks.x86_64-linux.pod-experiments`.
- [`ingest/ocaml/leakage_audit_13f/`](../../ingest/ocaml/leakage_audit_13f/leakage_audit_13f_test.ml): the 13F chain, `Thirteenf.view_at`, `Thirteenf_pairs` (PR 23) and `Thirteenf_family` (PR 30). Runs in `.#checks.x86_64-linux.ingest-ocaml`.

Each test is one of three kinds. A `check` is an invariant the module claims; a failure fails the suite. A `gap` is a reproduced weakness; it prints `GAP` while it reproduces and `fixed` once it no longer does, and never fails the suite, so the owning worker can fix it without touching this folder. A `judgment` marks a specification question rather than a leak and prints `JUDGE` or `fixed` the same way.

## Method

Every module that takes a decision, label, admission or match at a time was given a fixture with a known answer, then a stream of later records: corrections, retractions, conflicting versions, amendments, restatements, new family links, late-documented halts, duplicate and reordered events, and records known one millisecond or one second after the decision. The decision at the original instant must not move. Boundaries were probed at equality (a record known exactly at the decision), at DST changes for 15:25 ET, at UTC midnight and at year end.

## Findings

| # | Gap | Owning PR | Severity |
|---|-----|-----------|----------|
| 1 | `Thirteenf_pairs.build` takes one time-free family map for every decision. A family link that becomes known after a decision, passed in through `Thirteenf_family.labels_at` at a later instant, merges two managers and moves the decision itself. No snapshot time is recorded with the map, and PR 32's `Supplied_families` input has the same shape. | 23, 30, 32 | Medium-high |
| 2 | `F3_input.check` and `F3_pit.select` never tie `decision.at` to `decision.session`. A decision whose instant is a day later than its session admits rows received after 15:25 ET. | 18, 27 | Medium |
| 3 | The F3 path builds and checks a decision inside `[2026-11-01, 2027-01-31)` with no embargo refusal. | 18, 27 | Low-medium |
| 4 | One `Hl_flow_shock` detector fed two UTC days confirms a trigger raised before midnight using the previous day's book. The registered analysis resets daily, so the reset is left to the caller (PR 19 replay work). | 19 | Low |
| 5 | Judgment: in `Ibit_quotes` a halt dated before a mark but documented as disseminated after it is ignored at that mark, so a fill is labelled during a halt, while the same halt with unknown availability refuses the mark. Not leakage, since using the halt would be; it is an executable-fill question. | 29 | Medium (specification) |
| 6 | Judgment: `Ibit_admit` breaks equal `decision_ms` ties by input order. | 24 | Info |

## Verified clean

These held under every mutation tried: detector decisions under 200 random future streams (late trades, reused trade ids, duplicate copies, crossed and stale books, conflicts known after the decision); `Ibit_admit` decisions under 100 random suffixes; `Ibit_quotes` marks under 200 random feeds mutated after the mark (corrections and withdrawals known 1 ms late are not backdated, known time is the later of event and availability, stale at 2,000 ms but not 2,001); `Ibit_support` strict-J boundaries; `F3_pit` selection under seven kinds of revision known one second after the decision; `Thirteenf_family` families and names under facts known one second after the instant; `Thirteenf_pairs` decisions under later originals, restatements and new filers; `Thirteenf.view_at` restatements filed one second late.

PR 32 fixed a case where a later-filed report changed an earlier decision. In PR 23 the direction is supplied by the caller, so that path does not exist inside `Thirteenf_pairs` itself; it lives in whichever caller computes the direction, which is now PR 32's reconcile module. Finding 1 is the remaining path in PR 23.
