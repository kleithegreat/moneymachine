(** The plain files two reconstructions are compared through, one directory per period and convention.

    [0-about.tsv] is [name<TAB>value]. Each other file has a header line, then rows whose key columns ascend in
    byte order. [-] is a value the producer does not expose; so is a missing file. The files hold CIKs, accessions
    and CUSIPs and stay local. The comparison report and [9-totals.tsv] hold counts only. *)

exception Refused of string

type column =
  | Text of string
  | Ratio of string
  (** a fraction [n/d], compared exactly: a tolerance would pass a change on to the votes *)

(** Which key column names the manager or CUSIP a row belongs to, to trace a difference back. *)
type owner =
  | Manager of int
  | Cusip of int
  | Nobody

type stage =
  { file : string
  ; key : string list
  ; values : column list
  ; owner : owner
  }

(** In the order of the computation, [1-managers] to [9-totals]. *)
val stages : stage list

val hidden : string

type about =
  { producer : string
  ; period : string
  ; convention : string
  ; options : string
  ; inputs : string (** hash of the two extract files; two sides must share it *)
  }

val sha256_file : string -> string

(** The [inputs] value for an extract directory. *)
val inputs_hash : string -> string

(** Written last: a directory without it is incomplete and is not compared. *)
val write_about : string -> about -> unit

(** [write_stage dir stage fill] writes the header and the rows [fill] passes to its argument. *)
val write_stage : string -> stage -> ((string list -> unit) -> unit) -> unit

(** Writes every stage into the new directory [dir]: file, rows, sha256. *)
val write : dir:string -> inputs:string -> Core.result -> (string * int * string) list

type stage_report =
  { stage : string
  ; exposed : bool
  ; left_rows : int
  ; right_rows : int
  ; only_left : int
  ; only_right : int
  ; changed : (string * int) list
  ; hidden_values : int
  ; new_here : int
    (** differing rows whose manager (stages 1 to 5) or CUSIP (6 to 8) agreed at every earlier stage, so a second
        cause is not hidden behind the first *)
  }

type report =
  { left : about
  ; right : about
  ; compared : stage_report list
  ; first : string option
  ; unseen : string list
    (** stages before [first] that a side leaves out in whole or part, where the difference may have begun *)
  }

(** Refuses two directories for different periods, conventions or inputs. [detail] receives every difference with
    its identifiers. *)
val compare_dirs : ?detail:out_channel -> string -> string -> report

val report_to_json : report -> Yojson.Safe.t
