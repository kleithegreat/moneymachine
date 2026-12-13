# F · Learned Discovery

[Paper](../../../subprojects/learned-discovery/whitepaper.pdf) · [LaTeX](../../../subprojects/learned-discovery/whitepaper.tex) · [Proposal](proposal.md) · [Feasibility and report review](feasibility.md) · [Survey record](../literature-receipts.md#project-f--learned-discovery)

Can a small specialist trained on synthetic problems send more useful
formulas to an independent selector than a large general reasoner and a
strong statistical method? The critical test is what happens when the
relationships that were common in training become rare.

**Development only.** A [simple rule](../../../pods/ocaml/discovery_probe.ml)
that knows the generator's odds gained 0.00813 per synthetic round over
score screening across five equally weighted groups. It lost on triples
and majorities. See the [paired replay](../../../audit/context/2026-12-13-discovery-prior.md).
No specialist has been trained or compared with a generalist.

```sh
nix run .#discovery-probe -- --test
nix run .#discovery-probe
nix run .#exact-subset -- --test
nix run .#exact-subset
nix build .#whitepaper-learned-discovery
```

**Next:** solve the [small subset problem](feasibility.md#next-check) before
using a search heuristic as a training target. In [`exact_subset.ml`](../../../pods/ocaml/exact_subset.ml)
(29 subsets of size `<= 2`, 11 drivers, `65,536` selection draws per driver),
`Greedy + 1-swap` is not globally exact (2 counterexamples in exhaustive
`m=1..5` and `4/220,000` in an `m=16` stream, max regret `0.00010245`), and
`Screen Top-2` / `Posterior Top-2` are suboptimal on `35.14%` of `2,200` `m=16`
draws (`max regret 0.020468`). [Agent Selection](../agent-selection/index.md)
supplies the public development generator. Its blind S4b pilot has a
different information contract and separate custody.
