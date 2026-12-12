# moneymachine

An experiment lab for agent-assisted financial discovery. Start with
[what works and what's next](../PROGRESS.md) or the [research plan](../docs/future-work.md).

| Question | Start here |
|---|---|
| How do I hand off work? | [Shared instructions](../AGENTS.md) · [Coordinator](coordinator.md) |
| How does data move? | [Architecture and implementation status](architecture.md) · [Pods](../pods/README.md) |
| What did we learn? | [Papers and proposals](../subprojects/README.md) · [Research library](research/index.md) |
| Why was this chosen? | [ADRs](adrs/index.md) · [Decisions](../audit/decisions.md) · [Criteria](../audit/criteria.md) |
| How do I run it? | [Commands](operations.md) · [Known pitfalls](quirks.md) · [Cluster](../CLUSTER.md) |

Serve locally: `nix run .#wiki -- --root . --port 8080`. Search from a shell:
`nix run .#mmwiki -- search --root . "funding"`.
