(** A subset of tantivy's query language, parsed into the query tree that
    tantivy 0.26's [QueryParser] builds for the default fields [title] and
    [body] (default operator OR).

    Accepted: whitespace-separated terms and ["double"] or ['single'] quoted
    phrases, each optionally prefixed by [+] (must) or [-] (must not). A term
    or phrase that analyzes to several tokens becomes a phrase query on each
    field, one token a term query, none nothing. Leaves may also abut where
    tantivy's grammar allows it (after the first separator, e.g.
    [a b"c d"]).

    Rejected with ["unsupported query syntax: ..."]: field prefixes ([f:x]),
    grouping, [AND]/[OR]/[NOT]/[IN], ranges, sets, regexes, boosts, slop and
    fuzziness ([~]), wildcards ([*]), backslash escapes and repeated [+]/[-].
    Inputs that tantivy itself rejects give ["Syntax Error: <query>"] or
    ["Invalid query: Only excluding terms given"], as tantivy does. *)

type field =
  | Title
  | Body
[@@deriving sexp_of, compare, equal]

type occur =
  | Must
  | Should
  | Must_not
[@@deriving sexp_of, compare, equal]

type t =
  | Term of
      { field : field
      ; term : string
      }
  | Phrase of
      { field : field
      ; terms : (int * string) list (** (position offset, token), sorted by offset *)
      }
  | Boolean of
      { clauses : (occur * t) list
      ; minimum_should_match : int
      }
  | Empty
[@@deriving sexp_of]

(** [parse q] expects [q] already stripped, as [fabric/search.py] does. *)
val parse : string -> (t, string) result

(** Tokens on [field] reachable from the query, including excluded ones, as
    tantivy's [Query::query_terms] visits them. May contain duplicates. *)
val terms_on : t -> field -> string list
