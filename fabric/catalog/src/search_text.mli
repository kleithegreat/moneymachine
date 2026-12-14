(** Text handling that reproduces tantivy's default analyzer and the Python
    string operations used by [fabric/search.py].

    Strings are UTF-8. Invalid bytes decode as a non-alphanumeric,
    non-whitespace unit of one byte (Python and Rust strings are always valid,
    so this only matters for corrupt input). *)

(** [decode s i] is the code point starting at byte [i] and its byte length.
    Invalid bytes give [(-1, 1)]. *)
val decode : string -> int -> int * int

(** Rust [char::is_alphanumeric], as compiled into tantivy-py 0.26.0. *)
val is_alphanumeric : int -> bool

(** Rust [char::is_whitespace] (the Unicode [White_Space] property). *)
val is_rust_whitespace : int -> bool

(** Characters that Python's [str.strip()] removes. *)
val is_python_space : int -> bool

type token =
  { text : string (** lower-cased *)
  ; offset_from : int (** byte offset in the input *)
  ; offset_to : int
  ; position : int (** index among the simple tokenizer's tokens, gaps included *)
  }

(** tantivy's ["default"] analyzer: [SimpleTokenizer] (maximal runs of
    alphanumeric characters), [RemoveLongFilter.limit 40] (drops tokens of 40
    or more bytes, measured before lower-casing, keeping their position) and
    [LowerCaser] (per-character [char::to_lowercase]). *)
val tokenize : string -> token array

(** Python [str.strip()]. *)
val python_strip : string -> string

(** Python [s[:n]]: the first [n] code points. *)
val python_prefix : string -> int -> string
