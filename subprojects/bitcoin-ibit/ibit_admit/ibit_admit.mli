(** Historical IBIT association experiment (revised archival registration, desktop,
    2026-12-16): causal block admission of Hyperliquid BTC structural confirmations.

    Inherits the Phase 2 specification
    (audit/context/2026-12-15-astra-p2-hl-ibit-bip.md §2.5, §4.1) with the registered
    overrides: IBIT only, 137 complete UTC-day US sessions, at most 274 admissions, the
    first eligible buy confirmation per [\[09:35,12:40)] and [\[12:40,15:45)] ET block, no
    replacements, and [decision + 5 s + 12 min] strictly before the session close.

    The detector itself (known-ms batches, flush, UTC midnight reset, freshness, cooldown,
    pending expiries) is {!Hl_flow_shock}'s; this module only sees its confirmations. Pure,
    synthetic-only machinery: nothing here is judged or has seen target data. *)

(** {1 Frozen constants} *)

(** Registered session count: 137. *)
val expected_sessions : int

(** Two blocks per session: 274. *)
val max_admissions : int

(** Largest latency on the ladder, used for the common-sample horizon check: 5,000 ms. *)
val horizon_latency_ms : int

(** Primary holding horizon: 720,000 ms. *)
val horizon_ms : int

(** [decision + horizon_latency_ms + horizon_ms < close_ms], strictly. On a full session
    (16:00 close) every in-block decision fits, so in {!admit} this guard is defensive:
    shortened sessions are excluded from the universe rather than admitted with it. Exact
    for every [int]: no sum is formed, so a decision near [max_int] is refused, not wrapped. *)
val fits_before_close : close_ms:int -> int -> bool

(** {1 Universe} *)

