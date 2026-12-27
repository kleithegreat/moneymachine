open Core

exception Error of string

let () = Stdlib.Callback.register_exception "mmcatalog.duckdb.error" (Error "")

(* The C stubs build these by tag: keep the constructor order. *)
type value =
  | Null
  | Bool of bool
  | Int of int
  | Float of float
  | Text of string
  | Uuid of string
  | Timestamp of Ts.t
  | Text_list of string list
[@@deriving sexp_of, equal]

type t

external open_raw : string -> bool -> t = "mmcat_duckdb_open"
external close : t -> unit = "mmcat_duckdb_close"
external exec : t -> string -> unit = "mmcat_duckdb_exec"

external query_raw
  :  t
  -> string
  -> value array
  -> string array * value array list
  = "mmcat_duckdb_query"

let open_ ?(read_only = false) path = open_raw path read_only

let query t sql params =
  let names, rows = query_raw t sql (Array.of_list params) in
  names, List.rev rows
;;
