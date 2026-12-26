(** Bounded-memory archive witness: the counts, refusals and verdict of
    {!Ibit_witness.run} over legs passed one at a time, with peak memory set by the spill
    size rather than by the archive.

    Reconciliation is global, never per day or per file. All legs of the archive go
    through one external sort ({!Ibit_spill}) by (coin, tid, event time, role, source),
    which brings together every copy of a trade and every time a bare tid is used,
    wherever they were filed. The reconciled trades go through a second sort by order
    pair, which finds an order pair repeated in any two blocks. Each group is reduced in
    constant memory, so a trade with a million copies costs no more than one with two.

    The rules are those documented in {!Ibit_witness}; no criterion, threshold or
    convention differs. Results do not depend on the spill size, the fan-in or the order
    in which legs are added. *)

(** What {!Ibit_witness.report} says in counts. The handoff report uses nothing else. *)
type summary =
  { legs : int
  ; matches : int
  ; buys : int
  ; sells : int
  ; dates : int list
  ; fast : int
  ; slow : int
  ; explained_retransmissions : int
  ; explained_order_pairs : int
  ; late_taker_copies : int
  ; other_actions : (string * int) list
  ; tid_reuse : int
  ; order_pairs_across_blocks : int
  ; discrepancies : (string * int) list
    (** by {!Ibit_witness.discrepancy_name}, sorted, no zeros *)
  ; verdict : Ibit_witness.verdict
  ; match_digest : string
    (** of the set of matches (key, sign, known time) whatever their order: the sum of
        their SHA-256 values in eight 32-bit lanes. Two runs with equal counts but
        different matches differ here. *)
  }

(** The same summary of an in-memory report. *)
val summarize : Ibit_witness.report -> summary

(** One entry per discrepancy kind that occurred, with its first five cases in merge
    order. Malformed and never-known legs are listed in the order added. Independent of
    the spill settings. *)
type examples = (string * string list) list

type t

(** The store's directory must be private to this run. [spill] is the most legs held in
    memory (default {!Ibit_spill.default_run}). *)
val create : ?spill:int -> ?fan_in:int -> Ibit_spill.Store.t -> Ibit_witness.config -> t

val add : t -> Ibit_witness.leg -> unit

(** Merge and count. The witness must not be used again. *)
val finish : t -> (summary * examples, Ibit_witness.error) result

(** {1 Restart} *)

(** Plain data describing every leg added so far; the legs themselves stay in the store. *)
type state

val save : t -> state
val runs : state -> Ibit_spill.run list

val restore
  :  ?spill:int
  -> ?fan_in:int
  -> Ibit_spill.Store.t
  -> Ibit_witness.config
  -> state
  -> t
