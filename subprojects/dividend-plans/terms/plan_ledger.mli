(** Which version of a plan governs one dividend, at one decision time.

    The rules are those of "Which version governs a dividend" in wiki/research/dividend-plan-audit.md.
    Nothing accepted after the decision is read, and a version never reaches back past its effective
    date. *)

type doc =
  { doc_id : string
  ; issuer : string
  ; accepted : int (** seconds since 1970 *)
  ; fields : (string * string) list
  }

type side =
  | Below
  | At
  | Above

type nav =
  | Side of side
  (** settled by someone, against the switching line public at the time. It answers for another line
      only where the order of the two leaves no doubt. *)
  | Price of float
  (** the price as a percentage of NAV, which any line can be compared with *)

type dividend =
  { event_id : string
  ; issuer : string
  ; declared : Plan_date.t option
  ; record : Plan_date.t
  ; payment : Plan_date.t
  ; known_at : int
  ; decision : int
  ; nav : (nav * int) option (** the comparison, and when it was public *)
  }

type answer =
  | Market
  | Issue
  | Cash
  | Abstain of string (** reason *)

type result =
  { answer : answer
  ; governing : doc option
  ; from_ : doc option (** the version whose source clause applies, if inherited *)
  }

val get : doc -> string -> string

(** Every reason an [Abstain] can carry. *)
val reasons : (string * string) list

(** Using only documents accepted by the decision. *)
val at_decision : doc list -> dividend -> result

(** Using every document given. For measuring revisions, never for a signal. *)
val in_hindsight : doc list -> dividend -> result

(** Undated descriptions accepted on both sides of the payment date that state the same source. A
    diagnostic for how often dating is the only obstacle; it answers nothing. *)
val bracketed : doc list -> dividend -> string option

val answer_name : answer -> string
