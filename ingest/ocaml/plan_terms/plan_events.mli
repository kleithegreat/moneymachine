(** Reads the tables of the dividend plan tools and writes theirs. Every refusal is
    [Plan_tsv.Refused] and leaves no output. *)

type entry =
  { doc_id : string
  ; issuer : string
  ; form : string
  ; accepted : int
  ; sha256 : string option
  ; file : string
  }

val manifest_header : string list
val fields_header : string list
val dividends_header : string list
val economics_header : string list
val label_header : string list
val answers_header : string list

(** Checks every date of the manifest before any document is opened. *)
val manifest : string -> entry list

(** Refuses a directory inside [data/holdout] or an [embargo] tree, after resolving links. *)
val safe_dir : string -> string

(** [fields.tsv] for every document, and the count of documents by class. *)
val extract : dir:string -> entry list -> string

(** Re-reads every quoted clause from the raw files. The number of clauses checked. *)
val verify : dir:string -> entry list -> string -> int

(** [(doc_id, field) -> value] from [fields.tsv]. *)
val values : string -> (string * string, string) Hashtbl.t

(** The same from a label file. *)
val labels : string -> (string * string, string) Hashtbl.t

val docs : entry list -> string -> Plan_ledger.doc list
val dividends : string -> Plan_ledger.dividend list
val answers : Plan_ledger.doc list -> Plan_ledger.dividend list -> string

type band =
  { low : float
  ; high : float
  }

(** How a purchase window meets the 24D hold, from 15:40 on the payment date to 10:30 the next
    session. *)
type overlap =
  | Before_entry (** buying is over before the entry *)
  | After_exit (** it can't start until after the exit *)
  | Inside of float option
  (** The share of the buying that falls inside if it is spread evenly over the window's sessions.
      [None] when the window is not stated, or only its end is. *)

val overlap : payment:Plan_date.t -> string -> overlap

(** A number as the event file writes it: digits and a dot, six significant digits. *)
val decimal : float -> string

type written =
  { rows : string
  ; written : int
  ; before_entry : int (** left out *)
  ; after_exit : int (** left out *)
  ; entry_protected : int (** left out, and counted in [rows] under the header *)
  ; exit_protected : int
    (** the same, for a hold that starts before the window and ends in it *)
  }

(** Wave 27 event rows (hypothesis 24D) for dividends whose answer at the decision is [market] and
    whose agent can buy inside the hold. The size is only what falls inside it. [participation] is
    used where the governing document states none. *)
val events
  :  docs:Plan_ledger.doc list
  -> economics:string
  -> participation:band
  -> turnover:band
  -> synthetic:bool
  -> Plan_ledger.dividend list
  -> written
