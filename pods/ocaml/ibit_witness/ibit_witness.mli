(** Historical IBIT archive witness (revised archival registration H-1, desktop,
    2026-12-16, overriding audit/context/2026-12-15-astra-p2-hl-ibit-bip.md §2.1 and §3.4).

    Reconciles both legs of every Hyperliquid fill before any taker filtering and checks
    that the economic direction decoded from [dir] agrees with [side], without using
    [side] to decode it. Any unexplained repeat, missing leg or conflict is a HOLD, as is
    any witness criterion falling short. This is machinery for a source-only check: it
    never sees quotes, returns or targets, and a pass on synthetic fixtures says nothing
    about the archive.

    Identity is native precision. Prices, sizes, times, ids and hashes are compared as the
    exact strings recorded, so ["100.0"] and ["100"] are different prices.

    Conventions this module fixes, which a reviewer may dispute:
    - A trade is (coin, native event time, tid). A bare tid at another time is another
      trade and is never merged; such reuse is only reported.
    - Both legs must share the block (number and block time), carry distinct order ids and
      have opposite sides, identical price and size. One crossed leg, one resting leg.
    - Copies of one leg must agree in every recorded field except source position and
      receipt. A documented retransmission is named by block identity; it explains an
      identical copy only from another line, never a repeat within one line and never a
      content conflict. The copy known earliest is kept (ties: source order).
    - A match is a reconciled trade whose crossed leg has an ordinary perpetual [dir]
      agreeing with its side and whose resting leg, when ordinary, agrees too. Its sign is
      the taker's direction. Trades whose crossed leg has another action are counted by
      action and are neither matches nor disagreements.
    - An order pair (crossed oid, resting oid) seen in more than one block is reported.
      When its taker user, maker user, taker side, price and size are identical across
      blocks under different trade keys, the later copy is an unexplained repeat unless its
      block is documented, in which case it counts once at the earliest known time.
    - A leg with no receipt is never known: it is a discrepancy and takes no part in
      pairing (its partner then also reports a missing leg). Receipts are never imputed.

    Memory is linear in the legs passed. {!Ibit_witness_stream} gives the same counts,
    refusals and verdict in bounded memory; this module is its reference. *)

(** {1 Input} *)

(** Position in the archive: hourly file (UTC date [YYYYMMDD], hour), line in that file
    and position within the line. Ordering ties break on this, never on tid. *)
type source =
  { date : string
  ; hour : int
  ; line : int
  ; pos : int
  }

(** One raw [node_fills_by_block] leg, fields as recorded. [time] is the native event
    time in decimal UTC milliseconds; [receipt_ms] is the node receipt, [None] if absent. *)
type leg =
  { coin : string
  ; user : string
  ; oid : string
  ; block_number : string
  ; block_time : string
  ; side : string (** ["B"] or ["A"] *)
  ; dir : string
  ; crossed : bool
  ; px : string
  ; sz : string
  ; time : string
  ; tid : string
  ; hash : string
  ; receipt_ms : int option
  ; source : source
  }

(** {1 Configuration} *)

type criteria =
  { min_matches : int
  ; min_dates : int
  ; min_per_sign : int
  ; both_eras : bool
  }

(** Frozen H-1 witness criteria: 10,000 unique matches on at least 3 UTC dates, 1,000 of
    each sign, both eras. Zero unexplained discrepancies is always required. *)
val h1_criteria : criteria

type config =
  { lag_ms : int (** injected source lag ℓ in K = max(event, receipt) + ℓ; primary 0 *)
  ; documented : (string * string) list (** retransmitted (block number, block time) *)
  ; criteria : criteria
  }

(** [lag_ms = 0], nothing documented, {!h1_criteria}. *)
val h1_config : config

(** {1 Calendar} *)

(** First eligible archival day, 2026-04-03 UTC, in days since the epoch. *)
val first_day : int

(** First slow-era day, 2026-06-16 UTC. *)
val slow_from : int

(** First protected day, 2026-11-01 UTC. Nothing at or after it is accepted. *)
val embargo_day : int

val days_of_civil : int -> int -> int -> int
val utc_day_of_ms : int -> int

type era =
  | Fast
  | Slow

val era_of_day : int -> era

(** {1 Direction} *)

type direction =
  | Buy
  | Sell

(** Open Long and Close Short are buys; Open Short and Close Long are sells; anything else
    is [None]. Exact strings. *)
