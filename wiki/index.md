# moneymachine

Can agents discover financial relationships that survive new evidence?
The priority is a US-executable trading edge that survives costs and fresh evidence. The lab uses live recorders, point-in-time data, synthetic benchmarks and the Confirmation Wall simulator to test candidates. Four of the [original proposals](research/papers.md) are parked; the weather study stopped at its metadata check.

Start with [current progress](progress.md) or the [research plan](research/agenda.md).

| Question | Start here |
|---|---|
| How do I hand off work? | [Shared instructions](../AGENTS.md) · [Coordinator](coordinator.md) |
| How does data move? | [Architecture](architecture.md) · [System contracts](systems/index.md) · [Source gaps](research/sources.md) |
| What did we learn? | [Papers and proposals](research/papers.md) · [Research library](research/index.md) |
| Why was this chosen? | [ADRs](adrs/index.md) · [Decisions](../audit/decisions.md) · [Criteria](../audit/criteria.md) · [Audit layout](../audit/README.md) |
| How do I run it? | [Experiments](research/experiments.md) · [Commands](operations.md) · [Known pitfalls](quirks.md) · [Cluster](cluster.md) |

From the repository root, run `nix run .#wiki` and open [localhost:8080](http://127.0.0.1:8080/). Choose **All documents** to browse by folder, **Audit ledger** for decisions and gate memos, or **Audit archive** for the pilot's October–November evidence. The wiki is the source of truth for the current state, and `audit/` is the append-only evidence ([ADR 0010](adrs/0010-three-layer-knowledge-layout.md)). Search from a shell with `nix run .#mmwiki -- search --root . "funding"` (add `--in audit` to narrow it).
