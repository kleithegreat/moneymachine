(** Byte-exact renderings of a few Python built-ins, for identifiers and
    stored JSON text that the Python catalog derives from them. *)

(** [json.dumps(s)] with the default [ensure_ascii=True]. Raises
    [Invalid_argument] on invalid UTF-8, which a Python [str] cannot hold. *)
val json_string : string -> string

(** [json.dumps(list_of_str)]. *)
val json_string_list : string list -> string

(** [json.dumps(dict_of_str)], keeping the given order unless [sort_keys]. *)
val json_string_dict : ?sort_keys:bool -> (string * string) list -> string

(** [repr(float)]: the shortest round-trip form, e.g. [1.5], [2.0], [1e-05], [nan]. *)
val float_repr : float -> string

(** [repr(str)] for the error messages Python formats with [!r]. *)
val str_repr : string -> string

(** A Python dict built from pairs: first position of a key, last value. *)
val dict_of_pairs : (string * 'a) list -> (string * 'a) list
