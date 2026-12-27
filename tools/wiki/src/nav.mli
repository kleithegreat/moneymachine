(** Sidebar structure and directory listings derived from the document catalog.

    The sidebar foregrounds daily entry points and research projects, folds
    secondary material and never lists the audit ledger or its archive inline: large groups
    become a single link to [/browse/<dir>], which pages one directory level at
    a time. The current page always stays visible inside its group. *)

type target =
  | Page of string (** a document path, served under [/view/] *)
  | Folder of string (** a directory prefix, served under [/browse/]; [""] is the root *)

type item =
  { target : target
  ; label : string
  ; tooltip : string
  ; count : int option (** documents behind a folder link *)
  ; current : bool
  ; children : item list
  }

type section =
  { heading : string
  ; items : item list
  ; total : int (** documents represented by the section *)
  ; collapsible : bool
  ; expanded : bool
  }

(** Groups with more documents than this collapse to one browse link. *)
val inline_limit : int

(** Sidebar sections in display order; empty sections are omitted. [here] marks
    the page or browse folder being shown. *)
val build : docs:Catalog.doc_entry list -> here:target option -> section list

type listing =
  { folders : (string * int) list (** immediate subdirectories with document counts *)
  ; pages : Catalog.doc_entry list (** documents directly inside the directory *)
  ; doc_count : int (** all documents at any depth below the directory *)
  }

(** One directory level of the catalog. Index pages come first, dated names
    ([YYYY-MM...]) last and newest first; at the root, [wiki] leads and [audit]
    trails, and inside [audit] its [archive] trails. *)
val listing : docs:Catalog.doc_entry list -> dir:string -> listing

(** [Some "YYYY-MM"] when a file or directory name starts with a date. *)
val month_of : string -> string option
