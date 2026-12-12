# Operations & Commands Reference

Quick-reference guide for building, testing, ingesting data, running the Wiki, and inspecting the live cluster.

## 1. Development Environment & Full Verification

```bash
# Enter polyglot shell (OCaml 5.4, Lean 4.34, Python 3.13, DuckDB, Zstd, uv)
nix develop

# Root sandbox checks, then the offline experiments
nix flake check --builders '' --cores 3 --max-jobs 2
python -m pods.smoke
nix run .#selection

# Type-check retained Python with the pinned ty 1.0 and run Ruff
nix build --no-link .#checks.x86_64-linux.style

# Verify moved confirmation-wall Kernel v2 sub-flake
nix flake check -L ./subprojects/confirmation-wall/kernel2
```

`nix run .#test` also runs machine-local tests, some requiring real data.
Use only eligible inputs. For a fresh clone, `nix develop` enables the repo's Git hooks. Check the
staged audit trail against HEAD with `nix run .#guard -- check` or against a
branch point with `nix run .#guard -- check <base>`. List the documentation in
any revision (role, bytes, path) with `nix run .#guard -- inventory [revision]`.
`nix run .#guard-tests` exercises the refusal cases in disposable clones.
See [pitfalls](quirks.md) for new files and local-only builds.

## 2. Offline Wiki & Docs Server (`mmwiki`)

```bash
# Serve offline HTML + JSON Wiki on localhost:8080
nix run .#wiki -- --root . --addr 127.0.0.1 --port 8080

# CLI JSON queries for agents
nix run .#mmwiki -- index --root .
nix run .#mmwiki -- search --root . "retraction"
```

## 3. Data Fabric CLI (`python -m fabric` & `mmfabric`)

```bash
# Initialize CAS, DuckDB catalog, Tantivy index, and SQLite ForecastLedger
python -m fabric --root data/fabric init

# Validate YAML source manifests
python -m fabric validate-manifests

# Inspect table counts and ledger status
python -m fabric --root data/fabric status

# Run all causal, provenance, retraction, and hash-chain invariants
python -m fabric --root data/fabric audit

# Use separate synthetic or explicitly released input directories
python -m fabric --root data/fabric ingest-datalayer --live-dir "$POLL_FIXTURE"

# Ingest Hyperliquid Parquet archives or WS .jsonl(.zst) captures
python -m fabric --root data/fabric ingest-hl-ws --input "$BOOK_FIXTURE"

# Launch scoped FastMCP server for an agent pod
python -m fabric --root data/fabric mcp --pod-id pod_b --blinding BLINDED_ENTITIES

# Direct OCaml CAS CLI (`mmfabric`)
printf 'raw-bytes' | nix run .#mmfabric -- cas-put --root data/fabric
nix run .#mmfabric -- cas-verify --root data/fabric <sha256>
nix run .#mmfabric -- cas-get --root data/fabric <sha256>
```

## 4. Live Homelab Cluster (`moneymachine-live`)

Full Kubernetes & mirror runbook lives in [`../CLUSTER.md`](../CLUSTER.md):

```bash
KUBECONFIG=~/.kube/moneymachine-live.yaml kubectl -n moneymachine-live get pods,jobs,cronjobs
```
