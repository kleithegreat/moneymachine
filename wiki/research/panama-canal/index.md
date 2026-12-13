# C · Panama Canal

[Paper](../../../subprojects/panama-canal/whitepaper.pdf) · [LaTeX](../../../subprojects/panama-canal/whitepaper.tex) · [Proposal](proposal.md) ·
[Linkage audit plan](feasibility.md) · [Survey record](../literature-receipts.md)

Do capacity disruptions precede relative weakness among exposed importers?
Physical delays alone cannot answer this. A port pair is a route proxy;
unknown cargo weights and ownership changes can reverse classifications.

Before inspecting equity returns, test historical linkage for 60 importers
and audit a blinded subset against independent routes. The worked example
is synthetic (`nix run .#panama-probe -- --test` and `nix run .#panama-probe`,
[`panama_probe.ml`](../../../pods/ocaml/panama_probe.ml)). No manifests have been adjudicated. Count independent shock
episodes rather than treating firms hit by the same event as independent.

Build from the root: `nix build .#whitepaper-panama-canal`.
