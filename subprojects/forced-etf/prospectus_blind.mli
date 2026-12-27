(** Offline isolator for SEC 485BPOS / 497K / 497 HTML/SGML filings.

    Keeps only methodology, rebalance, index-change, and lifecycle paragraphs while strictly rejecting any
    paragraph carrying performance, return, NAV, market price, fee, yield, turnover, or dollar-value cues.
    Dates on or after {!Thirteenf.embargo_start} refuse the input ({!Nport_io.Refused}). *)

type paragraph =
  { doc_type : string
  ; index : int
  ; target_match : bool
  ; text : string
  }

type isolated =
  { file : string
  ; filed : string
  ; accepted : string
  ; form : string
  ; kept_paragraphs : int
  ; rejected_perf_paragraphs : int
  ; other_paragraphs : int
  ; paragraphs : paragraph list
  ; rendered : string
  ; sha256_raw : string
  }

(** Check emitted text for forbidden performance, price, NAV, fee, turnover, or dollar tokens.
    Returns [Error reasons] when any forbidden token appears (case-insensitive). *)
val leak_check : string -> (unit, string list) result

(** Isolate one raw [.txt] or [.txt.gz] SEC submission string given its metadata and digest.
    Raises {!Nport_io.Refused} on protected-window dates or failed {!leak_check}. *)
val isolate_string
  :  file:string
  -> sha256_raw:string
  -> ?match_target:string
  -> string
  -> isolated

(** Read and isolate one raw [.txt] or [.txt.gz] SEC submission file offline. *)
val isolate_file : ?match_target:string -> string -> isolated

(** Isolate filings and write [<basename>.isolated.txt] plus [manifest.tsv] into [out].
    Refuses an existing non-empty [out] directory or any failed {!leak_check}. *)
val run_files
  :  out:string
  -> ?match_target:string
  -> synthetic:bool
  -> string list
  -> Yojson.Safe.t
