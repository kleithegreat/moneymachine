(** Test support only: planted quote worlds over {!Ibit_design_fixture}, the files that go
    with its frozen run, and the two records a person writes. Everything is invented, and
    the signatures say so. *)

(** {1 Quote worlds} *)

(** Planted midpoint moves in bp over each event's primary holding, one quote every two
    seconds. *)
type world =
  { bp : [ `S | `B0 | `B1 | `R | `Sell ] -> float
  ; noise : float
  ; avail : int -> int option
  ; drop : int -> int -> bool (** day, ms *)
  }

(** Passes: S moves 40 bp, every control 8; quotes are available after 200 ms. *)
val positive : world

val px : int -> Ibit_cost.price
val day_quotes : world -> int -> Ibit_quotes.event list

(** Whether a quote at [ms] can bear on a label of the frozen design: all others may be
    dropped without changing a judgment. *)
val near_a_mark : int -> int -> bool

(** {1 Files of the source run} *)

(** The text of a JSON output of the handoff, closing hash included. *)
val json : Yojson.Safe.t -> string

val report : ?matches:int -> Ibit_manifest.t -> Yojson.Safe.t
val source : Ibit_manifest.t -> string
val config : string
val files : ?matches:int -> Ibit_manifest.t -> Ibit_pretarget.files

(** {1 Synthetic signatures} *)

(** Each field can be replaced or, with [None], left out. *)
val approval : ?change:(string * Yojson.Safe.t option) list -> string -> string

val audit
  :  ?change:(string * Yojson.Safe.t option) list
  -> identity:string
  -> report:string
  -> provenance:string
  -> unit
  -> string

(** {1 Responses} *)

(** The quotes of one day as the invented provider's pages. [ns] shifts each time. *)
val pages : ?ns:(int -> int) -> Ibit_quotes.event list -> string list

(** Invented documents for everything the quote schema lacks; each quote is available
    200 ms after its time. Takes every session's quotes. *)
val supplement : (int * Ibit_quotes.event list) list -> string

(** A fetch log for {!pages} of each planned session, bodies written through [body name],
    starting at [sent_ms]. *)
val log
  :  sent_ms:int
  -> body:(string -> string -> unit)
  -> (Ibit_sip.request * string list) list
  -> string
