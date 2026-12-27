# Operations & Commands Reference

Quick-reference guide for building, verifying, running the Wiki, managing the Data Fabric, deploying to the cluster, placing compute, and managing local disk space.

## 1. Development Environment & Full Verification

```bash
# Choose one shell from the repository root
nix develop .#editor   # OCaml, Dune, formatter, language server and project libraries
nix develop            # adds Python 3.13, ty, uv, DuckDB and research tools
nix develop .#full     # also includes Lean 4.34.0, Lake, kubectl, skopeo and notify-send

# Root sandbox checks, then offline smoke checks
nix flake check --builders ''
nix run .#fabric-smoke
nix run .#selection

# Type-check retained Python with ty and lint/format with Ruff
nix build --no-link .#checks.x86_64-linux.style

# Verify the Confirmation Wall Kernel2 sub-flake
nix flake check --builders '' -L ./subprojects/confirmation-wall/kernel2
```

- `nix run .#test` runs `nix flake check -L`, `pytest -m local`, `guard pre-commit`, `guard-tests`, and `workload-tests`.
- `nix run .#heavy -- 8G <command>` runs a memory-capped command in a transient systemd scope (`choom -n 1000`).
- The default and full shells configure `.githooks`. The [VS Code workspace](../.vscode/settings.json) selects `.#editor` for OCaml. After changing the sandbox, reload the window to replace the previous language server. Open VS Code outside a development shell to avoid inheriting extra tools.
- Repository guards:
  - `nix run .#guard -- check [base]` — verify staged audit append-only rules and `CLAUDE.md` symlink.
  - `nix run .#guard -- inventory [revision]` — list documentation files by role and byte size.
  - `nix run .#guard-tests` — run guard refusal tests in disposable clones.
- See [known pitfalls](quirks.md) before adding new tracked files or running remote builds.

### Test one study

From the repository root, `nix develop -c dune build @subprojects/tender-offers/runtest` exercises the filing reader and payoff model. Replace `tender-offers` with the study directory. Use `@tests/runtest` for cross-study checks. Add new study directories to [the package inputs](../nix/research.nix) so the sandbox runs them too.

The [root Dune workspace](../dune) includes only research and its shared dependencies. Use `nix develop -c dune build --root tools/wiki @runtest` for an independent component. [Confirmation Wall](research/confirmation-wall/index.md) has its own build instructions.

## 2. Offline Wiki & Docs Server (`mmwiki`)

```bash
# Serve offline HTML + JSON Wiki on localhost:8080 (offline MathML, syntax highlighting, and scrollable tables)
nix run .#wiki

# CLI JSON queries for agents
nix run .#mmwiki -- index --root .
nix run .#mmwiki -- search --root . "retraction"
nix run .#mmwiki -- search --root . --in audit "retraction"

# Check relative links and heading anchors on the tracked tree with .#checks.x86_64-linux.wiki-links
nix run .#mmwiki -- links --root . wiki AGENTS.md README.md
```

Global search lists current matches before audit records, library sources and retired handoffs. Results stop at 50. Search inside a folder to rank its matches by relevance alone.

When a port deletes or moves a file, `wiki-links` names each wiki page that still links to it. Fragments are checked against the heading ids `mmwiki` renders and against GitHub `#L<n>` line anchors. `audit/` is not checked because it is append-only and keeps historical machine-local paths.

### Public wiki site

The wiki is published at <https://kleithegreat.github.io/moneymachine/> by
`.github/workflows/pages.yml`, the repository's only workflow, on each push to
`main` that touches `wiki/`, `README.md`, `AGENTS.md`, the flake, or markdown and PDFs under
`subprojects/` (the linked papers). It deploys `.#wiki-site`, the
output of `mmwiki export`: every catalog page outside `audit/` as static HTML with
relative links, linked images and PDFs, and in-browser search. Links to `audit/`,
source files and other unpublished paths go to the GitHub repository instead.
Anything merged under `wiki/` is public; keep credentials out of it.

```bash
nix build .#wiki-site   # the exact site that deploys; open result/index.html
```

## 3. Data Fabric CLI (`python -m fabric` & `mmfabric`)

