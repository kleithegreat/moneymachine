# S4b · `agy 1.5.21` JSON attestation & session-persistence dry run

2026-12-14 (`05:33:07` to `05:34:55 UTC`, `00:33:07` to `00:34:55 EST`), Wave 11 worker (W5).
Strictly unjudged 2-call synthetic schema dry run on `agy 1.5.21` to complete item 1 of S4b pre-spend readiness ([`wiki/research/agent-selection/index.md`](../../wiki/research/agent-selection/index.md)).
No S4b packet prompts, `data/holdout/`, `~/embargo/`, or `[2026-11-01, 2027-01-31)` recordings accessed; no `claude` CLI invoked.

---

## 1. Environment & pre-run state

- `agy --version`: `1.5.21`
- `agy models` confirmed requested aliases `gemini-4-neon-medium` (`Gemini 4 Neon (Medium)`) and `claude-opus-5-5-high` (`Claude Opus 5.5 (High)`).
- Pre-run `agy conversations list`: `Saved conversations: 150 (total 675.1 MB)`.

---

## 2. Exact dry-run commands & observed stdout JSON envelopes

Both calls used the identical trivial synthetic prompt and 4-slot JSON schema:

- Prompt: `Reply ONLY with {"slots":["PASS","PASS","PASS","PASS"]}.`
- Schema: `{"type":"object","properties":{"slots":{"type":"array","items":{"type":"string"},"minItems":4,"maxItems":4}},"required":["slots"],"additionalProperties":false}`

### Call 1 · `gemini-4-neon-medium` (`--effort medium`, started `2026-12-14T05:33:30Z` / `00:33:30 EST`)

```sh
agy -p 'Reply ONLY with {"slots":["PASS","PASS","PASS","PASS"]}.' \
  --model gemini-4-neon-medium --effort medium \
  --disable-slash-commands --output-format json \
  --json-schema '{"type":"object","properties":{"slots":{"type":"array","items":{"type":"string"},"minItems":4,"maxItems":4}},"required":["slots"],"additionalProperties":false}'
```

Exit code `0`. Verbatim stdout JSON envelope:

```json
{"conversation_id":"4c36439b-2f80-4a8c-99c0-f5155cfb0fc5","status":"SUCCESS","response":"{\"slots\":[\"PASS\",\"PASS\",\"PASS\",\"PASS\"]}\n","duration_seconds":4.856217387,"num_turns":1,"structured_output":{"slots":["PASS","PASS","PASS","PASS"]},"json_schema":{"type":"object","properties":{"slots":{"type":"array","items":{"type":"string"},"minItems":4,"maxItems":4}},"required":["slots"],"additionalProperties":false},"usage":{"input_tokens":10609,"output_tokens":407,"thinking_tokens":378,"cache_read_tokens":0,"total_tokens":11016}}
```

### Call 2 · `claude-opus-5-5-high` (`--effort high`, started `2026-12-14T05:33:52Z` / `00:33:52 EST`)

```sh
agy -p 'Reply ONLY with {"slots":["PASS","PASS","PASS","PASS"]}.' \
  --model claude-opus-5-5-high --effort high \
  --disable-slash-commands --output-format json \
  --json-schema '{"type":"object","properties":{"slots":{"type":"array","items":{"type":"string"},"minItems":4,"maxItems":4}},"required":["slots"],"additionalProperties":false}'
```

Exit code `0`. Verbatim stdout JSON envelope:

```json
{"conversation_id":"d1908664-25c5-4fca-96e2-4f7189d29e1a","status":"SUCCESS","response":"{\"slots\":[\"PASS\",\"PASS\",\"PASS\",\"PASS\"]}\n","duration_seconds":2.208890537,"num_turns":1,"structured_output":{"slots":["PASS","PASS","PASS","PASS"]},"json_schema":{"type":"object","properties":{"slots":{"type":"array","items":{"type":"string"},"minItems":4,"maxItems":4}},"required":["slots"],"additionalProperties":false},"usage":{"input_tokens":16327,"output_tokens":118,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":16445}}
```

---

## 3. Observed JSON schema & field inventory

