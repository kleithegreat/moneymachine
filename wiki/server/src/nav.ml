open Core

type target =
  | Page of string
  | Folder of string

type item =
  { target : target
  ; label : string
  ; tooltip : string
  ; count : int option
  ; current : bool
  ; children : item list
  }

type section =
  { heading : string
  ; items : item list
  ; total : int
  ; collapsible : bool
  ; expanded : bool
  }

type listing =
  { folders : (string * int) list
  ; pages : Catalog.doc_entry list
  ; doc_count : int
  }

let inline_limit = 12

(* Curated pages in reading order; each appears only in its curated section,
   with its full document title kept in the tooltip. *)
let start_pages =
  [ "wiki/index.md", "Home"
  ; "wiki/progress.md", "Current progress"
  ; "wiki/research/index.md", "Research index"
  ; "wiki/research/agenda.md", "Research plan"
  ; "wiki/systems/index.md", "System contracts"
  ; "wiki/operations.md", "Operations & commands"
  ; "AGENTS.md", "Shared instructions"
  ]
;;

let operation_pages =
  [ "wiki/coordinator.md", "Coordinator notes"
  ; "wiki/research/experiments.md", "Experiments"
  ; "wiki/quirks.md", "Known pitfalls"
  ; "wiki/cluster.md", "Cluster"
  ]
;;

let research_pages =
  [ "wiki/research/papers.md", "Papers & proposals"
  ; "wiki/research/findings.md", "Findings"
  ]
;;

let decision_pages =
  [ "wiki/adrs/index.md", "ADR index"
  ; "audit/decisions.md", "Decision log"
  ; "audit/criteria.md", "Criteria"
  ; "audit/README.md", "Audit layout"
  ]
;;

let curated_pages = start_pages @ operation_pages @ research_pages @ decision_pages

let labels =
  curated_pages
  @ [ "wiki/architecture.md", "Architecture"
    ; "wiki/research/confirmation-wall/index.md", "Confirmation Wall"
    ; "wiki/research/sources.md", "Source gaps"
    ]
;;

let is_under ~dir path = String.is_prefix path ~prefix:(dir ^ "/")
let segments path = String.split path ~on:'/'

let project_of path =
  match segments path with
  | "wiki" :: "research" :: name :: _ :: _ when not (String.equal name "library") ->
    Some name
  | _ -> None
;;

let subproject_of path =
  match segments path with
  | "subprojects" :: name :: _ :: _ -> Some name
  | _ -> None
;;

let is_research_note path =
  match segments path with
  | [ "wiki"; "research"; _ ] -> true
  | _ -> false
;;

let is_systems path =
  String.equal path "wiki/architecture.md" || is_under ~dir:"wiki/systems" path
;;

let is_adr path = is_under ~dir:"wiki/adrs" path
let is_library path = is_under ~dir:"wiki/research/library" path

let page_is_current here path =
  match here with
  | Some (Page p) -> String.equal p path
  | Some (Folder _) | None -> false
;;

(* A browse folder stays highlighted while the reader is anywhere below it. *)
let folder_is_current here dir =
  match here with
  | Some (Folder d) ->
    String.equal d dir || ((not (String.is_empty dir)) && is_under ~dir d)
  | Some (Page _) | None -> false
;;

let page_item ?(children = []) here (d : Catalog.doc_entry) =
  let label =
    match project_of d.path, Filename.basename d.path with
    | Some _, "proposal.md" -> "Proposal"
    | Some _, "feasibility.md" -> "Feasibility"
    | _ ->
      List.Assoc.find labels d.path ~equal:String.equal |> Option.value ~default:d.title
  in
  let tooltip =
    if String.equal label d.title then d.path else sprintf "%s · %s" d.title d.path
  in
  { target = Page d.path
  ; label
  ; tooltip
  ; count = None
  ; current = page_is_current here d.path
  ; children
  }
;;

let folder_item ?(children = []) here ~dir ~label ~count =
  { target = Folder dir
  ; label
  ; tooltip = (if String.is_empty dir then "Browse all documents" else dir ^ "/")
  ; count = Some count
  ; current = folder_is_current here dir
  ; children
  }
;;

let current_pages here docs =
  List.filter docs ~f:(fun (d : Catalog.doc_entry) -> page_is_current here d.path)
  |> List.map ~f:(page_item here)
;;

(* Short groups are listed; long ones become one browse link that still shows
   the current page beneath it. *)