(** A validated set of full RTH sessions, keyed by ET day (days since epoch). Each closes
    at 16:00 ET; half-days are the caller's to exclude before building it. *)
type universe

type universe_error =
  | Duplicate_session of int
  | Not_weekday of int
  | Exchange_closed of int (** listed in {!Hl_flow_shock.nyse_2026_closed} *)
  | Embargoed_session of int (** session close at or after 2026-11-01T00:00Z *)
  | Wrong_session_count of
      { expected : int
      ; got : int
      }

val universe_error_name : universe_error -> string

(** Any number of sessions; for synthetic tests and diagnostics. *)
val universe : int list -> (universe, universe_error list) result

(** As {!universe}, also requiring exactly {!expected_sessions}: the judged universe. *)
val registered_universe : int list -> (universe, universe_error list) result

(** Sessions in ascending order. *)
val sessions : universe -> int list

(** UTC ms of 09:30 and 16:00 ET on an ET day (DST from {!Hl_flow_shock.et_offset_ms}). *)
val session_open_ms : int -> int

val session_close_ms : int -> int

(** {1 Archival calendar} *)

type era =
  | Fast (** UTC dates 2026-04-03 to 2026-06-15 *)
  | Slow (** UTC dates 2026-06-16 to 2026-10-31 *)

(** Era of a UTC date (days since epoch); [None] outside [\[2026-04-03, 2026-11-01)]. *)
val era_of_date : int -> era option

(** Monday-start week index: equal for dates in the same Monday-Sunday week. *)
val week_of_date : int -> int

(** H-1 inventory of the full-session intersection: 137 dates, 50 fast, 87 slow, 29
    Monday-start weeks. *)
type inventory =
  { dates : int list (** ascending *)
  ; fast : int
  ; slow : int
  ; weeks : int
  ; dropped : (int * string) list (** candidate session and why it is not in [dates] *)
  }

(** Sessions whose UTC date is a complete fill day and a complete book day inside the
    archival interval. [candidates] are full NYSE sessions as ET days (an RTH session
    lies within its own UTC date); shortened sessions must not be passed. Days are never
    inferred complete: absent from either list means dropped. *)
val intersect
  :  fill_days:int list
  -> book_days:int list
  -> candidates:int list
  -> inventory

type inventory_error =
  | Inventory_mismatch of
      { field : string
      ; expected : int
      ; got : int
      }
  | Session_identity of
      { missing : int list
      ; extra : int list
      } (** the dates are not {!registered_dates}, whatever their counts *)

val inventory_error_name : inventory_error -> string

(** The registered session identities (H-1, "Population and clocks"): weekdays from
    2026-04-03 to 2026-10-31 less the five closures and less July 8, July 13-17, August 24,
    September 4 and September 17, whose books miss an hour. 137 dates, ascending. *)
val registered_dates : int list

(** [Ok] only when the dates are exactly {!registered_dates}. The counts 137/50/87/29
    are also reported field by field, since another set can share them; the
    universe is then built from [dates] with {!registered_universe}'s checks. *)
val registered_inventory
  :  inventory
  -> ( universe
       , [ `Inventory of inventory_error list | `Universe of universe_error list ] )
       result

(** {1 Confirmations} *)

type sign =
  | Up
  | Down

(** One detector confirmation. [decision_ms] is the signal time [t_S = K(b_1)]: the known
    time of the confirming book, never the trigger trade or the book's exchange time. *)
type confirmation =
  { cid : int (** caller's identifier, echoed back *)
  ; decision_ms : int
  ; sign : sign
  }

type block =
  | Am (** [\[09:35,12:40)] ET *)
  | Pm (** [\[12:40,15:45)] ET *)

val block_name : block -> string

(** The block containing a UTC instant, if any. Bounds are exact milliseconds. *)
val block_of : int -> block option

(** UTC ms at which a block opens on an ET day. *)
val block_start_ms : int -> block -> int

type refusal =
  | Not_buy (** IBIT is long/flat: [Down] confirmations are never admitted *)
  | Outside_universe (** ET day of the decision is not a registered session *)
  | Outside_blocks (** before 09:35, at or after 15:45 ET *)
  | Crosses_close (** [decision + 5 s + 12 min >= close] *)
  | Block_filled
  (** a later confirmation in a block already admitted: never a replacement *)

val refusal_name : refusal -> string

(** Whether a refusal is removal by the admission cap, as opposed to ineligibility. Only
    [Block_filled] is. *)
val removed_by_cap : refusal -> bool

type input_error =
  | Unsorted of int (** [cid] of the first confirmation known before its predecessor *)
  | Embargoed_decision of int (** [cid] decided at or after the embargo *)

val input_error_name : input_error -> string

(** Diagnostic only, never a refusal: H-1 section 5 registers no overlap rule, so an
    admission whose decision is at or before an earlier admission's latest exit
    ([decision + 5 s + 12 min]) is still admitted and listed here. The detector's 15-minute
    cooldown should keep this list empty. *)
type overlap =
  { earlier : confirmation (** the earlier admission *)
  ; later : confirmation (** the admission that overlaps it *)
  }

type admission =
  { conf : confirmation
  ; session : int
  ; block : block
  ; offset_ms : int (** decision minus block start: the admission-time distribution *)
  }

type report =
  { confirmations : int (** every input, both signs (uncapped detector confirmations) *)
  ; buys_in_mask : int (** [Up] confirmations inside a registered session's blocks *)
  ; admitted : admission list (** in decision order; at most two per session *)
  ; refused : (confirmation * refusal) list (** in decision order *)
  ; refusal_counts : (refusal * int) list (** every refusal kind, zeros included *)
  ; removed_by_cap : int
  ; per_session : (int * int) list (** every registered session with its admissions *)
  ; zero_event_sessions : int
  ; overlaps : overlap list (** in decision order of [later]; see [overlap] *)
  }

(** Admit in known-time order. Input must be sorted by [decision_ms] (ties keep input
    order); an unsorted or embargoed input is an [Error], never silently reordered or
    dropped. Each confirmation's fate depends only on it and earlier ones. *)
val admit : universe -> confirmation list -> (report, input_error) result
