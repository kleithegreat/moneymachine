# Research subprojects

## Working papers

| Question | Project | Paper | Source |
|---|---|---|---|
| How much evidence does it take to confirm an edge after a search? | [Confirmation Wall](confirmation-wall/README.md) | [52 pages](confirmation-wall/whitepaper.pdf) | [TeX](confirmation-wall/whitepaper.tex) |
| Does an agent choose better than a rule given the same information? | [Agent Selection](agent-selection/README.md) | [3 pages](agent-selection/whitepaper.pdf) | [TeX](agent-selection/whitepaper.tex) |

Each project owns its `whitepaper.tex`, `whitepaper.pdf` and a README that
connects the claims to the experiments. Build one from the repository root
with `nix build .#whitepaper-agent-selection` or `nix build .#whitepaper-confirmation-wall`.
`nix build .#whitepapers` puts named PDFs under `result/`.
The old `.#whitepaper` target and `docs/whitepaper.*` links point to
Confirmation Wall for historical references.

To add a paper, register its directory name in `papers` in [flake.nix](../flake.nix),
build its target, copy the PDF into that directory, and link both here.
Use a proposal until there is evidence to report. Shared infrastructure
lives in the [data fabric](../wiki/architecture.md).

## Research agenda

`git show ff4aa41:docs/future-work.md` recovers five research themes:
macro revisions, biotech disclosures, supply chains, prediction markets
and microstructure. See the [web prompts](../docs/proposal-prompts.md).
The [architecture roadmap](../docs/quantitative_multi_modal_data_fabric_architecture.md)
uses “A” for a different, numeric ingestion test. The original Gemini web
conversation is the reference for additional ideas and attribution.
