# Historical IBIT quote adapter (H-1 target side, offline)

`ibit_sip` plans requests for the provider's historical SIP quotes, checks the record of a fetch that something else performed, and turns the saved responses into [`Ibit_quotes`](../../subprojects/bitcoin-ibit/ibit_quotes/ibit_quotes.mli) events one session at a time. It opens no connection, reads no clock and takes no credential. It has only read invented responses. **It does not authorize a request:** [H-1](../../audit/context/2026-12-15-hl-ibit-archive-h1.md) requires the source freeze and human review H1, H3–H5 and H12 first. The code is in [`subprojects/bitcoin-ibit/ibit_sip/`](../../subprojects/bitcoin-ibit/ibit_sip/ibit_sip.mli).

What the provider sends is taken from three records only: the [broker documentation table](../../audit/context/2026-12-15-wave17-preflight.md#broker-documentation-not-entitlement), the [Alpaca closeout](../../audit/context/2026-12-16-duet-closeout.md#alpaca-basic) and the [Gate 1 schema notes](../../audit/context/2026-12-15-astra-run1-gate1-verification.md). Anything they leave open is stated configuration, a documented supplement, or a HOLD. On present evidence every real session would be a HOLD.

## Commands

```bash
nix build .#checks.x86_64-linux.pod-experiments     # synthetic checks, including ibit_sip
nix build .#mmpods                                  # result/bin/ibit_sip
./result/bin/ibit_sip questions                     # open provider questions, JSON
```

`plan`, `normalize` and `export` run in the order given in [freeze, target join and verdict](ibit-target-join.md#commands). Each first checks the [sealed freeze and its approval](ibit-target-join.md#one-identity-before-any-quote), and reads no log or page if they don't match. `plan` always asks for every registered session.

Keep the pages and every output outside the repository. `--dirty` declares uncommitted changes, and the run is then refused. Nothing in the repository performs the fetch.

| Exit | Meaning |
|---|---|
| 0 | Plan written, every session `ready`, or quotes exported |
| 3 | The freeze, approval or audit doesn't match, with the reasons and nothing written; or `normalize` found a HOLD: `report.json` and `provenance.txt` written, one `hold DAY KIND` line per reason |
| 2 | Bad arguments, supplement or code identity, or an output name [taken by another file](ibit-target-join.md#commands): nothing changed |
| 1 | The log or a page cannot be read, or the log contradicts the state machine; no report |

## Inputs

**Sessions** take the [handoff's](ibit-handoff.md#inputs) `--sessions` file: `YYYY-MM-DD` asks for the full regular session, 09:30 ET to 1 ns before 16:00 ET. `YYYY-MM-DD<TAB>start<TAB>end` gives RFC-3339 bounds instead. Both ends are inclusive. A window is refused when its end is at or after 2026-11-01T00:00:00Z, when it starts before 2026-04-03, or when it leaves its ET day, falls on a weekend or listed closure, or overlaps the one before. Leave out shortened sessions; the tool does not know them.

**Configuration** is a JSON object. Every key is required and no other is allowed. The names on the provider's side are not in our records, so they must be read from the pinned schema document:

| Keys | Meaning |
|---|---|
| `doc_sha256` | The schema document the names come from |
| `endpoint`, `symbol_param` | `https` address without a query. `null` when the symbol is part of the path |
| `sort_param`, `sort_ascending`, `limit_param`, `page_limit`, `token_param` | Request parameters. `feed=sip`, `start` and `end` are fixed |
| `quotes_key`, `symbol_key`, `next_token_key` | Response keys. `next_token_key` holds text, or `null` on the last page |
| `calls_per_minute`, `backoff_ms`, `max_pages` | At most 200, the Basic plan's documented limit; wait before each retry; page bound |

**Log** holds one attempt a line, in order: `{"request","page","attempt","sent_ms","done_ms","status","body"}`, where `body` names a file in `--pages` with the exact response bytes, or the same first five keys with `"timeout": true`. Times are UTC milliseconds. Pages count from 0 and attempts from 1.

**Supplement** is a JSON object with the keys below, each `null` or an object with `doc`, `sha256` and the fields shown. Times are RFC-3339. The tool records these claims and cannot check them.

| Key | Fields | States |
|---|---|---|
| `nbbo` | | Each row is the consolidated best bid and offer |
| `time_semantics` | | What `t` marks |
| `tie_order` | | Rows sharing a timestamp are in dissemination order |
| `absent_side` | | A zero price or size means no quote on that side |
| `conditions` | `rows`: `{tape, code, meaning}` | `firm`, `non_firm`, `withdraws` or `halts`. Code `""` is an empty list |
| `availability` | `rows`: `[event, available]` | Historical availability of each quote, never its retrieval time |
| `halts` | `from`, `to`, `rows`: `{at, avail, status}` | Every `halted` and `resumed` in the span |
| `corrections` | `from`, `to`, `rows`: `{target, at, avail, replacement}` | Every correction. A `null` replacement cancels; otherwise `{bp, bs, ap, as, firm}` |

An empty `rows` is a documented absence, and the span must cover the session.

## Fetch rules

[`Fetch`](../../subprojects/bitcoin-ibit/ibit_sip/ibit_sip.mli) is a pure state machine that says which call is due and when. A fetcher should follow it, and `normalize` replays the log through it.

- **Waiting:** a window must be 15 minutes old. Every attempt, failed or not, counts toward the limit in any 60 s interval.
- **Retried:** 429, 5xx, a timeout, and a 200 whose body is not JSON. When the declared waits run out the request has failed.
- **Fails the request:** any other status, a repeated token, body or quote across pages, pages running back in time, an empty page that names another, too many rows or pages, a changed envelope, or a quote outside the window.
- **Stops the plan:** any other 4xx, or a quote dated at or after the cutoff.
- **Record:** each attempt keeps its request id, page, token hash, status, byte count, raw SHA-256 and retrieval time.

## Normalization

- **Exact values:** prices come from the JSON text and must fit six decimals; sizes must be whole. Every window is after 2025-11-03, from when sizes are documented as shares.
- **Times:** nanoseconds are kept, and `Ibit_quotes` gets milliseconds rounded up. For a mark on a whole millisecond this never changes which quote is the last at or before it, and quotes in one millisecond keep their order. Rounding does make a quote look up to 1 ms younger, so `Ibit_sip.label` and [`ibit_judge`](ibit-target-join.md) both apply the registered 2 s limit to the exact age, which the exported file carries as `event_ns`.
- **Sequence:** the provider's records show none. `seq` is file order, assigned only when times strictly increase or equal-time rows are identical. Differing quotes at one instant hold the **whole session**: busy moments are the likeliest to tie, so dropping only the affected marks would select against them. `ambiguous_quotes` and `ambiguous_ms` count the quotes and the whole-millisecond marks touched.
- **Receipt:** the records show none. `avail_ms` stays empty without a documented value, and neither event nor retrieval time stands in for it.
- **Quiet, empty and failed:** gaps over 2 s are measured and never filled. An empty complete response, a truncated chain, a failed request and a request never made are four different holds.
- **Memory:** one session is held at a time. On a 4-core Linux container, 500,000 synthetic quotes normalized in 7.2 s with a 361 MB peak, and four such sessions in 23.6 s with 426 MB. Repeat with `ibit_sip_test.exe bench SESSIONS QUOTES`.

## Holds

| Kind | Raised when |
|---|---|
| `undocumented NAME` | The supplement leaves `nbbo`, `time_semantics`, `halts` or `corrections` open, or `availability`, `tie_order` or `absent_side` where a row needs it |
| `condition_code tape T code C` | A code, or an empty list, has no documented meaning |
| `row FAULT` | A missing, repeated, unlisted or malformed field, another symbol, or an unknown tape |
| `order_regression`, `mixed_tape` | Times run back within a page, or a second tape appears |
| `empty_session`, `fetch STATE` | See above |
| `supplement FAULT` | A supplement contradicts itself, the session or a quote |

Locked, crossed, non-firm, undersized and stale quotes are not holds. They reach `Ibit_quotes`, which refuses the mark without falling back, and they count against coverage. A held session yields no events, with one exception: when only availability is missing the events are kept, undated, to show what the registered clock does with them. `Ibit_sip.join` refuses both.

## Outputs

`report.json` (`mm-ibit-sip-report/1`) gives each session's holds, counts and times, and the open questions. `provenance.txt` (`mm-ibit-sip-target/3`) binds the pre-target identity and its approval, the code, license tag, configuration, documents, requests, every attempt with its raw hash, and the hash of the quote file each ready session would be exported to. Neither contains a price or size, so both can be read in the blind audit of Gate 1B.

[`Ibit_manifest`](../../subprojects/bitcoin-ibit/ibit_manifest/ibit_manifest.mli) has no place for quotes, which is how it proves that the target join changed nothing upstream. It is unchanged. This record is separate, comes after it, and names its digest.

The quote files hold prices, so only `export` writes them, one `YYYY-MM-DD.jsonl` for each session without a hold, and only under a [signed blind audit](ibit-target-join.md#one-identity-before-any-quote) of these two files. A run that is refused or doesn't finish leaves none, and existing ones are never replaced. `ibit_judge` accepts a file only with the hash the audited provenance records.

## Decision needed: the label clock

H-1 replaces the parent's §§5.1–5.2 and says to "use the last quote state at or before each fixed mark in documented event/sequence order". It also says "never represent event time as client receipt". The parent's §5.2 made event time alone an exploratory proxy, and its §12.3 still asks for documented availability semantics.

`Ibit_quotes` follows the stricter reading. Without documented availability it refuses every mark, coverage is zero, and the 95% gate gives a HOLD. Whether the SIP timestamp alone is enough for a label is a registration question for a human, to be settled before any request. This adapter does not settle it. Alpaca's `t` may not be the SIP's time at all: see the [evidence table, provider questions and alternatives](ibit-sip-evidence.md).

## Unresolved provider questions

`ibit_sip questions` prints each with the evidence and what would settle it. In order of consequence: availability; whether a row is the consolidated quote; what `t` marks; order within a timestamp; quote corrections; halts; condition codes; zero prices and sizes; response names; request names; IBIT history; how calls are counted; the exact-age reading; the share unit, where the streaming notes say round lots; and rights.

An unlisted response field always holds the session, because it could be the sequence or receipt that the records lack. Accepting one means changing the adapter.
