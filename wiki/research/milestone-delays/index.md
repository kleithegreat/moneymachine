# B · Milestone delays

[Paper](../../../subprojects/milestone-delays/whitepaper.pdf) · [LaTeX](../../../subprojects/milestone-delays/whitepaper.tex) · [Proposal](proposal.md) ·
[Clock probe](../../../pods/ocaml/milestones.ml) · [Survey record](../literature-receipts.md)

Can registry or filing changes anticipate publicly disclosed timetable
slippage? A single Monday origin 30–45 days before the deadline puts the
45-day grace date inside the 90-day forecast window.

`nix run .#milestones` checks 27 invented disclosure histories, including
late receipt, withdrawals and monitoring gaps. It reports six deliveries,
four changes, nine silent misses, two exits, three unknowns and three
ineligible histories. It tests report timing through grace and withdrawals
through day 90. It does not implement the paper's later ascertainment,
establish achievement dates or infer noncompletion from silence.

**[Source check](../../../audit/context/2026-12-13-milestone-sources.md):**
the documented registry API serves the latest record, and EDGAR acceptance
can precede dissemination (post-17:30 ET filings wait until 06:00 ET next
business day, and nightly `master.idx` lacks intraday clocks). Neither
establishes receipt by the Monday cutoff, and AACT sits behind auth as a
daily batch ETL. See the [Wave 9 prospective capture plan](../../../audit/context/2026-12-13-wave9-sources.md),
[Wave 10 schema probe](../../../audit/context/2026-12-13-wave10-probes.md#3-study-b--clinicaltrialsgov-v2--sec-edgar-atom-wire-schema-probe)
(CT.gov `dataTimestamp` is timezone-naive and lags >2 days; EDGAR `getcurrent`
Atom carries `-05:00` `<updated>` clocks), and offline OCaml capture core
`nix run .#capture-b` ([`capture_b.ml`](../../../fabric/ocaml/src/capture_b.ml))
before collecting a cohort.

Build with `nix build .#whitepaper-milestone-delays` from the root.
