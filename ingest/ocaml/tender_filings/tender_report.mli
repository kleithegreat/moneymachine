(** The three offline commands: what to fetch, how many listed closed-end fund offers there were,
    and an allowlisted pilot check on selected original documents.

    Filings can include market prices. Only [pilot] restricts output to identifiers, categories and
    counts. *)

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
    became known later about the same offers is in [sample_later.tsv]. Clause snippets in
    [history.tsv], [sample.tsv] and [sample_later.tsv] are suppressed unless [synthetic] is true. *)
val count : interval -> options -> loaded -> docs:string -> out:string -> Yojson.Safe.t

(** Static error code raised by {!pilot}. Never contains paths, filenames, raw text or exception
    messages. *)
exception Pilot_refused of string

(** Offline pilot check for a small directory of explicitly selected [ACCESSION.txt] or
    [ACCESSION.txt.gz] original tender filings. Writes [pilot.tsv] and [pilot.json] with validated
    accessions, strictly allowlisted categorical flags and aggregate counts only. *)
val pilot : ?synthetic:bool -> docs:string -> out:string -> string list -> Yojson.Safe.t
