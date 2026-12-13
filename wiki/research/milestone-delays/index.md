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

Next check lead times and false alarms in a historically reconstructed
risk set with documented receipt, sponsor links and coverage.
Build with `nix build .#whitepaper-milestone-delays` from the root.
