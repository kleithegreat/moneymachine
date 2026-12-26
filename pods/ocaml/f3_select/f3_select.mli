(** Competing F3 position selectors behind one explicit contract.

    Phase 2 (audit/context/2026-12-15-astra-run1-phase2-f3.md, section 3.1)
    orders the position selection frozen before any observation, but no
    selection rule was ever registered. This module therefore implements the
    alternatives the registration text supports, each named in a {!contract},
    and chooses none of them.

    One rule runs twice per observation: on the naive scores and on the
    structural scores, with the same candidates, sizes, borrow answers and
    limits. Only the score differs, so a position difference is attributable to
    the score (or, when chosen, to {!Flat_unless_robust}).

    {b Executable disagreement} is a statement about positions: the signed
    share counts of the two books differ for at least one underlying, both books
    being permitted by the same execution answers. A rank reversal between names
    neither book holds is not one, and neither is a reversal inside one side of
    a book. {!rank_counts} reports ranks separately.

    Nothing is broken by convention: a selection boundary that the rounding
    bound cannot resolve, or an execution answer that is unknown, holds the
    observation ({!hold}) instead of picking a side.

    Synthetic fixtures only; this module reads no files and no market data. *)

type rule =
  | Opposing_signs
  (** "Pair opposing signals" (Run 1 Phase 1, rank 3): buy the largest
      positive scores, sell short the most negative, in equal numbers. With
      fewer than [pairs] names on one side, fewer pairs are traded. *)
  | Rank_extremes
  (** Phase 2's ranking language (sections 1.4 and 2.1): buy the top [pairs]
      scores and sell short the bottom [pairs], whatever their sign. *)

(** What happens when a chosen leg may not be traded (no borrow, halted, over
    the participation limit). The registration asks for contemporaneous
    borrow eligibility and does not say what replaces an ineligible leg. *)
type infeasible_leg =
  | Substitute (** each side ranks only the names it may trade *)
  | Stand_aside (** rank every name; a book with an ineligible leg is flat *)

(** The registration reports shock-robust disagreement separately and gives
    no abstention rule. *)
type abstention =
  | Always_trade
  | Flat_unless_robust
  (** the structural book goes flat when its selection does not survive the
      1% box. Every such session with a non-flat naive book is then a
      position difference created by abstaining, not by ranking; see
      {!kind.Structural_flat}. *)

type contract = private
  { name : string
  ; rule : rule
  ; pairs : int (** Phase 1 plans two pairs per session *)
  ; infeasible : infeasible_leg
  ; abstention : abstention
  ; leg_usd : float (** Phase 2 section 3.2: $20,000 per leg *)
  ; max_participation : float option
    (** largest [leg_usd] / dollar ADV; [None]: no limit. Unregistered. *)
  ; frozen : bool (** frozen before evaluation data *)
  }

(** [Error] for a blank name, [pairs < 1], or a size or limit that is not
    finite and positive. *)
val contract
  :  name:string
  -> rule:rule
  -> pairs:int
  -> infeasible:infeasible_leg
  -> abstention:abstention
  -> leg_usd:float
  -> max_participation:float option
  -> frozen:bool
  -> (contract, string) result

(** The answer to "may this side be traded now", as known at the decision.
    An unknown answer is never read as a yes or a no. *)
type permission =
  | Allowed
  | Refused of string
  | Unknown of string

(** One underlying's shared execution facts, identical for both books. A halt is
    [Refused] on both sides. *)
type market =
  { m_underlying : string
  ; price : float (** last price known at the 15:45 observation *)
  ; dollar_adv : float (** must equal the ADV the leg was scored with *)
  ; buy : permission
  ; sell_short : permission
  }

type book =
  { longs : string list (** highest score first *)
  ; shorts : string list (** lowest score first *)
  }

type flat_reason =
  | No_opposing_signs
  | Too_few_names (** {!Rank_extremes} with fewer than [pairs] on a side *)
  | Overlapping_sides (** {!Rank_extremes}: one name is both a top and a bottom choice *)
  | Leg_not_executable of string list (** {!Stand_aside} *)
  | Not_shock_robust (** {!Flat_unless_robust}, structural book only *)

type choice =
  | Trade of book
  | Flat of flat_reason

type view =
  | Naive
  | Structural

