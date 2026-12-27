(** Static HTML export of the wiki for a plain file host such as GitHub Pages.

    Every catalog document outside [excluded] becomes [<path>.html] beside its
    repository path, rendered with the same chrome as [mmwiki serve]. Links are
    rewritten to relative site paths; anything not on the site (source files,
    excluded directories) links to the repository on GitHub instead. Search runs
    in the browser over [search-index.json]. See wiki/operations.md. *)

type config =
  { root : string (** repository root to read *)
  ; out : string (** output directory; must be absent or empty *)
  ; repo_url : string (** e.g. [https://github.com/owner/repo], no trailing slash *)
  ; branch : string (** branch named in GitHub blob and tree links *)
  ; base_path : string (** URL path the site is served under, e.g. [/repo/] *)
  ; excluded : string list (** repository paths kept off the site, e.g. [audit] *)
  }

type summary =
  { pages : int (** documents rendered *)
  ; browse_pages : int
  ; assets : int (** linked images and PDFs copied beside their pages *)
  ; missing : (string * string) list
    (** (page, target) links to files that do not exist *)
  }

val export : config -> summary

(** Site path of a document: [wiki/a.md] is served as [wiki/a.html]. *)
val site_of_doc : string -> string

(** Relative URL from the site file [from] to the site file [target]. *)
val relative_href : from:string -> target:string -> string

(** Rewrites every [href], [src] and [action] attribute of one rendered page.
    [page] is the page's site path and [page_dir] the repository directory its
    relative markdown links resolve against. [docs] are the exported documents. *)
val rewrite_page
  :  config
  -> docs:Catalog.doc_entry list
  -> page:string
  -> page_dir:string
  -> string
  -> string
