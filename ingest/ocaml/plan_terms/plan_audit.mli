(** Sampling, reader agreement and provisional decision rules of the 100-document audit
    (wiki/research/dividend-plan-audit.md). *)

type candidate =
  { issuer : string
  ; stratum : string
  ; doc_id : string
  }

type pick =
  { doc : candidate
  ; rank : int (** 1 is first in its stratum *)
  ; reserve : bool
  }

(** One document per issuer, both chosen by hash order from the seed, so a rerun or a second person
    draws the same list. Each stratum also gets as many reserves as its quota. *)
val sample : seed:string -> quota:(string * int) list -> candidate list -> pick list

(** Observed agreement and Cohen's kappa over paired values. Kappa is [None] when both readers used
    one value throughout. *)
val agreement : (string * string) list -> float * float option

(** Exact two-sided interval for a proportion at the given total error. *)
val interval : k:int -> n:int -> alpha:float -> float * float

type call =
  | Kill
  | Pass
  | Unsettled

(** [Kill] when even the favourable count is under [cut], [Pass] when the unfavourable one reaches
    it. *)
val call : favourable:int -> unfavourable:int -> n:int -> cut:float -> call
