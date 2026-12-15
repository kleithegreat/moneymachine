(** The [fabric.cas.CASStore] client: writes go through [mmfabric cas-put],
    which stores Zstd objects under [<root>/cas/sha256/] keyed by the SHA-256
    of the uncompressed bytes. *)

type t

(** [uri_prefix] loses trailing slashes, as in Python. *)
val create : ?uri_prefix:string -> ?level:int -> string -> t

val sha256_hex : string -> string

(** Store [raw] once. Raises [Catalog.Rejected] with [mmfabric]'s message on
    failure, or when the record does not describe [raw]. *)
val put : t -> string -> Catalog.artifact

(** [put] in batches of up to 128 framed objects (8 MiB at most per batch),
    checking each returned record against its payload. *)
val put_many : t -> string list -> Catalog.artifact list
