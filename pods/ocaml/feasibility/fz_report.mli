(** The three verdicts, and the report around them. *)

type verdict =
  | Impossible_if_favorable of string
  (** arithmetic: fails with every assumption at its favourable end. It holds
        only for the events given and the assumptions printed beside it. *)
  | Insufficient_evidence of string list
  (** everything else, including a design that looks fine *)
  | Empirically_rejected of Fz_evidence.rejection

type section =
  { profile : Fz_profile.t
  ; events : Fz_event.t list
  ; excluded : (string * int) list (** left out of the file, by reason *)
  ; synthetic : bool
  ; verdict : verdict
  ; favourable : Fz_screen.outcome
  ; planning : Fz_screen.outcome
  ; daily : Fz_screen.outcome
  ; adverse : Fz_screen.outcome
  ; needed : float option
  ; not_admitted : (Fz_evidence.t * string) list
  }

(** With any exclusion the file covers too little to show that something is
    impossible. *)
val judge
  :  ?excluded:Fz_event.exclusion list
  -> Fz_profile.t
  -> Fz_event.t list
  -> Fz_evidence.t list
  -> section

(** One section for every hypothesis present, in name order. *)
val sections
  :  ?excluded:Fz_event.exclusion list
  -> (Fz_event.hypothesis -> Fz_profile.t)
  -> Fz_event.t list
  -> Fz_evidence.t list
  -> section list

val verdict_name : verdict -> string
val render : section list -> string
val to_json : section list -> Yojson.Safe.t
