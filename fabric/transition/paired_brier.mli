(** Weekly-clustered paired Brier difference between a reading arm and its matched
    ablation arm (wiki/research/agenda.md, eventual backlog 1).

    Anti-selection: [score] takes the full registered cohort and refuses to score unless
    every registered pair is present exactly once, has both arms and is resolved. There
    is no filter argument: pairs whose session was denied, failed an audit or exited
    early are scored like any other, and [audit_status] is only tallied. *)

type arm =
  | Reading
  | Ablation

type audit_status =
  | Passed
  | Denied
  | Early_exit
  | Failed
  | Unknown

type pair =
  { pair_id : string
  ; registration_week : int (** see [week_index] *)
  ; p_reading : float option
  ; p_ablation : float option
  ; outcome : int option
  ; audit_status : audit_status
  ; resolved_at : string option (** informational only *)
  }

type error =
  | Empty_cohort
  | Empty_pair_id
  | Duplicate_registration of string
  | Duplicate_pair of string
  | Unregistered_pair of string
  | Dropped_pair of string (** registered but absent from the scored list *)
  | Missing_arm of string * arm
  | Unresolved of string
  | Bad_probability of string * arm * float
  | Bad_outcome of string * int
  | Bad_looks of int
  | Bad_alpha of float

(** How far the clustered SE can be trusted. Only [Clustered] yields a z statistic. *)
type inference =
  | Clustered (** at least two weeks and a positive SE *)
  | Single_cluster
  (** one week: the week sum of deviations from the mean is identically zero, so SE is
      undefined ([se = None]) *)
  | Zero_variance (** at least two weeks, every week sum zero: [se = Some 0.] *)

type report =
  { n_pairs : int
  ; n_clusters : int
  ; status_counts : (audit_status * int) list (** every status, in declaration order *)
  ; differences : (string * float) list (** d_i in input order *)
  ; mean_brier_reading : float
  ; mean_brier_ablation : float
  ; mean_d : float (** negative: the reading arm has the lower Brier loss *)
  ; se : float option (** sqrt (sum_w s_w^2) / n_pairs *)
  ; se_iid : float option (** the same formula with one pair per cluster; n >= 2 *)
  ; z : float option (** mean_d / se, normal reference *)
  ; p_two_sided : float option
  ; p_one_sided : float option (** H1: mean d < 0 *)
  ; looks : int
  ; alpha : float
  ; alpha_per_look : float (** alpha / looks *)
  ; p_adjusted : float option (** min 1 (looks * p_two_sided) *)
  ; reject : bool (** p_adjusted <= alpha; always false unless [Clustered] *)
  ; inference : inference
  }

val arm_to_string : arm -> string
val audit_status_to_string : audit_status -> string
val audit_status_of_string : string -> audit_status option
val error_to_string : error -> string

(** UTC week index, weeks starting Monday 00:00. Week 0 holds 1970-01-01. *)
val week_index : Ledger.Time.t -> int

(** Standard normal CDF. *)
val normal_cdf : float -> float

(** [min 1 (looks * p)]. [looks] must be 1 or 2. *)
val bonferroni : looks:int -> float -> (float, error) result

(** [looks] defaults to 1, [alpha] to 0.05. *)
val score
  :  ?looks:int
  -> ?alpha:float
  -> registered:string list
  -> pair list
  -> (report, error) result
