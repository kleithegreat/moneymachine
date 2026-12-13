open Core

let with_temp_repo f =
  let base =
    Filename.concat
      Filename.temp_dir_name
      (sprintf
         "mmwiki-test-%d-%f"
         (Core_unix.getpid () |> Pid.to_int)
         (Core_unix.gettimeofday ()))
  in
  Core_unix.mkdir_p (Filename.concat base "wiki/adrs");
  Core_unix.mkdir_p (Filename.concat base "data");
  Out_channel.write_all
    (Filename.concat base "wiki/index.md")
    ~data:"# Knowledge Hub\n\nWelcome to the causal data fabric.\n";
  Out_channel.write_all
    (Filename.concat base "wiki/adrs/0001-pivot.md")
    ~data:"# ADR-0001\n\nRetractions never resurrect earlier revisions.\n";
  Out_channel.write_all (Filename.concat base ".keys.env") ~data:"SECRET=1\n";
  Out_channel.write_all (Filename.concat base "data/secret.md") ~data:"# Hidden\n";
  Exn.protect
    ~f:(fun () -> f base)
    ~finally:(fun () ->
      ignore
        (Core_unix.system (sprintf "rm -rf %s" (Filename.quote base))
         : Core_unix.Exit_or_signal.t))
;;

let body_string (resp : Tiny_httpd.Response.t) =
  match resp.body with
  | `String s -> s
  | `Stream _ | `Writer _ | `Void -> "<non-string>"
;;

let%expect_test "sanitize_rel_path blocks traversal, dotfiles, tokens, data, and _build" =
  let cases =
    [ "wiki/index.md"
    ; "../etc/passwd"
    ; "/etc/passwd"
    ; ".git/config"
    ; ".keys.env"
    ; ".CLAUDE_CODE_OAUTH_TOKEN_TAMU"
    ; "data/secret.md"
    ; "wiki/server/_build/default"
    ; "subprojects/confirmation-wall/kernel2/target/foo"
    ]
  in
  List.iter cases ~f:(fun p ->
    printf "%s => %b\n" p (Result.is_ok (Mmwiki.Catalog.sanitize_rel_path p)));
  [%expect
    {|
    wiki/index.md => true
    ../etc/passwd => false
    /etc/passwd => false
    .git/config => false
    .keys.env => false
    .CLAUDE_CODE_OAUTH_TOKEN_TAMU => false
    data/secret.md => false
    wiki/server/_build/default => false
    subprojects/confirmation-wall/kernel2/target/foo => false
    |}]
;;

let%expect_test "discover_docs, search, and server dispatch endpoints" =
  with_temp_repo (fun root ->
    let docs = Mmwiki.Catalog.discover_docs ~root in
    printf
      "docs=%d paths=%s\n"
      (List.length docs)
      (List.map docs ~f:(fun d -> d.path) |> String.concat ~sep:",");
    let hits = Mmwiki.Catalog.search ~root ~query:"retractions" in
    printf
      "hits=%d first=%s\n"
      (List.length hits)
      (match hits with
       | h :: _ -> h.path
       | [] -> "none");
    let r_root = Mmwiki.Server.dispatch ~root ~meth:`GET ~path_components:[] ~query:[] in
    let r_health =
      Mmwiki.Server.dispatch ~root ~meth:`GET ~path_components:[ "healthz" ] ~query:[]
    in
    let r_view =
      Mmwiki.Server.dispatch
        ~root
        ~meth:`GET
        ~path_components:[ "view"; "wiki"; "index.md" ]
        ~query:[]
    in
    let r_api_search =
      Mmwiki.Server.dispatch
        ~root
        ~meth:`GET
        ~path_components:[ "api"; "search" ]
        ~query:[ "q", "causal" ]
    in
    let r_blocked_dot =
      Mmwiki.Server.dispatch
        ~root
        ~meth:`GET
        ~path_components:[ "raw"; ".keys.env" ]
        ~query:[]
    in
    let r_blocked_data =
      Mmwiki.Server.dispatch
        ~root
        ~meth:`GET
        ~path_components:[ "view"; "data"; "secret.md" ]
        ~query:[]
    in
    let search_json = Yojson.Safe.from_string (body_string r_api_search) in
    let search_count = Yojson.Safe.Util.(member "count" search_json |> to_int) in
    printf
      "codes=(%d,%d,%d,%d,%d,%d) has_heading=%b search_count=%d\n"
      r_root.code
      r_health.code
      r_view.code
      r_api_search.code
      r_blocked_dot.code
      r_blocked_data.code
      (String.is_substring (body_string r_view) ~substring:"Knowledge Hub")
      search_count);
  [%expect
    {|
    docs=2 paths=wiki/index.md,wiki/adrs/0001-pivot.md
    hits=1 first=wiki/adrs/0001-pivot.md
    codes=(302,200,200,200,403,403) has_heading=true search_count=1
    |}]
