# Forecast ledger compatibility

Forecasts are stored separately from outcomes in an append-only, SHA-256 hash-chained SQLite database so claims are locked before evaluation. The [OCaml implementation](../../fabric/transition/ledger.ml) is the only writer.
Python callers use [`fabric.ledger`](../../fabric/ledger.py), which sends one
JSON request per call to `forecast-ledger` ([CLI](../../fabric/transition/ledger_cli.ml))
and keeps the old `ForecastLedger` API. A simulation sends one reading of its
injected clock per write; a live ledger reads the system clock under the write
lock. Python still normalizes `horizon_end` with `datetime.fromisoformat`, so
callers keep every timestamp spelling the retired Python writer accepted. Writes acquire an
immediate transaction before reading the clock. Roll back on failure. Enforce
$\text{submitted\_at} < \text{horizon\_end} \le \text{resolved\_at}$, reject clock rollback, and
store lowercase SHA-256 evidence identifiers. Keep live and simulated origins
separate. Legacy rows through `legacy_seq` stay in place but are untrusted.

## Proofs and model replay

[`Fabric/Ledger.lean`](../../fabric/lean/Fabric/Ledger.lean) models both tables as
lists in `seq` order, with the hash as a parameter. It proves that committed writes
only append and that a run never shrinks either table; that `verify_chain` equals the
chain property, which is prefix-closed and preserved by every write; and that, for a
hash injective on (content, previous hash) that never yields the genesis value, two
valid chains with the same head are equal. Holding the head hash therefore detects any
edit, insertion, deletion or reordering. Truncation of the newest rows still verifies.
The clock rule reads only the newest trusted row of each table; under the invariants
(`Good`) this equals checking every trusted reading, so committed writes carry
non-decreasing times. Every trusted forecast has `submitted_at < horizon_end`, and
every trusted resolution has `horizon_end <= resolved_at`. Legacy rows are outside
these rules. Input formats (probabilities, NUL, evidence digests, timestamp text) are
not modelled.

The `ledger-model-replay` check links the model to the writer.
`ledger-trace` ([source](../../fabric/transition/ledger_trace.ml)) runs 400 random
scripts through `Ledger`: simulated clocks with ties and rollback, duplicate IDs,
bad outcomes, and live ledgers with legacy rows dated 2000 or 2100. Each script also
tries raw `UPDATE`/`DELETE`, edits copies of the database, and dumps both tables.
`ledger-spec` replays each script through the same Lean `step` and `verify` that the
proofs cover, with free terms standing for hashes. It requires the same commit or
rejection kind, the same final tables, the same verdict on every edited copy, and a
one-to-one mapping from SHA-256 digests to terms. The SHA-256 values themselves are
rechecked by the Python differential test below.

## Replaying a chain

`ledger-parity NEW_DB_PATH` emits synthetic JSONL transitions. The
[differential test](../../fabric/tests/test_views_and_ledger.py) replays
original inputs with each recorded clock through `fabric.ledger` and
compares rows, hashes and aggregate scores. Both sides now run the native
writer, so the test also recomputes each stored hash, citation string and
`submitted_at` with Python's `json`, `hashlib` and `datetime`. Do not replay
normalized outputs: that would mask timestamp and serialization differences.
The retired Python writer is `5256d1b:fabric/ledger.py`; at the switch,
1,500 random scripts gave identical rows, hashes, exception types and scores.

Inputs outside the native subset below (non-finite floats or lone surrogates in
citations, NUL in identifiers) now raise `ValueError` instead of being written.
Error messages differ from the old writer's; exception types do not.

The hash uses compact, sorted, ASCII-escaped Python JSON. The native writer
requires valid UTF-8, escapes supplementary characters as surrogate pairs,
and rejects NUL in identifiers and targets. Integer literals must have
canonical spelling and at most 4,300 digits. Finite floats use shortest
round-trip digits, fixed notation at exponents $-4$ through $15$. At powers of
two the unequal gaps may require trying the next higher decimal. Tests cover
all positive binary64 powers of two.

JSON text preserves `-0.0`. SQLite REAL loses its sign, so both writers
reject negative zero in probabilities. An old entry hashed with that sign
fails verification. Never repair a chain in place. A lone surrogate in a
legacy rationale yields an unsupported input rather than a chain verdict.

The native timestamp subset is `YYYY-MM-DDTHH:MM:SS`, optional one to six
fractional digits and optional `Z` or `±HH:MM` (offset sign $\pm$), years 0001–9999. Missing
offset means UTC. Verify unsupported inputs and migration before cutover
using the read-only verifier (`nix run .#ledger-audit -- [--allow-unsafe] DB_PATH`),
which opens the database with `READONLY` + `PRAGMA query_only = ON`, checks
unsupported timestamps, `-0.0` probabilities, lone UTF-16 surrogates,
ordering invariants and hash chains, and exits `0` iff `cutover_safe` is true
(`2` when blockers exist, `1` on IO/usage error).
