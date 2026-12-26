(** Synthetic exchange market for the historical IBIT rehearsal (H-1, 23D).

    Plants a market process and nothing else: a BTC price path, small two-sided takers,
    large one-sided metaorders, a five-level book whose depth reacts to them, and an IBIT
    quote path. Archive hour files come out in the raw formats {!Ibit_handoff} reads, so
    every count, admission, match and gate result downstream has to emerge from the
    production modules. The generator knows nothing of triggers, checks, admissions,
    controls or thresholds. The default sizes were chosen by an author who does know them, so
    events are easy to detect.

    Every parameter is the author's choice for a machinery test. None is calibrated to
    Hyperliquid, IBIT or any other data, so nothing computed from this market is evidence
    about a real one.

    Output is a pure function of the parameters, the date and the file (splitmix64
    streams keyed by seed, date and purpose): reading a file twice gives the same bytes.
    Across machines it also depends on the C library's [exp], [log] and [cos]. *)

(** {1 Market parameters} *)

type params =
  { seed : int
  ; vol_bp : float (** BTC volatility, bp per square-root minute *)
  ; vol_day_sd : float (** log SD of the daily volatility multiplier *)
  ; tick_gap_s : float * float (** uniform gap between background takers, session hours *)
  ; bursts_per_session : float
    (** mean metaorders per session: 120 s apart at least, exponential gaps beyond *)
  ; buy_share : float (** probability that a metaorder buys *)
  ; toxic_share : float
    (** probability that the consumed side of the book stays thin after a metaorder *)
  ; burst_usd : float * float (** uniform metaorder size *)
  ; burst_s : float * float (** uniform metaorder duration *)
  ; impact_bp : float (** mean permanent BTC impact of one metaorder *)
  ; depth_usd : float (** mean five-level depth per side *)
  ; depth_ou_sd : float (** log SD of slow depth variation (10-minute memory) *)
  ; depth_snap_sd : float (** log SD of independent per-snapshot depth noise *)
  ; thin : float * float (** depth multiplier of the consumed side when it stays thin *)
  ; refilled : float * float (** the same when it refills *)
  ; support : float * float (** depth multiplier of the other side after a metaorder *)
  ; book_gap_fast_s : float (** mean book spacing before 2026-06-16, jittered 0.6-1.4x *)
  ; book_gap_slow_s : float (** mean book spacing after it, jittered 0.5-1.5x *)
  }

(** Seed 20261223; 5 bp volatility; takers every 2-6.2 s; 20 metaorders a session, 65%
    buys, 27% leaving a thin book; $3.2M-$7M over 5-25 s; $150k depth; books every 0.56 s
    then 5.4 s (the spacings of the feasibility audit; everything else is invented). *)
val default : params

(** {!default} with three metaorders a session: too few events for source support. *)
val sparse : params

(** {1 Calendar} *)

(** Full NYSE sessions of the archival interval: weekdays 2026-04-03 to 2026-10-30 less
    the five closures. *)
val candidates : int list

(** Hour files of the archive: fills on all 212 UTC days, books except the hours the
    desktop inventory reports missing (audit/context/2026-12-15-wave18-local.md). *)
val files : Ibit_replay.file list

(** {1 Archive} *)

(** Lazily generated hour files, one UTC day cached. Dense from 09:10 to 16:00 ET on full
    sessions, sparse otherwise. *)
val archive : params -> Ibit_handoff.source

(** [between first last src]: the files of UTC dates [first] to [last] only. *)
val between : int -> int -> Ibit_handoff.source -> Ibit_handoff.source

(** Machinery-failure controls: one recorded fact of the archive altered. *)
type fault =
  | Missing_file of Ibit_replay.file
  | Swapped_sides of int (** both legs' [side] inverted on one UTC date *)
  | Protected_fill of Ibit_replay.file
  (** one more fill line whose [time] is 2026-11-01T00:00Z; an invented value *)
  | Conflicting_copy of Ibit_replay.file
  (** the file's first BTC trade again in a later block, with another size *)
  | Truncated_line of Ibit_replay.file (** the file's last line cut in half *)

val with_fault : fault -> Ibit_handoff.source -> Ibit_handoff.source

(** {1 Target worlds}

    One archive serves every world. The metaorders' IBIT effect is a premium of IBIT over
    BTC, so it never appears in the archive, and the source stage cannot depend on it. The
    quote feed is a {e hypothetical} provider that documents both a sequence and a
    historical availability time; no real provider is claimed to. *)

type world =
  { name : string
  ; about : string
  ; thin_buy_bp : float
    (** IBIT move after a buying metaorder that leaves the ask thin, spread linearly over
        12 minutes from 10 s after the metaorder ends *)
  ; thin_sell_bp : float (** after a selling metaorder that leaves the bid thin *)
  ; refilled_buy_bp : float
  ; refilled_sell_bp : float
  ; own_vol_bp : float (** IBIT's own noise, bp per square-root minute *)
  ; avail_delay_ms : int (** added to every quote's 1-20 ms availability delay *)
  ; outages_per_session : float (** mean quote outages *)
  ; outage_s : float (** outage length *)
  ; halts_per_session : float (** mean trading halts, 5 minutes each *)
  ; corrections_per_1000 : float (** quotes corrected about 1 s later, per 1,000 *)
  ; small_per_1000 : float (** displayed sizes below the 100-share order, per 1,000 *)
  ; locked_per_1000 : float (** quotes with bid equal to ask, per 1,000 *)
  }

(** positive, null, weak, generic, wrong_sign, delayed, outages, halts, locked. The positive
    effect is about seven times the 6.4-6.9 bp retail cost floor the parent specification
    plans for: large on purpose, so a failure to pass points at machinery. *)
val worlds : world list

(** One ET session's quotes, 09:30-16:00 ET, about one a second, in sequence order.
    [\[\]] when [day] is not in {!candidates}. *)
val quotes : params -> world -> day:int -> Ibit_quotes.event list

(** {1 Latent state, for tests and diagnostics only} *)

type metaorder =
  { start_ms : int
  ; end_ms : int
  ; buy : bool
  ; stays_thin : bool
  ; usd : float
  }

(** What the market drew on one day. Nothing downstream may read it. *)
val metaorders : params -> day:int -> metaorder list
