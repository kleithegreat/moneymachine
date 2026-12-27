# moneymachine

Can an AI agent find a trading opportunity that still pays after costs, using only information available at the time?

Take a company buyback. Small shareholders sometimes get priority. To test whether that helps a $5,000 account, we need to identify the offer terms, check who qualifies, and account for failed offers and the time cash stays tied up. The [research agenda](wiki/research/agenda.md) shows where the evidence runs out for this and other ideas.

| I want to… | Start here |
|---|---|
| Pick up the current work | [Handoff](wiki/progress.md) |
| Find a study or its evidence | [Research guide](wiki/research/index.md) |
| Find the implementation | [Wiki and code map](wiki/index.md#code-map) |
| Make a change | [Contributor rules](AGENTS.md) · [Build and test](wiki/operations.md) |

To browse the wiki locally, run this from the repository root with Nix flakes enabled. No market data or API keys are needed.

```sh
nix run .#wiki
```

Open <http://127.0.0.1:8080/> or [read the wiki here](wiki/index.md).
