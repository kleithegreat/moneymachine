(** Which manager family is which across decisions.

    {!Thirteenf_pairs} labels a family only within one decision: the label is its smallest member CIK {i as known
    then}. {!Thirteenf_gates} counts families across decisions to find "the five largest", so it needs an identity
    that lasts. When a merger, a new joint report or a split becomes known mid-window, one family carries two
    labels, or one label names two families, and a count by label is then a count of labels.

    The registration (audit/context/2026-12-15-astra-run3-nonkalshi.md, line 184) says "the five largest manager
    families" and defines neither identity nor size. {b This module chooses neither.} It computes each identity
    {!basis} and each size {!measure}, says where they disagree, and refuses to attribute an event it cannot.

    Everything here is a diagnostic of decisions already made: no identity feeds back into breadth, a decision or
    a prediction. A basis that reads later knowledge says so ({!attributed.later_knowledge}). *)

type basis =
  | Label_at_decision
  (** the label as it stood at each decision, compared as text: what {!Thirteenf_gates} does by default. Refused
        when a label or a CIK is unstable ({!instability}), since the counts would then mix families *)
  | Snapshot of int
  (** every voting CIK's family from one lookup at one instant, whatever it was at the decision. A CIK with no
        single family there refuses the attribution *)
  | Lineage
  (** families that ever shared a member across the given decisions are one: the connected components of the
        decisions' own families. Stable by construction; two families that merge mid-window are one throughout *)

val basis_code : basis -> string

type instability = Thirteenf_gates.label_instability =
  { split_labels : (string * string list list) list
  ; moved_ciks : (string * string list) list
  }

(** {!Thirteenf_gates.label_instability}: what the decisions themselves show about their labels. *)
val instability : Thirteenf_pairs.event list -> instability

type attributed =
  { basis : basis
  ; attribution : Thirteenf_gates.attribution list
    (** one per event, in event order: its distinct families and its filing day *)
  ; families : (string * string list) list
    (** identity and the voting CIKs seen under it, sorted *)
  ; later_knowledge : bool
    (** some event's identity rests on something not known at its decision ([Snapshot] after it, or a [Lineage]
        joined by a later decision) *)
  }

type problem =
  | Unstable_labels of instability
  | No_family_at_snapshot of
      { issuer : string
      ; ciks : string list
      }

(** [attribute basis ~families events]: [families] is the same lookup {!Thirteenf_pairs.build} used, asked only for
    [Snapshot]. [label_is_cik] (default true) says that a ten-digit label is a member CIK, as {!Thirteenf_family}'s
    are, so that two decisions under one label are one [Lineage] even when different members voted. *)
val attribute
  :  ?label_is_cik:bool
  -> basis
  -> families:Thirteenf_pairs.families
  -> Thirteenf_pairs.event list
  -> (attributed, problem) result

(** What "largest" can mean, each measured over the attributed events. *)
type measure =
  | Decisions
  (** events the family voted in: {!Thirteenf_gates.By_attributed_decisions} *)
  | Voting_filers (** distinct CIKs that voted under it *)
  | Rows (** disclosure rows it counted across events *)
  | Pivotal_decisions
  (** events whose breadth would not reach the threshold without its vote; needs the threshold *)

val measures : measure list
val measure_code : measure -> string

type ranking =
  { measure : measure
  ; order : (string * int) list (** all families, largest first, ties by identity *)
  ; top : string list (** the first five *)
  ; tied_at_cutoff : bool
    (** the fifth and sixth are equal, so [top] rests on label order: not an answer *)
  }

(** [rankings ~threshold attributed events]: every {!measure}, for {!Thirteenf_gates.Ranked}. *)
val rankings : threshold:int -> attributed -> Thirteenf_pairs.event list -> ranking list

val instability_to_json : instability -> Yojson.Safe.t
val problem_to_json : problem -> Yojson.Safe.t
val attributed_to_json : attributed -> Yojson.Safe.t
val ranking_to_json : ranking -> Yojson.Safe.t
