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

## Proposals from the Gemini web session

| Pod | Forecast | What to check before spending |
|---|---|---|
| [A · Payroll revisions](payroll-revisions/proposal.md) | Release-day two-year Treasury futures drift | Can we reconstruct vintages, expectations and quotes by the deadline? |
| [B · Milestone delays](milestone-delays/proposal.md) | Public guidance slippage within 90 days | Does the registry lead filings, and can silence be distinguished from missing coverage? |
| [C · Panama Canal](panama-canal/proposal.md) | 20-day importer return spread | Can manifests establish which firms actually use the canal? |
| [D · Weather markets](weather-markets/proposal.md) | Daily high-temperature bracket probabilities | Can forecasts be locked on time, and does local prose add to numerical guidance? |
| [E · Funding dispersion](funding-dispersion/proposal.md) | 15-minute relative perpetual returns | Are the three venues' predicted rates comparable and fresh? |

These are edited research briefs from the five **user-supplied Gemini
web results** of December 12, 2026. Each separates the web design from
the lab review. The prompts supplied the questions; the web replies
selected specific instruments, mechanisms, gates and budgets. Source
links are leads, not independent verification. Prices, rights, power and
coverage estimates are provisional. Nothing here authorizes spending or
opens the protected interval. No project has registered or scored a claim.

For every brief, require a dated source and license, content hash, publication
and actual receipt before use. A correction supersedes a version only when
known. Keep forecasts distinct from observations. Historical agent replays
are exploratory; freeze judged designs before fresh evidence. A failed
feasibility check, inadequate precision and evidence against the hypothesis
are different outcomes. Execution requires its own test.

### Background

`git show ff4aa41:docs/future-work.md` recovers five research themes:
macro revisions, biotech disclosures, supply chains, prediction markets
and microstructure. See the [web prompts](../docs/proposal-prompts.md).
The [architecture roadmap](../docs/quantitative_multi_modal_data_fabric_architecture.md)
uses “A” for a different, numeric ingestion test. The original Gemini web
conversation is the reference for additional ideas and attribution.
