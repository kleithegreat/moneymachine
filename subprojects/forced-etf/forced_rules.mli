(** Announced fund rules and scheduled rebalances: what a fund said it would do, and when it said so.

    This is the only source of a scheduled event. A difference between two holdings reports is a
    {!Forced_measure.difference}, another type with no conversion to this one. *)

type method_ =
  | Cap of float (** weights above this are cut to it *)
  | Equal
  | Reconstitution of
      { enter : int (** joins when ranked at or above this *)
      ; keep : int (** stays while ranked at or above this; [keep >= enter] *)
      }
  | Unstated (** the notice gives dates and no method *)

type notice = private
  { event : string (** the fund's own name for the rebalance, the same in every version *)
  ; series : string
  ; trade_date : string
  ; sessions : int
    (** sessions over which the notice says trading is spread, 1 when it says one *)
  ; sessions_stated : bool
  ; reference_date : string option
  ; method_ : method_
  ; cancelled : bool
  ; known_at : int
  ; source : string
  ; weights_source : string option
    (** Evidence that target weights for this version were available by [known_at]. *)
  }

type t

(** TSV: [event, series, trade_date, sessions, reference_date, method, cap, enter_rank, keep_rank, status, known_at,
    source]. [method] is cap, equal, reconstitution or unstated, [status] scheduled or cancelled; [sessions],
    [reference_date] and the three parameters may be [?]. A later [known_at] with the same series and event replaces
    the earlier version from that time on. Simultaneous versions are refused. Optional [weights_source] is a
    citation or [?]. Use a new version at actual availability; never backdate it to the schedule or reference date. *)
val load : string -> t

(** The version of every event in force at [at], cancelled ones left out. *)
val in_force : t -> at:int -> notice list

(** Every version, in the order it became known. *)
val versions : t -> notice list

(** What an announcement changed: the version before and the version after, for one event. *)
type change = private
  { before : notice
  ; after : notice
  }

val changes : t -> at:int -> change list

(** A version announced only on or after the day it trades cannot have been used. *)
val announced_late : notice -> bool
