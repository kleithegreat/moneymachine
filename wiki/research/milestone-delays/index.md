# B · Milestone delays

[Paper](../../../subprojects/milestone-delays/whitepaper.pdf) · [LaTeX](../../../subprojects/milestone-delays/whitepaper.tex) · [Proposal](proposal.md) · [Clock probe](../../../subprojects/milestone-delays/milestones.ml) · [Survey record](../literature-receipts.md)

**Status: Parked (2026-12-14).** Not pursued for live-edge development following [Astra Run 1 Phase 1](../../../audit/context/2026-12-15-astra-run1-phase1.md) (registry delay forecast $\ne$ abnormal return; 0 fully mature at 90d under 150d clock).

Can public clinical-trial registry edits or SEC filings anticipate publicly disclosed biotech timetable slippage? Using a Monday origin 30–45 days before a scheduled deadline places the 45-day grace cutoff inside a 90-day forecast window.

`nix run .#milestones` checks 27 invented disclosure histories (including late receipt, withdrawals, and monitoring gaps), reporting 6 deliveries, 4 changes, 9 silent misses, 2 exits, 3 unknowns, and 3 ineligible histories. It tests timing through grace and withdrawals through day 90, without asserting real achievement dates or inferring noncompletion from silence.

**Source and capture status:**
- **Public APIs alone fail the Monday clock ([source check](../../../audit/context/2026-12-13-milestone-sources.md)):** The ClinicalTrials.gov v2 API serves only the latest record, Aggregate Analysis of ClinicalTrials.gov (`AACT`) is an authenticated daily batch extract-transform-load (`ETL`) snapshot, and SEC EDGAR `master.idx` is nightly with `acceptanceDateTime` distinct from dissemination (under SEC Regulation S-T Rule 13, filings accepted after `17:30` Eastern wait until `06:00` Eastern the next business day).
- **Prospective capture core ready:** [Wave 10 schema probes](../../../audit/context/2026-12-13-wave10-probes.md#3-study-b--clinicaltrialsgov-v2--sec-edgar-atom-wire-schema-probe) verified ClinicalTrials.gov v2 (`apiVersion 2.0.5`, timezone-naive `dataTimestamp` lagging >2 days) and SEC EDGAR `getcurrent` Atom feeds (carrying explicit `-05:00` `<updated>` dissemination timestamps). The offline OCaml capture core ([`capture_b.ml`](../../../services/storage/src/capture_b.ml), `nix run .#capture-b`) implements parsers, CAS storage, an append-only JSONL ledger, and New York EST/EDT Reg S-T Rule 13 eligibility ([Wave 9 capture plan](../../../audit/context/2026-12-13-wave9-sources.md)). Deploy prospective capture before collecting a cohort.

Build the paper PDF from the repository root with `nix build .#whitepaper-milestone-delays`.
