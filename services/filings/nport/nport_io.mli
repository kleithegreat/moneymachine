(** Streaming files for the N-PORT ledger: hashed line input, archive members and a disk sort with a fixed budget. *)

(** An input that must not be used. The message names a file, a line and a reason, never the content of a value. *)
exception Refused of string

val refuse : ('a, unit, string, 'b) format4 -> 'a
val sha256_file : string -> string

(** Lines of a file with CR and a leading byte-order mark dropped, and the sha256 of its bytes. *)
val with_lines : in_channel -> ((unit -> string option) -> 'a) -> 'a * string

val with_file : string -> ((unit -> string option) -> 'a) -> 'a * string

(** A ZIP or a directory. Members are matched by upper-case base name. *)
type archive

val open_archive : string -> archive
val close_archive : archive -> unit
val member_names : archive -> string list
val has_member : archive -> string -> bool

(** Decompresses into a pipe, so no unpacked copy is written. Refuses a missing or repeated member. *)
val read_member : archive -> string -> ((unit -> string option) -> 'a) -> 'a * string

(** [table ~name ~need ~want next f] reads a header, then calls [f line get ok] per row. [get c] is the trimmed field
    of a column in [need] or [want] ([""] when an optional column is absent). [ok] is false when the row's width
    differs from its header's. Returns the data rows and the header columns that are neither needed nor wanted:
    those are never handed out. *)
val table
  :  name:string
  -> need:string list
  -> want:string list
  -> (unit -> string option)
  -> (int -> (string -> string) -> bool -> unit)
  -> int * string list

(** Bytewise sort of lines on disk. *)
module Sort : sig
  type t

  (** Runs are spilled in [dir] whenever [budget] bytes of lines are held, and merged 32 at a time. *)
  val create : dir:string -> budget:int -> t

  val add : t -> string -> unit

  (** Sorted lines, duplicates kept. The sorter is spent and its files are gone afterwards. *)
  val drain : t -> (string -> unit) -> unit

  val discard : t -> unit
end

(** Output that hashes what it writes; refuses to replace a file. *)
type writer

val create : string -> writer
val write_line : writer -> string -> unit

(** Closes after an fsync. Returns the sha256 and the size in bytes. *)
val finish : writer -> string * int

(** {1 Fields} *)

(** [YYYY-MM-DD]; a date on or after {!Thirteenf.embargo_start} refuses the whole input. [Error] when unreadable. *)
val guarded_date : name:string -> line:int -> string -> (string, unit) result

(** UTC seconds from which a row is usable. A date is usable from the next Eastern midnight; [YYYY-MM-DDTHH:MM:SSZ]
    is taken as it stands. Refuses anything else and the protected window. *)
val known_at : name:string -> line:int -> string -> int

(** Eastern midnight that ends the given day. *)
val end_of_day : string -> int

val add_days : string -> int -> string
val days_between : string -> string -> int

(** Eastern calendar date of a UTC second. *)
val eastern_date : int -> string

(** The first second of the protected window. *)
val embargo : int

(** Refuses a clock inside the protected window. *)
val check_clock : int -> unit

(** Shares in millionths, from a plain or exponent decimal; the flag says digits past the sixth were cut. [None]
    when unreadable or out of range. *)
val micro : string -> (int * bool) option
