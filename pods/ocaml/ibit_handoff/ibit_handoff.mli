(** Historical IBIT association experiment (H-1, W19 19K): the desktop source-only run.

    One offline pass composes the Wave 19 machinery over hourly Hyperliquid archive files
    and stops before any target: the archive witness ({!Ibit_witness}), the streaming
    replay with its detector, strict-check and shadow traces ({!Ibit_replay}), the
    complete-day inventory and causal admissions ({!Ibit_admit}), the B0/B1 grids and
    policies, the shadow cohort and matching ({!Ibit_match}), and the source-support and
    slow-era gates ({!Ibit_support}). Its result is a source-stage verdict, a report and a
    frozen manifest ({!Ibit_manifest}) of every source-side output. Nothing here reads a
    quote, a return or any other target, and a [Ready_for_target_join] verdict says only
    that the source side is adequate to be judged later; it is no evidence about returns.

    The module is pure over a {!source}: a list of hour files and a reader. The
    executable [ibit_handoff] supplies the file system; the wiki page
    [wiki/systems/ibit-handoff.md] documents the layout, commands, resources, output
    schema, restart behaviour and limits. Synthetic fixtures only in this repository. *)

(** {1 Layout} *)

(** UTC date of a day directory named [YYYYMMDD] or [YYYY-MM-DD]. *)
val day_of_dir : string -> int option

(** Hour of a file named [H.jsonl] or [HH.jsonl], 0-23. *)
val hour_of_name : string -> int option

(** Whether a UTC date lies in the archival interval [\[2026-04-03, 2026-11-01)]. A day
    directory outside it is skipped by name and never opened. *)
val admissible_day : int -> bool

(** Path of an hour file relative to the root: [fills/YYYYMMDD/HH.jsonl] or
    [books/YYYYMMDD/HH.jsonl]. *)
val canonical_path : Ibit_replay.file -> string

(** {1 Fill legs}

    The witness needs every leg of a [node_fills_by_block] line with its fields as
    recorded. Text is kept exactly: a JSON string's contents, or a number's literal, so
    ["100.0"] and [100.0] both read as [100.0] but never as [100]. Receipts
    ([local_time]) round sub-millisecond fractions up ({!Hl_flow_shock.ms_of_iso}); a line
    with no [local_time] gives legs that were never known. *)

type leg_reject =
  | Not_json
  | Leg_embargoed (** a fill time, [local_time] or [block_time] in the protected window *)
  | Bad_shape of string

val leg_reject_name : leg_reject -> string

(** Legs of [coin] in one line, in event order. [date] is ["YYYYMMDD"], [line] 0-based.
    Every fill's time, of any coin, is checked against the protected window first; an
    offending line yields no leg at all. *)
val legs_of_fill_line
  :  coin:string
  -> date:string
  -> hour:int
  -> line:int
  -> string
  -> (Ibit_witness.leg list, leg_reject) result

(** {1 Run} *)

type options =
  { coin : string (** ["BTC"] *)
  ; lag_ms : int (** injected source lag; primary 0 *)
  ; documented : (string * string) list
    (** retransmitted blocks (block number, block time), as recorded *)
  ; reuse : Hl_flow_shock.trade_key list (** documented composite identities *)
  ; candidates : int list
    (** full NYSE sessions as ET days, shortened sessions excluded by the caller *)
  ; code : Ibit_manifest.code
  ; license : string (** license tag recorded for every input file *)
  }

(** Hour files as found, and a reader. [read] returns a file's bytes; it is called twice
    for fill files of registered sessions (the run checks the second read matches the
    first) and once for every other file. *)
type source =
  { files : Ibit_replay.file list
  ; read : Ibit_replay.file -> string
  }

type hold =
  | Witness_rejected_lines of (string * int) list (** reason, count *)
  | Witness_outside_archive of string
  | Witness_hold of
      { unexplained : int
      ; shortfalls : string list
      }
  | Replay_invalid of string list
  | Inventory_mismatch of string list
  | Admission_error of string
  | Shadow_disagreement of int (** retained shadow checks found by one cohort only *)
  | Session_error of int * string (** ET day, reason *)
  | Policy_error of string
  | Support_hold of string list
  | Manifest_error of string list

val hold_name : hold -> string

(** Source-stage verdict. Machinery and support HOLDs come before any economic question,
    which this stage never asks. *)
type stage =
  | Ready_for_target_join
  | Hold of hold list

type error =
  | Replay_error of string (** a boundary or file error: the replay could not finish *)
  | Input_changed of string (** a file's bytes differed between the two reads *)
  | Bad_options of string list

val error_name : error -> string

type outcome =
  { stage : stage
  ; manifest : Ibit_manifest.t option (** [None] only under [Manifest_error] *)
  ; report : Yojson.Safe.t (** schema [mm-ibit-handoff/1]; see the wiki page *)
  }

(** Deterministic: the same files, bytes and options give byte-identical output. [pool] is
    the clock-placebo pool convention, open in the specification and recorded in the
    manifest's design section; it defaults to {!Ibit_design.default_pool}. *)
val run : ?pool:Ibit_design.pool_options -> options -> source -> (outcome, error) result

(** {1 Option files} *)

(** Session list: one [YYYY-MM-DD] per line; blank lines and [#] comments ignored. *)
val parse_sessions : string -> (int list, string) result

(** Retransmissions: [block_number<TAB>block_time] per line, text as recorded. *)
val parse_documented : string -> ((string * string) list, string) result

(** Reuse: [coin<TAB>event_ms<TAB>tid] per line. *)
val parse_reuse : string -> (Hl_flow_shock.trade_key list, string) result

(** One line of detail for a HOLD, for logs and the report. *)
val hold_detail : hold -> string
