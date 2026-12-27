(** Unicode tables generated from the tantivy-py 0.26.0 wheel; see the header
    of [search_unicode_tables.ml]. Used by {!Search_text}. *)

(** Flattened inclusive [lo; hi] pairs of code points for which Rust's
    [char::is_alphanumeric] holds, sorted ascending. *)
val alnum_ranges : int array

(** Flattened [lo; hi; step; delta] runs: the code points [lo], [lo + step],
    ..., [hi] lower-case to [cp + delta]. *)
val lower_runs : int array

(** Code points whose lower case is several code points. *)
val lower_multi : (int * int list) list
