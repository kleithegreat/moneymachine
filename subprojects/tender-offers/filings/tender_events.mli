(** Issuer tender filings to economic events, with every value dated by when it could be used.

    An event is one offer by one subject company for one class of security. Amendments, extensions
    and repeated filings join the event they belong to. Filings are taken in the order in which
    they became usable, so nothing about an event at an instant depends on a later filing. *)

type facts =
  { header : Submission.header
  ; sha256 : string
  ; kind : Edgar_index.kind
  ; as_original : (Clauses.field * Clauses.reading) list
  ; as_amendment : (Clauses.field * Clauses.reading) list
    (** empty for an original, unless it says that an offer has ended *)
  }

(** [None] when the form is not an issuer tender form. *)
val facts : Submission.t -> facts option

(** Why a filing could not be read. *)
type unread =
  | Missing (** no document was supplied *)
  | Unreadable of string

type group =
  | Listed_fund of string (** the exchange *)
  | Interval_fund
  | Unlisted_fund
  | Business_development of string (** listed, unlisted or unknown *)
  | Operating_company
  | Other_security of string
  (** preferred, debt, options or warrants, whoever the issuer is *)
  | Unresolved of
      { reason : string
      ; could_be_listed : bool
      }

val group_name : group -> string

type entry =
  { field : Clauses.field
  ; value : string
  ; accession : string
  ; usable : string (** first New York instant at which the value could be used *)
  ; cite : Clauses.cite
  }

type abstention =
  { what : string
  ; why : string
  ; source : string (** accession *)
  }

type event =
  { id : string (** accession of the first filing and the subject's CIK *)
  ; cik : string
  ; company : string
  ; launched : string (** filing date of the first statement *)
  ; usable : string
  ; clock : Submission.clock
  ; announced : string option
    (** when an earlier SC TO-C could be used, if one was filed in the 120 days before *)
  ; group : group (** from the first filing and index rows dated before it *)
  ; history : entry list (** oldest first *)
  ; abstentions : abstention list
  ; folded : string list (** accessions joined to this event after the first *)
  ; deregistered : string option
    (** first deregistration row after the launch. Known only from that date. *)
  }

type outcome =
  { events : event list (** launch order *)
  ; orphans : (string * string * string) list
    (** (CIK, filing date, accession) of amendments that fit no event, or several *)
  ; announced_only : int (** SC TO-C with no offer within 120 days *)
  ; unread : (string * string * string * unread) list
    (** (CIK, filing date, accession, why) for originals and amendments *)
  }

(** A company's index rows, any order. *)
type issuer =
  { cik : string
  ; company : string
  ; rows : Edgar_index.row list
  }

(** Days looked back for evidence that the filer is a fund, an operating company or an interval
    fund. Funds and companies report at least twice a year. *)
val lookback_days : int

(** True on positive evidence only: a 10-K or 10-Q in the {!lookback_days} before the date, and no
    earlier sign of a fund. Rows dated on or after [before] never count. *)
val clearly_operating : rows:Edgar_index.row list -> before:string -> bool

(** Whether an index row could be used at the instant. Always true without one. *)
val visible : until:string option -> Edgar_index.row -> bool

(** [group ~rows ~launched facts] uses only rows filed before [launched]. *)
val group : rows:Edgar_index.row list -> launched:string -> facts -> cik:string -> group

(** [build ?until issuers read]. With [until], filings that could not be used at that instant are
    ignored. *)
val build : ?until:string -> issuer list -> (string -> (facts, unread) result) -> outcome

(** The most days after its launch that an offer's expiry is believed. *)
val longest_days : int

(** The value last known at an instant, or at the end when none is given. *)
val value : ?at:string -> event -> Clauses.field -> string option