(** Why an observation has no decided positions. *)
type hold =
  | Unknown_permission of
      { underlying : string
      ; side : string (** ["buy"] or ["sell_short"] *)
      ; detail : string
      }
  | Tied of
      { view : view
      ; chosen : string
      ; other : string
      } (** the selection boundary lies within the rounding bound *)
  | Bad_market of string
  (** duplicate, missing or extra underlying, a non-positive price or ADV, or
      an ADV other than the scored leg's *)

type kind =
  | Opposite_side (** some name is long in one book and short in the other *)
  | Different_names (** both books trade, no name on opposite sides *)
  | Structural_flat (** only the naive book trades *)
  | Naive_flat (** only the structural book trades *)

type disagreement =
  | Same_positions
  | Different of
      { kind : kind
      ; differing : string list (** sorted; underlyings with different shares *)
      ; differing_pairs : int
        (** pairs that differ under the pairing of longs with shorts that
            makes the most pairs equal. It matters when the observation unit
            is a pair rather than a session: it is the smallest count any
            pairing convention can report. *)
      }

type decision =
  { contract : contract
  ; naive : choice
  ; structural : choice (** after {!abstention} *)
  ; structural_ranked : choice (** before {!abstention} *)
  ; required : F3_stress.comparison list
    (** every structural comparison needed to keep [structural_ranked], with
        {!F3_stress.zero_name} standing for the score 0. For a book that
        trades they survive the 1% box exactly when no flow in the box changes
        the book (tested by brute force); for a flat book they are sufficient. *)
  ; robust : bool (** every required comparison survives *)
  ; positions : F3_stress.position_pair (** signed whole shares *)
  ; disagreement : disagreement
  ; selection : F3_stress.selection
  ; certificate : F3_stress.certificate
    (** [F3_stress.certify] on [selection], the legs and the zero reference *)
  }

(** Run the contract on both score sets. [Error] lists every hold, sorted; no
    positions exist then. The result does not depend on the order of the
    markets or legs. *)
val decide
  :  contract
  -> market list
  -> F3_stress.scored list
  -> (decision, hold list) result

(** The positions differ and the certificate resolves: a frozen contract, and
    returns known in time for checked legs. *)
val executable_disagreement : decision -> bool

(** The certificate is [Executable]: the above and [robust]. *)
val robust_disagreement : decision -> bool

(** An {!executable_disagreement} that exists only because
    {!Flat_unless_robust} emptied the structural book. Report it apart: it
    measures the width of the box, not the score. *)
val abstention_disagreement : decision -> bool

(** Whether [structural_ranked] is unchanged for every structural score within
    [radius u] of its value, independently per underlying (sufficient for a
    flat book, as {!decision.required}). [radius] replaces the registered 1%
    flow radius, for example to test an exposure error. *)
val invariant_within
  :  contract
  -> market list
  -> F3_stress.scored list
  -> radius:(string -> F3_guard.t)
  -> bool

type count =
  { num : int
  ; den : int
  }

(** q_rank (section 3.1): strictly reversed pairs over pairs strictly ordered
    by both scores, over every pair of legs. *)
val rank_counts : F3_stress.scored list -> count

(** q_sign (section 3.1): opposite-sign scores over scores whose naive and
    structural signs are both strict. *)
val sign_counts : F3_stress.scored list -> count

(** [max_i |L_i - 1| |beta_i (1 + R_a) / L_i - 1| |r_late|] over a stock's
    funds. Without AP-flow innovations a stock's structural correction is at
    most this times its [H = sum |L_i| A_i / ADV], while the 1% box moves it by
    [0.01 H]. So with zero innovations, exposures on the target's side and
    [R_a > -1], a {!robust_disagreement} under {!Always_trade} needs some stock
    above [F3_reset.shock_fraction] (derivation in
    wiki/systems/f3-selectors.md; tested). *)
val zero_flow_reach : r_a:float -> r_late:float -> F3_reset.fund list -> float

val rule_code : rule -> string
val infeasible_code : infeasible_leg -> string
val abstention_code : abstention -> string
val kind_code : kind -> string
val flat_code : flat_reason -> string
val hold_code : hold -> string

(** [code \t subject \t detail], one line. *)
val hold_to_tsv : hold -> string

(** ["trade L=... S=..."] or ["flat ..."]. *)
val choice_to_string : choice -> string
