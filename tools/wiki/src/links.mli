(** Relative-link checking for repository markdown.

    A link resolves when its path, taken relative to the linking document,
    names a file or directory inside [root] (a trailing [/] requires a
    directory) and its fragment, if any, names an anchor of the target:

    - in a markdown target, an [id] that {!Render.render_markdown_html} emits,
      so fragments are judged by the pages [mmwiki] actually serves;
    - in any target, a GitHub line anchor [#L<n>] or [#L<n>-L<m>] within the
      file's line count;
    - other fragments on non-markdown targets (for example [#page=3] on a PDF)
      are not checked.

    URLs with a scheme other than [file:] are external and skipped. [file:]
    URLs, absolute paths and paths that climb out of [root] are broken because
    they cannot resolve in another checkout. *)

type broken =
  { source : string (** linking document, relative to the root *)
  ; line : int (** 1-based line of the link in [source] *)
  ; dest : string (** destination as written *)
  ; reason : string
  }
[@@deriving sexp_of, equal]

type report =
  { docs : int (** markdown documents scanned *)
  ; links : int (** repository-relative links checked *)
  ; broken : broken list (** in document order *)
  }
[@@deriving sexp_of]

(** Link and image destinations in a markdown document with their 1-based
    lines, in document order. Reference links contribute their resolved
    definition. *)
val destinations : string -> (int * string) list

(** Fragment identifiers that the rendered page of a markdown document
    defines. *)
val anchors : string -> string list

(** [check ~root ~scopes] checks every catalogued markdown document whose path
    equals or lies under one of [scopes] (repository-relative files or
    directories). *)
val check : root:string -> scopes:string list -> report

(** One [path:line: dest (reason)] line. *)
val to_string_broken : broken -> string
