(** Synthetic leg streams for the witness tests and bench. Every value is invented; field
    widths follow the documented [node_fills_by_block] shape (42-character users,
    66-character hashes, 12- and 15-digit ids, nanosecond block times), because memory
    depends on them. *)

(** Chances per trade, in parts per thousand, of each planted fault or feature. *)
type profile =
  { copy_same_line : int (** one leg repeated within its line *)
  ; copy_other_line : int
    (** an earlier trade repeated on a later line; explained when its block is documented *)
  ; conflict : int (** such a copy with another size *)
  ; missing_leg : int
  ; tid_reuse : int (** an earlier trade's tid at a new time *)
  ; repeat_pair : int
    (** an earlier trade's orders and economics in a new block; explained when the new
        block is documented *)
  ; repeat_pair_other_size : int (** the same orders with another size *)
  ; other_dir : int (** a crossed leg whose [dir] is not an ordinary action *)
  ; inverted : int (** both sides swapped against [dir] *)
  ; mismatched : int
    (** legs that disagree in side, price, size or block, or share an order id *)
  ; malformed : int
  ; never_known : int
  }

val clean : profile

(** Every fault, at two to six percent of trades each. *)
val hostile : profile

(** [iter p ~seed ~trades f] calls [f] on each leg in source order. Memory is constant:
    faults refer to earlier trades kept in a bounded pool. Trades spread evenly over
    [days] UTC days from 2026-06-13 (default 6), so both eras occur. [far] fills the pool
    from the whole stream so far instead of its last 64 trades, so that copies fall far
    from their originals. *)
val iter
  :  ?far:bool
  -> ?days:int
  -> profile
  -> seed:int
  -> trades:int
  -> (Ibit_witness.leg -> unit)
  -> unit

val list
  :  ?far:bool
  -> ?days:int
  -> profile
  -> seed:int
  -> trades:int
  -> Ibit_witness.leg list

(** The blocks a stream of [trades] documents as retransmitted: every tenth. *)
val documented : trades:int -> (string * string) list

(** Peak resident memory of this process in MiB ([VmHWM]); 0 where unavailable. *)
val peak_rss_mib : unit -> float
