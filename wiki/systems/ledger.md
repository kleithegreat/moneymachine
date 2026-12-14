# Forecast ledger compatibility

Forecasts are stored separately from outcomes in an append-only, SHA-256 hash-chained SQLite database so claims are locked before evaluation. The [OCaml implementation](../../fabric/transition/ledger.ml) shares SQLite
storage with the [Python writer](../../fabric/ledger.py). Writes acquire an
immediate transaction before reading the clock. Roll back on failure. Enforce
$\text{submitted\_at} < \text{horizon\_end} \le \text{resolved\_at}$, reject clock rollback, and
store lowercase SHA-256 evidence identifiers. Keep live and simulated origins
separate. Legacy rows through `legacy_seq` stay in place but are untrusted.

## Replaying a chain

`ledger-parity NEW_DB_PATH` emits synthetic JSONL transitions. The
[differential test](../../fabric/tests/test_views_and_ledger.py) replays
original inputs with each recorded clock in a fresh Python database and
compares rows, hashes and aggregate scores. Do not replay normalized outputs:
that would mask timestamp and serialization differences.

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
