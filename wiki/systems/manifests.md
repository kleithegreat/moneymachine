# Source manifests

A source manifest (`fabric/manifests/*.yaml`) declares a source's modality, storage tier, temporal semantics, polarity, license class, entity resolvers and quality SLA. A manifest is a contract, not evidence that a feed is deployed.

```bash
nix run .#mmfabric -- validate-manifests                    # default: fabric/manifests
nix run .#mmfabric -- validate-manifests --manifests "$DIR"
```

The validator ([`manifest.ml`](../../services/storage/src/manifest.ml)) prints a JSON summary keyed by `source_id`, in file-name order, and exits 1 with one line per problem. It reports every invalid field in every file, plus repeated `source_id`s.

## Relation to the Pydantic model

[`fabric/manifest.py`](../../fabric/manifest.py) stays as the Python loader for `python -m fabric init` and the adapters. The OCaml validator reads YAML as PyYAML's `SafeLoader` does (YAML 1.1: `cadence: 60`, `1:30`, `yes` and `2026-01-01` are not strings) and accepts no manifest that Pydantic rejects. [`test_manifest.py`](../../fabric/tests/test_manifest.py) checks this, and that both give the same report for the shipped manifests.

The OCaml validator rejects some input that Pydantic accepts:

| Input | Pydantic | OCaml |
|---|---|---|
| Timestamp without an offset, date only, or a number | naive datetime, midnight, or Unix seconds | RFC 3339 with seconds and `Z` or `±HH:MM` only |
| Timestamp before 1823-11-12 or after 2116-02-20 | any year 1 to 9999 | error (outside a 63-bit nanosecond `Time_ns.t`) |
| Quoted number, `1e3`, hex, sexagesimal, `.inf` for `max_freshness_lag_hours` | coerced | plain decimal only, finite and `> 0` |
| `1`, `0`, `"true"`, `y` for a boolean | coerced | plain YAML boolean only |
| A key given twice | last value wins | error |
| Anchors, aliases, explicit tags, merge keys | resolved | error |
| A NUL character or `\0`-style escape | kept | error (the libyaml binding would truncate it) |
| Missing directory | empty report | error |