Both calls emitted the exact same 8 top-level keys and 5 nested `usage` keys:

| Key | Type | Call 1 (`gemini-4-neon-medium`) | Call 2 (`claude-opus-5-5-high`) | Notes |
|---|---|---|---|---|
| `conversation_id` | string (UUID) | `4c36439b-2f80-4a8c-99c0-f5155cfb0fc5` | `d1908664-25c5-4fca-96e2-4f7189d29e1a` | Replaces `session_id` |
| `status` | string | `"SUCCESS"` | `"SUCCESS"` | Replaces `type` / `subtype` / `is_error` |
| `response` | string | `"{\"slots\":[\"PASS\",\"PASS\",\"PASS\",\"PASS\"]}\n"` | `"{\"slots\":[\"PASS\",\"PASS\",\"PASS\",\"PASS\"]}\n"` | Raw JSON text + trailing newline; replaces `result` |
| `duration_seconds` | float | `4.856217387` | `2.208890537` | Wall-clock duration reported by CLI |
| `num_turns` | int | `1` | `1` | Single-turn completion |
| `structured_output` | object | `{"slots":["PASS","PASS","PASS","PASS"]}` | `{"slots":["PASS","PASS","PASS","PASS"]}` | Matches `--json-schema` |
| `json_schema` | object | (echo of input schema) | (echo of input schema) | Echoes requested schema |
| `usage.input_tokens` | int | `10609` | `16327` | Includes full CLI system prompt & workspace context |
| `usage.output_tokens` | int | `407` | `118` | Includes thinking tokens on Call 1 |
| `usage.thinking_tokens` | int | `378` | `0` | Reported `0` on Call 2 despite non-empty `thinking` in transcript |
| `usage.cache_read_tokens` | int | `0` | `0` | Zero on fresh conversations |
| `usage.total_tokens` | int | `11016` | `16445` | Exactly `input_tokens + output_tokens` in both calls |

**Explicitly absent from stdout JSON:** `type`, `subtype`, `is_error`, `session_id`, `result`, `model`, `served_model`, `modelUsage`, `total_cost_usd`, `cost_usd`, `cost_micros`.

---

## 4. Session persistence & cleanup behavior

- `agy --help` exposes **no** `--no-session-persistence` flag. Every `agy -p` call persists state locally:
  - Post-run `agy conversations list --limit 0` incremented from `150` to `152` saved conversations, listing both dry-run IDs at `480.0 KB` each (`status: idle`).
  - Each run created two local paths:
    1. `~/.gemini/antigravity-cli/conversations/<conversation_id>.db` (`491,520` B)
    2. `~/.gemini/antigravity-cli/brain/<conversation_id>/.system_generated/logs/transcript.jsonl` (and `transcript_full.jsonl`), containing 3 JSONL records (`step_index` `0`: `USER_INPUT`, `1`: `PLANNER_RESPONSE`, `2`: `GENERIC`).
- Inspecting `transcript.jsonl` step `1` (`source: "MODEL"`, `type: "PLANNER_RESPONSE"`) showed:
  - Call 1: `"model": "gemini-4-neon-medium"`, `"input_tokens": 10609`, `"output_tokens": 407`, `"cache_read_tokens": 0`, `"tool_calls": [{"name": "finish", "args": {"slots": "[\"PASS\",\"PASS\",\"PASS\",\"PASS\"]"}}]`.
  - Call 2: `"model": "claude-opus-5-5-high"`, `"input_tokens": 16327`, `"output_tokens": 118`, `"cache_read_tokens": 0`, `"tool_calls": [{"name": "finish", "args": {"slots": "[\"PASS\",\"PASS\",\"PASS\",\"PASS\"]"}}]`.
  - In `transcript_full.jsonl`, `finish` `args.slots` was a JSON array (untruncated) rather than a stringified array.
- Cleanup verification:
  - `agy conversations clean --dry-run <id1> <id2>` matched only the two dry-run conversations (`960.0 KB`).
  - `agy conversations clean --yes <id1> <id2>` deleted both `.db` files (reclaimed `960.0 KB`; `agy conversations list` returned to `150` saved conversations), **but left `~/.gemini/antigravity-cli/brain/<conversation_id>/` directories (and their `transcript.jsonl` files) on disk**.

