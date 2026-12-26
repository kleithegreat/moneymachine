(** Historical IBIT association experiment (H-1, desktop registration 2026-12-16):
    deterministic replay of hourly Hyperliquid archive files through the registered
    detector, the strict-check trace and the shadow replenishment detector.

    Inherits Phase 2 §2.1-2.3, §3.1, §3.3 and §7.2
    (audit/context/2026-12-15-astra-p2-hl-ibit-bip.md) with H-1's overrides: complete UTC
    days, state reset at UTC midnight, order by known time, event time, source (fills
    before books), UTC date, hour, line and within-line sequence; one pending trigger; the
    first structurally valid book known in [\[u+10 s, u+16 s\]] is the definitive check.

    The registered signal S and every registered trigger's outcome come from
    {!Hl_flow_shock}'s detector, unchanged ({!Hl_flow_shock.traces}). Beside it runs a
    {e trace} of the same rules, used only for what the detector does not expose: the
    check book's depth and imbalance, the books known between trigger and check, and the
    shadow labels. It calls PR 19's own rules (dedup and admission,
    {!Hl_flow_shock.fsum}, {!Hl_flow_shock.trade_ok}, {!Hl_flow_shock.book_depth},
    {!Hl_flow_shock.depleted}) and keeps only the flow window, freshness, cross-day and
    pending-check logic as its own. In registered mode it must
    reproduce the detector's shocks, counters and per-trigger record exactly on every day,
    or the replay is invalid ({!Detector_mismatch}), so any drift from PR 19 is caught
    rather than reported. The shadow detector stays outside {!Hl_flow_shock}: that detector
    ends a trigger whose check is not depleted as refilled, while the shadow keeps the
    first fresh aligned check whatever its depletion, labels it S or R, and then waits
    60 s (§7.2).

    Pure library over lines already read: no file, network or clock access. Synthetic
    fixtures only; nothing here has seen archive or target data, and no output of it is
    evidence about returns. Conventions this module had to choose are listed with
    {!report} and in the 19B draft pull request; a wiki note is left to integration. *)

(** {1 Frozen configuration} *)

(** Parent §2.2 [primary_hl_config]: 60 s window, ratio >= 16, >= $3M, imbalance >= 0.20,
    refill 10 s, refill fraction 0.80, stale 6 s, 15 min cooldown, no lag. Refill plus
    stale is the H-1 confirmation deadline, 16 s. *)
val h1_config : Hl_flow_shock.config

(** {!h1_config} with the 60 s shadow cooldown of §7.2. *)
val shadow_config : Hl_flow_shock.config

(** {1 Traces} *)

type policy =
  | Registered
  (** a fresh check is S only below [refill_frac] of prior depth and aligned; only S
      starts the cooldown *)
  | Shadow
  (** a fresh aligned check is S below [refill_frac] of prior depth, R at or above it
      (exactly 0.80 is R, decided on the decimal depths by {!Hl_flow_shock.depleted});
      either starts the cooldown *)

type label =
  | S
  | R

(** The first structurally valid book known at or after [u + refill_ms]: five finite,
    positive, strictly ordered levels per side, uncrossed. *)
type check =
  { d : int (** known time of the check book *)
  ; e_b1 : int (** its exchange time *)
  ; age_ms : int (** [d - e_b1] *)
  ; opp_now_usd : float
  ; same_now_usd : float
  ; imbalance : float (** aligned: (same - opp) / (same + opp) *)
  ; depth_ratio : float (** opp now / opp prior; diagnostic, never compared *)
  ; mid : float
  ; spread_bps : float
  }

