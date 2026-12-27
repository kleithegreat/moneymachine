(** Offline pure-OCaml syntax highlighter for Markdown code blocks and viewable
    source files in [mmwiki]. All emitted text is HTML-escaped. *)

(** Map a raw language tag or alias (case-insensitive) to a canonical language
    name supported by {!highlight}, or [None] for plain text. *)
val normalize_lang : string -> string option

(** Infer a canonical language name from a repository-relative file path
    (e.g. ["flake.nix"] -> [Some "nix"], ["foo.ml"] -> [Some "ocaml"]). *)
val language_of_path : string -> string option

(** [highlight ~lang code] returns HTML-escaped [code] wrapped in semantic
    [<span class="hl-...">] tokens for recognized languages, or plain
    HTML-escaped text when [lang] is [None] or unrecognized. *)
val highlight : lang:string option -> string -> string