```bash
# Initialize Content-Addressed Store (CAS), DuckDB catalog, Tantivy index, and SQLite ForecastLedger
python -m fabric --root data/fabric init

# Validate YAML source manifests (see wiki/systems/manifests.md)
nix run .#mmfabric -- validate-manifests

# Static endpoint counts, registry coverage, and credential checks (reads no secrets)
nix eval --raw .#checks.x86_64-linux.feed-plan.text | jq .

# Inspect table counts and ledger status
python -m fabric --root data/fabric status

# Run all causal, provenance, retraction, and hash-chain invariants
python -m fabric --root data/fabric audit

# Before any approved live write, verify that the native writer supports every row.
nix run .#ledger-audit -- data/fabric/ledger.sqlite

# Bridge synthetic or explicitly released poll logs or Hyperliquid captures into the fabric
python -m fabric --root data/fabric ingest-datalayer --live-dir "$POLL_FIXTURE"
python -m fabric --root data/fabric ingest-hl-ws --input "$BOOK_FIXTURE"

# Pre-score inventory: single-coin Hyperliquid l2Book JSONL stream (ms interval & gap threshold)
nix run .#mmfabric -- book-coverage TEST 1700000000000 1700000060000 5000 < "$ONE_COIN_JSONL"

# Launch scoped FastMCP server for an agent pod
python -m fabric --root data/fabric mcp --pod-id pod_b --blinding BLINDED_ENTITIES

# Direct OCaml CAS CLI (`mmfabric`)
printf 'raw-bytes' | nix run .#mmfabric -- cas-put --root data/fabric
nix run .#mmfabric -- cas-verify --root data/fabric <sha256>
nix run .#mmfabric -- cas-get --root data/fabric <sha256>

# OCaml catalog (`mmcatalog`): same DuckDB file as `fabric.catalog`
nix run .#mmcatalog -- audit --db data/fabric/catalog.duckdb --now 2026-12-01T00:00:00Z
nix run .#mmcatalog -- replay --db "$SCRATCH/catalog.duckdb" < ops.jsonl   # one {"op", "args"} per line
nix run .#mmcatalog -- sql   # schema and macros, checked against fabric/catalog.py

# Study B (ClinicalTrials.gov v2 + SEC EDGAR) offline capture & eligibility core
nix run .#capture-b -- --help
# Study B scheduled poller (receipt per request; `run`/`once` reach the network, `plan`/`gaps` do not)
nix run .#capture-b-poll -- --help
nix build .#checks.x86_64-linux.capture-b-plan   # lists targets still lacking a source certificate
```

The [capture-b workload](../ops/capture-b.nix) is not wired into `ops/workloads.nix`: it throws until every target URL has a certificate in `venue/sources.toml`, and its placement awaits a decision. `capture-b-poll gaps` reports active schedule time with no successful receipt, the monitoring gaps Study B must treat as unknown rather than silent.

### Poll coverage

`nix run .#feed-health -- --config venue/sources/datalayer.json --from 1700000000000 --to 1700086400000 < /dev/null` reports all 644 configured feeds missing. Substitute synthetic or released poll JSONL to measure attempts, HTTP 200 coverage, empty-200 vs. payload coverage (`empty_200_rows` / `payload_200_coverage`), latency, duplicates, transport failures, and gaps over a half-open millisecond interval. An index request does not establish payload receipt, and HTTP 200 does not establish a usable observation.

The static [feed plan](../ops/feed-plan.nix) evaluates with the cluster image. It checks unique names and literal endpoints, positive polling periods, HTTPS, credential destinations, and the GDELT discovery rule. Counts say nothing about API key availability, live poll success, or license eligibility.

`book-coverage` accepts pre-November 2026 clocks (select eligible inputs first). Use `--multiplexed` for a channel carrying multiple coins; keep fast and deep channels separate. Only envelope timing is checked, not depth or tradability. Consistent copies use earliest receipt; conflicting same-millisecond updates are excluded from gap calculations. The whole-window inventory must never be used to filter historical decisions.

### Synthetic retrieval

`nix run .#fabric-bench` writes 512 deterministic 8 KiB objects in a temporary store and checks returned bytes, revisions, and retraction fallback. Point-in-time (PIT) and as-of (ASOF) queries filter quality and withdrawals **after** ranking so a bad winner cannot resurrect an earlier version (see [`pit_test.ml`](../services/storage/test/pit_test.ml)). Reusing an immutable index at a fixed cutoff accelerates warm queries (measured at 8,798/s ASOF and 34,556/s PIT on 4,096 rows vs. 1,963/s and 10,051/s unindexed), excluding construction cost; rebuild on any cutoff or input change.