val decode_dir : string -> direction option

(** ["B"] is a buy, ["A"] a sell. *)
val side_direction : string -> direction option

(** {1 Result} *)

type trade_key =
  { k_coin : string
  ; k_time : string
  ; k_tid : string
  }

type pair_fault =
  | Same_side
  | Price
  | Size
  | Block_differs
  | Same_oid

type discrepancy =
  | Malformed of
      { source : source
      ; reason : string
      }
  | Never_known of source
  | Repeat of
      { key : trade_key
      ; crossed : bool
      ; within_line : bool
      ; copy : source
      }
  | Content_conflict of
      { key : trade_key
      ; crossed : bool
      ; sources : source list
      }
  | Missing_leg of
      { key : trade_key
      ; present_crossed : bool
      }
  | Pair_mismatch of
      { key : trade_key
      ; fault : pair_fault
      }
  | Side_disagreement of
      { key : trade_key
      ; crossed : bool
      ; dir : string
      ; side : string
      }
  | Repeated_order_pair of
      { kept : trade_key
      ; repeat : trade_key
      }

val discrepancy_name : discrepancy -> string

type witness_match =
  { key : trade_key
  ; sign : direction
  ; known_ms : int (** max of both legs' K *)
  ; day : int
  ; era : era
  }

type shortfall =
  | Too_few_matches of int
  | Too_few_dates of int
  | Too_few_buys of int
  | Too_few_sells of int
  | Missing_era of era

type verdict =
  | Pass
  | Hold of
      { unexplained : int
      ; shortfalls : shortfall list
      }

type report =
  { legs : int
  ; matches : witness_match list (** ordered by known time, event time, source *)
  ; buys : int
  ; sells : int
  ; dates : int list
  ; fast : int
  ; slow : int
  ; explained_retransmissions : int
  ; explained_order_pairs : int
    (** of those, order pairs repeated in a documented block under another trade key: a
        reader that knows trades by (coin, time, tid) cannot see that they are repeats *)
  ; late_taker_copies : int
    (** crossed copies, explained or not, filed two or more UTC file dates after the copy
        filed before them: beyond the replay's identity horizon *)
  ; other_actions : (string * int) list (** crossed-leg [dir], sorted *)
  ; tid_reuse : (string * string) list (** (coin, tid) seen at more than one time *)
  ; order_pairs_across_blocks : int
  ; discrepancies : discrepancy list
  ; verdict : verdict
  }

type error =
  | Outside_archive of
      { source : source
      ; day : int
      } (** event day before {!first_day} or at/after {!embargo_day} *)
  | Known_in_protected_window of
      { source : source
      ; ms : int
      }
  (** receipt, or K = max(event, receipt) + lag, at or after 2026-11-01T00:00Z, even
      when the event is earlier; equality refuses *)

val error_name : error -> string

(** Pure and deterministic in the set of legs: the order of the input list does not
    matter, only each leg's recorded source. Any leg whose event is dated outside
    [\[first_day, embargo_day)], or whose receipt or known time is at or after the start
    of {!embargo_day}, refuses the whole input; the error is that of the last such leg in
    source order. *)
val run : config -> leg list -> (report, error) result

(** {1 Rules shared with the streaming witness} *)

(** What one leg is on its own, before any pairing. *)
type checked =
  | Refused of error
  | Unusable of discrepancy (** [Malformed] or [Never_known] *)
  | Usable of
      { event_ms : int
      ; known_ms : int
      ; day : int
      }

val check_leg : lag_ms:int -> leg -> checked

(** What is wrong with a leg whatever its dates, or [None]. *)
val structural_fault : leg -> string option

(** The [date] of a source in days since the epoch. *)
val filed_day : source -> int

(** Dates between two filings from which a copy counts as late: 2. *)
val files_apart : int

(** Date, hour, line, position. *)
val compare_source : source -> source -> int

(** The error whose leg is later in source order. *)
val later_error : error -> error -> error

(** The first fault between the kept copies of a trade's crossed and resting legs. *)
val pair_fault : leg -> leg -> pair_fault option

val shortfalls
  :  criteria
  -> matches:int
  -> dates:int
  -> buys:int
  -> sells:int
  -> fast:int
  -> slow:int
  -> shortfall list

val verdict_of : unexplained:int -> shortfall list -> verdict
