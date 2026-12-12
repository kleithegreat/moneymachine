# Operations & Commands Reference

Quick-reference guide for building, testing, ingesting data, running the Wiki, and inspecting the live cluster.

## Local space review

December 12, 2026, after Docker cleanup: 105,989,840,896 bytes available
out of 491,109,457,920 on the shared ext4 filesystem. The [20% reserve](../CLUSTER.md#capacity-guard)
leaves **7.23 GiB** of working room. The hourly alarm previously failed to
deliver via `notify-send`; verify a visible alert before a large job.

**Best candidate: identical files in two frozen synthetic references.**
`data/stage6/c64-reference` and `data/stage6/c64-reference-mpfr` have
different numerical semantics. The original and MPFR runs are both
evidence. Their `SHA256SUMS` hashes begin `1d5456ed` and `975cfa6f`
respectively, matching the [historical record](../audit/decisions.md).
Running `sha256sum --quiet --check --strict SHA256SUMS` in each succeeded.
Grouping the verified `.zst` files across both lists by digest and byte
length gives this estimate, before filesystem rounding and index costs:

| Streams | Count | Bytes | GiB |
|---|---:|---:|---:|
| Stored (one link per file) | 12,480 | 50,529,946,063 | 47.06 |
| Distinct content | 5,964 | 27,343,768,274 | 25.47 |
| Repeated content | 6,516 | 23,186,177,789 | 21.59 |

These are already Zstandard streams. Avoid in-place hard links: the
trees have different write permissions and a write could alter both.
Test an immutable deduplicating archive on synthetic duplicate and
near-duplicate fixtures. Stage the full archive **on another volume**,
keeping both path maps, modes, manifests, logs and checksums. Restore
both trees independently, verify the original lists plus unlisted files,
and test the readers and backup before considering any local replacement.
The table measures potential savings; no files were removed.

Wave 7: `nix build --no-link --print-out-paths .#checks.x86_64-linux.archive-fixture`
returns a log. The [OCaml fixture](../ops/archive_fixture.ml) compares two
SquashFS images built with data compression off. Duplicate elimination
reduced 1,052,672 to 790,528 bytes, exactly one 256 KiB duplicate. Different
modes, near-duplicates and manifests survived separate extractions. Changing
one restored copy left the other intact. This verifies a method on invented
bytes only. The local `.#diskguard -- --test-alarm` failed with D-Bus
`ServiceUnknown` for `org.freedesktop.Notifications`; verify desktop delivery
before bulk work. A successful non-alarm service run does not exercise delivery.

**Secondary candidate: derived book tables.** Metadata for 3,379
pre-November 2026 Parquet snapshots accounts for 14.35 GiB allocated.
3,298 have 24 nonempty raw hour files, 64 have 23 and 17 have 13.
File presence does not establish rebuild parity. The [writer](../ingest/archive.py)
records source hours and [Kernel2](../subprojects/confirmation-wall/kernel2/ocaml/archive/reader.ml)
rejects absent tables when raw hours exist. Keep these in place until an
offline rebuild from eligible inputs preserves hours, values and any
referenced artifact hashes. Preserve original recordings. Local build
caches in the checked source directories were under 3 MiB.

## Synthetic retrieval

`nix run .#fabric-bench` writes 512 deterministic 8 KiB objects in a
temporary store and checks returned bytes, revisions and retraction fallback.
ASOF previously ran a full PIT scan per candidate. It now resolves each
visible key once per query, retaining the last input on equal ranks and
equal event times. Filter quality and withdrawals **after** ranking so a
bad winner cannot resurrect an earlier version. See [parity cases](../fabric/ocaml/test/pit_test.ml).

One local run per implementation, operations/s including validation and
warm payload fetch, 1,024 queries per size:

| Rows | ASOF before | ASOF after | PIT after |
|---:|---:|---:|---:|
| 64 | 8,668 | 18,751 | 22,214 |
| 256 | 1,349 | 15,263 | 22,884 |
| 512 | 363 | 11,196 | 20,822 |

Warm reads alone also varied (12,505 vs 21,043/s); the timing ratios
are indicative, not controlled speedup estimates. After the change new
and repeated puts measured 10,789 and 9,678/s. No cold storage, indexing
across queries, text search or production traffic was measured.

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

# Static endpoint counts, registry coverage and credential checks (no keys)
nix eval --raw .#checks.x86_64-linux.feed-plan.text | jq .

# Inspect table counts and ledger status
python -m fabric --root data/fabric status

# Run all causal, provenance, retraction, and hash-chain invariants
python -m fabric --root data/fabric audit

# Use separate synthetic or explicitly released input directories
python -m fabric --root data/fabric ingest-datalayer --live-dir "$POLL_FIXTURE"

# Ingest Hyperliquid Parquet archives or WS .jsonl(.zst) captures
python -m fabric --root data/fabric ingest-hl-ws --input "$BOOK_FIXTURE"

# Pre-score inventory: one synthetic or explicitly released single-coin
# mmrec l2Book JSONL stream, half-open event interval and gap threshold in ms
nix run .#mmfabric -- book-coverage TEST 1700000000000 1700000060000 5000 < "$ONE_COIN_JSONL"

# Launch scoped FastMCP server for an agent pod
python -m fabric --root data/fabric mcp --pod-id pod_b --blinding BLINDED_ENTITIES

# Direct OCaml CAS CLI (`mmfabric`)
printf 'raw-bytes' | nix run .#mmfabric -- cas-put --root data/fabric
nix run .#mmfabric -- cas-verify --root data/fabric <sha256>
nix run .#mmfabric -- cas-get --root data/fabric <sha256>
```

The [feed plan](../ops/feed-plan.nix) runs when evaluating the image.
It checks unique names and literal endpoints, positive polling periods,
HTTPS, credential destinations and the GDELT discovery rule. A registry
entry ending in `/` covers that directory; a named endpoint matches exactly.
Review `unregistered` before rollout: missing attribution on anonymous
polls is reported, not blocked. Counts say nothing about key availability,
successful polls or license eligibility.

`book-coverage` accepts pre-November 2026 clocks. Select eligible inputs
before invoking it. For one recorder channel containing multiple coins use
`--multiplexed` to count and skip other coins. Keep fast and deep channels
separate. Otherwise mixed coins fail, as do malformed envelopes or invalid
timestamps in either mode. Only envelope timing is checked, not depth or tradability.
Group by coin and exchange millisecond, compare serialized `msg.data` and
exclude conflicting groups from gap calculations. This can count distinct
same-ms updates as conflicts. Consistent copies use earliest receipt.
Event gaps include records without receipts. Known gaps use `max(event,recv)`
strictly before stop; both include the two edges. Empty coverage is a
full-window gap. A negative lag is a clock diagnostic. The whole-window
inventory must never be used to filter historical decisions.

## 4. Live Homelab Cluster (`moneymachine-live`)

Full Kubernetes & mirror runbook lives in [`../CLUSTER.md`](../CLUSTER.md):

```bash
KUBECONFIG=~/.kube/moneymachine-live.yaml kubectl -n moneymachine-live get pods,jobs,cronjobs
```
