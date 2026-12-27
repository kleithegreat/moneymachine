(** Reader for the compressed Hyperliquid archive as it is stored: hour objects inside
    split tar archives.

    {v
    [PREFIX/]fills_by_block/YYYYMMDD/H.jsonl.zst   node_fills_by_block, one block per line
    [PREFIX/]raw/YYYYMMDD/H/COIN.lz4               l2Book lines of one coin
    v}

    The tar is indexed by its headers and each object is read in place, so nothing is
    extracted and no second copy of the archive is made. Formats, their repository evidence
    and the details still unresolved: wiki/systems/ibit-handoff.md. *)

(** One tar as an ordered list of files whose bytes are concatenated: a tar cut by
    [split] is its parts in order, an uncut tar is a list of one. Archives that are each
    complete tars belong in separate lists; joining them is refused at the first end
    marker. *)
type tar = string list

(** One part file, as listed when the archive was opened. *)
type volume =
  { file : string (** base name *)
  ; bytes : int
  ; sha256 : string option (** set by {!verify_volumes} *)
  }

type t

(** Read every header, never an object. Refused as a whole:
    - an absolute, [..], empty-component or non-printable name;
    - a link, device, FIFO or sparse entry;
    - any path component that is a date from 2026-11-01 on ({!Ibit_source.Protected});
    - two members for one hour, or hour objects under two directory prefixes;
    - a header with a bad checksum or field;
    - a tar that ends inside a member or without its end marker, or that has data after
      the marker.

    Dates before 2026-04-03 and members of any other name are skipped and listed. [coin]
    selects the book objects. The part files stay open until {!close}. *)
val open_tars : coin:string -> tar list -> (t, Ibit_source.refusal) result

(** Hour objects as a source. A read holds the codec's window and one line. Every frame of
    an object is decoded; an unfinished frame, bytes that are no frame after the last one
    or a codec error is a refusal. *)
val source : t -> Ibit_source.t

(** Parts in the order given. *)
val volumes : t -> volume list

(** Members that are not hour objects of [coin], with the reason. The other coins' books
    are one entry with their count. *)
val skipped : t -> (string * string) list

(** Hash every part and compare it with the text of a [sha256sum] list, by base name. A
    part that the list lacks, names twice or gives another hash is refused. *)
val verify_volumes : t -> sums:string -> (t, Ibit_source.refusal) result

(** What the archive looked like when opened: one line per part (name, size) and per hour
    object (member, place, compressed size). Equal listings and equal part hashes mean the
    same archive. *)
val listing : t -> string

val close : t -> unit
