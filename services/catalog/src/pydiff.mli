(** Byte-for-byte ports of the pieces of CPython's [str.splitlines] and [difflib] that
    the catalog's document-version diff relies on.

    Strings are UTF-8; bytes that are not part of a valid sequence behave like ordinary
    characters, matching Python text decoded with [surrogateescape]. Only the
    [isjunk=None] configuration of [difflib.SequenceMatcher] is ported. *)

(** [splitlines s] is Python's [s.splitlines()]: split on [\n], [\r\n], [\r], [\x0b],
    [\x0c], [\x1c], [\x1d], [\x1e], U+0085, U+2028 and U+2029, dropping the terminators.
    There is no trailing empty element, and [splitlines ""] is [[]]. *)
val splitlines : string -> string list

module Match : sig
  (** A matching block: [a.(a + k) = b.(b + k)] for [0 <= k < size]. *)
  type t =
    { a : int
    ; b : int
    ; size : int
    }
  [@@deriving compare, equal, sexp_of]
end

module Opcode : sig
  type tag =
    | Replace
    | Delete
    | Insert
    | Equal
  [@@deriving compare, equal, sexp_of]

  (** [a.(i1 .. i2 - 1)] relates to [b.(j1 .. j2 - 1)] as described by [tag]. *)
  type t =
    { tag : tag
    ; i1 : int
    ; i2 : int
    ; j1 : int
    ; j2 : int
    }
  [@@deriving compare, equal, sexp_of]
end

(** [difflib.SequenceMatcher(None, a, b, autojunk)] over arrays of lines. *)
module Sequence_matcher : sig
  type t

  (** [create a b] indexes [b]. With [autojunk] (default [true]) and [length b >= 200],
      elements occurring more than [length b / 100 + 1] times in [b] are treated as
      "popular" and never start a match. The arrays must not be mutated afterwards. *)
  val create : ?autojunk:bool -> string array -> string array -> t

  (** Python's [find_longest_match(alo, ahi, blo, bhi)], including its tie-breaking
      (earliest [i], then earliest [j]) and the extension of the match over adjacent
      equal elements that are not indexed. *)
  val find_longest_match : t -> alo:int -> ahi:int -> blo:int -> bhi:int -> Match.t

  (** Python's [get_matching_blocks()]: sorted, adjacent blocks merged, terminated by the
      sentinel [{ a = length a; b = length b; size = 0 }]. *)
  val matching_blocks : t -> Match.t list

  (** Python's [get_opcodes()]. *)
  val opcodes : t -> Opcode.t list

  (** Python's [get_grouped_opcodes(n)]: hunks with up to [n] (default 3) lines of
      context. *)
  val grouped_opcodes : ?n:int -> t -> Opcode.t list list
end

(** [unified_diff ~fromfile ~tofile ~lineterm a b] is
    [list(difflib.unified_diff(a, b, fromfile, tofile, n=n, lineterm=lineterm))] with
    empty file dates. [lineterm] is appended only to the [---], [+++] and [@@] lines, as
    in Python; pass [""] for newline-free output. The result is [[]] when [a] and [b]
    are equal. *)
val unified_diff
  :  fromfile:string
  -> tofile:string
  -> ?n:int
  -> lineterm:string
  -> string list
  -> string list
  -> string list