The bench's `ledger-*` phases time Study B ingest against a ledger already holding 1k, 10k and 100k rows. Each `capture_b` ingest keeps a per-ledger index and reads only bytes appended since its last ingest, so warm ingest stayed near 6,000/s at all three sizes (2026-12-14, cloud container), while one full `read_ledger`, the old per-ingest cost, took 0.63 s at 100k rows. The index is rebuilt by one full read per process, refreshes under the ledger's lock, and refuses to append if the file was replaced, shrank, had its last indexed row changed or ends in a torn row. It does not reread older bytes; `read_ledger` (`capture-b check-eligibility --ledger`) remains the full validation.

## 4. Live Homelab Cluster (`moneymachine-live`)

Full Kubernetes and mirror runbook: [cluster](cluster.md).

```bash
KUBECONFIG=~/.kube/moneymachine-live.yaml kubectl -n moneymachine-live get pods,jobs,cronjobs

# Build and push a clean-revision container image, then apply selected workloads
nix run .#push
nix run .#apply -- <sha256:digest> <workload>...
```

## Compute Placement

For small edits, run `nix build --builders '' --no-link .#checks.x86_64-linux.<check>`. For broad cold builds, let Nix distribute independent derivations using the [cluster builder limits](cluster.md#6-tests-and-remote-builders-no-live-workloads). Remote cache misses and closure transfers can outweigh short compiles; keep proof work local when remote caches are cold.

### Kernel2 checks

For the [Kernel2 sub-flake](research/confirmation-wall/index.md#working-on-kernel2), `engine-proofs` requires the desktop's `native-optimized-desktop` feature. Keep one cold proof build active at a time (peak anonymous memory reached ~10.8 GiB in parallel builds on the desktop, and overlapping cold proof builds previously triggered `systemd-oomd`). The native and proof branches fork after `engine-runtime` elaboration, so OCaml tests, style, and local tools reuse one native build.

After proof/runtime parallelization (with toolchains cached, `--builders '' --max-jobs 2 --cores 6`), a clean desktop build ran `engine-proofs` in 80.2 s, `mm2-tests` in 19.7 s, `engine-proofs-fixtures` in 4.0 s, and the full sub-flake in 87.1 s (down from 561.1 s prior to parallelization).

To seed the pinned Lean 4.34.0 closure (3.0 GiB) onto the two non-recorder builders (`prodesk5` at `.153`, `gmktec` at `.229`):

```sh
K=./subprojects/confirmation-wall/kernel2
lean=$(nix build --builders '' --no-link --print-out-paths "$K#lean")
for host in 192.168.8.153 192.168.8.229; do
  nix copy --to "ssh-ng://kevin@$host?remote-program=/nix/var/nix/profiles/default/bin/nix-daemon" "$lean"
  ssh "kevin@$host" "$lean/bin/lean" --version
done
```

For daemon distribution to just those two machines (join entries with `;` so literal newlines do not break the signing hook's `NIX_CONFIG`; check logs for `building ... on ...` since a successful run can mean local fallback):

```sh
builders=$(grep -E '192\.168\.8\.(153|229) ' /etc/nix/machines | paste -sd ';')
nix flake check --builders "$builders" -L ./subprojects/confirmation-wall/kernel2
```

If `nixremote` SSH startup fails, test the key and host keys as administrator (`sudo nix store info --store "ssh-ng://nixremote@$host?ssh-key=/etc/nix/remote-builder_ed25519"`). Authorized keys live in `~/repos/Homelab/roles/nix-remote-builder/defaults/main.yml`; desktop host keys live in `~/repos/dotfiles/hosts/desktop/system.nix`. Keep remote users untrusted.

### Desktop and homelab measurements

Single-thread serial execution of the same signed `readiness` executable (`mmpods`, 55.8 MiB closure) took 0.89 s on the desktop (`i5-11400`, 6c/12t), 1.53 s on `gmktec` (`Ryzen 5 3500U`, 4c/8t), and 1.68 s on `prodesk5` (`i5-8500T`, 6c/6t). Prefer the desktop for short critical paths and `gmktec` for long independent synthetic shards; reserve `prodesk7` for recording.

### GPU workloads

The desktop RTX 3080 (10 GiB) is available for batched embeddings, reranking, and dense numerical sweeps. Benchmark against CPU on synthetic inputs (including transfer time, peak VRAM, and output agreement) before adding a GPU dependency. Keep exact scoring, hashes, and clocks on CPU.

## Local Space & Reference Restore

The desktop root filesystem (458 GiB total) had 199 GiB free after Stage 6 cleanup on Dec 16, 2026 (EST). Never delete original recordings. Verify that desktop [capacity alarms](cluster.md#capacity-guard) are visible before starting large jobs (`nix run .#diskguard -- --test-alarm`).

- **Hyperliquid archive:** `prodesk7:/home/kevin/terabox_upload/` holds 63.04 GiB in split tar files (`fills_by_block` and `raw` seven parts each, `snapshots` four) plus `hl-archive-meta.tar.zst`. [All 19 checksums passed on December 15](../audit/context/2026-12-15-wave18-local.md#relocated-archive-integrity). Preserve all files and `SHA256SUMS`; recheck with `ionice -c 3 nice -n 19 sha256sum --strict -c SHA256SUMS` there before use. No independent cloud backup established. [IBIT access scope](research/sources.md#live-edge-source-gates).
- **Stage 6:** The original synthetic run directories `c64-reference` and `c64-reference-mpfr` were retired after archive verification. [Restore before replay](#reference-restore). They have distinct numerical semantics and permissions; avoid hard links between them. Keep the tracked [`audit/stage6/`](../audit/stage6/) evidence in place: [Kernel2 readers](../subprojects/confirmation-wall/kernel2/ocaml/test/local_gate.ml) still use it.
- **Scratch:** `data/preview`, `data/crossmachine` and empty `data/tmp*` directories are candidates for cleanup under the [December 15 plan](../audit/decisions.md). Preserve `data/holdout`, `data/databento`, live recordings and ledgers.
- **Secondary candidate (`data/` derived Parquet tables):** 3,379 pre-November 2026 derived book snapshots account for 14.35 GiB. Keep them until offline rebuild from eligible raw hours preserves hours, values, and artifact hashes.

### Nix store space

`du -sh /nix/store` measures allocated space. After builds finish, `nix-store --gc --print-roots` lists what keeps paths live and `nix-store --gc --print-dead` lists collection candidates. Both are inspection commands. `nix-store -q --roots STORE_PATH` traces a particular dependency to its owners.

Check `/run/current-system`, the active Home Manager generation and standalone user profiles separately. An older profile can retain a second set of applications. An editor's `ocamllsp` process can retain its launch environment through `/proc/PID/environ`. The [editor shell](../nix/devshells.nix) keeps Lean and Python out of that environment. Check the process name and working directory; avoid dumping its environment.

For attribution, use `nix-store -qR` on each root and count each store path once, starting with the active system. Pass the ordered paths to a single `du` invocation to count hard-linked files once too. Adding `nix path-info -Sh` totals double-counts shared dependencies. A profile's incremental size estimates potential savings only if no other roots need those files.

### Reference restore

Under `/mnt/shared/moneymachine/` on `/dev/sda3`:

- `c64-wave8/` holds the 25.52 GiB deduplicated SquashFS archive `c64.sqfs` (18,778 files, 7,192 duplicates), the original `source-stat.tsv`, and their `SHA256SUMS` ([restore evidence](../audit/context/2026-12-12-c64-restore.md)). The [reader probe](../audit/context/2026-12-13-c64-reader.md) passed on one item per market. [B4 Part 1](../audit/context/2026-12-15-kernel2-desktop-checks.md) subsequently passed on all non-window streams.
- `c64-reference-v2/` holds the separate 23.59 GiB sealed v2 reference. It is **not** in the Wave 8 archive.
- `run-records/` holds the [generator and replay logs](research/confirmation-wall/b4-v2-reference.md#desktop-service) and the original launcher for provenance only.

**Keep both archive copies.** `prodesk7:/home/kevin/moneymachine-c64-wave8/` holds the independent backup of all three files. After [Kernel2 Part 2](research/confirmation-wall/b4-v2-reference.md#desktop-service) passed and both copies passed strict SHA-256 checks, the two `data/stage6` trees and `restore-a`/`restore-b` were retired on Dec 16, 2026 (EST).

Restore and verification procedure on a separate device:
1. Check `c64.sqfs` and `source-stat.tsv` against the [recorded digests](../audit/context/2026-12-12-c64-restore.md). Extract `c64-reference` and `c64-reference-mpfr` separately under `restore-a` and `restore-b`. Check each tree's `SHA256SUMS` against its recorded digest, then run `sha256sum --quiet --check --strict SHA256SUMS` in each tree.
2. Compare the complete path sets against `source-stat.tsv` (path, type, octal mode, numeric `owner:group`, fractional Unix `mtime`, size), resolving only beneath each restore root.
3. Replay saved modes (`Unix.chmod`) and exact decimal mtimes (`touch -cmh --date=@SECONDS` without float rounding, since SquashFS stores whole seconds and unprivileged extraction strips group-write bits).
4. Recheck all restored metadata against `source-stat.tsv`. Use the restored paths in place of the original `data/stage6` paths.
