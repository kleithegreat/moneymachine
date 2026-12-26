(** The two offline commands: what to fetch, and how many listed closed-end fund offers there were.

    Nothing here reads a price, a return or a trading volume. *)

exception Refused of string

type interval =
  { from : string
  ; until : string (** last filing date counted *)
  }

(** January 1, 2016 to October 31, 2026. *)
val counted : interval

(** 200 offers: Wave 24's proposed screen. PROVISIONAL. Nothing is registered. *)
val provisional_threshold : int

type verdict =
  | Reached (** the offers that are certainly listed reach the threshold *)
  | Below (** all that could be listed stay below it, and the inputs have no gap *)
  | Undecided

val verdict : threshold:int -> certain:int -> possible:int -> complete:bool -> verdict

(** Indexes and the companies that filed an issuer tender form. *)
type loaded

(** [load files] reads the indexes twice, keeping rows only for companies with a tender form. A
    directory stands for the files in it. *)
val load : interval -> string list -> loaded

(** Writes [fetch.tsv] and [plan.json]. The count of originals from filers that may be funds bounds
    the answer before any document is read. *)
val plan : interval -> loaded -> out:string -> Yojson.Safe.t

type options =
  { at : string option (** report what was known at this New York instant *)
  ; synthetic : bool
  ; cost_bp : (float * float) option
    (** assumed round-trip cost, copied into the 27H table *)
  }

(** Writes the event, history, abstention and source tables, [events-27h.tsv], [summary.json] and
    [summary.md]. [sample.tsv] is for a human check and holds only terms that stood at entry. What
    became known later about the same offers is in [sample_later.tsv]. *)
val count : interval -> options -> loaded -> docs:string -> out:string -> Yojson.Safe.t
