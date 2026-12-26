(** Writer of synthetic archives in the stored layout, for tests and rehearsals: hour
    objects compressed one by one, inside tar files cut into parts. It invents nothing
    about the real archive's part names. *)

(** A tar stream written straight to part files. *)
module Tar : sig
  type w

  (** Parts are [dir/base.000], [dir/base.001] and so on, each of at most [part_bytes]
      (default: one part). Cuts fall anywhere, inside headers too. *)
  val create : ?part_bytes:int -> dir:string -> string -> w

  (** A regular file. Names over 100 bytes use a GNU long-name entry, or a pax header with
      [~pax:true]. *)
  val file : ?pax:bool -> w -> string -> string -> unit

  val directory : w -> string -> unit

  (** Any entry type and link target, for hostile fixtures. *)
  val special : w -> string -> kind:char -> target:string -> unit

  (** Bytes as they are. *)
  val raw : w -> string -> unit

  (** End marker, padding to 10,240 bytes, and the part paths in order. *)
  val close : w -> Ibit_archive.tar
end

(** Member name of an hour in the stored layout: [fills_by_block/YYYYMMDD/H.jsonl.zst] or
    [raw/YYYYMMDD/H/COIN.lz4], under [prefix] when given. *)
val member : ?prefix:string -> coin:string -> Ibit_source.hour -> string

(** [write ~dir ~coin hours] writes the fills tar and the books tar, with their
    directories, and returns both. [f] gives an hour's logical text and is called once per
    hour, so a large archive need not be held in memory. *)
val write
  :  ?prefix:string
  -> ?part_bytes:int
  -> dir:string
  -> coin:string
  -> hours:Ibit_source.hour list
  -> (Ibit_source.hour -> string)
  -> Ibit_archive.tar list
