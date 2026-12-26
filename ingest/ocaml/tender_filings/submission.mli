(** One EDGAR full-submission text file ([ACCESSION.txt]): its header and its readable documents. *)

type party =
  { cik : string (** ten digits *)
  ; name : string
  ; sic : string option (** the industry code printed in brackets, when there is one *)
  }

type header =
  { accession : string
  ; form : string
  ; filed : string
  ; accepted : string option (** New York instant, from ACCEPTANCE-DATETIME *)
  ; subjects : party list
  ; filers : party list
  }

type document =
  { doc_type : string (** EDGAR's TYPE, such as "EX-99.(A)(1)(I)" *)
  ; text : string (** tags removed, entities decoded, one space between words *)
  }

type t =
  { header : header
  ; sha256 : string (** of the stored bytes *)
  ; documents : document list
  }

(** From when a reader could use a filing, on the clock the header supports.

    Accepted and filed on the same date: the acceptance time. Filed on a later date than accepted,
    as EDGAR does after 17:30: 06:00 on the filing date. No acceptance time: the start of the day
    after the filing date. Acceptance is not dissemination, so the first two are lower bounds. *)
val usable : header -> string

type clock =
  | Accepted
  | Next_morning
  | Filing_day

val clock : header -> clock

exception Refused of string

(** Header only: reads at most the first 256 KiB. *)
val read_header : string -> header

(** @raise Refused when the file has no EDGAR header, when it is over the size limit, or when it
    was filed or accepted in the protected window. The body of such a file is never read. *)
val read : ?max_bytes:int -> string -> t

(** The same normalization, for tests. *)
val plain_text : string -> string
