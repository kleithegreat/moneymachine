(** {!Shared_ownership} read off the N-PORT ledger, as it stood at one moment.

    Everything comes through [Nport_ledger.iter_latest] and [Nport_refs], which
    only return what was public by then. This module opens no filing and keeps
    no copy of the ledger. *)

type refs

(** Reads [funds.tsv], [securities.tsv] and [shares_out.tsv] from a directory,
    and [actions.tsv] and [fund_events.tsv] when present. *)
val load_refs : string -> refs

(** Share counts older than this are treated as unknown unless {!build} is told
    otherwise: 400 days, a reporting choice. *)
val count_age_limit : int

type tally =
  { reports : int (** newest visible reports read *)
  ; closed : int (** left out: final report, or a closure since *)
  ; replaced : int (** left out: the same fund reports under a newer series *)
  ; doubtful : int
    (** merged away with no report from the successor yet, too old, dated by
        clocks that contradict each other, or with versions in conflict. Their
        shares only raise the upper end, which takes the largest balance of each
        security over all versions *)
  ; incomplete : int
    (** funds with rows that could not be read. Above 0, no upper end holds *)
  ; gone : int (** holdings delisted since *)
  ; unclear : int (** holdings whose identifier cannot be followed *)
  ; not_public : int (** filings hidden at this time *)
  ; unplaced : int
    (** public filings the ledger could not place under a fund and date, at any
        time. Above 0, no upper end holds *)
  }

type t =
  { at : int
  ; on : string (** Eastern date of [at], to which balances are carried *)
  ; funds : Shared_ownership.t
  ; lookup : string -> Shared_ownership.security
  ; section : Shared_ownership.cross_section
  ; tally : tally
  }

val build : ?count_age:int -> Nport_ledger.t -> refs -> at:int -> t

(** {!Shared_ownership.gate}, never [Fails] while a fund is incomplete or a filing
    is unplaced. *)
val gate : t -> Shared_ownership.gate
