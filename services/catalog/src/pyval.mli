(** Python built-in behaviour that the fabric adapters ([fabric/adapters/*.py])
    rely on when they admit or reject a record, reproduced over Yojson values
    so the OCaml ports skip exactly the records Python skips.

    Known gaps, all of which only touch malformed input: Yojson accepts
    comments that [json.loads] rejects; non-ASCII whitespace and digits are
    not accepted by {!float_of_string}. *)

(** [json.loads] of a [str]: [None] where Python raises. *)
val json_loads : string -> Yojson.Safe.t option

(** [json.loads] of [bytes]: a leading UTF-8 BOM is dropped, and invalid UTF-8
    (encoded surrogates aside, as ["surrogatepass"] allows) is rejected. *)
val json_loads_bytes : string -> Yojson.Safe.t option

(** [d.get(key)] when the value is a dict (the last duplicate key wins, as in
    [json.loads]); [None] for a missing key or a non-dict. *)
val get : string -> Yojson.Safe.t -> Yojson.Safe.t option

(** [key in d] for a dict; [false] for anything else. *)
val mem : string -> Yojson.Safe.t -> bool

val is_dict : Yojson.Safe.t -> bool
val truthy : Yojson.Safe.t -> bool

(** [repr(value)] of the Python value. *)
val repr : Yojson.Safe.t -> string

(** [str(value)]: strings as-is, everything else as [repr]. *)
val str : Yojson.Safe.t -> string

(** [value == n] for a Python value and an [int]. *)
val equals_int : Yojson.Safe.t -> int -> bool

(** [str.isspace] on an ASCII character. *)
val is_space : char -> bool

(** [float(s)] for a [str]; [None] where Python raises. *)
val float_of_string : string -> float option

(** [float(value)]; [None] where Python raises. Integers too large for a
    double give an infinity here (Python raises [OverflowError]). *)
val float_of_value : Yojson.Safe.t -> float option

(** [datetime.fromtimestamp(secs, tz=UTC)]: microseconds rounded half to even,
    [None] outside years 1-9999 or for NaN. *)
val fromtimestamp : float -> Ts.t option

(** Whether [t] is inside [datetime]'s range (years 1-9999). *)
val in_datetime_range : Ts.t -> bool

(** [str(datetime)]: [isoformat(sep=" ")]. *)
val datetime_str : Ts.t -> string

(** [bytes.decode("utf-8", errors="replace")], one U+FFFD per maximal invalid
    subsequence as CPython does. *)
val decode_replace : string -> string

(** The first [n] code points of valid UTF-8 ([s[:n]] on a [str]). *)
val take_codepoints : int -> string -> string

(** [str(Path(p))]: repeated and trailing slashes and ["."] parts dropped. *)
val path_str : string -> string

(** [Path(p).absolute()] as a string. *)
val path_absolute : string -> string

(** [Path(p).parent.name]. *)
val parent_name : string -> string

(** [Path(p).suffix]. *)
val suffix : string -> string

(** [json.dumps(value, indent=2)] for values without floats outside
    {!Pyfmt.float_repr}'s range: the byte layout of Python's indenting encoder. *)
val dumps_indent2 : Yojson.Safe.t -> string
