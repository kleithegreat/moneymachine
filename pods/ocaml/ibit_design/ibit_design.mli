(** Historical IBIT association experiment (H-1): the source-only design a target join
    needs, computed and frozen before any target exists.

    Governing text: Phase 2 §7.4 (control vector X), §3.3 (J), §11.2 (clock-placebo pools)
    and §11.3 (sell shocks) in audit/context/2026-12-15-astra-p2-hl-ibit-bip.md, with
    H-1's instruction to freeze "all source-only pools, match lists and design matrices".
    {!rows} are appended to the [Design] section of the {!Ibit_manifest} written by the
    source run. {!of_manifest} rebuilds the whole join design from that manifest alone,
    re-deriving what can be re-derived (admissions, sell admissions, support, inventory)
    and refusing any row that disagrees, so the join never depends on a side channel.

    Nothing here takes a quote, a return or an outcome.

    {2 Unresolved conventions}

    Recorded in the frozen rows, never applied silently:
    - {e pool step}: §11.2 draws from "an eligible timestamp pool" without giving its
      spacing. {!pool_options.step_ms} is counted from the block start.
    - {e pool direction}: §11.2 asks for the "same direction". IBIT is long/flat, so
      {!Trade_direction} reads it as the direction of the simulated trade, always long;
      {!Momentum_up} would also require [M60 > 0] at the pool second.
    - {e pool overlap}: §11.2 excludes timestamps overlapping "the actual S trade". As for
      controls ({!Ibit_match.registered}), every admitted S holding of the session is
      excluded, over the same closed [\[t, t + 5 s + 12 min\]] interval. *)

(** {1 Control vector (§7.4)} *)

(** The ten column names, in §7.4's order. *)
val columns : string list

(** X at one structural event ([s = sign], bp and seconds as in §7.4), or [None] when a
    trailing input is unavailable on the tape. [e_b1] is the confirming book's exchange
    time. *)
val controls : Ibit_match.tape -> e_b1:int -> Ibit_match.structural -> float array option

(** {1 Clock-placebo pools (§11.2)} *)

type direction =
  | Trade_direction
  | Momentum_up

type pool_options =
  { step_ms : int (** positive multiple of 1,000 ms *)
  ; direction : direction
  }

(** 60 s, {!Trade_direction}: a proposed convention, not a registered one. §11.1's ranking
    hashes every pool member in every replication: at one second a block holds up to
    11,100 members, so 274 events and 9,999 replications need up to 3e10 SHA-256
    evaluations; at 60 s, at most 5e8. *)
val default_pool : pool_options

(** Block seconds on the step grid in the S decision's volatility bin, whose holding fits
    before the close and overlaps no [s_holdings] decision's holding. Empty when the S
    event has no bin. *)
val pool
  :  pool_options
  -> Ibit_match.tape
  -> s_holdings:int list
  -> decision_ms:int
  -> int list

(** {1 Building} *)

(** One session's design rows, computed while its tape is in memory. *)
type part

(** [s_check sid] gives an admitted S event's confirming-book exchange time and its J flag
    ({!Ibit_support.strict_j}); [r_e_b1 sid] a replenished check's. [r] is the candidate
    list given to {!Ibit_match.match_session}. An [Error] is a replay or matching defect:
    a matched event without its check or controls. *)
val session
  :  pool_options
  -> Ibit_match.tape
  -> s_check:(int -> (int * bool) option)
  -> r_e_b1:(int -> int option)
  -> r:Ibit_match.structural list
  -> Ibit_match.report
  -> (part, string) result

(** The S admission rule applied to sell shocks (§11.3): the same causal first-per-block
    admission with the signs exchanged. *)
val admit_sells
  :  Ibit_admit.universe
  -> Ibit_admit.confirmation list
  -> (Ibit_admit.report, Ibit_admit.input_error) result

(** Rows to append to the [Design] section, in session order. [holds] are the source
    stage's HOLD reasons as [(kind, detail)]: they are frozen, so a manifest of a held run
    can never be joined as if it had been ready. [sells] is [None] when admission itself
    failed. *)
val rows
  :  pool_options
  -> holds:(string * string) list
  -> sells:Ibit_admit.report option
  -> part list
  -> Ibit_manifest.row list

(** {1 The frozen design} *)

type control =
  { time : int (** the control's decision ms *)
  ; cid : int (** grid ms for B0/B1, shadow id for R *)
  }

type s_event =
  { sid : int
  ; session : int (** ET day, which is also the UTC date *)
  ; block : Ibit_admit.block
  ; decision_ms : int
  ; j : bool
  ; b0 : control option
  ; b1 : control option
  ; r : control option
  ; dx : float array option (** [X_S - X_R], present exactly when [r] is *)
  ; pool : int list
  }

(** An admission of a policy or of the sell arm: at most one per session and block. *)
type admission =
  { at_ms : int
  ; a_session : int
  ; a_block : Ibit_admit.block
  }

type frozen =
  { digest : string (** of the manifest it was read from *)
  ; holds : (string * string) list (** source-stage HOLDs, empty when ready *)
  ; sessions : int list
  ; inventory : (unit, string list) result
    (** the registered 137/50/87/29 session inventory, recounted from the session rows *)
  ; s : s_event list (** in decision order *)
  ; b0_policy : admission list
  ; b1_policy : admission list
  ; sells : admission list
  ; measurement : Ibit_support.measurement
  ; support : Ibit_support.report (** recomputed, never read *)
  ; design : (Ibit_infer.design, string) result (** recomputed from the frozen X *)
  ; pool_options : pool_options
  }

(** Everything a target join needs, from the manifest alone. [Error] lists every
    inconsistency found: a missing, repeated or malformed row; an admission or sell
    admission the frozen signals do not reproduce; a match outside its event's session,
    block or non-overlap rule, or reused; a pair without both control vectors; a pool
    member off its grid, block or overlap rule; stored counts, leverages, weights or
    singular values that differ from recomputed ones. What only the source run can derive
    (X itself, pool volatility bins, baseline policy admissions, fast-era J, trigger
    counts, source HOLDs) is protected by the recorded digest alone. *)
val of_manifest : Ibit_manifest.t -> (frozen, string list) result
