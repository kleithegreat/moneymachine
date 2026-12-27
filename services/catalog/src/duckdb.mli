(** A minimal binding to the DuckDB C API: one database and one connection per
    handle, SQL with positional parameters, and fully materialized results. *)

exception Error of string

type value =
  | Null
  | Bool of bool
  | Int of int
  | Float of float
  | Text of string
  | Uuid of string (** bound as VARCHAR; read from UUID columns *)
  | Timestamp of Ts.t (** bound as TIMESTAMPTZ; read from TIMESTAMP[TZ] columns *)
  | Text_list of string list (** bound as VARCHAR[] *)
[@@deriving sexp_of, equal]

type t

(** [":memory:"] opens a private in-memory database. *)
val open_ : ?read_only:bool -> string -> t

(** Idempotent. Later calls on a closed handle raise [Error]. *)
val close : t -> unit

(** Run one or more statements without parameters, discarding results. *)
val exec : t -> string -> unit

(** Run one statement with [?] parameters. Returns the column names and the
    rows in result order. *)
val query : t -> string -> value list -> string array * value array list
