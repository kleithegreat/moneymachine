(** Offline tender commands ([plan], [count], [pilot]); see [wiki/systems/tender-feasibility.md].
    Filings can contain market prices; only [pilot] restricts output to accessions, categories and counts. *)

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

(** Reads indexes twice for tender filers; directories expand to their files. *)
val load : interval -> string list -> loaded

(** Writes [fetch.tsv] and [plan.json] bounding possible fund offers before reading filings. *)
val plan : interval -> loaded -> out:string -> Yojson.Safe.t

type options =
  { at : string option (** report what was known at this New York instant *)
  ; synthetic : bool
  ; cost_bp : (float * float) option
    (** assumed round-trip cost, copied into the 27H table *)
  }

(** Writes full count tables and summaries (see [wiki/systems/tender-feasibility.md]).
    Clause snippets are suppressed unless [synthetic] is true; still exports terms and names. *)
val count : interval -> options -> loaded -> docs:string -> out:string -> Yojson.Safe.t

(** Static error code raised by {!pilot}; never contains paths, text or exception details. *)
exception Pilot_refused of string

(** Offline allowlisted check on selected original filings; writes [pilot.tsv] and [pilot.json]
    with validated accessions, closed categorical flags and counts only. *)
val pilot : ?synthetic:bool -> docs:string -> out:string -> string list -> Yojson.Safe.t
