(** A deterministic synthetic market for the 15 F3 funds and seven stocks.

    Every number is invented. The sizes in {!concentrated} are round planning
    values, not observations, and no output is evidence about any market. Dates
    are ordinary 2025 sessions, outside the protected window.

    The generator plants the process, never a result: stock paths, fund books
    that reset to target at each close, swaps by counterparty, ETF trading at a
    premium or discount, creations that follow that trading only as far as
    [creation_fidelity] says, and files published late, restated, withdrawn or
    not at all. What a selector then does is computed by {!F3_observe} from the
    published records alone. Prices after 15:45 are only in {!outcome}, which
    {!F3_observe.archive} cannot carry.

    Each draw comes from a stream keyed by seed, purpose and session, so
    changing one session never moves another session's draws. *)

type date = F3_input.date

type stock =
  { underlying : string
  ; price0 : float
  ; adv : float (** mean dollar volume per session *)
  ; vol : float (** standard deviation of a session's return *)
  }

type fund =
  { ticker : string
  ; aum0 : float
  ; nav0 : float
  ; turnover : float (** dollar volume per session over net assets *)
  }

(** Chance per file, bar, snapshot or quote, each session. *)
type hazards =
  { late : float (** received after 15:25 of the session that needs it *)
  ; missing : float
  ; restated : float (** a wrong first version, corrected before 15:25 *)
  ; restated_late : float (** corrected only after 15:25 *)
  ; withdrawn : float
  ; quote_gap : float (** no quote at 15:45 for a stock *)
  ; no_borrow : float
  ; halted : float
  ; late_trade : float (** an ETF trade reported an hour late *)
  }

val no_hazards : hazards

(** What the Direxion file really means in this world; the observer sees only
    the numbers. *)
type direxion_truth =
  { market_value_is_notional : bool
  ; trade_date_is_close : bool
  }

(** The assumptions that happen to be right in this world. A real run has no
    such function: the truth is what a first capture must establish. *)
val matching_conventions : direxion_truth -> F3_issuer.conventions

type params =
  { seed : int
  ; sessions : int (** from 2025-01-02, at most {!max_sessions} *)
  ; stocks : stock list
  ; funds : fund list
  ; common : float (** share of return variance common to all stocks *)
  ; premium_persistence : float
    (** chance that a five-minute bin keeps the previous bin's premium sign *)
  ; imbalance : float (** net share of a bin's volume on the premium's side, in [0, 1] *)
  ; creation_fidelity : float
    (** creations as a fraction of the session's signed turnover *)
  ; creation_noise : float (** standard deviation, fraction of shares outstanding *)
  ; exposure_error : float (** standard deviation of beta / L - 1 after a reset *)
  ; impact : float (** 15:45 to 16:00 return per unit of true remaining reset over ADV *)
  ; hazards : hazards
  ; actions : (int * F3_observe.action) list (** by session index *)
  ; truth : direxion_truth
  }

(** Fund assets concentrated in three stocks, with large differences between
    funds: 15% turnover, 0.7 premium persistence, 0.2 imbalance, zero creation
    fidelity, 0.15% exposure error, no impact, no hazards. *)
val concentrated : params

(** Equal assets, ADV and volatility everywhere, otherwise {!concentrated}. *)
val equal_sizes : params

val with_turnover : float -> params -> params
val max_sessions : int
val calendar : F3_issuer.calendar

(** Sessions that close early in 2025: they publish files and volume but are
    not scheduled observations. *)
val early_close : date -> bool

type world

(** Raises [Invalid_argument] unless the stocks and funds are exactly the
    frozen roster and every parameter is in range. *)
val build : params -> world

val params : world -> params
val sessions : world -> date array

(** Sessions that can be observed with this ADV window: enough history and not
    an early close. *)
val scheduled : world -> adv_sessions:int -> date list

(** Everything published for sessions in [from, upto], including records
    received later than the last of them. *)
val archive : world -> from:date -> upto:date -> F3_observe.archive

(** The records a decision on [session] could use, and nothing else that the
    generator knows is irrelevant. Tested equal in effect to the full
    {!archive}. *)
val archive_for : world -> session:date -> adv_sessions:int -> F3_observe.archive

(** Simple returns of each stock from 15:45 to 16:00. Never an input. *)
val outcome : world -> session:date -> (string * float) list

(** The true book behind the published files, after the reset at the close. *)
type book =
  { shares_outstanding : float
  ; nav : float
  ; direct : float (** USD held in the stock *)
  ; swaps : F3_issuer.swap list
  ; close : float (** the stock's *)
  }

val book : world -> close:date -> string -> book