type outcome =
  | Event of label (** Registered: always [S] *)
  | Refilled (** Registered: fresh check at or above [refill_frac] of prior depth *)
  | Misaligned (** fresh check below [imbalance_min] *)
  | Stale_check (** first valid check older than [stale_ms]: never retried *)
  | Cross_day_check
  (** first valid check's event or known time on another UTC day than the trigger
      (PR 19's guard): checked before freshness, never retried *)
  | Expired (** a later group arrived after the deadline with no valid check *)
  | Conflict_dropped (** a conflicting duplicate entered the flow while pending *)
  | Day_reset of { deadline_passed : bool }
  (** still pending at the UTC midnight reset (or the end of the last day);
      [deadline_passed] when no record arrived between the deadline and the reset *)

type trigger =
  { u : int (** known time of the trigger group *)
  ; sign : int
  ; flow_usd : float (** signed 60 s aggressive flow at [u] *)
  ; ratio : float
  ; opp_prior_usd : float
  ; b0_known : int
  ; e_b0 : int (** prior book's exchange time *)
  ; intermediate_known : int list
    (** known times of valid books known strictly between [u] and the check (or the end
        of pending), ascending, one per book *)
  ; check : check option
  ; outcome : outcome
  }

(** A valid check no older than [stale_ms] (§3.3 "timely fresh"), whatever its outcome. *)
val timely_fresh : Hl_flow_shock.config -> trigger -> bool

(** Counters a trace keeps beyond its triggers, named as in {!Hl_flow_shock.dtally}. *)
type trace_tally =
  { groups : int
  ; books : int
  ; bad_book : int
  ; trades : int
  ; dup_tid : int
  ; dup_conflict : int
  ; bad_trade : int (** price or size not finite and positive, or overflowing product *)
  ; stale_prior : int
  ; cross_day_prior : int
    (** prior book's event or known time on another UTC day than the trigger: no candidate *)
  ; ambiguous_blocked : int (** flow passed [min_usd] inside a conflict's window *)
  }

(** {1 Inputs} *)

type kind =
  | Fills (** [node_fills_by_block] hour file *)
  | Books (** archive [l2Book] hour file *)

(** One hour file. [date] is the UTC date (days since epoch) of its directory, [hour]
    0-23. Every record in it must be known no earlier than the hour's start: that bound
    is what lets the stream release records before later files are read. *)
type file =
  { kind : kind
  ; date : int
  ; hour : int
  }

type error =
  | Bad_file of file * string
  (** hour out of range, or date outside the archival interval *)
  | Duplicate_file of file (** batch input names a file twice *)
  | Hour_regressed of file (** streaming input returned to an hour already closed *)
  | Boundary of
      { file : file
      ; line : int (** 0-based *)
      ; known_ms : int
      } (** a record known before its file's hour started *)
  | Finished (** input after {!finish} *)

val error_name : error -> string

(** {1 Output} *)

(** The trades that entered one UTC known-date's flow: how many, and an order-free hash of
    known time, event time, [tid], price, size and side. *)
type flow_id =
  { trades : int
  ; hash : int
  }

(** One registered shock with its trace and the identifier handed to {!Ibit_admit}. *)
type signal =
  { cid : int (** chronological index over the whole replay *)
  ; date : int (** UTC date of the decision *)
  ; shock : Hl_flow_shock.shock
  ; trace : trigger
  }

type day =
  { date : int (** UTC date of known time *)
  ; shocks : Hl_flow_shock.shock list
  ; dtally : Hl_flow_shock.dtally
  ; registered : trigger list
    (** in trigger order; each outcome is {!Hl_flow_shock.traces}' own result *)
  ; registered_tally : trace_tally
  ; shadow : trigger list
  ; shadow_tally : trace_tally
  ; flow : flow_id (** what the registered detector's flow admitted that day *)
  }

type issue =
  | Conflicts of Hl_flow_shock.conflict list (** {!Hl_flow_shock.replay_check} *)
  | Embargoed_lines of int
  | Malformed_lines of int
  | Detector_mismatch of int list
  (** UTC dates whose registered trace disagrees with {!Hl_flow_shock} *)

val issue_name : issue -> string

type report =
  { days : day list (** every UTC date that had a known record, ascending *)
  ; tally : Hl_flow_shock.tally (** ingest, all files *)
  ; never_known : int (** records with no receipt: dropped, never imputed *)
  ; cross_midnight : int (** records known on a later UTC date than their file's *)
  ; max_buffered : int (** largest number of records held awaiting release *)
  ; leading_trades : int (** left out under [~leading:true] *)
  ; late_copies : int
    (** taker copies of documented blocks filed two or more dates after the last copy, met
        with the trade they repeat. The archive witness counts the same copies over all
        blocks ({!Ibit_witness.report}): a difference means a copy was counted as flow. *)
  ; documented_trades : (int * Hl_flow_shock.trade) list
    (** each trade of a documented block once: file date and earliest known copy, for
        {!session}'s [earlier] *)
  ; signals : signal list
  ; validity : (unit, issue list) result
  ; registered_levels :
      (int, Hl_flow_shock.level array * Hl_flow_shock.level array) Hashtbl.t
  ; shadow_levels : (int, Hl_flow_shock.level array * Hl_flow_shock.level array) Hashtbl.t
    (** per checked trigger [u] of each trace: the prior and check books' opposite-side
        levels, best first, as parsed; read them with {!check_levels} *)
  }

(** [check_levels r ~shadow u]: the opposite-side levels (prior, check) behind the check of
    trigger [u] in the shadow or registered trace, for an exact decimal label downstream.
    [None] when that trigger had no check. *)
val check_levels
  :  report
  -> shadow:bool
  -> int
  -> (Hl_flow_shock.level array * Hl_flow_shock.level array) option

(** {1 Replay} *)

(** Streaming replay. Push each hour's files line by line, in any interleaving within the
    hour; an hour closes when a line of a later hour arrives, or at {!finish}. A closed
    hour is ingested in canonical order (fills, then books), so the order in which files
    or chunks were pushed changes nothing. Memory holds one hour of lines plus records
    known after their hour. The ingest identity table holds the current and previous UTC
    file dates, so a retransmission just across midnight is still recognised. One filed two
    or more dates after its last copy is recognised only when its block is [documented];
    when two copies are known on different
    UTC dates only the earliest known one is replayed, whatever order they are read in. Each UTC
    known-time date gets fresh detector and trace state, which is what PR 19's detector
    does itself at the first group known on a new UTC day (tested: one detector over all
    days gives the same shocks, triggers and counters). *)
type t

(** [reuse] documents composite identities as distinct fills sharing a [tid]
    ({!Hl_flow_shock.new_dedup}); [config] defaults to {!h1_config}. The shadow trace
    uses [config] with the shadow cooldown.

    [documented] lists retransmitted blocks (block number and time, text as recorded):
    their trades are remembered for the whole replay, so a copy counts once at its earliest
    known time however late it is filed.

    [leading] (default false) leaves out trades whose event is dated 2026-04-02 in the fill
    file 2026-04-03 hour 0, before any identity, flow or order sees them, and nothing else.
    The line must parse whole first: malformed and protected lines count as before. *)
val create
  :  ?leading:bool
  -> ?documented:(string * string) list
  -> ?reuse:Hl_flow_shock.trade_key list
  -> ?config:Hl_flow_shock.config
  -> unit
  -> t

(** One line of a file. After an [Error] every later call returns the same error. *)
val push : t -> file -> string -> (unit, error) result

(** Close the last hour, release everything, flush and reset the last day. The last day
    ends at its UTC midnight: H-1 admits complete days only. *)
val finish : t -> (report, error) result

(** Batch reference: every file at once, globally sorted. Same output as streaming the
    files in hour order. *)
val batch
  :  ?leading:bool
  -> ?documented:(string * string) list
  -> ?reuse:Hl_flow_shock.trade_key list
  -> ?config:Hl_flow_shock.config
  -> (file * string list) list
  -> (report, error) result

(** The trades the detector's flow admits on UTC known-date [date], at their known time and
    in H-1 order (known, event, file, line, sequence), rebuilt from fill files alone: the
    taker tape that agrees with the replay. Pass the files of [date] and of [date - 1]: a
    file of [date] alone misses fills known after midnight and counts a retransmission
    whose first copy was filed the day before. Compare the {!flow_id} with the replay's
    [day.flow]: they differ exactly when files older than those passed contributed to that
    day, so such a tape can be refused instead of used.

    [earlier] is the replay's [documented_trades]: without it a documented copy whose
    original was filed before [date - 1] would count here. *)
val session_trades
  :  ?leading:bool
  -> ?documented:(string * string) list
  -> ?earlier:(int * Hl_flow_shock.trade) list
  -> ?reuse:Hl_flow_shock.trade_key list
  -> ?config:Hl_flow_shock.config
  -> date:int
  -> (file * string list) list
  -> ((int * Hl_flow_shock.trade) list * flow_id, error) result

(** {!session_trades} fed one file at a time, so memory holds one hour of lines, two dates
    of identities and the date's own trades. *)
type session

val session
  :  ?leading:bool
  -> ?documented:(string * string) list
  -> ?earlier:(int * Hl_flow_shock.trade) list
  -> ?reuse:Hl_flow_shock.trade_key list
  -> ?config:Hl_flow_shock.config
  -> date:int
  -> unit
  -> session

(** Files in order of date, hour and kind (fills, then books). *)
val session_file : session -> file -> string list -> (unit, error) result

val session_flow : session -> (int * Hl_flow_shock.trade) list * flow_id

(** {1 Hand-offs} *)

(** S signals as {!Ibit_admit} confirmations, in decision order. *)
val confirmations : report -> Ibit_admit.confirmation list

(** {!Ibit_support.check_times} of a signal: [u], [d], both books' exchange times and the
    valid books known in between. *)
val check_times : signal -> Ibit_support.check_times

(** Slow-era §3.3 counts: registered triggers on slow UTC dates and those with a timely
    fresh check; admissions decided on slow dates and those satisfying J. *)
val slow_measurement
  :  ?config:Hl_flow_shock.config
  -> report
  -> Ibit_admit.report
  -> Ibit_support.measurement

(** Shadow events (S and R) in decision order, with their UTC date. *)
val shadow_events : report -> (int * label * trigger) list

(** Pending-trigger fates over the whole replay, by trace. *)
type expiries =
  { stale_check : int
  ; cross_day_check : int
  ; expired : int
  ; conflict_dropped : int
  ; day_reset_open : int (** deadline not yet passed at the reset *)
  ; day_reset_closed : int (** deadline passed, no record after it before the reset *)
  }

val expiries : policy -> report -> expiries
