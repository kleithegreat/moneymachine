(** Replay of recorded [mmalpaca] envelopes into the F1 and F2 48-hour gates.

    The bridge from capture to scoring (wiki/systems/recorder.md for the recording,
    wiki/architecture.md for the pipeline): read each [.jsonl.zst] envelope line,
    decode the frame with {!Alpaca_wire}, feed every message to a per-session
    {!Alpaca_wire.Receipt_gate} at its client receipt time, then run
    {!F1_exhaustion.run_gate} or the F2 Gates A-C and print one deterministic JSON
    report. The report carries a [live_eval] section whose [sample] mirrors
    [Live_eval.sample] field for field ([fabric/transition/live_eval.mli]); that
    library depends on this one, so the bridge emits its input rather than calling it.

    Point in time: an observation's receipt time is the envelope's [recv_ns], never
    the exchange time. Lines are replayed in file order, so a clock that steps back
    shows up as a receipt regression instead of being sorted away. SIP corrections
    and cancels are counted but never rewrite earlier trades (F1 section 1.2: "not
    new trades"; the as-observed decision state is kept).

    Outcomes keep failed machinery apart from evidence: a malformed envelope or an
    undecodable frame makes the outcome [machinery_failed] whatever the gate says. *)

(** {1 Envelopes} *)

(** Strict RFC 4648 base64 with padding, as [Cryptokit.Base64.encode_compact_pad]
    writes it. *)
module Base64 : sig
  val encode : string -> string

  (** Rejects characters outside the alphabet, bad padding, nonzero trailing bits
      and a length that is not a multiple of four. *)
  val decode : string -> (string, string) result
end

module Envelope : sig
  (** One recorded frame. [recv_ms] is [recv_ns / 1_000_000]. *)
  type t =
    { recv_ms : int
    ; conn : int
    ; recv_ns : int
    ; mono_ns : int
    ; payload : string (** The frame's bytes, exactly. *)
    }
  [@@deriving sexp_of, equal]

  type storage =
    | Msg (** [,"msg":<frame>]: a JSON frame spliced byte for byte. *)
    | Bin (** [,"len":n,"bin":"<base64>"]: every OPRA frame and any other. *)

  (** The ["\n"]-terminated line [Alpaca_rec.Envelope.line] writes. [Msg] is only
      faithful for a strict JSON frame without CR or LF; the recorder decides that
      itself, so fixtures choose explicitly. *)
  val line : storage -> t -> string

  (** Inverse of [line] (with or without the ["\n"]). Checks [recv_ms], [len] and the
      base64. *)
  val read : string -> (t, string) result
end

(** One line of [alpaca-health.jsonl]. *)
module Health : sig
  type t =
    { utc_ns : int
    ; feed : string
    ; kind : string
    }
  [@@deriving sexp_of, equal]

  val read : string -> (t, string) result
end

(** {1 Replay} *)

type feed =
  | Sip (** Also the [test] feed: the same JSON schema. *)
  | Opra
[@@deriving sexp_of, equal]

(** Regular session [[open_ns, close_ns)]. Only receipts inside a session feed its
    receipt gate: overnight silence is not a drop, but a session that starts late,
    ends early or goes quiet inside is. *)
type session =
  { open_ns : int
  ; close_ns : int
  }
[@@deriving sexp_of, equal]

(** 6.5 hours after [open_ns]. *)
val regular_session : open_ns:int -> session

type tally =
  { lines : int
  ; envelopes : int
  ; malformed_envelopes : int
  ; undecodable_frames : int
  ; quotes : int
  ; trades : int
  ; corrections : int
  ; cancels : int
  ; controls : int
  ; server_errors : (int * int) list (** [(code, count)], ascending code. *)
  ; disconnects : int (** From the health log. *)
  ; outside_sessions : int (** Messages received outside every session. *)
  ; mono_regressions : int (** Monotonic clock went back on one [conn]. *)
  ; subscribed_quotes : int option
    (** Distinct quote symbols in the last subscription acknowledgement. *)
  }
[@@deriving sexp_of, equal]

type stream =
  { feed : feed
  ; quotes : Alpaca_wire.quote_obs list
  ; trades : Alpaca_wire.trade_obs list
  ; health : Alpaca_wire.Receipt_gate.stats
    (** Session gates merged: counts summed, maxima taken, and a gap added for each
        session edge more than [gap_ns] from its first or last receipt. Server errors,
        disconnects and receipt regressions outside every session count too. *)
  ; tally : tally
  ; problems : string list (** The first 20, with line numbers. *)
  }

(** [replay feed ~sessions ~health lines] replays one feed's envelope lines in order.
    [health] events of this feed with [kind = "disconnect"] are merged by receipt
    time. *)
val replay
  :  ?max_quote_age_ns:int
  -> ?gap_ns:int
  -> feed
  -> sessions:session list
  -> health:Health.t list
  -> string list
  -> stream

(** No malformed envelope and no undecodable frame. *)
val replay_ok : stream -> bool

(** The lines of a plain or, by its [.zst] suffix, Zstandard-compressed file. A torn
    trailing frame is an error: replay a rotated hour, not the one being written. *)
val read_lines : string -> (string list, string) result

(** {1 Plans}

    A plan is the frozen, pre-registered input of one 48-hour gate, as JSON. Times are
    RFC 3339. Missing evidence is never assumed: an absent [borrow] or
    [execution_capacity] is ["unverified"]. *)

type evidence_input =
  { borrow : (string * F1_exhaustion.evidence) list (** By hedge symbol. *)
  ; execution_capacity : F1_exhaustion.evidence
  }

(** [{"sessions":[{"open":ts,"close":ts?}...],"params":{<the 14 F1 parameters>},
    "vbar":{"CAT":n,"JPM":n},"risk_scale":{"CAT":n,"JPM":n},"borrow":{"XLI":
    "verified"|"unverified",...},"execution_capacity":"verified"|"unverified"}];
    [vbar] and [risk_scale] are keyed by the pair's stock and required for every pair
    of {!F1_exhaustion.universe}. *)
type f1_plan =
  { sessions : session list
  ; params : F1_exhaustion.params
  ; vbar : (string * float) list
  ; risk_scale : (string * float) list
  ; evidence : evidence_input
  }

val f1_plan_of_json : Yojson.Safe.t -> (f1_plan, string) result

(** [{"sessions":[s1,s2],"pairs":[{"underlying":u,"etf":e}...],"contracts":[{"symbol":
    s,"underlying":u,"strike":k,"expiry":ts,"right":"call"|"put","multiplier":m}...],
    "notional":n?}]: exactly two sessions; [notional] defaults to 10,000. *)
type f2_plan =
  { sessions : session list
  ; pairs : (string * string) list (** [(underlying, etf)] *)
  ; contracts : F2_options.contract list
  ; notional : float
  }

val f2_plan_of_json : Yojson.Safe.t -> (f2_plan, string) result

(** Window starts every 15 minutes from the open through 15:45 ET (26 per session),
    for every pair. *)
val f2_windows : F2_options.config -> f2_plan -> session -> F2_options.window list

(** {1 Reports} *)

type outcome =
  | Pass
  | Kill
  | Machinery_failed

val outcome_to_string : outcome -> string

type f1_report =
  { gate_episodes : F1_exhaustion.gate_episode list
  ; verdict : F1_exhaustion.verdict
  ; outcome : outcome
  ; json : Yojson.Safe.t
  }

(** F1 over a replayed SIP stream. [feed_healthy] is reported and attested to
    [live_eval]; the frozen F1 thresholds do not include it, so an unhealthy feed
    alone makes the outcome [Machinery_failed], never [Kill]. *)
val f1_gate : ?config:F1_exhaustion.config -> f1_plan -> sip:stream -> f1_report

type f2_report =
  { gates : F2_options.gate list (** A, B, C. *)
  ; outcome : outcome
  ; json : Yojson.Safe.t
  }

(** F2 over replayed SIP and OPRA streams on explicit windows (session one
    calibrates, session two decides). Gate A's subscription count is the OPRA
    stream's last acknowledgement, never a plan input. *)
val f2_gate_windows
  :  ?config:F2_options.config
  -> f2_plan
  -> session1:F2_options.window list
  -> session2:F2_options.window list
  -> sip:stream
  -> opra:stream
  -> f2_report

(** [f2_gate_windows] on the frozen schedule of {!f2_windows}. *)
val f2_gate
  :  ?config:F2_options.config
  -> f2_plan
  -> sip:stream
  -> opra:stream
  -> f2_report