---

## 5. Comparison against `Proposal_lock.attempt` / `s4b_cli.ml` & remaining gaps

| `Proposal_lock.attempt` field | `agy 1.5.21` stdout JSON | Gap / mitigation in [`pods/ocaml/s4b_agy.ml`](../../pods/ocaml/s4b_agy.ml) |
|---|---|---|
| `served` | **Absent** (`model` / `modelUsage` omitted) | **Gap 1 (blocker for stdout-only attestation):** `s4b_agy` fails closed on missing or mismatched served model. For `agy 1.5.21`, served model can only be supplied via a companion `--transcript` (`PLANNER_RESPONSE.model`) or a future envelope carrying `modelUsage`/`model`. Even the local transcript is client-recorded state, not a signed provider receipt. |
| `request_id` | `conversation_id` (UUID) | Mapped cleanly to `request_id` (also accepts `session_id` if present; rejects blank or conflicting values). |
| `input_tokens`, `output_tokens` | `usage.input_tokens`, `usage.output_tokens` | Present and nonnegative; `s4b_agy` also validates `thinking_tokens`, `cache_read_tokens`, `total_tokens >= input_tokens + output_tokens`, and cross-checks against companion transcript totals when supplied. |
| `cost_micros` | **Absent** (no `total_cost_usd` / `cost_usd` / `cost_micros`) | **Gap 2 (cost accounting):** `agy 1.5.21` reports no USD charge in stdout JSON or transcript. `s4b_agy` fails closed when cost is absent unless the operator passes explicit `--cost-micros <N>`, and records `cost_source` inside the canonical `attestation` object so `0` is never mistaken for a provider-attested zero charge. |
| `evaluator_calls` | Not reported (`num_turns: 1`) | **Gap 3 (workspace & tool isolation):** Running `agy -p` inside the repo injected ~10.6k–16.3k input tokens of system/workspace context and exposed agent tools (`--json-schema` is executed via a synthetic `finish` tool call). `s4b_agy` enforces `evaluator_calls = 0`, checks `num_turns = 1` on `SUCCESS`, and when a companion transcript is provided rejects any tool call other than `"finish"`. Before any judged S4b run, `agy -p` must still be invoked in an empty isolated directory with `--sandbox`. |
| `outcome` (`Reply text`) | `structured_output.slots` + `response` | `Slots.parse` ([`pods/ocaml/slots.ml`](../../pods/ocaml/slots.ml)) requires a bare 4-string JSON array (`<= 1024` bytes, printable ASCII, no escapes), not `{"slots": [...]}`. `s4b_agy` extracts `slots`, cross-checks `structured_output` against `response`, validates 4 printable-ASCII escape-free strings, and emits the bare JSON array as `outcome.text`. |
| `attestation` | Composite | `s4b_agy` emits a key-sorted canonical JSON object recording `adapter`, `session_id`, `served_model`, `model_source`, `modelUsage` (if present), `usage`, `cost_source`, `envelope_status`, `num_turns`, `duration_seconds`, and `transcript_sha256` (if supplied), compatible with `s4b_cli.ml`'s `attempt_of_json`. |

### Remaining uncertainties before judged S4b spend

1. **Error/timeout wire format on `agy 1.5.21`:** Both dry-run calls succeeded (`status: "SUCCESS"`). Exact `status` strings emitted by `agy 1.5.21` on `--print-timeout` expiry, API errors, or schema-validation failures were not triggered during this 2-call probe.
2. **Independent provider attestation:** Neither `agy 1.5.21` stdout JSON nor its local `transcript.jsonl` provides an externally verifiable provider receipt for served model or USD cost; independent custody of seed/digests and provider-side billing/model evidence remain open prerequisites (item 2 of `wiki/research/agent-selection/index.md`).
3. **Zero-context execution:** Testing `agy -p --sandbox` from an empty temporary directory outside the repo (to verify minimal input tokens and confirm `AGENTS.md`/repo files are not injected) was not part of this 2-call cap and should be checked before running judged packets.
