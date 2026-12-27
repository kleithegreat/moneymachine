(* Blinded multi-exhibit review packet builder and scorer for SC TO-I filings. *)

exception Refused of string

type exhibit_status =
  | Included
  | Skipped_binary
  | Empty

type exhibit =
  { seq : int
  ; doc_type : string
  ; filename : string
  ; status : exhibit_status
  ; text : string
  ; char_count : int
  }

type raw_submission =
  { header : Submission.header
  ; sha256 : string
  ; exhibits : exhibit list
  }

type security_label =
  | Sec_common
  | Sec_non_common
  | Sec_unknown
  | Sec_conflict

type listing_label =
  | List_listed
  | List_not_listed
  | List_unknown
  | List_conflict

type price_label =
  | Price_fixed_usd
  | Price_dutch
  | Price_nav_formula
  | Price_other
  | Price_unknown
  | Price_conflict

type priority_label =
  | Prio_odd_lots_yes
  | Prio_odd_lots_no
  | Prio_unknown
  | Prio_conflict

type labels =
  { security : security_label
  ; listing : listing_label
  ; price : price_label
  ; priority : priority_label
  }

type pack_summary =
  { cases : int
  ; exhibits_total : int
  ; exhibits_included : int
  ; exhibits_skipped_binary : int
  ; exhibits_empty : int
  ; seed : string
  ; out_dir : string
  }

type field_counts =
  { exact : int
  ; unresolved : int
  ; wrong : int
  }

type disagreement =
  { case_id : string
  ; field : string
  ; adjudication : string
  ; automated : string
  }

type score_report =
  { cases : int
  ; security : field_counts
  ; listing : field_counts
  ; price : field_counts
  ; priority : field_counts
  ; candidate_hits : int
  ; candidate_positives : int
  ; false_positives : int
  ; disagreements : disagreement list
  }

val status_to_string : exhibit_status -> string
val security_to_string : security_label -> string
val listing_to_string : listing_label -> string
val price_to_string : price_label -> string
val priority_to_string : priority_label -> string
val is_candidate : labels -> bool
val labels_of_readings : (Clauses.field * Clauses.reading) list -> labels
val auto_labels : (string * string) list -> labels
val read_submission : ?max_bytes:int -> string -> raw_submission
val list_submissions : string -> string list
val redact_text : header:Submission.header -> string -> string
val redact_submission : raw_submission -> string

val leak_check
  :  header:Submission.header
  -> ?extra_canaries:string list
  -> string
  -> (unit, string list) result

val pack
  :  ?seed:string
  -> paths:string list
  -> out:string
  -> unit
  -> (pack_summary, string list) result

val pack_dir
  :  ?seed:string
  -> docs_dir:string
  -> out:string
  -> unit
  -> (pack_summary, string list) result

val pack_summary_to_yojson : pack_summary -> Yojson.Safe.t

val score_adjudication
  :  key_path:string
  -> docs_dir:string
  -> adjudication_path:string
  -> out_path:string
  -> score_report

val score_report_to_yojson : score_report -> Yojson.Safe.t
