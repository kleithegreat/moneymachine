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
    ; "tools/wiki/_build/default"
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
    tools/wiki/_build/default => false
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
      ; "audit/decisions.md", "# Decisions\n"
      ; "audit/archive/stage0/exit.md", "# Stage 0 exit\n"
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
    Audit: audit/decisions.md
    Audit archive: audit/archive/stage0/exit.md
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
     ; "wiki/research/papers.md"
     ; "wiki/research/findings.md"
     ; "wiki/research/sources.md"
     ; "wiki/research/funding/index.md"
     ; "wiki/research/funding/fields.md"
     ; "wiki/research/weather/index.md"
     ; "wiki/systems/index.md"
     ; "wiki/systems/ledger.md"
     ; "wiki/adrs/0001-pivot.md"
     ; "AGENTS.md"
     ; "audit/decisions.md"
     ; "audit/README.md"
     ; "audit/archive/stage1/exit.md"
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

let%expect_test
    "sidebar leads with current work and keeps research projects and audit secondary"
  =
  print_nav (Mmwiki.Nav.Page "audit/context/2026-12-05-note.md");
  [%expect
    {|
    Start
      - Home
      - Current progress
      - Research index
      - Research plan
      - System contracts
      - Operations & commands
      - Shared instructions
    Operations [open]
      - Coordinator notes
      - Known pitfalls
    Systems [closed]
      - wiki/systems/ledger.md
    Research projects [closed]
      - wiki/research/funding/index.md
      - wiki/research/weather/index.md
    Research notes [closed]
      - Papers & proposals
      - Findings
      - Source gaps
    Decisions [closed]
      - Decision log
      - Audit layout
      - wiki/adrs/0001-pivot.md
    More wiki [closed]
      - wiki/glossary.md
    Subprojects [closed]
      - papers -> /browse/subprojects/papers (1)
    Browse
      - All documents -> /browse/ (42)
      - Audit ledger -> /browse/audit (22)
        * audit/context/2026-12-05-note.md
      - Audit archive -> /browse/audit/archive (1)
    |}];
  print_nav ~only:(String.equal "Start") (Mmwiki.Nav.Page "wiki/systems/index.md");
  print_nav ~only:(String.equal "Operations") (Mmwiki.Nav.Page "wiki/coordinator.md");
  print_nav
    ~only:(String.equal "Research projects")
    (Mmwiki.Nav.Page "wiki/research/funding/fields.md");
  print_nav
    ~only:(String.equal "Research notes")
    (Mmwiki.Nav.Page "wiki/research/papers.md");
  print_nav
    ~only:(String.equal "Research notes")
    (Mmwiki.Nav.Page "wiki/research/sources.md");
  print_nav ~only:(String.equal "Browse") (Mmwiki.Nav.Folder "audit/context");
  print_nav ~only:(String.equal "Browse") (Mmwiki.Nav.Folder "audit/archive/stage1");
  [%expect
    {|
    Start
      - Home
      - Current progress
      - Research index
      - Research plan
      * System contracts
      - Operations & commands
      - Shared instructions
    Operations [open]
      * Coordinator notes
      - Known pitfalls
    Research projects [open]
      - wiki/research/funding/index.md
        * wiki/research/funding/fields.md
      - wiki/research/weather/index.md
    Research notes [open]
      * Papers & proposals
      - Findings
      - Source gaps
    Research notes [open]
      - Papers & proposals
      - Findings
      * Source gaps
    Browse
      - All documents -> /browse/ (42)
      * Audit ledger -> /browse/audit (22)
      - Audit archive -> /browse/audit/archive (1)
    Browse
      - All documents -> /browse/ (42)
      - Audit ledger -> /browse/audit (22)
      * Audit archive -> /browse/audit/archive (1)
    |}]
;;

let%expect_test
    "sidebar pages are unique and every document highlights once in an open section"
  =
  let rec collect_pages (item : Mmwiki.Nav.item) =
    let self =
      match item.target with
      | Mmwiki.Nav.Page p -> [ p ]
      | Mmwiki.Nav.Folder _ -> []
    in
    self @ List.concat_map item.children ~f:collect_pages
  in
  let rec current_targets (item : Mmwiki.Nav.item) =
    let self = if item.current then [ item.target ] else [] in
    self @ List.concat_map item.children ~f:current_targets
  in
  let sections = Mmwiki.Nav.build ~docs:synthetic_docs ~here:None in
  let page_paths =
    List.concat_map sections ~f:(fun s -> List.concat_map s.items ~f:collect_pages)
  in
  let dupes =
    List.length page_paths
    - List.length (List.dedup_and_sort page_paths ~compare:String.compare)
  in
  printf
    "sections=%s\n"
    (List.map sections ~f:(fun s -> s.heading) |> String.concat ~sep:",");
  printf "page_links=%d dupes=%d\n" (List.length page_paths) dupes;
  let all_ok =
    List.for_all synthetic_docs ~f:(fun (d : Mmwiki.Catalog.doc_entry) ->
      let built =
        Mmwiki.Nav.build ~docs:synthetic_docs ~here:(Some (Mmwiki.Nav.Page d.path))
      in
      let hits =
        List.concat_map built ~f:(fun s ->
          List.concat_map s.items ~f:current_targets
          |> List.map ~f:(fun target -> s.expanded, target))
      in
      match hits with
      | [ (true, Mmwiki.Nav.Page p) ] -> String.equal p d.path
      | _ -> false)
  in
  printf "every_doc_selected_once_in_open_section=%b\n" all_ok;
  [%expect
    {|
    sections=Start,Operations,Systems,Research projects,Research notes,Decisions,More wiki,Subprojects,Browse
    page_links=19 dupes=0
    every_doc_selected_once_in_open_section=true
    |}]
