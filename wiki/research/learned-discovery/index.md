# F · Learned Discovery

[Paper](../../../subprojects/learned-discovery/whitepaper.pdf) · [LaTeX](../../../subprojects/learned-discovery/whitepaper.tex) · [Proposal](proposal.md) · [Feasibility and report review](feasibility.md) · [Survey record](../literature-receipts.md#project-f--learned-discovery)

Can a small specialist model trained on synthetic problems propose better formulas to an independent selector than a large general-purpose reasoner or a statistical screen—especially when the relationships common during training become rare at test time?

**Development status (no specialist trained yet):**
- **Prior probe ([`discovery_probe.ml`](../../../pods/ocaml/discovery_probe.ml)):** A rule knowing the generator's odds gained `0.00813` per synthetic round over score screening across five equally weighted groups, but lost on triples and majorities ([paired replay](../../../audit/context/2026-12-13-discovery-prior.md)).
- **Tiny-grammar exact solver ([`exact_subset.ml`](../../../pods/ocaml/exact_subset.ml)):** Enumerating all `65,536` selection draws across 29 subsets on a 3-sign grammar showed that `Greedy + 1-swap` is **not** globally exact (2 counterexamples in exhaustive `m=1..5` and `4/220,000` in an `m=16` stream, max regret `0.00010245`), while `Screen Top-2` and `Posterior Top-2` are suboptimal on `35.14%` of `2,200` `m=16` draws (max regret `0.020468`). Do not use greedy search as an exact training ceiling without verifying optimality on the target grammar.

```sh
nix run .#discovery-probe -- --test
nix run .#discovery-probe
nix run .#exact-subset -- --test
nix run .#exact-subset
nix build .#whitepaper-learned-discovery
```

See [Agent Selection](../agent-selection/index.md) for the public development generator and the separate-custody S4b pilot contract.