let bounded here ~dir ~label docs =
  if List.length docs <= inline_limit
  then List.map docs ~f:(page_item here)
  else
    [ folder_item
        here
        ~dir
        ~label
        ~count:(List.length docs)
        ~children:(current_pages here docs)
    ]
;;

let group_by docs ~key =
  List.filter_map docs ~f:(fun (d : Catalog.doc_entry) -> key d.path)
  |> List.dedup_and_sort ~compare:String.compare
  |> List.map ~f:(fun k ->
    ( k
    , List.filter docs ~f:(fun (d : Catalog.doc_entry) ->
        Option.equal String.equal (key d.path) (Some k)) ))
;;

(* A project lists its index; its other pages unfold while the reader is in it. *)
let project_item here name docs =
  let dir = "wiki/research/" ^ name in
  let index, others =
    List.partition_tf docs ~f:(fun (d : Catalog.doc_entry) ->
      String.equal d.path (dir ^ "/index.md"))
  in
  let inside =
    List.exists docs ~f:(fun (d : Catalog.doc_entry) -> page_is_current here d.path)
    || folder_is_current here dir
  in
  let children =
    if inside then bounded here ~dir ~label:"All project pages" others else []
  in
  match index with
  | d :: _ -> page_item here d ~children
  | [] -> folder_item here ~dir ~label:name ~count:(List.length docs) ~children
;;

let rec has_current item = item.current || List.exists item.children ~f:has_current

let section ?(collapsible = true) ?(expanded = false) heading ~total items =
  { heading
  ; items
  ; total
  ; collapsible
  ; expanded = (not collapsible) || expanded || List.exists items ~f:has_current
  }
;;

let build ~docs ~here =
  let find path =
    List.find docs ~f:(fun (d : Catalog.doc_entry) -> String.equal d.path path)
  in
  let curated pages = List.filter_map pages ~f:(fun (path, _) -> find path) in
  let reserved = String.Set.of_list (List.map curated_pages ~f:fst) in
  let rest =
    List.filter docs ~f:(fun (d : Catalog.doc_entry) -> not (Set.mem reserved d.path))
  in
  let only f = List.filter rest ~f:(fun (d : Catalog.doc_entry) -> f d.path) in
  let claimed path =
    Option.is_some (project_of path)
    || is_research_note path
    || is_systems path
    || is_adr path
    || is_library path
  in
  let in_audit = is_under ~dir:"audit" in
  let in_archive = is_under ~dir:"audit/archive" in
  let start = curated start_pages in
  let operations = curated operation_pages in
  let architecture, systems =
    List.partition_tf (only is_systems) ~f:(fun d ->
      String.equal d.path "wiki/architecture.md")
  in
  let projects = group_by rest ~key:project_of in
  let project_items =
    List.map projects ~f:(fun (name, ds) -> project_item here name ds)
  in
  let studies, core =
    List.partition_tf project_items ~f:(fun item ->
      String.is_substring item.label ~substring:" · ")
  in
  let research = curated research_pages in
  let notes = only is_research_note in
  let decisions = curated decision_pages in
  let adrs = only is_adr in
  let more_wiki = only (fun p -> is_under ~dir:"wiki" p && not (claimed p)) in
  let library = only is_library in
  let subprojects = group_by rest ~key:subproject_of in
  let repo =
    only (fun p ->
      (not (is_under ~dir:"wiki" p || Option.is_some (subproject_of p) || in_audit p))
      && ((not (String.equal p "CLAUDE.md")) || page_is_current here p))
  in
  let audit_all = List.filter docs ~f:(fun (d : Catalog.doc_entry) -> in_audit d.path) in
  let archive, ledger =
    List.partition_tf audit_all ~f:(fun (d : Catalog.doc_entry) -> in_archive d.path)
  in
  let rest_in f = only (fun p -> in_audit p && Bool.equal (in_archive p) f) in
  let grouped_total groups =
    List.sum (module Int) groups ~f:(fun (_, ds) -> List.length ds)
  in
  (* The live ledger and its archive (wiki/adrs/0010-*.md) are separate links;
     inside the archive only the archive link is current. *)
  let audit_link ~dir ~label ~archived group =
    if List.is_empty group
    then []
    else (
      let item =
        folder_item
          here
          ~dir
          ~label
          ~count:(List.length group)
          ~children:(current_pages here (rest_in archived))
      in
      [ { item with
          current =
            item.current && (archived || not (folder_is_current here "audit/archive"))
        }
      ])
  in
  let browse =
    folder_item here ~dir:"" ~label:"All documents" ~count:(List.length docs)
    :: (audit_link ~dir:"audit" ~label:"Audit ledger" ~archived:false ledger
        @ audit_link ~dir:"audit/archive" ~label:"Audit archive" ~archived:true archive)
  in
  [ section
      ~collapsible:false
      "Start"
      ~total:(List.length start)
      (List.map start ~f:(page_item here))
  ; section
      ~expanded:true
      "Operations"
      ~total:(List.length operations)
      (List.map operations ~f:(page_item here))
  ; section
      "Systems"
      ~total:(List.length architecture + List.length systems)
      (List.map architecture ~f:(page_item here)
       @ bounded here ~dir:"wiki/systems" ~label:"All system pages" systems)
  ; section
      "Research projects"
      ~total:(grouped_total projects)
      (core @ List.sort studies ~compare:(fun a b -> String.compare a.label b.label))
  ; section
      "Research notes"
      ~total:(List.length research + List.length notes)
      (List.map research ~f:(page_item here)
       @ bounded here ~dir:"wiki/research" ~label:"All research notes" notes)
  ; section
      "Decisions"
      ~total:(List.length decisions + List.length adrs)
      (List.map decisions ~f:(page_item here)
       @ bounded here ~dir:"wiki/adrs" ~label:"All ADRs" adrs)
  ; section
      "More wiki"
      ~total:(List.length more_wiki)
      (bounded here ~dir:"wiki" ~label:"All wiki pages" more_wiki)
  ; section
      "Research library"
      ~total:(List.length library)
      (bounded here ~dir:"wiki/research/library" ~label:"Browse library" library)
  ; section
      "Subprojects"
      ~total:(grouped_total subprojects)
      (List.map subprojects ~f:(fun (name, ds) ->
         folder_item
           here
           ~dir:("subprojects/" ^ name)
           ~label:name
           ~count:(List.length ds)
           ~children:(current_pages here ds)))
  ; section
      "Repository"
      ~total:(List.length repo)
      (bounded here ~dir:"" ~label:"Browse repository" repo)
  ; section ~collapsible:false "Browse" ~total:(List.length docs) browse
  ]
  |> List.filter ~f:(fun s -> not (List.is_empty s.items))
