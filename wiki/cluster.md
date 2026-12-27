# Live workloads on the homelab cluster

The recorders and the mirror run on the homelab's k3s cluster (1.36, containerd 2.3), so this desktop PC can be off without stopping them.

Section 1 describes what the Homelab repository (Flux) provisions; sections 2, 5, and 6 describe what this repository builds and runs against it.

## 1. Homelab objects

- **Namespace** `moneymachine-live`, Pod Security `enforce: restricted`. No licensed kernel-only data is mounted in it.
- **PriorityClass** `moneymachine-live`: value $-50$, `preemptionPolicy: Never`, so homelab services always win.
- **PVCs** (`local-path`, `ReadWriteOnce`, bound on `prodesk7`, not backed up): `hl` 50 GiB (retained; its old recorder retired 2026-11-22), `sources` 5 GiB, `datalayer` 20 GiB, `ws` 300 GiB (not mirrored—its only copy, by human choice on 2026-11-14), `thesis` 20 GiB, `agent` 20 GiB. Every SQLite ledger lives on one of these local volumes, never on NFS.
- **PV and PVC** `mirror`: NFS export from this desktop (`/srv/moneymachine/mirror`), `ReadWriteMany`, 200 GiB. This PC's NixOS configuration exports that directory beside `inputs` and `results`. It holds the only copy of the mirrored live data.
- **Secret** `datalayer-keys`, created out-of-band with `kubectl` from a local file outside Git: one key `.keys.env` holding `BLS_API_KEY`, `BEA_API_KEY`, `EIA_API_KEY`, and `SEC_USER_AGENT` (matching the feeds' declared `auth`). No `DATABENTO_API_KEY` and no FRED key.
- **RBAC**: ServiceAccount `deployer` (kubeconfig at `~/.kube/moneymachine-live.yaml`) may create, get, list, watch, update, patch, and delete statefulsets, jobs, cronjobs, and pods; read pods/log and events; and read PVCs and the quota. It cannot read Secrets, and its scope is `moneymachine-live` only. Workload pods run as ServiceAccount `live` with no permissions and `automountServiceAccountToken: false`.
- **NetworkPolicies**: deny all ingress and egress by default; allow egress on TCP 80 and 443 to `0.0.0.0/0` except private/LAN ranges (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `100.64.0.0/10`, `169.254.0.0/16`), plus DNS to `kube-dns`. IPv6 egress is denied. No homelab service or licensed-data host is reachable from the pods.
- **ResourceQuota**: 12 pods, 6 CPU, and 12 GiB memory requested.

## 2. Workloads (`ops/workloads.nix`, applied via `nix run .#apply`)

Workloads are defined declaratively in [`ops/workloads.nix`](../ops/workloads.nix), boundary-checked by [`ops/validate-workloads.nix`](../ops/validate-workloads.nix), and deployed with `nix run .#push` and `nix run .#apply` ([OCaml deployer](../ops/deploy/apply.ml)). The in-pod writer and desktop verifier share [`ops/maintenance/mirror.ml`](../ops/maintenance/mirror.ml).

| Name | Kind | Command | Volumes | Secret | Grace |
|---|---|---|---|---|---|
| `sources` | StatefulSet | `python -m ingest sources-record data/sources_live` | `sources` (rw) | none | 300 s |
| `datalayer` | StatefulSet | `python -m ingest datalayer-record data/datalayer` | `datalayer` (rw) | `datalayer-keys` | 300 s |
| `ws` | StatefulSet | `mmrec run data/ws` ([recorder spec](systems/recorder.md)) | `ws` (rw) | none | 30 s |
| `vault` | CronJob, hourly at `:07` | `mmvault run data/ws --user 0x53375ca9…2a06` ([vault spec](systems/vault.md)) | `ws` (rw) | none | 30 s |
| `mirror` | CronJob, every 10 min | `mirror mirror` (section 5) | `hl`, `sources`, `datalayer` (ro); `thesis`, `agent`, `mirror` (rw) | none | 600 s |

- Each volume mounts at its repository path (`hl` at `data/live`, `sources` at `data/sources_live`, `datalayer` at `data/datalayer`, `ws` at `data/ws`, `thesis` at `data/thesis`, `agent` at `data/agent`), so commands match local paths.
- All workloads run on `prodesk7` (`kubernetes.io/hostname` selector) with `moneymachine-live` priority, as uid `1000`, gid `100`, read-only root filesystem, and exec-form commands (no shell wrapper). All are restricted pods with `RuntimeDefault` seccomp and AppArmor profiles.
- **One writer per directory.** Each writer holds an exclusive `flock` on a lock file in its directory and exits if it is already held. Never force-delete a pod on an unreachable node until the node is confirmed down.
- **Stopping.** On `SIGTERM`, recorders stop between polls; waits wake on `SIGTERM`.
- **Retries.** A rollback never reruns a consumed date.
- **Clocks.** `sources` logs the node kernel's NTP error bound (`adjtimex`: `maxerror_ms`, `esterror_ms`, `unsynced`) every cycle as source `"clock"`, key `"kernel"`. This is a bound reported by the kernel's NTP daemon, not an offset against an external clock or a proof of freshness. Clock-health checks require `unsynced` false and `maxerror_ms` under 1000.
- **Image** `moneymachine`, built by `nix build .#image`, pushed and pinned by digest: the tracked repository at `/app/repo`, a lean Python 3.13 environment, `coreutils`, `util-linux`, `sqlite`, `cacert`, `mmrec`, `mmvault`, `mirror` (only that program of `mmops`), and writable `emptyDir` mounts at `/tmp` and `/scratch` (2 GiB cap each). `/bin/sh` and `/usr/bin/env` are included.
- **Requests and limits**: `ws` requests `250m` CPU and `512Mi` memory (`1Gi` limit); other recorders request `100m` and `256Mi` (`512Mi` limit); mirror jobs request `200m` and `256Mi` (`512Mi` limit). Capacity alarms: section 5.
- **Availability.** One node (`prodesk7`) holds every volume, so an outage stops all recording and its local disk holds the only copy of anything not yet mirrored. No second host records.

## 5. The mirror on this PC: the live data's only copy

The `mirror` CronJob (`concurrencyPolicy: Forbid`) runs every 10 minutes (`mirror mirror`, [`ops/maintenance/mirror.ml`](../ops/maintenance/mirror.ml)). Any failed check stops the run:

- Outside sandbox workspaces (`work/`), day files (`*.jsonl`) only grow: one that shrank, changed below its mirrored length, or vanished from the source is refused.
- The mirror captures day-file sizes before listing other files (including `raw/`) and copies only those prefixes. The datalayer writes each body before its row, so every row in a copied prefix has its body listed. Later rows and new day files wait for the next run. No history is parsed; malformed lines are copied as bytes, not refused.
- Every copy's bytes are compared with the source's over the same length.
- SQLite ledgers outside workspaces are point-in-time snapshots (`sqlite3` backup API) that must pass `PRAGMA integrity_check`; a previously mirrored ledger vanishing is refused, as for day files.
- Other files, including everything inside a `work/` workspace regardless of suffix, are copied whole when their size or `mtime` changes; disappearance during enumeration, copying, or source comparison omits them from the new manifest without publishing an unchecked copy. Writers' transient `*.tmp`, locks, and SQLite sidecars (`-wal`, `-shm`) are excluded.
- A mirrored file shorter than its manifest entry is refused.

Pull-only copies, append-only prefixes, a manifest published last, and checked SQLite snapshots are preservation choices: they keep prior bytes and separate a live writer from its verifier. They bound no throughput, backlog, or recovery point, and a valid old mirror is no proof of freshness.

### Publication and verification

Check actual manifest ages. On December 21 the writer took 16m53s over Tailscale, longer than its ten-minute schedule. All five volumes passed desktop verification in 23.85s. A successful check alone says little about lag.

`prodesk7` re-hashes every previously recorded day prefix at source on each mirror run, even if its metadata is unchanged. A volume's `MANIFEST.json` lists file sizes, source mtimes (nanoseconds), SHA-256 hashes and source filesystem capacity. The desktop's `mm-mirror-verify.timer` runs `mirror verify` daily on `/srv/moneymachine/mirror` and catches up after downtime. It needs no source mounts. It checks all five manifests, hashes every listed file locally (only the committed prefix for days) and runs read-only `PRAGMA integrity_check` on each SQLite snapshot.

The writer stages replacements while readers can still use the old generation. It holds an exclusive POSIX record lock on `.<volume>.lock` in the export root for the replacement renames and final manifest publication. The verifier takes the corresponding shared lock before reading each manifest and holds it through that volume's checks. Day files can grow concurrently: a writer never rewrites the committed prefix.

Keep the lock inodes stable and use NFSv4 with server-side locking. Only the lock files need write access on the desktop: a synthetic cross-host probe admitted a conflicting NFS writer on first open with a local `O_RDONLY` descriptor. `O_RDWR` prevented that conflict. This is **per-volume** exclusion, not a transaction across volumes or crash-atomic multi-file rename. A crash during publication can leave a mismatch; verification fails closed. Check the writer and preserve both copies before investigating.

`mm-mirror-verify-failed.service` alerts immediately on failure or timeout. Only a successful run updates the desktop state stamp (`%S/moneymachine/verified`). The hourly guard independently alarms if the stamp is missing, future-dated or older than 26 hours. A successful scan of an old copy cannot clear a stale source report.

```sh
systemctl --user start mm-mirror-verify.service
journalctl --user -u mm-mirror-verify.service -n 20
systemctl --user list-timers 'mm-*'
```

When this PC is off, mirror runs fail and the next run catches up. Until then, `prodesk7`'s volumes hold the only copy of anything newer.

### Capacity guard

[`ops/maintenance/diskguard.ml`](../ops/maintenance/diskguard.ml), run hourly by `mm-diskguard.timer` (declared in [`ops/units.nix`](../ops/units.nix), the flake's `homeManagerModules.default`, also available as `nix run .#diskguard`), alarms when **available bytes or inodes are at or below 20% of the filesystem's total**. One fifth is a precautionary choice, not a response guarantee: it leaves a substantial minority of each filesystem for intervention and scales with the real filesystem, at the cost of earlier alarms. At constant growth $g$ on capacity $C$ it leaves $0.2C/g$ of time, which requires detection delay plus human response time to stay below that margin; neither is measured, and a burst can exhaust the reserve.

The guard measures this PC's `data/` and `/srv/moneymachine/mirror` directly and checks all five `prodesk7` volumes through their manifests' `capacity` counters and `taken` timestamp. These are real filesystem capacities, not local-path PVC requests (which do not enforce disk quotas). Byte availability excludes blocks reserved from the writer (`statvfs.f_bavail`); inode availability uses `f_favail`. Missing, malformed, future-dated, or older-than-30-minute reports and unmeasurable filesystems also alarm. Nothing stops copying or deletes recordings.

Each unhealthy check logs its reasons to the user service's journal and sends a **critical, non-expiring desktop notification** with `notify-send`; it repeats hourly until healthy rather than suppressing an acknowledged alarm. The guard's exit status ([`capacity.ml`](../ops/maintenance/capacity.ml)) is 0 when healthy, 1 when an alarm was raised **and delivered**, and anything else (2 for a notification that failed, a crash, a missing program) when the guard itself failed. `mm-diskguard.service` sets `SuccessExitStatus=1`, so a delivered alarm is a successful run, and `OnFailure=mm-diskguard-failed.service`, which sends its own critical notification ("disk guard could not run", bounded by a 60 s start timeout). Both notifications go through the same session bus, so a dead bus silences both, and a timer that never fires is seen by nobody. [`units_test.ml`](../ops/maintenance/units_test.ml) checks the units. The timer runs only while the human is logged in: **there is no off-PC alarm**. Missing reports alarm after login. Thirty minutes is a tolerance of three ten-minute mirror periods; with the hourly checker, nominal stale-alarm delay while logged in is up to $30 + 60 = 90$ minutes plus scheduling delays. Notification delivery failure fails the service and so starts the failure alarm. Deployment must verify that the human actually sees the alarm.

### Coordinated rollout

Apply the new image to `mirror` alone; let any previous writer finish. After the lock-aware writer has published the five volumes, update the desktop's `moneymachine` flake input and activate Home Manager. Require a successful local run and enabled timer before deleting the old `mirror-verify` CronJob (`apply` does not prune). To roll back, restore the previous desktop generation, drain the local verifier, then apply `mirror` and `mirror-verify` from the previous revision with the previous digest. Never run the local verifier alongside a writer that ignores the locks. The `volume-table` check binds the writer, verifier and guard to the same five volumes.

Check the visible alarm (injects an in-memory test result; expected exit 1):
```sh
nix run .#diskguard -- --test-alarm
```

## 6. Tests and remote builders (no live workloads)

`nix run .#test` from the worktree runs the full suite in five steps:
```sh
nix flake check -L                 # sandboxed checks on local + remote Nix builders
nix develop -c pytest -m local     # machine-local Python tests (real data/, process kills, git history)
nix run .#guard -- pre-commit      # staged audit append-only, symlink, and progress-cap checks
nix run .#guard-tests              # repository guard refusal tests in disposable clones
nix run .#workload-tests           # deployer and manifest boundary mutation tests
```

A Nix flake sees only tracked files, so `git add -N` new ones first. `nix build -L .#checks.x86_64-linux.<name>` runs one check, and `nix log <drv>` shows a failure's full output.

- **Root flake checks** (`flake.nix`, `checks.x86_64-linux`):
  - **Python & data fabric:** `style` (Ruff + `ty`), `fabric`, `ingest`, `ops`.
  - **OCaml & wiki:** `mmfabric-tests`, `fabric-ocaml-style`, `ledger-transitions`, `pod-experiments`, `operations`, `mmrec-tests`, `recorder-style`, `mmwiki-tests`, `wiki-style`.
  - **Lean proofs:** `fabric-proofs` (`services/proofs`), `ledger-model-replay` (OCaml ledger traces through the Lean model), `lean-proofs` (`subprojects/confirmation-wall/reference`).
  - **Manifests, papers, & repo hygiene:** `workload-boundaries`, `volume-table`, `feed-plan`, `deployer`, `archive-fixture`, `progress-cap`, `whitepapers`, `whitepaper-copies`.
- **The `local` pytest marker** (`pyproject.toml`): tests that need this PC (reading real `data/`, killing forked processes, or reading git history). `nix flake check` skips them; `nix run .#test` runs them here.
- **Builders:** the three nodes (`prodesk5`, `gmktec`, `prodesk7`) are Nix remote builders for this PC. `prodesk7` holds every live recording, so its builds run inside `mmtest.slice` (5 GiB memory with no swap, CPUs 0–9, idle CPU weight, I/O caps) with `ProtectHome` and PVCs/k3s inaccessible; Nix's sandbox isolates everything else. Nothing of the project is kept on a node outside the Nix store.

For [build placement](operations.md#compute-placement), the configured builder limits are $2 \times 4$ cores on `gmktec` (speed factor 2), $2 \times 3$ on `prodesk5`, and $1 \times 4$ on `prodesk7`. These are scheduling settings, not measured throughput. Favor `gmktec` for independent builds and synthetic shards, and keep memory-heavy jobs off `prodesk7`. For distributed experiments, fix packet IDs before sharding, merge in packet order, and verify against single-host replay.
