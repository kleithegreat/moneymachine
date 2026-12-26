(** Synthetic funds whose true creations are known, for {!F3_flow}.

    Every number is invented and no result is evidence about any market. The
    generator plants investors, market makers and authorized participants
    separately, so turnover can be large without a single creation:

    - investors trade a net amount each session (own drift, chasing of the
      stock's return, a part common to all funds);
    - two-way trading adds turnover with no net amount. Each five-minute bin has
      one print at the offer and one at the bid, signed by
      [F3_reset.ap_proxy], the registered rule;
    - the fund trades above its indicative value when investors are net buyers,
      plus noise, plus whatever a late underlying quote adds;
    - market makers carry the net amount and create or redeem whole units from
      it, only as far as [passed_on] and [speed] say;
    - other creations ([unrelated]) never touch the tape: block orders placed
      with a participant, or shares made to be lent. *)

type world =
  { name : string
  ; note : string
  ; drift : float (** standard deviation of a session's net buying, share of the fund *)
  ; chasing : float (** net buying per unit of the stock's return *)
  ; common : float (** share of the net buying's variance common to all funds *)
  ; two_way : float (** two-way turnover per session, share of the fund *)
  ; pressure : float (** premium in bp when a bin's net buying is one typical size *)
  ; noise : float (** standard deviation of the premium's own noise, bp *)
  ; half_spread : float (** bp *)
  ; quote_delay : int (** age in bins of the stock price the proxy uses *)
  ; passed_on : float (** share of the net buying that ends in creations *)
  ; speed : float (** share of the outstanding inventory created each session *)
  ; unrelated : float (** standard deviation of other creations, share of the fund *)
  ; memory : float
    (** correlation from one session to the next of the premium's average level
        and, separately, of the other creations *)
  ; dated_late : bool (** counts carry the date of the next session *)
  ; stale_base : bool (** the proxy starts from the NAV of two closes ago *)
  ; split_every : int (** sessions between a fund's 1:2 splits; 0: never *)
  ; splits_declared : bool
  ; blind_late : bool
    (** after 15:25 the premium is only noise and two-way trading is heavy *)
  }

(** Turnover that is exactly the creations of the same session: the best case
    for the proxy. *)
val faithful : world

val worlds : world list

(** One stock's late move and one fund's late flow, before any selection. *)
type late =
  { l_ticker : string
  ; assets : float
  ; flow : float (** true creations from 15:25 to 15:45, USD *)
  ; proxied : float (** the registered [F_hat(15:45) - F_hat(15:25)] *)
  }

type run =
  { rows : F3_flow.row list
  ; true_change : float array array
    (** session, fund: true creations as a share of the fund *)
  ; late : late list array
  ; returns : (string * (float * float)) list array
    (** session: stock, return to 15:25, return from 15:25 to 15:45 *)
  }

(** Every fund's net buying and two-way turnover per session, same world
    otherwise. *)
val sized : drift:float -> two_way:float -> world -> world

(** Sessions of 2024 and 2025, at most 480. [funds] limits the roster to its first
    [n] entries. The same arguments always give the same run. *)
val run : ?funds:int -> seed:int -> sessions:int -> world -> run

type books =
  { decided : int
  ; proxy_differs : int (** from the naive book *)
  ; truth_differs : int (** the book the true flow gives, from the naive book *)
  ; proxy_right : int (** differs from the naive book and equals the true one *)
  ; proxy_wrong : int (** naive book was the true one, the proxy left it *)
  ; robust : int (** proxy books that survive the 1% box *)
  ; robust_right : int (** of those that differ from the naive book: equal the true one *)
  ; robust_differs : int
  }

(** Books of [F3_select] (opposing signs, two pairs, always trade) under the
    naive score, the proxy and the true flow. Needs the whole roster. *)
val books : run -> books

(** Share of the late window's squared true flow removed by the proxy of that
    window at face value. No real daily count can show this number. *)
val late_skill : run -> float

(** Signed turnover outside the late window, as a share of the fund. *)
type outside =
  | Silent
  | Noise of float (** independent, with this standard deviation *)
  | Opposing of float (** minus the late proxy, plus such noise *)

type split_day =
  { day_rows : F3_flow.row list
  ; late_removed : float
    (** share of the late flow's squared size the late proxy removes, on the
        sessions {!F3_flow} judges *)
  }

(** The desktop review's counterexample (2026-12-26). Late creations are L, 1% of
    the fund in standard deviation; the late proxy is L plus independent 0.2%
    noise; the day's creations are L plus an independent 1%. The late proxy is
    good whatever [outside] is, and only [signed] depends on [outside]. *)
val split_day : ?funds:int -> seed:int -> sessions:int -> outside -> split_day
