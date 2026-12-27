(** Hour sources for the historical IBIT source stage (H-1): one interface over the raw
    staging tree and the compressed archive objects. The same logical lines give the same
    results through either.

    A source lists hour objects and streams one at a time. Nothing here holds an object in
    memory: a line is passed to the caller and dropped, and lines and objects are capped.
    An object that is truncated, corrupt, unsafely named or dated in the protected window
    is a {!refusal}, never a short read. A caller that has already consumed lines when a
    refusal arrives must discard what it derived from them.

    Layout, formats and their evidence: wiki/systems/ibit-handoff.md. *)

(** {1 Hours} *)

(** Kind (fills or books), UTC date in days since the epoch, hour 0-23. *)
type hour = Ibit_replay.file

(** Date, hour, then fills before books: the order in which a replay reads. *)
val compare_hour : hour -> hour -> int

(** Logical path, the same for every storage form: [fills/YYYYMMDD/HH.jsonl] or
    [books/YYYYMMDD/HH.jsonl]. *)
val canonical_path : hour -> string

(** Whether the UTC date lies in the archival interval [\[2026-04-03, 2026-11-01)]. *)
val admissible : hour -> bool

(** {1 Identity} *)

type digest =
  { sha256 : string (** 64 lowercase hex digits *)
  ; bytes : int
  }

type codec =
  | Zstd
  | Lz4

val codec_name : codec -> string

(** The archive object behind an hour. *)
type stored =
  { member : string (** path inside the archive, as recorded *)
  ; codec : codec
  ; compressed : digest
  ; frames : int (** compressed frames in the object; more than one is unusual *)
  }

(** What one complete read of an hour saw. *)
type summary =
  { path : string (** {!canonical_path} *)
  ; logical : digest (** of the decompressed bytes *)
  ; lines : int
  ; stored : stored option (** [None] for a raw file *)
  }

(** {1 Refusals} *)

type fault =
  | Unlisted (** the source has no such hour *)
  | Unsafe of string (** path or entry type *)
  | Protected of string (** dated outside the archival interval *)
  | Truncated of string
  | Corrupt of string
  | Too_large of string (** a line or object over its cap *)
  | Changed of string (** bytes differ from an earlier read *)
  | Unreadable of string (** operating-system error *)

type refusal =
  { where : string (** logical path, member or volume *)
  ; fault : fault
  }

val refusal_name : refusal -> string

(** {1 Sources} *)

type t

(** Every hour, in {!compare_hour} order. *)
val hours : t -> hour list

(** [iter t h f] calls [f line_number line] for each line of [h], from 0 and in order,
    then returns the summary. Lines are separated by ['\n']; a final newline ends the last
    line rather than starting an empty one. Exceptions from [f] propagate after the object
    is closed. *)
val iter : t -> hour -> (int -> string -> unit) -> (summary, refusal) result

(** Confirm that an hour's bytes are still those of an earlier {!summary}: the compressed
    bytes for an archive object, the file's bytes otherwise. No line is parsed. *)
val recheck : t -> hour -> summary -> (unit, refusal) result

(** Hours held as strings, for fixtures. A duplicate hour or one outside the archival
    interval is refused. *)
val of_strings : (hour * string) list -> (t, refusal) result

(** {1 For implementations} *)

(** Hours are sorted; duplicates and inadmissible dates are refused before any read. *)
val make
  :  hours:hour list
  -> iter:(hour -> (int -> string -> unit) -> (summary, refusal) result)
  -> recheck:(hour -> summary -> (unit, refusal) result)
  -> (t, refusal) result

(** Default caps: 256 MiB for one line, 16 GiB for one decompressed object. *)
val max_line : int

val max_object : int

(** Incremental line splitter with a running SHA-256 of everything fed. *)
module Splitter : sig
  type s

  exception Over of string

  (** [Over] is raised by {!feed} when a line or the object passes its cap. *)
  val create : ?max_line:int -> ?max_object:int -> (int -> string -> unit) -> s

  val feed : s -> bytes -> int -> int -> unit

  (** Emits an unterminated last line; returns the digest and the number of lines. *)
  val finish : s -> digest * int
end
