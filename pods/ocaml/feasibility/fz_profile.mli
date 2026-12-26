(** What each hypothesis assumes, kept apart from every other hypothesis. None
    of these numbers is a measurement, and no gate below is registered. *)

type span =
  { least : float
  ; most : float
  ; why : string
  }

type t =
  { hypothesis : Fz_event.hypothesis
  ; title : string
  ; payer : string (** who would be paying for the edge *)
  ; sigma : span (** bp per day of the hedged position *)
  ; capture : span (** share of the price impact earned; 1 if not a flow design *)
  ; impact : span (** Y in [Y s sqrt (Q / V)] *)
  ; gate : string (** its own provisional gate, in words *)
  ; gate_check : Fz_event.t list -> string (** the gate's own count on a file *)
  ; baseline : string
  ; max_events : float option
    (** the most events that can ever exist, only if somebody has shown it *)
  }

val get : Fz_event.hypothesis -> t

(** Applies an assumptions file: [hypothesis, name, low, high, source], tab
    separated with that header. [name] is [sigma_bp_day], [capture], [impact_y]
    or [max_events] (whose two ends must agree). Raises {!Fz_event.Refused}. *)
val override
  :  file:string
  -> string
  -> (Fz_event.hypothesis -> t)
  -> Fz_event.hypothesis
  -> t

(** The header row of an assumptions file. *)
val header : string
