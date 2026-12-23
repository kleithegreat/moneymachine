(** Reader for the compressed Hyperliquid archive as it is stored: hour objects inside
    split tar archives.

    {v
    fills_by_block/YYYYMMDD/H.jsonl.zst     node_fills_by_block, one block per line
    raw/YYYYMMDD/H/<COIN>.lz4               l2Book lines of one coin
    v}

    The tar is indexed by its headers and each object is read in place, so nothing is
    extracted and no second copy of the archive is made. Formats, their repository evidence
    and the details still unresolved: wiki/systems/ibit-handoff.md. *)

(** One tar as an ordered list of files whose bytes are concatenated: a tar cut by
    [split] is its parts in order, an uncut tar is a list of one. Archives that are each
    complete tars belong in separate lists. *)
type tar = string list

type layout =
  { fills : tar list
  ; books : tar list
  }

(** One part file, as listed when the archive was opened. *)
type volume =
  { file : string (** base name *)
  ; bytes : int
  ; sha256 : string option (** set once {!verify_volumes} has read it *)
  }

type t

(** Read every header, never an object. Refused as a whole: an absolute, [..] or
    otherwise unsafe name; a link, device or sparse entry; a dated member outside the
    archival interval; two members for one hour; two directory prefixes; a header with a
    bad checksum; a tar cut short or with data after its end marker. Other members are
    skipped and listed. [coin] selects the book objects. *)
val open_tars : coin:string -> layout -> (t, Ibit_source.refusal) result

(** Hour objects as a source. Each read is bounded by the codec's window and one line.
    Every frame of an object is decoded; bytes after the last frame, an unfinished frame
    or a codec error is a refusal. *)
val source : t -> Ibit_source.t

(** Parts in the order given, fills before books. *)
val volumes : t -> volume list

(** Members that are not hour objects of [coin]: path and reason, plus one line counting
    the other coins' books. *)
val skipped : t -> (string * string) list

(** Hash every part and compare with a [sha256sum] file (base names). A part that is
    absent from the list or differs is refused. *)
val verify_volumes : t -> sums:string -> (t, Ibit_source.refusal) result