;;

let%expect_test "wiki layout categories, directory index redirects, and file classes" =
  with_temp_repo (fun root ->
    let write rel data =
      let abs = Filename.concat root rel in
      Core_unix.mkdir_p (Filename.dirname abs);
      Out_channel.write_all abs ~data
    in
    List.iter
      ~f:(fun (rel, data) -> write rel data)
      [ "AGENTS.md", "# Agents\n"
      ; "wiki/progress.md", "# Progress\n"
      ; "wiki/cluster.md", "# Cluster\n"
      ; "wiki/research/index.md", "# Research\n"
      ; "wiki/research/agent-selection/index.md", "# Agent Selection\n"
      ; "wiki/research/library/old.md", "# Old\n"
      ; "wiki/research/library/old/media/image1.png", "png"
      ; "wiki/other.png", "not a library asset"
      ; "wiki/systems/recorders.md", "# Recorders\n"
      ; "subprojects/agent-selection/whitepaper.pdf", "%PDF-1.4\n"
      ];
    List.iter (Mmwiki.Catalog.discover_docs ~root) ~f:(fun d ->
      printf "%s: %s\n" d.category d.path);
    let get parts =
      Mmwiki.Server.dispatch ~root ~meth:`GET ~path_components:parts ~query:[]
    in
    List.iter
      [ [ "view"; "wiki"; "research"; "" ]
      ; [ "view"; "wiki"; "research"; "agent-selection" ]
      ; [ "view"; "subprojects"; "agent-selection"; "whitepaper.pdf" ]
      ; [ "view"; "wiki"; "research"; "library"; "old"; "media"; "image1.png" ]
      ; [ "raw"; "wiki"; "research"; "library"; "old"; "media"; "image1.png" ]
      ; [ "view"; "wiki"; "other.png" ]
      ]
      ~f:(fun parts ->
        let r = get parts in
        printf
          "%s => %d %s\n"
          (String.concat ~sep:"/" parts)
          r.code
          (Option.value (Tiny_httpd.Headers.get "location" r.headers) ~default:"-")));
  [%expect
    {|
    Wiki: wiki/index.md
    Wiki: wiki/progress.md
    Quirks & Ops: wiki/cluster.md
    Research: wiki/research/index.md
    Research: wiki/research/agent-selection/index.md
    Systems: wiki/systems/recorders.md
    ADRs: wiki/adrs/0001-pivot.md
    Governance: AGENTS.md
    Research Library: wiki/research/library/old.md
    view/wiki/research/ => 302 /view/wiki/research/index.md
    view/wiki/research/agent-selection => 302 /view/wiki/research/agent-selection/index.md
    view/subprojects/agent-selection/whitepaper.pdf => 200 -
    view/wiki/research/library/old/media/image1.png => 200 -
    raw/wiki/research/library/old/media/image1.png => 200 -
    view/wiki/other.png => 403 -
    |}]
;;

let synthetic_docs =
  let doc path : Mmwiki.Catalog.doc_entry =
    { path; title = path; category = ""; size_bytes = 0 }
  in
  List.map
    ~f:doc
    ([ "wiki/index.md"
     ; "wiki/progress.md"
     ; "wiki/coordinator.md"
     ; "wiki/glossary.md"
     ; "wiki/operations.md"
     ; "wiki/quirks.md"
     ; "wiki/research/index.md"
     ; "wiki/research/agenda.md"
     ; "wiki/research/sources.md"
     ; "wiki/research/funding/index.md"
     ; "wiki/research/funding/fields.md"
     ; "wiki/research/weather/index.md"
     ; "wiki/systems/ledger.md"
     ; "wiki/adrs/0001-pivot.md"
     ; "AGENTS.md"
     ; "audit/decisions.md"
     ]
     @ List.init 20 ~f:(fun i -> sprintf "audit/context/2026-12-%02d-note.md" (i + 1))
     @ [ "subprojects/papers/README.md" ])
;;

let rec print_nav_item depth (item : Mmwiki.Nav.item) =
  let target =
    match item.target with
    | Mmwiki.Nav.Page _ -> ""
    | Mmwiki.Nav.Folder dir ->
      sprintf " -> /browse/%s (%d)" dir (Option.value item.count ~default:0)
  in
  printf
    "%s%s %s%s\n"
    (String.make (2 * depth) ' ')
    (if item.current then "*" else "-")
    item.label
    target;
  List.iter item.children ~f:(print_nav_item (depth + 1))
;;

let print_nav ?(only = Fn.const true) here =
  List.iter
    (Mmwiki.Nav.build ~docs:synthetic_docs ~here:(Some here))
    ~f:(fun (s : Mmwiki.Nav.section) ->
      if only s.heading
      then (
        printf
          "%s%s\n"
          s.heading
          (match s.collapsible, s.expanded with
           | false, _ -> ""
           | true, true -> " [open]"
           | true, false -> " [closed]");
        List.iter s.items ~f:(print_nav_item 1)))
;;

let%expect_test "sidebar leads with daily pages and keeps the audit archive last" =
  print_nav (Mmwiki.Nav.Page "audit/context/2026-12-05-note.md");
  [%expect
    {|
    Start
      - Home
      - Current progress
      - Coordinator handoff
      - Research plan
      - Shared instructions
    Research projects
      - wiki/research/funding/index.md
      - wiki/research/weather/index.md
    Research notes [closed]
      - Research index
      - Source gaps
    Operations [open]
      - Commands
      - Known pitfalls
    Systems [closed]
      - wiki/systems/ledger.md
    Decisions [closed]
      - Decision log
      - wiki/adrs/0001-pivot.md
    More wiki [closed]
      - wiki/glossary.md
    Subprojects [closed]
      - papers -> /browse/subprojects/papers (1)
    Browse
      - All documents -> /browse/ (37)
      - Audit archive -> /browse/audit (21)
        * audit/context/2026-12-05-note.md
    |}];
  print_nav
    ~only:(String.equal "Research projects")
    (Mmwiki.Nav.Page "wiki/research/funding/fields.md");
  print_nav
    ~only:(String.equal "Research notes")
    (Mmwiki.Nav.Page "wiki/research/sources.md");
  print_nav ~only:(String.equal "Browse") (Mmwiki.Nav.Folder "audit/context");
  [%expect
    {|
    Research projects
      - wiki/research/funding/index.md
        * wiki/research/funding/fields.md
      - wiki/research/weather/index.md
    Research notes [open]
      - Research index
      * Source gaps
    Browse
      - All documents -> /browse/ (37)
      * Audit archive -> /browse/audit (21)
    |}]
;;

let%expect_test "browse listings order folders and dated pages" =
  List.iter [ ""; "audit"; "audit/context"; "wiki/research" ] ~f:(fun dir ->
    let l = Mmwiki.Nav.listing ~docs:synthetic_docs ~dir in
    printf
      "%s: %d docs; folders=%s; pages=%s\n"
      (if String.is_empty dir then "/" else dir)
      l.doc_count
      (List.map l.folders ~f:(fun (name, n) -> sprintf "%s:%d" name n)
       |> String.concat ~sep:",")
      (List.take l.pages 3
       |> List.map ~f:(fun (d : Mmwiki.Catalog.doc_entry) -> Filename.basename d.path)
       |> String.concat ~sep:","));
  [%expect
    {|
    /: 37 docs; folders=wiki:14,subprojects:1,audit:21; pages=AGENTS.md
    audit: 21 docs; folders=context:20; pages=decisions.md
    audit/context: 20 docs; folders=; pages=2026-12-20-note.md,2026-12-19-note.md,2026-12-18-note.md
    wiki/research: 6 docs; folders=funding:2,weather:1; pages=index.md,agenda.md,sources.md
    |}]
;;

let%expect_test "browse route, breadcrumbs and scoped search" =
  with_temp_repo (fun root ->
    let write rel data =
      let abs = Filename.concat root rel in
      Core_unix.mkdir_p (Filename.dirname abs);
      Out_channel.write_all abs ~data
    in
    write "audit/context/2026-12-01-a.md" "# Alpha note\n\nfunding clock\n";
    write "wiki/research/funding/index.md" "# Funding\n\nfunding clock\n";
    let get ?(query = []) parts =
      Mmwiki.Server.dispatch ~root ~meth:`GET ~path_components:parts ~query
    in
    let has resp substring = String.is_substring (body_string resp) ~substring in
    let home = get [ "view"; "wiki"; "index.md" ] in
    let note = get [ "view"; "audit"; "context"; "2026-12-01-a.md" ] in
    let listing = get [ "browse"; "audit"; "context" ] in
    let count query =
      Yojson.Safe.from_string (body_string (get ~query [ "api"; "search" ]))
      |> Yojson.Safe.Util.member "count"
      |> Yojson.Safe.Util.to_int
    in
    printf
      "home: archive link=%b audit links=%b\n"
      (has home "href=\"/browse/audit\"")
      (has home "/view/audit/");
    printf
      "note: crumb=%b current=%b\n"
      (has note "href=\"/browse/audit/context\"")
      (has note "aria-current=\"page\" href=\"/view/audit/context/2026-12-01-a.md\"");
    printf
      "codes: browse=%d listing=%d listed=%b missing=%d data=%d scoped_search=%d\n"
      (get [ "browse" ]).code
      listing.code
      (has listing "href=\"/view/audit/context/2026-12-01-a.md\"")
      (get [ "browse"; "audit"; "missing" ]).code
      (get [ "browse"; "data" ]).code
      (get ~query:[ "q", "funding"; "in", "audit" ] [ "search" ]).code;
    printf
      "search: all=%d audit=%d slashed=%d\n"
      (count [ "q", "funding" ])
      (count [ "q", "funding"; "in", "audit" ])
      (count [ "q", "funding"; "in", "/audit/" ]));
  [%expect
    {|
    home: archive link=true audit links=false
    note: crumb=true current=true
    codes: browse=200 listing=200 listed=true missing=404 data=403 scoped_search=200
    search: all=2 audit=1 slashed=1
    |}]
;;

let%expect_test "catalog instructions alias links to the canonical page only" =
  with_temp_repo (fun root ->
    Out_channel.write_all (Filename.concat root "AGENTS.md") ~data:"# Instructions\n";
    Core_unix.symlink ~target:"AGENTS.md" ~link_name:(Filename.concat root "CLAUDE.md");
    Core_unix.symlink ~target:"AGENTS.md" ~link_name:(Filename.concat root "other.md");
    List.iter
      [ "view", "CLAUDE.md"; "raw", "CLAUDE.md"; "view", "other.md" ]
      ~f:(fun (route, name) ->
        let r =
          Mmwiki.Server.dispatch
            ~root
            ~meth:`GET
            ~path_components:[ route; name ]
            ~query:[]
        in
        printf
          "%d %s\n"
          r.code
          (Option.value (Tiny_httpd.Headers.get "location" r.headers) ~default:"-")));
  [%expect
    {|
    302 /view/AGENTS.md
    302 /raw/AGENTS.md
    404 -
    |}]
;;
