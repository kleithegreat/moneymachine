(** Historical IBIT association experiment (H-1, W19 19J): an end-to-end synthetic
    rehearsal of verdict precedence.

    Each scenario plants a source-side design (S admissions with B0, B1 and R controls,
    sell-shock events and clock-placebo pools on ET sessions inside the archival interval)
    and a synthetic SIP IBIT quote feed whose price path carries the planted effect. The
    rehearsal then runs the real components: it freezes an {!Ibit_manifest} of the design,
    labels every leg with {!Ibit_quotes} and {!Ibit_cost}, checks source support with
    {!Ibit_support}, runs {!Ibit_infer}'s frozen inference and placebos (seed and 9,999
    replications), verifies the freeze after the target join, and decides with
    {!Ibit_verdict}. One scenario takes its source stage from a real {!Ibit_handoff} run.

    Synthetic fixtures only. A scenario's verdict shows which machinery decided it and
    whether the precedence was respected; it is never evidence about IBIT, Hyperliquid or
    any market. *)

type arm =
  | S (** admitted structural event *)
  | B0 (** momentum baseline control *)
  | B1 (** aggressive-flow baseline control *)
  | R (** replenished control *)
  | Sell (** wrong-sign arm: the S rule on sell shocks, still long/flat *)

val arm_name : arm -> string

(** Mean opportunity value of S minus a baseline over every session block (parent §6.6).
    One pair a session, for its AM block, where every planted decision sits: [None] when
    the policy stood aside, which earns zero, and [Some None] when its value is not known,
    which leaves the mean unknown. The PM block adds zero for both. *)
val policy_difference : (float option option * float option option) list -> float option

type expected =
  | Expect_hold
  | Expect_kill
  | Expect_inconclusive
  | Expect_pass

val expected_name : expected -> string

(** Where the scenario's source stage comes from. *)
type source =
  | Planted_ready
  (** the fixture starts after the source stage: a planted assumption, never a real
      [Ready_for_target_join] *)
  | Handoff_empty_day
  (** a real {!Ibit_handoff} run over one UTC day of empty hour files *)

(** How each event's planted move is laid out in time. *)
type ramp =
  | Over_holding (** linear across the primary +2 s, 12 min holding window *)
  | Within of int (** complete within this many ms of the decision: priced before entry *)

type scenario =
  { name : string
  ; planted : string (** one line: what is planted and why *)
  ; expected : expected
  ; keep_every : int option
    (** sessions: weekdays from 2026-04-06 to 2026-10-30 except Wednesdays, or, with
        [Some k], every [k]-th weekday of that span (sparser designs) *)
  ; gross_bp : arm -> float (** planted midpoint move per event, before noise *)
  ; noise_bp : arm -> float (** standard deviation of the per-event noise *)
  ; ramp : ramp
  ; best_week_bp : float (** added to S in one slow-era week (2026-08-10) *)
  ; quote_delay_ms : int (** documented availability after the quote's event time *)
  ; drop_exit_every : int option (** S events whose 12-min exit quotes are missing *)
  ; source : source
  ; rights_resolved : bool
  ; mutate_after_freeze : bool (** move one S decision after the freeze *)
  }

(** The planted cases, each with the verdict its plant should produce: positive, null,
    wrong-sign, delayed, sparse, concentrated, stale, confounded, weak, fast-decaying,
    and four machinery holds (source stage, rights, a post-freeze edit, and a null that a
    source HOLD must mask). *)
val scenarios : scenario list

type result =
  { scenario : scenario
  ; decision : Ibit_verdict.decision
  ; matches : bool (** the verdict's kind is [scenario.expected] *)
  ; economics_diagnostic : Ibit_verdict.finding list
    (** the economics tier when it was not judged, computed only to show what the
        precedence set aside; never part of the verdict *)
  ; proxy_net_s : float option
    (** mean net S at the primary setting on the exchange-time proxy clock: a diagnostic
        that can never support PASS *)
  }

(** [reps] defaults to {!Ibit_infer.replications}; any other value makes the placebo gates
    unmeasurable, as the frozen procedure requires. *)
val run : ?reps:int -> scenario -> result

val report : result list -> Yojson.Safe.t
