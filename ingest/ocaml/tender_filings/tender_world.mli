(** Invented companies, indexes and tender filings. No text here is copied from a filing.

    The wording follows the general shape of issuer tender documents, so it can show that the
    reader handles a form of words. It cannot show how often real filings use it. *)

(** CIK, name, industry code *)
type party = string * string * string option

type filing =
  { accession : string
  ; form : string
  ; filed : string
  ; accepted : string option (** YYYYMMDDHHMMSS *)
  ; subjects : party list
  ; filers : party list
  ; documents : (string * string) list (** type and body *)
  }

type world =
  { rows : (string * string * string * string * string) list
    (** CIK, company, form, filing date, accession *)
  ; filings : filing list
  }

val submission : filing -> string

(** The master index text of some rows, dated like a quarterly index. *)
val index : (string * string * string * string * string) list -> string

(** "2019-04-15" as "20190415". *)
val compact : string -> string

(** "April 15, 2019". *)
val long : string -> string

(** A row for each party of a filing. *)
val rows_of : filing -> (string * string * string * string * string) list

type terms =
  { fund : string
  ; exchange : string option (** [None]: not listed *)
  ; percent_nav : string
  ; size : string (** "25% of its" or "2,512,000 of its" *)
  ; expires : string (** "May 17, 2019" *)
  ; adviser : string
  }

(** Offer documents for a fund in three house styles, 0 to 2. *)
val offer : style:int -> terms -> (string * string) list

type truth =
  { event : string (** accession and CIK, as {!Tender_events.event} identifies it *)
  ; kind : string
    (** as {!Tender_events.group_name}, or "unresolved" when the text cannot say *)
  ; expiry : string
  ; rate : string option
  ; cancelled : bool
  }

(** A mixed population from a seed, with extensions, repeated filings, results, cancellations and
    dissolved funds planted. *)
val population : seed:int -> issuers:int -> world * truth list

(** Writes [index/master-YYYYQn.idx] and [docs/ACCESSION.txt] below a new directory. *)
val write : dir:string -> world -> unit
