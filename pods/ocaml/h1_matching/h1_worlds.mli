(** Synthetic worlds for the H-1 matching bias (Wave 26E). Each world switches on one way in
    which a matched control, or the S event itself, can depend on a return that is still to
    come. No strategy earns anything in any world without [drift], so a matched difference
    away from zero is bias.

    Prices, flows and events are invented. The baselines' grids, volatility bins and the
    matching are the registered code ({!Ibit_match}), called and never changed. *)

(** How a price path moves. *)
type path =
  { drift : float
    (** SD of a slowly varying drift, as a share of the step SD: positive values make
        returns persist (half-life 5 minutes) *)
  ; vol_sd : float (** SD of log volatility (half-life 1 hour) *)
  }

val martingale : path

type s_rule =
  | Random_time (** S ignores every price *)
  | First_rise of float
  (** S is the first one-minute rise of 1.5 trailing volatilities at or after a start drawn
      in the first given share of the block; 0 is the block's own start *)
  | Coin_label
  (** every such rise, at least 60 s apart, is a shock; a fair coin calls it depleted. S is
      the block's first depleted shock and R are the replenished ones *)

type world =
  { name : string
  ; path : path (** the price that pays *)
  ; signal : path option
    (** [None]: the baselines read the price that pays. [Some p]: they read an independent
        price moving as [p], so they know nothing about any payoff *)
  ; s_rule : s_rule
  }

(** One control candidate or event, with what a trade decided there earns. *)
type point =
  { t : int
  ; bin : int
  ; am : bool
  ; pay : float (** bp over the registered holding interval *)
  }

type leg =
  { at : int (** S's decision *)
  ; s : float
  ; c : float
  ; gap_ms : int (** control decision minus S decision *)
  }

(** What one session contributes to every estimator. *)
type session =
  { events : point list
  ; cells : (float * float) * (float * float)
    (** S's and the baseline policy's pay per block (B0, then B1), a block it stands aside
        in earning zero *)
  ; b0 : side
  ; b1 : side
  ; r : side
  }

and side =
  { registered : leg list (** {!Ibit_match.match_session} as registered *)
  ; foreign_pay : leg list (** the same matches, paid by an unrelated price *)
  ; earlier : leg list (** only controls decided before S offered *)
  ; later : leg list (** only controls decided after S offered *)
  ; washed : leg list (** later controls whose own look-back starts after S's exit *)
  ; first_later : leg list
    (** {!H1_causal.first_after}: the first later control that passes the registered block,
        bin and caliper filters. Chosen without looking ahead *)
  ; no_bin : leg list (** volatility bins ignored *)
  ; recentred : leg list
    (** [s] is S minus control, [c] the same for a random instant of S's placebo pool *)
  ; candidates : point list (** everything the matcher could choose *)
  ; strata : (int * float * int) list
    (** stratum, summed pay and count of every candidate: no matching at all *)
  }

(** A stratum of the pooled comparison: block and volatility bin. *)
val stratum : point -> int

(** The registered grids over one world's own price, by the simulator's shortcut and by
    {!Ibit_match.grid}. For the test that they agree. *)
val grids : path -> seed:int -> (Ibit_match.point list * Ibit_match.point list) list

(** Session [i] of a seed. [full = false] leaves everything but [registered],
    [foreign_pay] and [first_later] empty and takes a third of the time. [future = (t, seed)]
    redraws every price after [t], and only those. *)
val session : ?full:bool -> ?future:int * int -> world -> seed:int -> int -> session

(** [n] sessions, in parallel, without their candidate lists, which would fill memory. The
    result does not depend on [domains]. *)
val sessions : ?domains:int -> ?full:bool -> world -> seed:int -> n:int -> session array
