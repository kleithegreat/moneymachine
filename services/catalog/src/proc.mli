(** External tools the adapters call: [mmfabric] (CAS and daily central bank
    decoding, as the Python adapters do), and [gzip] / [zstd] for decompression,
    which this package does not link. All are looked up on [PATH]. *)

type result =
  { status : int (** the exit code, or 128 + signal number *)
  ; stdout : string
  ; stderr : string
  }

(** Run [prog args] with [stdin] as its input. Raises [Failure] when the
    program cannot be started. *)
val run : string -> string list -> stdin:string -> result

(** [gzip.decompress]: [None] for anything [gzip -dc] rejects or warns about
    (trailing garbage included). *)
val gunzip : string -> string option

(** Every frame of a Zstandard stream. Raises [Failure] on a corrupt stream. *)
val unzstd : string -> string
