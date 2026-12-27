(** Historical IBIT association experiment (H-1): the target join and verdict, from a
    frozen source manifest.

    Everything about the design (events, controls, sell shocks, placebo pools, control
    vectors) is read from the manifest through {!Ibit_design.of_manifest}; the only other
    inputs are the digest recorded at the freeze, human attestations and a per-session
    quote reader. The quote reader is not called until the source stage, rights, freeze,
    clock, support and design rank have all passed: {!pre_target} is that gate. A run
    stopped there reports [targets_requested = false].

    Evidence then goes to {!Ibit_verdict.decide} in its registered tiers. Statistics are
    {!Ibit_infer}'s, labels {!Ibit_quotes}'s and costs {!Ibit_cost}'s; no threshold is set
    here. Quotes are labels only: one session's feed is held at a time, reduced to the
    fixed marks of that session's events, and dropped.

    {2 Readings of the registered text}

    - {b Common support}: both baseline differences use events matched to B0 {e and} B1
      (H-1), at every latency.
    - {b Coverage}: a comparison's cell counts complete {e pairs} (§5.8), so S-B0 needs
      both legs complete; its denominator is the frozen eligible pairs.
    - {b Policy comparison} (§6.6A): every session x block cell counts; an abstention or
      a missing entry earns zero; an unresolved exit makes it unmeasurable.
    - {b Wrong sign} (§11.3): "common day/block support" restricts both arms to cells with
      an admission of each sign, then {!Ibit_infer.difference_inference} on days.
    - {b Clock placebo} (§11.2): events of a session draw in decision order, each the
      complete pool member with the smallest {!Ibit_infer.rank_key} that overlaps no
      member already drawn in that session and replication. *)

type attestation =
  { rights_resolved : bool
    (** a human has recorded that the target data may be used this way *)
  ; additions : Ibit_cost.addition list
    (** verified extra costs; [\[\]] asserts that none applies *)
  }

(** Whether targets may be requested at all: the source stage, registered inventory,
    freeze, rights and clock (machinery), then source support and design rank. [Error]
    lists every blocking finding. Reads no quote. *)
val pre_target
  :  ?clock:Ibit_quotes.clock
  -> attestation
  -> frozen_digest:string
  -> Ibit_manifest.t
  -> (Ibit_design.frozen, Ibit_verdict.finding list) result

(** The clock placebo's replications: element [r - 1] is the mean over events of the value
    drawn in replication [r]. [sessions] gives, per session id, its events in decision
    order, each as (pool ms, value) members. [None] if some event is left without a
    non-overlapping member in some replication. The result does not depend on
    [domains]. *)
val clock_draws
  :  ?domains:int
  -> reps:int
  -> (int * (int * float) array list) list
  -> float array option

type result =
  { decision : Ibit_verdict.decision
  ; targets_requested : bool
  ; report : Yojson.Safe.t
    (** schema [mm-ibit-judge/1]. Economic fields are [null] with a reason unless the
        economics tier was judged. *)
  }

(** [quotes day] is called at most once per session, in ascending order, for sessions with
    at least one event. Its events must all be dated on that ET day. [reps] other than the
    registered 9,999 makes the placebos unmeasurable. *)
val run
  :  ?reps:int
  -> ?domains:int
  -> ?clock:Ibit_quotes.clock
  -> attestation
  -> frozen_digest:string
  -> Ibit_manifest.t
  -> quotes:(int -> (Ibit_quote_file.day, string) Stdlib.result)
  -> result
