# ADR-0005: OCaml-First Live Ingestion and Cluster Cutover

- **Status:** Accepted, partly deployed. The live recorders moved 2026-11-25 21:23 UTC (16:23 EST). `mirror` and `mirror-verify` moved 2026-12-15 14:54 UTC (09:54 EST). `sources` and `datalayer` are still Python.

## Context

The cluster (`moneymachine-live` on `prodesk7`, see [cluster](../cluster.md)) records data that cannot be fetched again. [ADR 0002](0002-polyglot-language-hierarchy.md) makes OCaml the default for programs. A recorder can only be replaced while capture keeps running, so each swap must be reversible.

## Decision

1. **The live capture paths are OCaml.** [`mmrec`](../systems/recorder.md) (workload `ws`) and [`mmvault`](../systems/vault.md) (workload `vault`) have been live since image `d8bbc35`. [`mirror`](../../ops/maintenance/mirror.ml) originally shipped both jobs in `e5a6ec7`. Keep [source checks on the node and destination verification on the desktop](../cluster.md#publication-and-verification) to avoid reading the entire mirror back over NFS.
2. **[`mmingest`](../systems/ingest-ocaml.md) replaces `python -m ingest`** for `sources` and `datalayer` only at a coordinated image cutover. Before then it must match the Python outputs, rejections and recovery on synthetic fixtures or released records, and pass its `SIGKILL` crash tests. Until then the Python modules are frozen (`pyproject.toml` `tool.ty.src.exclude`) and are not extended.
3. Every rollout goes through `nix run .#push` and `nix run .#apply -- <digest> <workloads…>`, needs the human's explicit approval, and is logged with the image digest in [`audit/decisions.md`](../../audit/decisions.md).

## Consequences

- Each capture path has one runtime. The [Python extinction plan](../../audit/program/python-extinction.md) orders the remaining ports.
- A swap can open a capture gap. Record maintenance intervals as possible gaps, not as measured losses.
- **Reverse:** `nix run .#apply` with the previous image digest from the decision log, one workload at a time.
