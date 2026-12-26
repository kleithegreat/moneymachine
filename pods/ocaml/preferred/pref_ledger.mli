(** Dated facts about preferred series and their issuers.

    Every fact has two dates. [effective] is when it applies: a reset or a
    redemption can lie in the future. [known] is when it became public. A
    question names both the day it asks about and the instant it is asked, and
    only facts public by that instant answer it. Appending a later notice can
    therefore never change an earlier answer.

    The file is tab-separated with the header {!header}, in any row order. A
    missing, stale, contradicted or unreadable fact is [Unknown], never a
    default. *)

(** days since 1970-01-01 *)
type day = int

type conversion =
  | Not_convertible
  | Change_of_control_only
  (** converts only after a change of control, as many REIT series do *)
  | Convertible (** at the holder's option, or mandatorily *)

type listing =
  | Listed of string (** a national exchange *)
  | Otc
  | Delisted
  | Absent (** no longer named by a source that named it before *)

type redemption =
  | Full
  | Partial
  | Withdrawn

(** Rates and spreads are in hundredths of a percent. *)
type coupon =
  | Fixed of int
  | Reset of string * int (** benchmark and spread, fixed between resets *)
  | Floating of string * int

type kind =
  | Preferred (** shares, or depositary shares in them *)
  | Trust_preferred
  | Exchange_traded_debt
  | Other_security

type bankruptcy =
  | No_petition
  | Petition
  | Emerged

type value =
  | Unstated (** ["?"]: a source addresses the field but doesn't settle it *)
  | Issuer of string
  | Symbol of string
  | Kind of kind
  | Listing of listing
  | Conversion of conversion
  | Paying of bool (** [false]: suspended or deferred *)
  | Redemption of redemption (** effective on the redemption date *)
  | Notices_searched
  (** the issuer's filings were searched for redemption notices through the
        effective date. Without it, no notice in the ledger means nothing. *)
  | Liquidation of int (** cents per listed share, not per underlying share *)
  | Rank of string (** equal text means equal seniority *)
  | Cumulative of bool
  | Coupon of coupon
  | First_call of day option (** [None]: never callable at the issuer's choice *)
  | Ex_dividend of int option
  (** hundredths of a cent per share, effective on the ex-date; [None]: cancelled *)
  | Successor of string (** exchanged into this series on the effective date *)
  | Terms_amended (** terms effective before this date must be restated *)
  | Parent of string option (** of an issuer; [None]: independent *)
  | Sector of string
  | Bankruptcy of bankruptcy

type entity =
  | Series of string
  | Issuer_entity of string

type fact =
  { entity : entity
  ; field : string
  ; value : value
  ; effective : day
  ; known : int (** UTC milliseconds *)
  ; source : string (** accession number or document name *)
  ; sha256 : string (** of the document's bytes *)
  ; locator : string (** clause, tag or page *)
  }

val header : string

(** One row. [Error] for an unknown field, a value outside its vocabulary, a
    field on the wrong entity, a malformed date or hash, or a fact that became
    public at or after 2026-11-01T00:00:00Z. A [known_at] that is a bare date
    counts as the end of that day in New York. *)
val parse : string -> (fact, string) result

val print : fact -> string

(** A value as the file writes it. *)
val print_value : value -> string

type t

(** Exact repeats collapse. *)
val of_facts : fact list -> t

(** Whole file, header included. The error names the line. *)
val of_lines : string list -> (fact list, string) result

(** All series, or all issuers, with any fact known by the instant, sorted. *)
val series : t -> known:int -> string list

(** {1 Asking} *)

type gap =
  | Missing
  | Conflict (** equally recent statements disagree *)
  | Stale
  | Unreadable

type 'a answer =
  | Known of 'a
  | Unknown of gap

type statement =
  { effective : day
  ; known : int
  ; answer : value answer
  }

(** One statement per effective date, oldest first, future dates included. For
    each date the latest [known] wins. *)
val schedule : t -> entity -> string -> known:int -> statement list

(** The statement in force on day [on] as known at [known]: the last of
    {!schedule} with [effective <= on]. A document that drops a scheduled change
    must therefore restate that change's own date. *)
val in_force : t -> entity -> string -> on:day -> known:int -> statement option

(** {1 Days} *)

(** raises on a malformed date *)
val day : string -> day

val show_day : day -> string

(** 09:00 in New York on that day, when a count for the day is taken. *)
val decision : day -> int

val gap_name : gap -> string
