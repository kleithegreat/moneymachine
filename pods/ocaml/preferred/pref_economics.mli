(** What an issuer count leaves out: cost and dependence. Arithmetic on stated
    assumptions, with no market data. Basis points and trading sessions. *)

(** Share of a gap that closes in [hold] sessions at half-life [half_life]. *)
val recovered : half_life:float -> hold:float -> float

(** The gap that only covers [cost] after [hold] sessions, if the whole recovery
    comes from the cheap leg (the memo's assumption, and the generous one). *)
val required_gap : cost:float -> half_life:float -> hold:float -> float

(** Evenly spread events over one 90-day window, under Run 3's planning formula
    [N / (1 + .18 k_issuer + .01 k_day + .04 k_sector-day + .003 k_week + .05 k_batch)].
    The weights are unverified assumptions. [shared_shock] treats each block's
    events as one batch, as a common rate or credit move would. *)
type design =
  { issuers : float
  ; per_issuer : float (** events per issuer in the window *)
  ; blocks : float (** entry dates *)
  ; weeks : float
  ; sectors : float
  ; shared_shock : bool
  }

(** The memo's design: 1,092 events over 20 blocks, 13 weeks and 11 sectors. *)
val memo : issuers:float -> design

val n_eff : design -> float

(** The limit of {!n_eff} as issuers grow, all else fixed. *)
val n_eff_limit : design -> float

(** Fewest issuers with [n_eff >= target] at a fixed number of events each.
    [None] when no number suffices. *)
val issuers_needed : design -> target:float -> int option

(** Smallest confirmable net mean, [3.41 sigma / sqrt n]. *)
val mde : sigma:float -> n_eff:float -> float
