# C · Panama Canal

[Paper](../../../subprojects/panama-canal/whitepaper.pdf) · [LaTeX](../../../subprojects/panama-canal/whitepaper.tex) · [Proposal](proposal.md) · [Linkage audit plan](feasibility.md) · [Survey record](../literature-receipts.md)

Do Panama Canal capacity disruptions predict relative equity weakness among exposed U.S. importers? Physical canal delays alone cannot answer this: an East Asia-to-East/Gulf port pair is only a route proxy, and confidential cargo redactions, freight intermediaries, Suez routing, or subsidiary divestitures can flip exposure classifications.

**Current status (pre-spend linkage plan only; no manifests adjudicated):**
- Test historical linkage across 60 importers and audit a blinded subset against independent transit records *before* inspecting equity returns, counting independent shock episodes rather than treating firms hit by the same disruption as independent.
- Exercise the synthetic four-mechanism exposure audit and Go/Defer gates offline via `nix run .#panama-probe -- --test` and `nix run .#panama-probe` ([`panama_probe.ml`](../../../pods/ocaml/panama_probe.ml)).

Build the paper PDF from the repository root with `nix build .#whitepaper-panama-canal`.
