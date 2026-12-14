# Operations & Commands Reference

Quick-reference guide for building, testing, ingesting data, running the Wiki, and inspecting the live cluster.

## Local space review

December 12, 2026, after Docker cleanup: 105,989,840,896 bytes available
out of 491,109,457,920 on the shared ext4 filesystem. The [20% reserve](cluster.md#capacity-guard)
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
The [full restore trial](#reference-restore) uses a separate device.

Wave 7: `nix build --no-link --print-out-paths .#checks.x86_64-linux.archive-fixture`
returns a log. The [OCaml fixture](../ops/archive_fixture.ml) compares two
SquashFS images built with data compression off. Duplicate elimination
reduced 1,052,672 to 790,528 bytes, exactly one 256 KiB duplicate. Different
modes, near-duplicates and manifests survived separate extractions. Changing
one restored copy left the other intact. This verifies a method on invented
bytes only. A later `.#diskguard -- --test-alarm` reached the desktop
notification service; human visibility still needs confirmation.

**Secondary candidate: derived book tables.** Metadata for 3,379
pre-November 2026 Parquet snapshots accounts for 14.35 GiB allocated.
3,298 have 24 nonempty raw hour files, 64 have 23 and 17 have 13.
File presence does not establish rebuild parity. The [writer](../ingest/archive.py)
records source hours and [Kernel2](../subprojects/confirmation-wall/kernel2/ocaml/archive/reader.ml)
rejects absent tables when raw hours exist. Keep these in place until an
offline rebuild from eligible inputs preserves hours, values and any
referenced artifact hashes. Preserve original recordings. Local build
caches in the checked source directories were under 3 MiB.

### Reference restore

Wave 8: `/mnt/shared/moneymachine-c64-wave8` on `/dev/sda3` holds the
27,398,238,208-byte `c64.sqfs` (18,778 files, 7,192 duplicates), the
original `source-stat.tsv` and their `SHA256SUMS`. [Restore evidence](../audit/context/2026-12-12-c64-restore.md).
Compared with about 47.16 GiB of original files, the image is 25.52 GiB.
The two extractions are test copies on that same disk. Keep both originals
until an independent backup and the application readers are verified.
No local space reclaimed. The [application-reader probe](../audit/context/2026-12-13-c64-reader.md)
replays one item per market after verifying both manifests. That probe
does not substitute for a full replay or an independent backup (a full
read-only `b4-local` replay on `/mnt/shared` ran past `N1/gen-173` with zero
mismatches or decoder errors during Wave 9 and remains to be completed before
any archive cutover).

1. Check both digests. Extract `c64-reference` and `c64-reference-mpfr`
   separately under `restore-a` and `restore-b`. Run
   `sha256sum --quiet --check --strict SHA256SUMS` in each tree.
2. Compare the complete path sets against the TSV. Columns are path,
   type, octal mode, numeric owner:group, fractional Unix mtime and size.
   Strip `data/stage6/` and resolve only beneath the corresponding restore
   root. Verify type, ownership, file size and whole seconds before repair.
3. Replay the saved modes and exact decimal mtimes on the copies only.
   The trial used OCaml `Unix.chmod` and GNU `touch -cmh --date=@SECONDS`
   without rounding through a float. SquashFS stores whole seconds and
   unprivileged extraction stripped group write on 6,260 files.
4. Recompare metadata for every entry. With the originals available,
   `rsync -anric --modify-window=-1 --delete SOURCE/ RESTORE/` should
   print nothing. Keep `-n` (dry run). This includes unlisted logs.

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
across queries, text search or production traffic was measured in Wave 7.

Wave 8 (`4e65d16`): reusing an immutable index **at one cutoff** changed
4,096-row ASOF from 1,963 to 8,798/s and PIT from 10,051 to 34,556/s
(1,024 warm queries each, parity checked). Building 16 indexes took
16.6 ms total. Rebuild on a different cutoff or input snapshot; the
indexed numbers exclude construction. The [native smoke](research/experiments.md)
gave Brier .0625 versus .25 on one constructed case, a wiring check only.

## Compute placement

For small edits run `nix build --builders '' --no-link .#checks.x86_64-linux.pod-experiments`
or the affected check. For a broad cold build, let Nix distribute independent
derivations. The [builder limits](cluster.md#6-tests-no-live-workloads)
apply per host. Remote cache misses and closure transfer can outweigh a
short compile. Keep proof work local when remote caches are cold.

### Kernel2 checks

For the [Kernel2 subflake](research/confirmation-wall/index.md#working-on-kernel2)
use the desktop command below. `engine-proofs` requires the desktop's
`native-optimized-desktop` feature. Lake schedules modules within that
one derivation. Keep one cold proof build active at a time: a single S1
witness used about 6 GiB peak RSS on gmktec. Overlapping the old policy
rebuild with another proof build triggered systemd-oomd on the desktop.
The native and proof branches now share runtime elaboration; tests,
style and local tools reuse one native build. Proof fixtures use writable
copies of the checked Lake output.

Desktop wall seconds, one clean run per revision with toolchains cached,
`--builders '' --max-jobs 2`. The baseline used `--cores 2`; the new run
used `--cores 6` and passes `NIX_BUILD_CORES` to `LEAN_NUM_THREADS`.
New project derivations forced misses; no store paths were deleted.

| Check | `8c788bd` | After |
|---|---:|---:|
| `engine-proofs`, including runtime | 229.0 | 80.2 |
| `Engine.Laws` | 160 | 0.743 |
| Slowest module | `Engine.Laws` 160 | `Engine.Witnesses.Orders` 32 |
| `mm2-tests` | 326.6 including policy | 19.7 |
| Compiled policy | 312.1 inside tests | 26.0 standalone |
| `engine-proofs-fixtures` after proofs | 29.0 | 4.0 |
| Full subflake | 561.1 | 87.1 |

Module timings come from `proofs.txt`; other intervals use timestamped
Nix logs and a timer around the old protected test. The fixture interval
includes scheduling gaps. Jobs overlap, so don't add the rows. Runtime
elaboration took 9.9 s; the proof branch then took 70.3 s alongside the
native build and tests. The daemon's anonymous memory peaked at 10.8 GiB
in one-second samples. Load and thread settings differed between runs.

To seed the pinned Lean closure (3.0 GiB) on the two non-recorder hosts:

```sh
K=./subprojects/confirmation-wall/kernel2
lean=$(nix build --builders '' --no-link --print-out-paths "$K#lean")
for host in 192.168.8.153 192.168.8.229; do
  nix copy --to "ssh-ng://kevin@$host?remote-program=/nix/var/nix/profiles/default/bin/nix-daemon" "$lean"
  ssh "kevin@$host" "$lean/bin/lean" --version
done
```

For daemon distribution, select just those two machines. Join the entries
with a semicolon: literal newlines break the signing hook's `NIX_CONFIG`.
Check for `building ... on ...` in the log; a successful check can also
mean local fallback.

```sh
builders=$(grep -E '192\.168\.8\.(153|229) ' /etc/nix/machines | paste -sd ';')
nix flake check --builders "$builders" --cores 6 --max-jobs 2 -L ./subprojects/confirmation-wall/kernel2
```

The cold filtered check passed in 88.1 s **locally**: both configured
`nixremote` connections failed at SSH startup. The role
forces `nix-daemon --stdio` and the desktop owns the private key. To
diagnose as an administrator, test the actual key and pinned host keys:

```sh
for host in 192.168.8.153 192.168.8.229; do
  sudo nix store info --store "ssh-ng://nixremote@$host?ssh-key=/etc/nix/remote-builder_ed25519"
done
```

If the authorized key or signing trust has drifted, verify the public
keys in `~/repos/Homelab/roles/nix-remote-builder/defaults/main.yml`,
then from `~/repos/Homelab` run
`ansible-playbook playbooks/nodes.yml --tags nix-remote-builder --limit gmktec,prodesk5`.
For stale desktop host keys, verify fingerprints out of band, update
`homelabNodes` in `~/repos/dotfiles/hosts/desktop/system.nix`, then run
`sudo nixos-rebuild switch --flake .#desktop --builders ''` from that
repository. Keep the remote users untrusted. No system changes were
needed for direct builds.

For a direct check, copy its derivation, then build on the selected host.
For example, with `K` and the Lean installation above:

```sh
host=192.168.8.229
drv=$(nix path-info --derivation "$K#checks.x86_64-linux.mm2-tests")
nix copy --to "ssh-ng://kevin@$host?remote-program=/nix/var/nix/profiles/default/bin/nix-daemon" "$drv"
ssh "kevin@$host" "/nix/var/nix/profiles/default/bin/nix --extra-experimental-features nix-command build --builders '' --no-link --max-jobs 2 --cores 3 -L $drv^out"
```

Remote substitutes stalled in the first trial. To seed dependencies from
the desktop, include the store paths printed by `nix-store -q --binding`
for `stdenv`, `nativeBuildInputs` and `buildInputs` of the check in the
copy. For the timed builds we also copied the signed `engine-runtime`
output and used `--no-substitute` remotely. With transfers excluded:

- prodesk5 (`--cores 3`): native build, tests and local tools passed
  in 51.5 s. Proof fixtures passed in 10.5 s with the desktop proof cache.
- gmktec (`--cores 4`): native build, policy and style passed in 108.4 s.

Prefer local checks for latency. The independent branches can free
desktop capacity during larger builds, but gmktec's policy run alone
took 79.1 s.

### Desktop and homelab measurements

Single low-priority `readiness` run per machine, identical signed Nix
output at `8731208`, excluding SSH and distribution. All three stdout
hashes matched the [frozen development replay](../audit/context/2026-12-12-wave8-results.md#s4b).

| Machine | CPU | Cores / threads | Elapsed |
|---|---|---:|---:|
| Desktop | i5-11400 | 6 / 12 | 0.89 s |
| gmktec | Ryzen 5 3500U | 4 / 8 | 1.53 s |
| prodesk5 | i5-8500T | 6 / 6 | 1.68 s |

This measures one serial OCaml experiment, not Lean or saturated throughput.
Prefer the desktop for a short critical path. For long independent runs
copy the signed executable closure once, then distribute fixed packet
ranges or independent experiments. `mmpods` needed a 55.8 MiB closure;
both nodes already had its runtime. Both now have Lean 4.34.0;
repeat the copy after remote garbage collection. Reserve prodesk7 for recording.

To repeat on a configured non-recorder node, get `OUT` with
`nix build --builders '' --no-link --print-out-paths .#mmpods`. Replace
`HOST` with its SSH address and `OUT` with that exact store path:

```sh
nix copy --to 'ssh-ng://kevin@HOST?remote-program=/nix/var/nix/profiles/default/bin/nix-daemon' OUT
ssh kevin@HOST /usr/bin/time nice -n 15 OUT/bin/readiness | sha256sum
```

This copies a signed runtime, not a checkout or data directory. Compare
stdout hashes, including the local result, before combining calculations.

### GPU workloads

The desktop RTX 3080 (10 GiB) is a candidate for batched embeddings,
reranking and dense numerical sweeps. Benchmark against CPU on synthetic
inputs including transfer time, peak VRAM and output agreement before
adding a GPU dependency. Keep exact scoring, hashes and clocks on CPU.

## 1. Development Environment & Full Verification

```bash
# Enter polyglot shell (OCaml 5.4, Lean 4.34, Python 3.13, DuckDB, Zstd, uv)
nix develop

# Root sandbox checks, then the offline experiments
nix flake check --builders '' --cores 3 --max-jobs 2
nix run .#fabric-smoke
nix run .#selection

# Type-check retained Python with the pinned ty 1.0 and run Ruff
nix build --no-link .#checks.x86_64-linux.style

# Verify moved confirmation-wall Kernel v2 sub-flake
nix flake check --builders '' --cores 6 --max-jobs 2 -L ./subprojects/confirmation-wall/kernel2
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
# Serve offline HTML + JSON Wiki on localhost:8080 (offline MathML + scrollable tables)
nix run .#wiki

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

### Poll coverage

`nix run .#feed-health -- --config venue/sources/datalayer.json --from 1700000000000 --to 1700086400000 < /dev/null`
reports all 644 configured feeds missing. Substitute synthetic or released
poll JSONL to measure attempts, HTTP 200 coverage, empty-200 vs payload coverage
(`empty_200_rows` / `payload_200_coverage`), latency, duplicates,
transport failures and gaps. The half-open interval is in milliseconds.
An index request does not establish payload receipt; a 200 does not
establish a usable observation. No live coverage has been inferred.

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

Full Kubernetes & mirror runbook: [cluster](cluster.md).

```bash
KUBECONFIG=~/.kube/moneymachine-live.yaml kubectl -n moneymachine-live get pods,jobs,cronjobs
```