;;

let%expect_test "browse listings order folders and dated pages" =
  List.iter
    [ ""; "audit"; "audit/archive"; "audit/context"; "wiki/research" ]
    ~f:(fun dir ->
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
    /: 42 docs; folders=wiki:17,subprojects:1,audit:23; pages=AGENTS.md
    audit: 23 docs; folders=context:20,archive:1; pages=README.md,decisions.md
    audit/archive: 1 docs; folders=stage1:1; pages=
    audit/context: 20 docs; folders=; pages=2026-12-20-note.md,2026-12-19-note.md,2026-12-18-note.md
    wiki/research: 8 docs; folders=funding:2,weather:1; pages=index.md,agenda.md,findings.md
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

let feasibility_excerpt =
  {|# E · Feasibility: Cross-Venue Predicted Funding Dispersion

| Dimension | Binance USDS-M | OKX Perp Swap | Bybit Linear Perp | Tardis Raw / `derivative_ticker` | Fields to Verify |
|---|---|---|---|---|---|
| **Predicted funding** | Lead: `r` (`@markPrice@1s`) | `fundingRate` current | `fundingRate` in V5 ticker | Lead: `funding_rate` mapped | Confirm upcoming vs next-cycle meaning. |

Assume $N=8\text{h}$ on Binance and Peer; true funding pressure rises identically on both from $+8\text{ bps}$ (`12:00`) to $+16\text{ bps}$ (`12:15`). True 15m dispersion change is **$0.0\text{ bp/h}$**.

*Interval-scaling variant:* if one venue switches $N:8\text{h}\to 4\text{h}$ without scaling its quoted rate (`+8 bps`), naive `rate/N` jumps `+1.0→+2.0 bp/h`.

- Exclude if quote age $\ge 2\text{s}$ (stress: $\ge 1\text{s}$), funding publication age $\ge 120\text{s}$, or require $60\text{s}$ continuous recovery.
|}
;;

let%expect_test "feasibility table wrapper and inline MathML rendering" =
  let html = Mmwiki.Render.render_markdown_html feasibility_excerpt in
  let has substring = String.is_substring html ~substring in
  printf
    "table_wrap=%b raw_paren=%b raw_bracket=%b\n"
    (has {|<div class="table-wrap"><table>|})
    (has {|\(|})
    (has {|\[|});
  List.iter
    [ {|N=8\text{h}|}
    ; {|+16\text{ bps}|}
    ; {|\ge 2\text{s}|}
    ; {|N:8\text{h}\to 4\text{h}|}
    ]
    ~f:(fun tex ->
      let expected = Mmwiki.Mathml.to_mathml ~display:false tex in
      printf "%s => in_html=%b => %s\n" tex (has expected) expected);
  [%expect
    {|
    table_wrap=true raw_paren=false raw_bracket=false
    N=8\text{h} => in_html=true => <math><mi>N</mi><mo>=</mo><mn>8</mn><mtext>h</mtext></math>
    +16\text{ bps} => in_html=true => <math><mo>+</mo><mn>16</mn><mtext> bps</mtext></math>
    \ge 2\text{s} => in_html=true => <math><mo>≥</mo><mn>2</mn><mtext>s</mtext></math>
    N:8\text{h}\to 4\text{h} => in_html=true => <math><mi>N</mi><mo>:</mo><mn>8</mn><mtext>h</mtext><mo>→</mo><mn>4</mn><mtext>h</mtext></math>
    |}]
;;

let%expect_test "MathML covers display math, fences, LaTeX constructs, and XSS escaping" =
  let cases =
    [ "display $$", {|$$\frac{a + b}{c^2}$$|}
    ; ( "fenced math"
      , "```math\n\\sum_{i=1}^{n} x_i^2 + \\sqrt[3]{y} = \\mathbb{E}[\\hat{\\theta}]\n```"
      )
    ; ( "fenced latex"
      , "```latex\n\
         \\mathcal{F}_t = \\left\\{ x \\in \\mathbb{R} \\mid \\alpha \\le x \\le \\Omega \
         \\right\\}\n\
         ```" )
    ; ( "sub_sup_order"
      , {|$a_i^j = a^j_i + \bar{x} + \tilde{\varphi} + \widehat{xy} + \mathbf{v} + \mathrm{d}x$|}
      )
    ; ( "greek_and_ops"
      , {|$\varepsilon \vartheta \varrho \Gamma \forall \exists \land \lor \neg \implies \iff \notin \subseteq \pm \mp \times \cdot \infty \cdots \quad 50\% \_\$$|}
      )
    ; "unknown_macro", {|$\unknownmacro{x} + \customop$|}
    ; "xss_inline", {|$<script>alert(1)</script> + \text{<script>x & "y"</script>}$|}
    ; "xss_block", "```math\n<img src=x onerror=alert(1)>\n```"
    ]
  in
  List.iter cases ~f:(fun (label, md) ->
    let html = Mmwiki.Render.render_markdown_html md in
    let has_raw_script =
      String.is_substring html ~substring:"<script"
      || String.is_substring html ~substring:"<img"
    in
    let has_raw_delim =
      String.is_substring html ~substring:{|\(|}
      || String.is_substring html ~substring:{|\[|}
    in
    printf
      "[%s] safe=%b no_raw_delim=%b\n%s\n"
      label
      (not has_raw_script)
      (not has_raw_delim)
      (String.strip html));
  [%expect
    {|
    [display $$] safe=true no_raw_delim=true
    <p><math display="block"><mfrac><mrow><mi>a</mi><mo>+</mo><mi>b</mi></mrow><msup><mi>c</mi><mn>2</mn></msup></mfrac></math></p>
    [fenced math] safe=true no_raw_delim=true
    <math display="block"><munderover><mo movablelimits="true">∑</mo><mrow><mi>i</mi><mo>=</mo><mn>1</mn></mrow><mi>n</mi></munderover><msubsup><mi>x</mi><mi>i</mi><mn>2</mn></msubsup><mo>+</mo><mroot><mi>y</mi><mn>3</mn></mroot><mo>=</mo><mi>𝔼</mi><mo>[</mo><mover accent="true"><mi>θ</mi><mo>^</mo></mover><mo>]</mo></math>
    [fenced latex] safe=true no_raw_delim=true
    <math display="block"><msub><mi>ℱ</mi><mi>t</mi></msub><mo>=</mo><mrow><mo stretchy="true">{</mo><mi>x</mi><mo>∈</mo><mi>ℝ</mi><mo>∣</mo><mi>α</mi><mo>≤</mo><mi>x</mi><mo>≤</mo><mi>Ω</mi><mo stretchy="true">}</mo></mrow></math>
    [sub_sup_order] safe=true no_raw_delim=true
    <p><math><msubsup><mi>a</mi><mi>i</mi><mi>j</mi></msubsup><mo>=</mo><msubsup><mi>a</mi><mi>i</mi><mi>j</mi></msubsup><mo>+</mo><mover accent="true"><mi>x</mi><mo stretchy="true">¯</mo></mover><mo>+</mo><mover accent="true"><mi>φ</mi><mo>~</mo></mover><mo>+</mo><mover accent="true"><mrow><mi>x</mi><mi>y</mi></mrow><mo stretchy="true">^</mo></mover><mo>+</mo><mi>𝐯</mi><mo>+</mo><mi mathvariant="normal">d</mi><mi>x</mi></math></p>
    [greek_and_ops] safe=true no_raw_delim=true
    <p><math><mi>ε</mi><mi>ϑ</mi><mi>ϱ</mi><mi>Γ</mi><mo>∀</mo><mo>∃</mo><mo>∧</mo><mo>∨</mo><mo>¬</mo><mo>⇒</mo><mo>⇔</mo><mo>∉</mo><mo>⊆</mo><mo>±</mo><mo>∓</mo><mo>×</mo><mo>⋅</mo><mi>∞</mi><mo>⋯</mo><mspace width="1em"></mspace><mn>50</mn><mo>%</mo><mo>_</mo><mo>$</mo></math></p>
    [unknown_macro] safe=true no_raw_delim=true
    <p><math><mi>unknownmacro</mi><mi>x</mi><mo>+</mo><mi>customop</mi></math></p>
    [xss_inline] safe=true no_raw_delim=true
    <p><math><mo>&lt;</mo><mi>s</mi><mi>c</mi><mi>r</mi><mi>i</mi><mi>p</mi><mi>t</mi><mo>&gt;</mo><mi>a</mi><mi>l</mi><mi>e</mi><mi>r</mi><mi>t</mi><mo>(</mo><mn>1</mn><mo>)</mo><mo>&lt;</mo><mo>/</mo><mi>s</mi><mi>c</mi><mi>r</mi><mi>i</mi><mi>p</mi><mi>t</mi><mo>&gt;</mo><mo>+</mo><mtext>&lt;script&gt;x &amp; &quot;y&quot;&lt;/script&gt;</mtext></math></p>
    [xss_block] safe=true no_raw_delim=true
    <math display="block"><mo>&lt;</mo><mi>i</mi><mi>m</mi><mi>g</mi><mi>s</mi><mi>r</mi><mi>c</mi><mo>=</mo><mi>x</mi><mi>o</mi><mi>n</mi><mi>e</mi><mi>r</mi><mi>r</mi><mi>o</mi><mi>r</mi><mo>=</mo><mi>a</mi><mi>l</mi><mi>e</mi><mi>r</mi><mi>t</mi><mo>(</mo><mn>1</mn><mo>)</mo><mo>&gt;</mo></math>
    |}]
;;

let%expect_test "currency stays plain text and CSS avoids anywhere-wrapping on tables" =
  let currency_md =
    "The subscription costs $29 per month, or under $500 for an annual pilot.\n"
  in
  let currency_html = Mmwiki.Render.render_markdown_html currency_md in
  printf
    "currency: has_29=%b has_math=%b\n"
    (String.is_substring currency_html ~substring:"$29")
    (String.is_substring currency_html ~substring:"<math");
  let page_html =
    Mmwiki.Render.render_doc_page
      ~docs:[]
      ~rel_path:"wiki/test.md"
      ~title:"Test"
      ~markdown:feasibility_excerpt
  in
  let style_start =
    String.substr_index_exn page_html ~pattern:"<style>" + String.length "<style>"
  in
  let style_end = String.substr_index_exn page_html ~pattern:"</style>" in
  let css = String.sub page_html ~pos:style_start ~len:(style_end - style_start) in
  let lines = String.split_lines css in
  let find_rule prefix =
    List.find lines ~f:(fun l -> String.is_prefix (String.strip l) ~prefix)
    |> Option.value ~default:"<missing>"
  in
  let main_rule = find_rule "main {" in
  let cell_rule = find_rule "th, td {" in
  let wrap_rule = find_rule ".table-wrap {" in
  let math_rule = find_rule "math {" in
  let block_math_rule = find_rule "math[display=\"block\"] {" in
  printf
    "main_has_anywhere=%b main_has_break_word=%b\n"
    (String.is_substring main_rule ~substring:"anywhere")
    (String.is_substring main_rule ~substring:"overflow-wrap: break-word");
  printf
    "cell_has_anywhere=%b cell_has_break_word=%b cell_has_word_break_normal=%b \
     cell_has_min_width=%b\n"
    (String.is_substring cell_rule ~substring:"anywhere")
    (String.is_substring cell_rule ~substring:"overflow-wrap: break-word")
    (String.is_substring cell_rule ~substring:"word-break: normal")
    (String.is_substring cell_rule ~substring:"min-width:");
  printf
    "wrap_scroll=%b math_styled=%b block_math_styled=%b\n"
    (String.is_substring wrap_rule ~substring:"overflow-x: auto")
    (String.is_substring math_rule ~substring:"font-size: 1.05em")
    (String.is_substring block_math_rule ~substring:"overflow-x: auto");
  let hl_var = String.is_substring css ~substring:"--hl-kw:" in
  let hl_cls = String.is_substring css ~substring:".hl-kw {" in
  printf "hl_var=%b hl_cls=%b\n" hl_var hl_cls;
  [%expect
    {|
    currency: has_29=true has_math=false
    main_has_anywhere=false main_has_break_word=true
    cell_has_anywhere=false cell_has_break_word=true cell_has_word_break_normal=true cell_has_min_width=true
    wrap_scroll=true math_styled=true block_math_styled=true
    hl_var=true hl_cls=true
    |}]
;;

let%expect_test
    "MathML supports hyperbolic/relation macros, decimals, ties, arrays, and table lvert"
  =
  let tex_cases =
    [ "tanh_dot", {|$\tanh(.005) \triangleq x \coloneqq 120~\text{s}$|}
    ; "mathrel", {|$x \mathrel{-}= 1$|}
    ; "array", {|$$\begin{array}{cc} a & b \\ c & d \end{array}$$|}
    ]
  in
  List.iter tex_cases ~f:(fun (label, md) ->
    printf "[%s]\n%s\n" label (String.strip (Mmwiki.Render.render_markdown_html md)));
  let table_md = "| Rule |\n|---|\n| $\\lvert q \\rvert \\le 10$ |\n" in
  let table_html = Mmwiki.Render.render_markdown_html table_md in
  printf
    "table_single_td=%b has_lvert=%b\n"
    (String.substr_index_all table_html ~may_overlap:false ~pattern:"<td>"
     |> List.length
     = 1)
    (String.is_substring table_html ~substring:"<mo>|</mo><mi>q</mi><mo>|</mo>");
  [%expect
    {|
    [tanh_dot]
    <p><math><mi>tanh</mi><mo>(</mo><mn>.005</mn><mo>)</mo><mo>≜</mo><mi>x</mi><mo>≔</mo><mn>120</mn><mspace width="0.25em"></mspace><mtext>s</mtext></math></p>
    [mathrel]
    <p><math><mi>x</mi><mo>−</mo><mo>=</mo><mn>1</mn></math></p>
    [array]
    <p><math display="block"><mtable><mtr><mtd><mi>a</mi></mtd><mtd><mi>b</mi></mtd></mtr><mtr><mtd><mi>c</mi></mtd><mtd><mi>d</mi></mtd></mtr></mtable></math></p>
    table_single_td=true has_lvert=true
    |}]
;;

let%expect_test "Syntax highlighting covers fenced markdown code blocks and escapes XSS" =
  let cases =
    [ "ocaml", "```ocaml\n(* <script> *) let x : 'a = 42\n```"
    ; "lean", "```lean\n-- comment\ntheorem foo (n : Nat) : True := by trivial\n```"
    ; "nix", "```nix\n# pkg\n{ pkgs }: let x = ./foo; in true\n```"
    ; "python", "```python\n@dec\ndef f(x: int) -> None:\n  return \"<hi>\"\n```"
    ; "bash", "```sh\n# run\nfor x in \"$HOME\"; do echo --flag 1; done\n```"
    ; "json", "```json\n{\"k\": \"v\", \"n\": 12, \"ok\": true}\n```"
    ; "yaml", "```yaml\n---\nkey: \"val\" # c\ncount: 3\n```"
    ; "toml", "```toml\n[section]\nname = \"a\"\nport = 8080\n```"
    ; "tex", "```tex\n\\section{Title} % <tag>\n$x + 1$\n```"
    ; "latex_is_math", "```latex\nx + 1\n```"
    ; "rust", "```rust\n#[inline] fn f<'a>(x: &'a u64) { println!(\"ok\"); }\n```"
    ; "sql", "```sql\nSELECT a FROM t WHERE b = 'x' AND c = 1;\n```"
    ; "sexp", "```dune\n(library (name mmwiki))\n```"
    ; "diff", "```diff\n--- a/x\n+++ b/x\n+added\n-removed\n```"
    ; "untagged", "```\nplain <script>alert(1)</script>\n```"
    ]
  in
  List.iter cases ~f:(fun (label, md) ->
    let html = Mmwiki.Render.render_markdown_html md |> String.strip in
    let safe = not (String.is_substring html ~substring:"<script>") in
    let has_hl = String.is_substring html ~substring:"<span class=\"hl-" in
    let has_math = String.is_substring html ~substring:"<math" in
    printf "[%s] safe=%b hl=%b math=%b\n%s\n" label safe has_hl has_math html);
  [%expect
    {|
    [ocaml] safe=true hl=true math=false
    <pre class="code-block" data-lang="ocaml"><code class="language-ocaml"><span class="hl-com">(* &lt;script&gt; *)</span> <span class="hl-kw">let</span> x : <span class="hl-ty">&#39;a</span> = <span class="hl-num">42</span></code></pre>
    [lean] safe=true hl=true math=false
    <pre class="code-block" data-lang="lean"><code class="language-lean"><span class="hl-com">-- comment</span>
    <span class="hl-kw">theorem</span> foo (n : <span class="hl-ty">Nat</span>) : True := <span class="hl-kw">by</span> trivial</code></pre>
    [nix] safe=true hl=true math=false
    <pre class="code-block" data-lang="nix"><code class="language-nix"><span class="hl-com"># pkg</span>
    { pkgs }: <span class="hl-kw">let</span> x = <span class="hl-str">./foo</span>; <span class="hl-kw">in</span> <span class="hl-num">true</span></code></pre>
    [python] safe=true hl=true math=false
    <pre class="code-block" data-lang="python"><code class="language-python"><span class="hl-attr">@dec</span>
    <span class="hl-kw">def</span> f(x: <span class="hl-ty">int</span>) -&gt; <span class="hl-num">None</span>:
      <span class="hl-kw">return</span> <span class="hl-str">&quot;&lt;hi&gt;&quot;</span></code></pre>
    [bash] safe=true hl=true math=false
    <pre class="code-block" data-lang="bash"><code class="language-sh"><span class="hl-com"># run</span>
    <span class="hl-kw">for</span> x <span class="hl-kw">in</span> <span class="hl-str">&quot;</span><span class="hl-attr">$HOME</span><span class="hl-str">&quot;</span>; <span class="hl-kw">do</span> echo <span class="hl-fn">--flag</span> <span class="hl-num">1</span>; <span class="hl-kw">done</span></code></pre>
    [json] safe=true hl=true math=false
    <pre class="code-block" data-lang="json"><code class="language-json">{<span class="hl-fn">&quot;k&quot;</span>: <span class="hl-str">&quot;v&quot;</span>, <span class="hl-fn">&quot;n&quot;</span>: <span class="hl-num">12</span>, <span class="hl-fn">&quot;ok&quot;</span>: <span class="hl-num">true</span>}</code></pre>
    [yaml] safe=true hl=true math=false
    <pre class="code-block" data-lang="yaml"><code class="language-yaml"><span class="hl-hdr">---</span>
    <span class="hl-fn">key</span>: <span class="hl-str">&quot;val&quot;</span> <span class="hl-com"># c</span>
    <span class="hl-fn">count</span>: <span class="hl-num">3</span></code></pre>
    [toml] safe=true hl=true math=false
    <pre class="code-block" data-lang="toml"><code class="language-toml"><span class="hl-attr">[section]</span>
    <span class="hl-fn">name</span> = <span class="hl-str">&quot;a&quot;</span>
    <span class="hl-fn">port</span> = <span class="hl-num">8080</span></code></pre>
    [tex] safe=true hl=true math=false
    <pre class="code-block" data-lang="tex"><code class="language-tex"><span class="hl-kw">\section</span>{Title} <span class="hl-com">% &lt;tag&gt;</span>
    <span class="hl-attr">$</span>x + 1<span class="hl-attr">$</span></code></pre>
    [latex_is_math] safe=true hl=false math=true
    <math display="block"><mi>x</mi><mo>+</mo><mn>1</mn></math>
    [rust] safe=true hl=true math=false
    <pre class="code-block" data-lang="rust"><code class="language-rust"><span class="hl-attr">#[inline]</span> <span class="hl-kw">fn</span> f&lt;<span class="hl-attr">&#39;a</span>&gt;(x: &amp;<span class="hl-attr">&#39;a</span> <span class="hl-ty">u64</span>) { <span class="hl-fn">println!</span>(<span class="hl-str">&quot;ok&quot;</span>); }</code></pre>
    [sql] safe=true hl=true math=false
    <pre class="code-block" data-lang="sql"><code class="language-sql"><span class="hl-kw">SELECT</span> a <span class="hl-kw">FROM</span> t <span class="hl-kw">WHERE</span> b = <span class="hl-str">&#39;x&#39;</span> <span class="hl-kw">AND</span> c = <span class="hl-num">1</span>;</code></pre>
    [sexp] safe=true hl=true math=false
    <pre class="code-block" data-lang="sexp"><code class="language-dune">(<span class="hl-kw">library</span> (<span class="hl-kw">name</span> mmwiki))</code></pre>
    [diff] safe=true hl=true math=false
    <pre class="code-block" data-lang="diff"><code class="language-diff"><span class="hl-hdr">--- a/x</span>
    <span class="hl-hdr">+++ b/x</span>
    <span class="hl-add">+added</span>
    <span class="hl-del">-removed</span></code></pre>
    [untagged] safe=true hl=false math=false
    <pre class="code-block"><code>plain &lt;script&gt;alert(1)&lt;/script&gt;</code></pre>
    |}]
;;

let%expect_test "Viewable source files render with syntax highlighting and XSS escaping" =
  with_temp_repo (fun root ->
    let write rel data =
      let abs = Filename.concat root rel in
      Core_unix.mkdir_p (Filename.dirname abs);
      Out_channel.write_all abs ~data
    in
    write "src/app.ml" "let f x = x + 1 (* <script> *)\n";
    write "src/proof.lean" "theorem t : Prop := True\n";
    write "src/mod.py" "def g(): return True\n";
    write "flake.nix" "{ pkgs ? import <nixpkgs> {} }: pkgs.hello\n";
    write "nix/checks.nix" "let n = 1; in n\n";
    write "subprojects/study/dune" "(library (name study))\n";
    write "paper.tex" "\\begin{document}x\\end{document}\n";
    write "cfg.json" "{\"a\": 1}\n";
    write "audit/control-1/log.jsonl" "{\"ok\": true}\n";
    write "cfg.toml" "[s]\nk = 1\n";
    write "cfg.yaml" "k: true\n";
    write "run.sh" "export X=1\n";
    write "notes.txt" "hello <script>world</script>\n";
    let paths =
      [ [ "view"; "src"; "app.ml" ]
      ; [ "view"; "src"; "proof.lean" ]
      ; [ "view"; "src"; "mod.py" ]
      ; [ "view"; "flake.nix" ]
      ; [ "view"; "nix"; "checks.nix" ]
      ; [ "view"; "subprojects"; "study"; "dune" ]
      ; [ "view"; "paper.tex" ]
      ; [ "view"; "cfg.json" ]
      ; [ "view"; "audit"; "control-1"; "log.jsonl" ]
      ; [ "view"; "cfg.toml" ]
      ; [ "view"; "cfg.yaml" ]
      ; [ "view"; "run.sh" ]
      ; [ "view"; "notes.txt" ]
      ]
    in
    List.iter paths ~f:(fun parts ->
      let resp =
        Mmwiki.Server.dispatch ~root ~meth:`GET ~path_components:parts ~query:[]
      in
      let body = body_string resp in
      let has_hl = String.is_substring body ~substring:"<span class=\"hl-" in
      let has_lang = String.is_substring body ~substring:"data-lang=\"" in
      let safe = not (String.is_substring body ~substring:"<script>") in
      printf
        "%s => code=%d hl=%b data_lang=%b safe=%b\n"
        (String.concat ~sep:"/" parts)
        resp.code
        has_hl
        has_lang
        safe));
  [%expect
    {|
    view/src/app.ml => code=200 hl=true data_lang=true safe=true
    view/src/proof.lean => code=200 hl=true data_lang=true safe=true
    view/src/mod.py => code=200 hl=true data_lang=true safe=true
    view/flake.nix => code=200 hl=true data_lang=true safe=true
    view/nix/checks.nix => code=200 hl=true data_lang=true safe=true
    view/subprojects/study/dune => code=200 hl=true data_lang=true safe=true
    view/paper.tex => code=200 hl=true data_lang=true safe=true
    view/cfg.json => code=200 hl=true data_lang=true safe=true
    view/audit/control-1/log.jsonl => code=200 hl=true data_lang=true safe=true
    view/cfg.toml => code=200 hl=true data_lang=true safe=true
    view/cfg.yaml => code=200 hl=true data_lang=true safe=true
    view/run.sh => code=200 hl=true data_lang=true safe=true
    view/notes.txt => code=200 hl=false data_lang=false safe=true
    |}]
;;

let%expect_test "Gruvbox Light/Dark CSS variables, syntax tokens, and offline hygiene" =
  let html =
    Mmwiki.Render.render_doc_page
      ~docs:[]
      ~rel_path:"wiki/index.md"
      ~title:"Theme Check"
      ~markdown:"# Hello\n\nParagraph.\n"
  in
  let style_start =
    String.substr_index_exn html ~pattern:"<style>" + String.length "<style>"
  in
  let style_end = String.substr_index_exn html ~pattern:"</style>" in
  let css = String.sub html ~pos:style_start ~len:(style_end - style_start) in
  let has_css s = String.is_substring css ~substring:s in
  let light_hexes =
    [ "#fbf1c7"
    ; "#f2e5bc"
    ; "#ebdbb2"
    ; "#d5c4a1"
    ; "#3c3836"
    ; "#504945"
    ; "#7c6f64"
    ; "#af3a03"
    ; "#9d0006"
    ; "#79740e"
    ; "#b57614"
    ; "#076678"
    ; "#8f3f71"
    ; "#427b58"
    ]
  in
  let dark_hexes =
    [ "#282828"
    ; "#3c3836"
    ; "#504945"
    ; "#665c54"
    ; "#ebdbb2"
    ; "#d5c4a1"
    ; "#a89984"
    ; "#fe8019"
    ; "#fb4934"
    ; "#b8bb26"
    ; "#fabd2f"
    ; "#83a598"
    ; "#d3869b"
    ; "#8ec07c"
    ]
  in
  let hl_rules =
    [ ".hl-kw { color: var(--hl-kw);"
    ; ".hl-ty { color: var(--hl-ty);"
    ; ".hl-str { color: var(--hl-str);"
    ; ".hl-num { color: var(--hl-num);"
    ; ".hl-com { color: var(--hl-com);"
    ; ".hl-fn { color: var(--hl-fn);"
    ; ".hl-attr { color: var(--hl-attr);"
    ; ".hl-add { color: var(--hl-add); background: var(--hl-add-bg);"
    ; ".hl-del { color: var(--hl-del); background: var(--hl-del-bg);"
    ; ".hl-hdr { color: var(--hl-hdr);"
    ]
  in
  let hl_gruvbox_vars =
    [ "--hl-kw: var(--gb-red);"
    ; "--hl-ty: var(--gb-yellow);"
    ; "--hl-str: var(--gb-green);"
    ; "--hl-num: var(--gb-purple);"
    ; "--hl-com: var(--gb-gray);"
    ; "--hl-fn: var(--gb-blue);"
    ; "--hl-attr: var(--gb-aqua);"
    ; "--hl-hdr: var(--gb-orange);"
    ]
  in
  let alert_css =
    [ ".markdown-alert-note"
    ; ".markdown-alert-tip"
    ; ".markdown-alert-important"
    ; ".markdown-alert-warning"
    ; ".markdown-alert-caution"
    ]
  in
  printf
    "selectors: light=%b dark=%b media_dark=%b not_light_fallback=%b\n"
    (has_css {|:root, [data-theme="light"]|})
    (has_css {|[data-theme="dark"]|})
    (has_css "@media (prefers-color-scheme: dark)")
    (has_css {|:root:not([data-theme="light"])|});
  printf
    "palettes: light=%b dark=%b hl_rules=%b hl_gb_vars=%b alerts_css=%b zebra=%b hover=%b\n"
    (List.for_all light_hexes ~f:has_css)
    (List.for_all dark_hexes ~f:has_css)
    (List.for_all hl_rules ~f:has_css)
    (List.for_all hl_gruvbox_vars ~f:has_css)
    (List.for_all alert_css ~f:has_css)
    (has_css "tr:nth-child(even) td")
    (has_css "tr:hover td");
  let lower_html = String.lowercase html in
  let has_external =
    List.exists
      [ "http://"; "https://"; "<link"; "@import"; "fonts.googleapis"; "cdn." ]
      ~f:(fun pat -> String.is_substring lower_html ~substring:pat)
  in
  printf "zero_external_links=%b\n" (not has_external);
  [%expect
    {|
    selectors: light=true dark=true media_dark=true not_light_fallback=true
    palettes: light=true dark=true hl_rules=true hl_gb_vars=true alerts_css=true zebra=true hover=true
    zero_external_links=true
    |}]
;;

let%expect_test
    "Theme toggle button and pre-paint localStorage script appear on all pages"
  =
  let pages =
    [ ( "doc"
      , Mmwiki.Render.render_doc_page
          ~docs:[]
          ~rel_path:"wiki/index.md"
          ~title:"Doc"
          ~markdown:"# Doc\n" )
    ; ( "text"
      , Mmwiki.Render.render_text_page
          ~docs:[]
          ~rel_path:"src/app.ml"
          ~content:"let x = 1\n" )
    ; ( "dir"
      , Mmwiki.Render.render_dir_page ~docs:[] ~rel_dir:"wiki" ~entries:[ "index.md" ] )
    ; "browse", Mmwiki.Render.render_browse_page ~docs:[] ~dir:"" ~month:None
    ; "search", Mmwiki.Render.render_search_page ~docs:[] ~query:"x" ~within:"" ~hits:[]
    ; "error", Mmwiki.Render.render_error_page ~docs:[] ~code:404 ~message:"missing"
    ]
  in
  List.iter pages ~f:(fun (name, html) ->
    let head_end = String.substr_index_exn html ~pattern:"</head>" in
    let head = String.prefix html head_end in
    let has s = String.is_substring html ~substring:s in
    let in_head s = String.is_substring head ~substring:s in
    let pre_paint =
      in_head "mmwiki-theme-init"
      && in_head "localStorage.getItem('mmwiki-theme')"
      && in_head "prefers-color-scheme: dark"
      && in_head "document.documentElement.dataset.theme"
    in
    let toggle_btn =
      has {|id="theme-toggle"|}
      && has {|type="button"|}
      && has {|aria-pressed="false"|}
      && has {|aria-label=|}
    in
    let toggle_js =
      has "mmwiki-theme-toggle"
      && has "localStorage.setItem('mmwiki-theme'"
      && has "setAttribute('aria-pressed'"
    in
    let offline =
      not
        (String.is_substring (String.lowercase html) ~substring:"http://"
         || String.is_substring (String.lowercase html) ~substring:"https://")
    in
    printf
      "%s: pre_paint=%b toggle_btn=%b toggle_js=%b offline=%b\n"
      name
      pre_paint
      toggle_btn
      toggle_js
      offline);
  [%expect
    {|
    doc: pre_paint=true toggle_btn=true toggle_js=true offline=true
    text: pre_paint=true toggle_btn=true toggle_js=true offline=true
    dir: pre_paint=true toggle_btn=true toggle_js=true offline=true
    browse: pre_paint=true toggle_btn=true toggle_js=true offline=true
    search: pre_paint=true toggle_btn=true toggle_js=true offline=true
    error: pre_paint=true toggle_btn=true toggle_js=true offline=true
    |}]
;;

let%expect_test
    "GitHub-style alerts render with semantic classes and preserve blockquotes"
  =
  let md =
    {|
> [!NOTE]
> Useful context with $x + 1$ and `<script>no</script>`.

> [!TIP]
> Helpful hint.

> [!IMPORTANT]
> Crucial invariant.

> [!WARNING]
> Check receipt timestamps.

> [!CAUTION]
> Never touch holdout data.

> Plain blockquote stays a blockquote.
|}
  in
  let html = Mmwiki.Render.render_markdown_html md in
  let has s = String.is_substring html ~substring:s in
  List.iter [ "note"; "tip"; "important"; "warning"; "caution" ] ~f:(fun kind ->
    printf "%s=%b " kind (has (sprintf {|class="markdown-alert markdown-alert-%s"|} kind)));
  printf
    "\nplain_bq=%b math_in_alert=%b safe=%b\n"
    (has "<blockquote>\n<p>Plain blockquote stays a blockquote.</p>\n</blockquote>")
    (has "<math><mi>x</mi><mo>+</mo><mn>1</mn></math>")
    (not (has "<script>"));
  [%expect
    {|
    note=true tip=true important=true warning=true caution=true 
    plain_bq=true math_in_alert=true safe=true
    |}]
;;

let%expect_test "links: relative paths, anchors and line anchors must resolve" =
  with_temp_repo (fun root ->
    Core_unix.mkdir_p (Filename.concat root "ops");
    Out_channel.write_all
      (Filename.concat root "ops/tool.ml")
      ~data:"let a = 1\nlet b = 2\n";
    Out_channel.write_all
      (Filename.concat root "wiki/notes.md")
      ~data:
        "# Notes\n\n\
         ## Storage & Recovery\n\n\
         ## Storage & Recovery\n\n\
         ## 4. Study A: bls.gov\n";
    Out_channel.write_all (Filename.concat root "wiki/my file.md") ~data:"# Spaced\n";
    Out_channel.write_all
      (Filename.concat root "wiki/links.md")
      ~data:
        {|# Links

## Same page

- [ok file](notes.md) [ok dir](adrs/) [ok parent](../ops/tool.ml)
- [ok anchor](notes.md#storage--recovery) [ok dup](notes.md#storage--recovery-1)
- [ok numbered](notes.md#4-study-a-blsgov) [ok self](#same-page)
- [ok lines](../ops/tool.ml#L1-L2) [ok spaces](my%20file.md) [ok angle](<my file.md>)
- [ok external](https://example.com/x.md) ![ok image](adrs/0001-pivot.md)
- [ok ref][r] `[code span](nope.md)`

```
[code block](nope.md)
```

- [missing](nope.md)
- [bad anchor](notes.md#storage)
- [past end](../ops/tool.ml#L3)
- [not dir](notes.md/)
- [absolute](/home/kevin/notes.md)
- [file url](file:///home/kevin/x.md)
- [escape](../../etc/passwd)
- [bad ref][missing-ref]
- [bad self](#nowhere)

[r]: ../ops/tool.ml
[missing-ref]: gone.md
|};
    let report = Mmwiki.Links.check ~root ~scopes:[ "wiki/links.md" ] in
    printf "docs=%d links=%d\n" report.docs report.links;
    List.iter report.broken ~f:(fun b -> print_endline (Mmwiki.Links.to_string_broken b));
    let all = Mmwiki.Links.check ~root ~scopes:[ "wiki" ] in
    printf "wiki docs=%d\n" all.docs);
  [%expect
    {|
    docs=1 links=21
    wiki/links.md:16: nope.md (no such file or directory)
    wiki/links.md:17: notes.md#storage (no anchor #storage in wiki/notes.md)
    wiki/links.md:18: ../ops/tool.ml#L3 (line anchor #L3 is past the end of ops/tool.ml)
    wiki/links.md:19: notes.md/ (not a directory)
    wiki/links.md:20: /home/kevin/notes.md (absolute path)
    wiki/links.md:21: file:///home/kevin/x.md (file URL points outside the repository)
    wiki/links.md:22: ../../etc/passwd (climbs above the repository root)
    wiki/links.md:23: gone.md (no such file or directory)
    wiki/links.md:24: #nowhere (no anchor #nowhere in wiki/links.md)
    wiki docs=5
    |}]
;;
