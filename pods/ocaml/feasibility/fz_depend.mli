(** How many independent observations a set of events is worth.

    Two events are given a correlation that adds one weight for each key they
    share. With [s_i] the standard deviation of event [i], the variance of the
    equally weighted mean of [n] events is exactly

    [(sum s_i^2 + sum_k w_k (sum_g (sum_{i in g} s_i)^2 - sum s_i^2)) / n^2]

    over the keys [k] and their groups [g]. With equal [s_i] the effective count
    is [n / (1 + sum_k w_k k_k)], [k_k] being the mean number of other events
    that share the key. That is Run 3's planning formula, with [k] averaged over
    events, so uneven groups count in full. *)

type weights =
  { issuer : float
  ; batch : float
  ; day : float
  ; sector_day : float
  ; week : float
  ; family : float
  }

(** No dependence at all. The best case that can be imagined, not a belief. *)
val independent : weights

(** Run 3's unverified planning weights: 0.18, 0.05, 0.01, 0.04, 0.003, and no
    family term. *)
val planning : weights

(** Twice the planning weights, and 0.05 for a shared family. An assumption. *)
val adverse : weights

(** Every event of one day counts as a single observation. *)
val one_a_day : weights

(** What an unknown key means: its own group, or one group with every other
    unknown. Unknown sectors only group within a day. *)
type unknowns =
  | Apart
  | Together

(** A set that grows one event at a time. *)
type t

val create : weights -> unknowns -> t
val add : t -> Fz_event.t -> s:float -> unit
val count : t -> int

(** Standard deviation of the mean, 0 for the empty set. *)
val sd_mean : t -> float

(** [sum s_i^2 / (n^2 sd_mean^2)] times [n]. 0 for the empty set. *)
val n_eff : t -> float

type concentration =
  { groups : int (** known groups *)
  ; unknown : int (** events whose key is unknown *)
  ; largest : float (** share of events in the largest known group *)
  ; top5 : float
  ; effective : float
    (** inverse Herfindahl count, unknown keys apart: the number of independent
        observations if events that share the key were one observation *)
  }

type key =
  | Issuer
  | Family
  | Sector
  | Batch
  | Day
  | Week

val keys : key list
val key_name : key -> string
val concentration : key -> Fz_event.t list -> concentration

(** Groups joined by a chain of shared issuers or batches, and the share of
    events in the largest one. Events in different groups share neither. *)
val components : Fz_event.t list -> int * float