;;

let month_of name =
  let digit i = Char.is_digit name.[i] in
  if
    String.length name >= 7
    && digit 0
    && digit 1
    && digit 2
    && digit 3
    && Char.equal name.[4] '-'
    && digit 5
    && digit 6
  then Some (String.prefix name 7)
  else None
;;

let name_rank ~top ~dir name =
  if String.equal name "index.md" || String.equal name "README.md"
  then 0
  else if top && String.equal name "wiki"
  then 1
  else if top && String.equal name "subprojects"
  then 2
  else if
    (top && String.equal name "audit")
    || (String.equal dir "audit" && String.equal name "archive")
  then 5
  else if Option.is_some (month_of name)
  then 4
  else 3
;;

let compare_names ~top ~dir a b =
  match Int.compare (name_rank ~top ~dir a) (name_rank ~top ~dir b) with
  | 0 -> if Option.is_some (month_of a) then String.compare b a else String.compare a b
  | c -> c
;;

let listing ~docs ~dir =
  let top = String.is_empty dir in
  let prefix = if top then "" else dir ^ "/" in
  let inside =
    List.filter_map docs ~f:(fun (d : Catalog.doc_entry) ->
      Option.map (String.chop_prefix d.path ~prefix) ~f:(fun rest -> rest, d))
  in
  let folders =
    List.filter_map inside ~f:(fun (rest, _) ->
      Option.map (String.lsplit2 rest ~on:'/') ~f:fst)
    |> List.sort_and_group ~compare:String.compare
    |> List.filter_map ~f:(function
      | name :: _ as group -> Some (name, List.length group)
      | [] -> None)
    |> List.sort ~compare:(fun (a, _) (b, _) -> compare_names ~top ~dir a b)
  in
  let pages =
    List.filter_map inside ~f:(fun (rest, d) ->
      if String.mem rest '/' then None else Some d)
    |> List.sort ~compare:(fun (a : Catalog.doc_entry) (b : Catalog.doc_entry) ->
      compare_names ~top ~dir (Filename.basename a.path) (Filename.basename b.path))
  in
  { folders; pages; doc_count = List.length inside }
;;
