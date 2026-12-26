(** What an issuer count leaves out: cost and dependence. Arithmetic on stated
    assumptions, with no market data. Basis points and trading sessions. *)

(** Share of a gap that closes in [hold] sessions at half-life [half_life]. *)
val recovered : half_life:float -> hold:float -> float

(** The gap that only covers [cost] after [hold] sessions, if the whole recovery
    comes from the cheap leg (the memo's assumption, and the generous one). *)
val required_gap : cost:float -> half_life:float -> hold:float -> float

(** {1 Dependence}

    Run 3's planning formula,
    [N / (1 + .18 k_issuer + .01 k_day + .04 k_sector-day + .003 k_week + .05 k_batch)],
    with unverified weights. Each [k] is the mean, over {e events}, of how many
    others share that key: [sum n_g^2 / N - 1] over groups of [n_g]. That is what
    the variance of an equally weighted mean needs. The plain average group size
    less one is smaller whenever groups are uneven and overstates the result. *)

type event =
  { issuer : string
  ; sector : string
  ; entry : int (** day *)
  ; exit : int (** day. Its Monday-to-Sunday week is the event's week. *)
  }

(** The formula on actual events. [shared_shock] treats each entry date's events as
    one batch, as a common rate or credit move would. 0 for no events. *)
val n_eff_of_events : shared_shock:bool -> event list -> float

(** A planned 90-day window with no event list. Issuers, dates, sectors and weeks
    are alike, so every figure is a best case for its event count.

    [chance] says how events fall into slots. At 1 every group has exactly its
    average size. Below 1 each slot fills independently with that probability, and
    an event then expects [mean - chance] others in its group, not [mean - 1]. *)
type design =
  { issuers : float
  ; per_issuer : float (** events per issuer in the window *)
  ; blocks : float (** entry dates *)
  ; weeks : float
  ; sectors : float
  ; chance : float
  ; shared_shock : bool
  }

(** The memo's design: 1,092 events over 20 blocks, 13 weeks and 11 sectors,
    spread evenly. *)
val memo : issuers:float -> design

val n_eff : design -> float

(** The limit of {!n_eff} as issuers grow, all else fixed. Uneven dates only
    lower it. *)
val n_eff_limit : design -> float

(** Fewest issuers with [n_eff >= target] at a fixed number of events each.
    [None] when no number suffices. *)
val issuers_needed : design -> target:float -> int option

(** Smallest confirmable net mean, [3.41 sigma / sqrt n]. *)
val mde : sigma:float -> n_eff:float -> float
