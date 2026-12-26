(** The recipe, stage by stage. Pure over an {!Input.t}: one {!prepare} serves the conventions that share its row
    filter, one {!evaluate} per convention. *)

type status =
  | Eligible
  | No_prior
  | Prior_not_earlier
  | Current_rows
  | Prior_rows
  | Few_continuing

(** In the order the tests are applied; a manager carries the first it fails. *)
val statuses : (status * string) list

val status_name : status -> string

type position =
  { cusip : int
  ; shares : int
  ; com : bool (** some qualifying row of it has a [COM] title *)
  }

(** The median is the mean of the two; they are equal unless an even count is averaged. *)
type median =
  { low : Exact.ratio
  ; high : Exact.ratio
  }

val median_float : median -> float

type manager =
  { cik : string
  ; current : Input.filing
  ; before : Input.filing option
  ; status : status
  ; current_rows : int
  ; prior_rows : int
  ; now : position array (** by CUSIP number; empty unless both row counts passed *)
  ; earlier : position array
  ; continuing : int
  ; entries : int
  ; exits : int
  ; median : median option
  ; now_any : int array
  ; earlier_any : int array
  }

type kind =
  | Continuing
  | Entry
  | Exit

type vote =
  { cusip : int
  ; date : Day.t
  ; accession : string
  ; cik : string
  ; kind : kind
  ; adjusted : int
  ; raw : int
  }

(** Cumulative breadth of one CUSIP after a date's votes. *)
type step =
  { cusip : int
  ; date : Day.t
  ; adjusted : int
  ; raw : int
  }

type event =
  { at : step
  ; day : int
  ; imbalance : int (** adjusted votes over the outcome window *)
  }

type prepared =
  { input : Input.t
  ; options : Recipe.t
  ; canonical : int array
  ; managers : manager list (** by CIK *)
  ; exclusions : (string * int) list
    (** holdings rows of the managers' two reports, by the first test each fails *)
  }

type result =
  { prepared : prepared
  ; convention : Recipe.convention
  ; votes : vote array (** by CUSIP number, date, accession; both zero is left out *)
  ; breadth : step list
  ; events : event list
  }

(** Whether a convention filters titles before the counts, which decides {!prepare}'s [com]. *)
val com_in_rows : Recipe.t -> Recipe.convention -> bool

val prepare : Input.t -> Recipe.t -> com:bool -> prepared
val evaluate : prepared -> Recipe.convention -> result
val run : Input.t -> Recipe.t -> Recipe.convention -> result

(** [`Decided (adjusted right, raw right, raw tied)]. *)
val score : event -> [ `Undecided | `Decided of bool * bool * bool ]

(** The five columns of the record's table, in its order. *)
type totals =
  { events : int
  ; decided : int
  ; adjusted_correct : int
  ; raw_correct : int
  ; raw_ties : int
  }

val totals : result -> totals
val cusip_name : prepared -> int -> string
