(** Offline HTML and Markdown page rendering for [mmwiki]. *)

val html_escape : string -> string
val url_encode_path : string -> string
val render_markdown_html : string -> string

val render_doc_page
  :  docs:Catalog.doc_entry list
  -> rel_path:string
  -> title:string
  -> markdown:string
  -> string

val render_text_page
  :  docs:Catalog.doc_entry list
  -> rel_path:string
  -> content:string
  -> string

val render_dir_page
  :  docs:Catalog.doc_entry list
  -> rel_dir:string
  -> entries:string list
  -> string

(** One directory level of the catalog under [/browse/<dir>]; [month] narrows
    a large dated directory to one [YYYY-MM] group. *)
val render_browse_page
  :  docs:Catalog.doc_entry list
  -> dir:string
  -> month:string option
  -> string

(** [within] is the directory the search was restricted to, or [""]. *)
val render_search_page
  :  docs:Catalog.doc_entry list
  -> query:string
  -> within:string
  -> hits:Catalog.search_hit list
  -> string

val render_error_page
  :  docs:Catalog.doc_entry list
  -> code:int
  -> message:string
  -> string
