(** Historical IBIT association experiment (H-1): verdict precedence.

    The overnight directive's order, refining Phase 2 §12.7
    (audit/context/2026-12-15-astra-p2-hl-ibit-bip.md):

    + invalid machinery, unresolved rights, inadequate coverage or support: HOLD, before any
      economic judgment;
    + adequately measured nonpositive required economics, or a failed required falsifier:
      ARCHIVE KILL;
    + positive points but insufficient inference: INCONCLUSIVE HOLD;
    + every required pass: ARCHIVE PASS, for independent review only.

    Tiers are forced in that order and evaluation stops at the first one that decides, so a
    HOLD never computes, and never reports, an economic judgment. A quantity that could not
    be measured is machinery, whatever tier asked for it: an [Unmeasurable] finding in any
    tier is a HOLD, never a KILL. A verdict here is a function of its inputs; on synthetic
    fixtures it demonstrates the machinery and is not evidence about any market. *)

type tier =
  | Machinery (** source stage, rights, freeze, target availability, coverage, exits *)
  | Support (** source support, per-endpoint dates/weeks/N_eff, design rank *)
  | Economics (** Gate 2 point tests at the primary +2 s, 12 min setting *)
  | Falsifier (** latency, era, concentration, wrong-sign and structural-median checks *)
  | Inference (** Gate 4 lower bounds and placebo p-values *)

val tier_name : tier -> string

type outcome =
  | Pass
  | Fail
  | Unmeasurable

val outcome_name : outcome -> string

type finding =
  { tier : tier
  ; name : string
  ; outcome : outcome
  ; detail : string
  }

(** The names each tier must report exactly once; a missing or repeated name is a
    machinery HOLD, so an empty tier can never pass vacuously. *)
val required : tier -> string list

(** Tiers in precedence order, each computed only if every earlier tier passed. *)
type evidence =
  { machinery : finding list Lazy.t
  ; support : finding list Lazy.t
  ; economics : finding list Lazy.t
  ; falsifiers : finding list Lazy.t
  ; inference : finding list Lazy.t
  }

type verdict =
  | Hold of finding list (** the blocking machinery or support findings *)
  | Archive_kill of finding list (** the failed economics and falsifier findings *)
  | Inconclusive_hold of finding list (** the failed inference findings *)
  | Archive_pass (** eligible for independent review only; never an execution licence *)

val verdict_name : verdict -> string

type decision =
  { verdict : verdict
  ; judged : finding list (** every finding of the tiers that were forced, in order *)
  ; not_judged : tier list (** tiers never computed because an earlier tier decided *)
  }

val decide : evidence -> decision
