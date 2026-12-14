open Core

let html_escape s =
  let buf = Buffer.create (String.length s) in
  String.iter s ~f:(function
    | '&' -> Buffer.add_string buf "&amp;"
    | '<' -> Buffer.add_string buf "&lt;"
    | '>' -> Buffer.add_string buf "&gt;"
    | '"' -> Buffer.add_string buf "&quot;"
    | '\'' -> Buffer.add_string buf "&#39;"
    | c -> Buffer.add_char buf c);
  Buffer.contents buf
;;

let is_unreserved_path_char = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_' | '.' | '~' | '/' -> true
  | _ -> false
;;

let url_encode_path path =
  let buf = Buffer.create (String.length path) in
  String.iter path ~f:(fun c ->
    if is_unreserved_path_char c
    then Buffer.add_char buf c
    else Buffer.add_string buf (sprintf "%%%02X" (Char.to_int c)));
  Buffer.contents buf
;;

let url_encode_query s =
  let buf = Buffer.create (String.length s) in
  String.iter s ~f:(fun c ->
    match c with
    | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_' | '.' | '~' ->
      Buffer.add_char buf c
    | ' ' -> Buffer.add_char buf '+'
    | _ -> Buffer.add_string buf (sprintf "%%%02X" (Char.to_int c)));
  Buffer.contents buf
;;

let code_block_raw cb =
  Cmarkit.Block.Code_block.code cb
  |> List.map ~f:Cmarkit.Block_line.to_string
  |> String.concat ~sep:"\n"
;;

let math_block_html cb = Mathml.to_mathml ~display:true (code_block_raw cb)

let code_block_lang cb =
  match Cmarkit.Block.Code_block.info_string cb with
  | None -> None
  | Some (info, _) ->
    (match Cmarkit.Block.Code_block.language_of_info_string info with
     | Some (lang, _) -> Some lang
     | None -> None)
;;

let is_math_code_block cb =
  match code_block_lang cb with
  | Some lang ->
    (match String.lowercase lang with
     | "math" | "latex" -> true
     | _ -> false)
  | None -> false
;;

let render_code_block c cb =
  let raw_lang = code_block_lang cb in
  let canonical = Option.bind raw_lang ~f:Highlight.normalize_lang in
  let code = code_block_raw cb in
  let highlighted = Highlight.highlight ~lang:canonical code in
  let open Cmarkit_renderer in
  Context.string c {|<pre class="code-block"|};
  (match canonical, raw_lang with
   | Some label, _ ->
     Context.string c {| data-lang="|};
     Context.string c (html_escape label);
     Context.byte c '"'
   | None, Some raw ->
     Context.string c {| data-lang="|};
     Context.string c (html_escape (String.lowercase raw));
     Context.byte c '"'
   | None, None -> ());
  Context.string c "><code";
  Option.iter raw_lang ~f:(fun raw ->
    Context.string c {| class="language-|};
    Context.string c (html_escape raw);
    Context.byte c '"');
  Context.byte c '>';
  Context.string c highlighted;
  Context.string c "</code></pre>\n"
;;

let render_table c t =
  let open Cmarkit_renderer in
  let start align tag =
    Context.byte c '<';
    Context.string c tag;
    match align with
    | None -> Context.byte c '>'
    | Some `Left -> Context.string c {| class="left">|}
    | Some `Center -> Context.string c {| class="center">|}
    | Some `Right -> Context.string c {| class="right">|}
  in
  let close tag =
    Context.string c "</";
    Context.string c tag;
    Context.string c ">\n"
  in
  let rec cols tag ~align count cs =
    match align, cs with
    | (a, _) :: align, (col, _) :: cs ->
      start (fst a) tag;
      Context.inline c col;
      close tag;
      cols tag ~align (count - 1) cs
    | (a, _) :: align, [] ->
      start (fst a) tag;
      close tag;
      cols tag ~align (count - 1) []
    | [], (col, _) :: cs ->
      start None tag;
      Context.inline c col;
      close tag;
      cols tag ~align:[] (count - 1) cs
    | [], [] ->
      for _ = count downto 1 do
        start None tag;
        close tag
      done
  in
  let row tag ~align count cs =
    Context.string c "<tr>\n";
    cols tag ~align count cs;
    Context.string c "</tr>\n"
  in
  let rec rows col_count ~align = function
    | ((`Header cs, _), _) :: rs ->
      let align, rs =
        match rs with
        | ((`Sep align, _), _) :: rs -> align, rs
        | _ -> align, rs
      in
      row "th" ~align col_count cs;
      rows col_count ~align rs
    | ((`Data cs, _), _) :: rs ->
      row "td" ~align col_count cs;
      rows col_count ~align rs
    | ((`Sep align, _), _) :: rs -> rows col_count ~align rs
    | [] -> ()
  in
  Context.string c {|<div class="table-wrap"><table>|};
  Context.byte c '\n';
  rows (Cmarkit.Block.Table.col_count t) ~align:[] (Cmarkit.Block.Table.rows t);
  Context.string c "</table></div>\n"
;;

let render_markdown_html md =
  let doc = Cmarkit.Doc.of_string ~heading_auto_ids:true ~strict:false md in
  let default = Cmarkit_html.renderer ~safe:true () in
  let inline c = function
    | Cmarkit.Inline.Ext_math_span (ms, _) ->
      let display = Cmarkit.Inline.Math_span.display ms in
      let tex = Cmarkit.Inline.Math_span.tex ms in
      Cmarkit_renderer.Context.string c (Mathml.to_mathml ~display tex);
      true
    | _ -> false
  in
  let block c = function
    | Cmarkit.Block.Ext_table (t, _) ->
      render_table c t;
      true
    | Cmarkit.Block.Ext_math_block (cb, _) ->
      Cmarkit_renderer.Context.string c (math_block_html cb);
      Cmarkit_renderer.Context.byte c '\n';
      true
    | Cmarkit.Block.Code_block (cb, _) when is_math_code_block cb ->
      Cmarkit_renderer.Context.string c (math_block_html cb);
      Cmarkit_renderer.Context.byte c '\n';
      true
    | Cmarkit.Block.Code_block (cb, _) ->
      render_code_block c cb;
      true
    | _ -> false
  in
  let custom = Cmarkit_renderer.make ~inline ~block () in
  let renderer = Cmarkit_renderer.compose default custom in
  Cmarkit_renderer.doc_to_string renderer doc
;;

let view_href path = "/view/" ^ url_encode_path path

let browse_href dir =
  if String.is_empty dir then "/browse" else "/browse/" ^ url_encode_path dir
;;

let css =
  {|
:root { color-scheme: light dark; --bg: #fdfdfd; --fg: #181a1f; --muted: #5f6672; --panel: #f4f5f7; --border: #dde1e7; --accent: #0969da; --code-bg: #f1f3f5; --hl-kw: #cf222e; --hl-ty: #953800; --hl-str: #0a3069; --hl-num: #0550ae; --hl-com: #57606a; --hl-fn: #8250df; --hl-attr: #116329; --hl-add: #116329; --hl-add-bg: #dafbe1; --hl-del: #82071e; --hl-del-bg: #ffebe9; --hl-hdr: #0550ae; }
@media (prefers-color-scheme: dark) {
  :root { --bg: #0d1117; --fg: #e6edf3; --muted: #8b949e; --panel: #161b22; --border: #30363d; --accent: #58a6ff; --code-bg: #1c2128; --hl-kw: #ff7b72; --hl-ty: #ffa657; --hl-str: #a5d6ff; --hl-num: #79c0ff; --hl-com: #8b949e; --hl-fn: #d2a8ff; --hl-attr: #7ee787; --hl-add: #aff5b4; --hl-add-bg: rgba(46,160,67,0.18); --hl-del: #ffdcd7; --hl-del-bg: rgba(248,81,73,0.18); --hl-hdr: #79c0ff; }
}
* { box-sizing: border-box; }
body { margin: 0; font-family: system-ui, -apple-system, sans-serif; background: var(--bg); color: var(--fg); line-height: 1.6; }
.skip-link { position: absolute; left: -999px; top: 0.5rem; z-index: 10; padding: 0.35rem 0.7rem; background: var(--bg); border: 1px solid var(--accent); border-radius: 4px; }
.skip-link:focus { left: 0.5rem; }
.layout { display: grid; grid-template-columns: 290px minmax(0, 1fr); min-height: 100vh; }
aside { background: var(--panel); border-right: 1px solid var(--border); padding: 1rem 0.85rem 1.5rem; overflow-y: auto; max-height: 100vh; position: sticky; top: 0; }
aside .brand { font-size: 1rem; font-weight: 700; margin: 0 0 0.75rem 0.35rem; }
aside .brand a { color: inherit; text-decoration: none; }
form.search { display: flex; gap: 0.35rem; margin-bottom: 0.75rem; }
main form.search { max-width: 32rem; margin: 0.75rem 0 1.25rem; }
input[type="search"] { flex: 1; min-width: 0; padding: 0.35rem 0.5rem; border: 1px solid var(--border); border-radius: 4px; background: var(--bg); color: var(--fg); font-size: 0.85rem; }
button, .nav-toggle-label { padding: 0.35rem 0.6rem; border: 1px solid var(--border); border-radius: 4px; background: var(--bg); color: var(--fg); cursor: pointer; font-size: 0.85rem; }
.nav-toggle, .nav-toggle-label { display: none; }
aside h2, aside summary { display: flex; align-items: center; gap: 0.4rem; font-size: 0.72rem; font-weight: 600; text-transform: uppercase; letter-spacing: 0.05em; color: var(--muted); margin: 1rem 0 0.3rem 0; padding: 0.1rem 0.35rem; }
aside .nav-section:first-child > h2 { margin-top: 0.25rem; }
aside summary { cursor: pointer; list-style: none; border-radius: 4px; }
aside summary::-webkit-details-marker { display: none; }
aside summary::after { content: "\25B8"; margin-left: auto; font-size: 0.8rem; transition: transform 0.15s; }
aside details[open] > summary::after { transform: rotate(90deg); }
aside summary:hover { color: var(--fg); background: var(--border); }
aside ul { list-style: none; margin: 0; padding: 0; }
aside ul.sub { margin: 0.1rem 0 0.25rem 0.75rem; padding-left: 0.4rem; border-left: 1px solid var(--border); }
aside li a { display: flex; align-items: baseline; gap: 0.5rem; padding: 0.18rem 0.35rem; border-radius: 4px; color: var(--fg); text-decoration: none; font-size: 0.86rem; }
aside li a .label { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
aside li a:hover, aside li a.active { background: var(--border); color: var(--accent); }
aside li a.active { font-weight: 600; }
aside a.folder .count::after { content: " \203A"; }
.count { color: var(--muted); font-size: 0.75rem; font-weight: 400; font-variant-numeric: tabular-nums; }
a:focus-visible, summary:focus-visible, button:focus-visible, input:focus-visible, .nav-toggle:focus-visible + .nav-toggle-label { outline: 2px solid var(--accent); outline-offset: 1px; }
main { padding: 1.5rem 2.5rem; max-width: 1080px; min-width: 0; overflow-wrap: break-word; }
header.topbar { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 0.5rem; padding-bottom: 0.75rem; margin-bottom: 1.25rem; border-bottom: 1px solid var(--border); font-size: 0.85rem; color: var(--muted); }
header.topbar a { color: var(--accent); text-decoration: none; }
.crumbs { display: flex; flex-wrap: wrap; align-items: center; gap: 0.3rem; min-width: 0; overflow-wrap: anywhere; }
.crumbs .sep { color: var(--muted); opacity: 0.6; }
.crumbs [aria-current] { color: var(--fg); }
.meta { color: var(--muted); font-size: 0.9rem; }
ul.listing { list-style: none; margin: 0.25rem 0 1.25rem; padding: 0; }
ul.listing li { display: flex; align-items: baseline; gap: 0.75rem; padding: 0.3rem 0.2rem; border-bottom: 1px solid var(--border); }
ul.listing li a { flex: 1; min-width: 0; overflow-wrap: anywhere; text-decoration: none; }
ul.listing li a:hover { text-decoration: underline; }
ul.listing .file { color: var(--muted); font-size: 0.8rem; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; overflow-wrap: anywhere; }
a { color: var(--accent); }
pre, code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; background: var(--code-bg); border-radius: 4px; }
code { padding: 0.12rem 0.32rem; font-size: 0.88em; }
pre { padding: 0.85rem; overflow-x: auto; }
pre code { padding: 0; background: none; }
pre.code-block { position: relative; border: 1px solid var(--border); }
pre.code-block[data-lang] { padding-top: 1.55rem; }
pre.code-block[data-lang]::before { content: attr(data-lang); position: absolute; top: 0.25rem; right: 0.65rem; font-size: 0.7rem; font-weight: 600; text-transform: uppercase; letter-spacing: 0.04em; color: var(--muted); user-select: none; pointer-events: none; }
.hl-kw { color: var(--hl-kw); font-weight: 600; }
.hl-ty { color: var(--hl-ty); }
.hl-str { color: var(--hl-str); }
.hl-num { color: var(--hl-num); }
.hl-com { color: var(--hl-com); font-style: italic; }
.hl-fn { color: var(--hl-fn); }
.hl-attr { color: var(--hl-attr); }
.hl-add { color: var(--hl-add); background: var(--hl-add-bg); display: inline-block; width: 100%; }
.hl-del { color: var(--hl-del); background: var(--hl-del-bg); display: inline-block; width: 100%; }
.hl-hdr { color: var(--hl-hdr); font-weight: 600; }
.table-wrap { overflow-x: auto; margin: 1rem 0; max-width: 100%; }
table { border-collapse: collapse; margin: 0; width: 100%; }
th, td { border: 1px solid var(--border); padding: 0.5rem 0.7rem; text-align: left; vertical-align: top; overflow-wrap: break-word; word-break: normal; min-width: 7.5rem; }
th { background: var(--panel); }
td code, th code { overflow-wrap: break-word; word-break: normal; }
math { font-size: 1.05em; }
math[display="block"] { margin: 1rem auto; overflow-x: auto; max-width: 100%; padding: 0.2rem 0; text-align: center; }
blockquote { border-left: 3px solid var(--border); margin: 1rem 0; padding: 0.15rem 1rem; color: var(--muted); }
@media (max-width: 820px) {
  .layout { grid-template-columns: minmax(0, 1fr); }
  aside { position: static; max-height: none; border-right: none; border-bottom: 1px solid var(--border); padding: 0.75rem; }
  .nav-toggle { display: block; position: absolute; width: 1px; height: 1px; opacity: 0; }
  .nav-toggle-label { display: flex; justify-content: space-between; align-items: center; }
  .sidebar-nav { display: none; }
  .nav-toggle:checked ~ .sidebar-nav { display: block; }
  main { padding: 1rem; }
  aside li a, aside summary { padding-block: 0.5rem; }
  aside li a .label { white-space: normal; overflow-wrap: anywhere; }
  ul.listing li { flex-wrap: wrap; gap: 0.1rem 0.75rem; }
}
|}
;;

let nav_href (target : Nav.target) =
  match target with
  | Nav.Page path -> view_href path
  | Nav.Folder dir -> browse_href dir
;;

let rec add_nav_item buf (item : Nav.item) =
  let is_folder =
    match item.target with
    | Nav.Folder _ -> true
    | Nav.Page _ -> false
  in
  let classes =
    List.filter_opt
      [ Option.some_if item.current "active"; Option.some_if is_folder "folder" ]
  in
  let cls =
    if List.is_empty classes
    then ""
    else sprintf " class=\"%s\"" (String.concat ~sep:" " classes)
  in
  let aria =
    match item.current, is_folder with
    | false, _ -> ""
    | true, false -> " aria-current=\"page\""
    | true, true -> " aria-current=\"location\""
  in
  let count =
    match item.count with
    | Some n -> sprintf "<span class=\"count\">%d</span>" n
    | None -> ""
  in
  Buffer.add_string
    buf
    (sprintf
       "<li><a%s%s href=\"%s\" title=\"%s\"><span class=\"label\">%s</span>%s</a>"
       cls
       aria
       (nav_href item.target)
       (html_escape item.tooltip)
       (html_escape item.label)
       count);
  if not (List.is_empty item.children)
  then (
    Buffer.add_string buf "<ul class=\"sub\">";
    List.iter item.children ~f:(add_nav_item buf);
    Buffer.add_string buf "</ul>");
  Buffer.add_string buf "</li>"
;;

let add_nav_section buf (section : Nav.section) =
  let heading = html_escape section.heading in
  if section.collapsible
  then
    Buffer.add_string
      buf
      (sprintf
         "<details class=\"nav-section\"%s><summary><span>%s</span><span \
          class=\"count\">%d</span></summary><ul>"
         (if section.expanded then " open" else "")
         heading
         section.total)
  else
    Buffer.add_string
      buf
      (sprintf "<section class=\"nav-section\"><h2>%s</h2><ul>" heading);
  List.iter section.items ~f:(add_nav_item buf);
  Buffer.add_string
    buf
    (if section.collapsible then "</ul></details>" else "</ul></section>")
;;

(* Without scripts: native <details> folds secondary sections, and on narrow
   screens a checkbox toggles the whole list so content is not pushed below it. *)
let render_sidebar ~docs ~here ~query =
  let buf = Buffer.create 8192 in
  Buffer.add_string buf "<aside>";
  Buffer.add_string
    buf
    {|<div class="brand"><a href="/view/wiki/index.md">moneymachine wiki</a></div>|};
  Buffer.add_string
    buf
    (sprintf
       {|<form class="search" role="search" action="/search" method="get"><input type="search" name="q" value="%s" placeholder="Search docs..." aria-label="Search all documents"/><button type="submit">Go</button></form>|}
       (html_escape query));
  Buffer.add_string
    buf
    {|<input type="checkbox" id="nav-toggle" class="nav-toggle"/><label for="nav-toggle" class="nav-toggle-label"><span>Navigation</span><span aria-hidden="true">&#9776;</span></label>|};
  Buffer.add_string buf {|<nav class="sidebar-nav" aria-label="Wiki">|};
  List.iter (Nav.build ~docs ~here) ~f:(add_nav_section buf);
  Buffer.add_string buf "</nav></aside>";
  Buffer.contents buf
;;

(* Source-only directories have a file listing but no catalog entry. *)
let breadcrumbs ~docs rel =
  let parts = String.split rel ~on:'/' |> List.filter ~f:(Fn.non String.is_empty) in
  let last = List.length parts - 1 in
  let root =
    if List.is_empty parts
    then {|<span aria-current="page">All documents</span>|}
    else {|<a href="/browse">All documents</a>|}
  in
  let crumbs =
    List.mapi parts ~f:(fun i seg ->
      if i = last
      then sprintf {|<span aria-current="page">%s</span>|} (html_escape seg)
      else (
        let dir = String.concat ~sep:"/" (List.take parts (i + 1)) in
        let has_docs =
          List.exists docs ~f:(fun (d : Catalog.doc_entry) ->
            String.is_prefix d.path ~prefix:(dir ^ "/"))
        in
        sprintf
          {|<a href="%s">%s</a>|}
          (if has_docs then browse_href dir else view_href dir)
          (html_escape seg)))
  in
  sprintf
    {|<nav class="crumbs" aria-label="Breadcrumb">%s</nav>|}
    (String.concat
       ~sep:{|<span class="sep" aria-hidden="true">/</span>|}
       (root :: crumbs))
;;

let shell ~docs ~here ~page_title ~topbar ~body_html ?(query = "") () =
  let sidebar = render_sidebar ~docs ~here ~query in
  sprintf
    {|<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width, initial-scale=1"/>
<title>%s — moneymachine wiki</title>
<style>%s</style>
</head>
<body>
<a class="skip-link" href="#content">Skip to content</a>
<div class="layout">
%s
<main id="content">
<header class="topbar">%s</header>
%s
</main>
</div>
</body>
</html>
|}
    (html_escape page_title)
    css
    sidebar
    topbar
    body_html
;;

let render_doc_page ~docs ~rel_path ~title ~markdown =
  let raw_href = "/raw/" ^ url_encode_path rel_path in
  let topbar =
    sprintf
      "%s<span><a href=\"%s\">Raw Markdown</a> &middot; <a href=\"/api/index\">JSON \
       Index</a></span>"
      (breadcrumbs ~docs rel_path)
      raw_href
  in
  let body_html = render_markdown_html markdown in
  shell ~docs ~here:(Some (Nav.Page rel_path)) ~page_title:title ~topbar ~body_html ()
;;

let render_text_page ~docs ~rel_path ~content =
  let raw_href = "/raw/" ^ url_encode_path rel_path in
  let topbar =
    sprintf
      "%s<span><a href=\"%s\">Raw File</a> &middot; <a href=\"/api/index\">JSON \
       Index</a></span>"
      (breadcrumbs ~docs rel_path)
      raw_href
  in
  let lang = Highlight.language_of_path rel_path in
  let highlighted = Highlight.highlight ~lang content in
  let code_html =
    match lang with
    | Some l ->
      let esc = html_escape l in
      sprintf
        {|<pre class="code-block code-file" data-lang="%s"><code class="language-%s">%s</code></pre>|}
        esc
        esc
        highlighted
    | None ->
      sprintf {|<pre class="code-block code-file"><code>%s</code></pre>|} highlighted
  in
  let body_html = sprintf "<h1>%s</h1>%s" (html_escape rel_path) code_html in
  shell ~docs ~here:(Some (Nav.Page rel_path)) ~page_title:rel_path ~topbar ~body_html ()
;;

let render_dir_page ~docs ~rel_dir ~entries =
  let prefix = if String.is_empty rel_dir then "" else rel_dir ^ "/" in
  let items =
    List.map entries ~f:(fun name ->
      let full = prefix ^ name in
      sprintf
        "<li><a href=\"/view/%s\">%s</a></li>"
        (url_encode_path full)
        (html_escape name))
    |> String.concat ~sep:"\n"
  in
  let browse =
    if (Nav.listing ~docs ~dir:rel_dir).doc_count = 0
    then ""
    else sprintf "<a href=\"%s\">Browse documents</a> &middot; " (browse_href rel_dir)
  in
  let topbar =
    sprintf
      "%s<span>%s<a href=\"/api/index\">JSON Index</a></span>"
      (breadcrumbs ~docs rel_dir)
      browse
  in
  let body_html = sprintf "<h1>Index of %s</h1><ul>%s</ul>" (html_escape rel_dir) items in
  shell
    ~docs
    ~here:(Some (Nav.Folder rel_dir))
    ~page_title:("Index: " ^ rel_dir)
    ~topbar
    ~body_html
    ()
;;

let scoped_search_form ~within ~query =
  let hidden =
    if String.is_empty within
    then ""
    else sprintf {|<input type="hidden" name="in" value="%s"/>|} (html_escape within)
  in
  let where = if String.is_empty within then "all documents" else within ^ "/" in
  sprintf
    {|<form class="search" role="search" action="/search" method="get"><input type="search" name="q" value="%s" placeholder="Search %s" aria-label="Search %s"/>%s<button type="submit">Search</button></form>|}
    (html_escape query)
    (html_escape where)
    (html_escape where)
    hidden
;;

(* Directories with more direct documents than this page dated names by month. *)
let browse_page_limit = 100

let render_browse_page ~docs ~dir ~month =
  let listing = Nav.listing ~docs ~dir in
  let heading = if String.is_empty dir then "All documents" else dir ^ "/" in
  let page_row (d : Catalog.doc_entry) =
    sprintf
      "<li><a href=\"%s\">%s</a><span class=\"file\">%s</span></li>"
      (view_href d.path)
      (html_escape d.title)
      (html_escape (Filename.basename d.path))
  in
  let page_list pages =
    sprintf "<ul class=\"listing\">%s</ul>" (String.concat (List.map pages ~f:page_row))
  in
  let month_of_doc (d : Catalog.doc_entry) = Nav.month_of (Filename.basename d.path) in
  let dated, undated =
    List.partition_tf listing.pages ~f:(fun d -> Option.is_some (month_of_doc d))
  in
  let folders_html =
    if List.is_empty listing.folders
    then ""
    else
      List.map listing.folders ~f:(fun (name, count) ->
        let sub = if String.is_empty dir then name else dir ^ "/" ^ name in
        sprintf
          "<li><a href=\"%s\">%s/</a><span class=\"count\">%d</span></li>"
          (browse_href sub)
          (html_escape name)
          count)
      |> String.concat
      |> sprintf "<h2>Folders</h2><ul class=\"listing\">%s</ul>"
  in
  let pages_html =
    match month with
    | Some m ->
      let in_month =
        List.filter dated ~f:(fun d ->
          Option.equal String.equal (month_of_doc d) (Some m))
      in
      sprintf
        "<h2>%s</h2><p class=\"meta\">%d documents &middot; <a href=\"%s\">All \
         months</a></p>%s"
        (html_escape m)
        (List.length in_month)
        (browse_href dir)
        (if List.is_empty in_month
         then "<p>No documents for this month.</p>"
         else page_list in_month)
    | None when List.length listing.pages > browse_page_limit && not (List.is_empty dated)
      ->
      let months =
        List.filter_map dated ~f:month_of_doc
        |> List.sort_and_group ~compare:String.compare
        |> List.filter_map ~f:(function
          | m :: _ as group -> Some (m, List.length group)
          | [] -> None)
        |> List.rev
      in
      let month_rows =
        List.map months ~f:(fun (m, count) ->
          sprintf
            "<li><a href=\"%s?month=%s\">%s</a><span class=\"count\">%d</span></li>"
            (browse_href dir)
            (url_encode_query m)
            (html_escape m)
            count)
        |> String.concat
      in
      sprintf
        "%s<h2>By month</h2><ul class=\"listing\">%s</ul>"
        (if List.is_empty undated then "" else "<h2>Documents</h2>" ^ page_list undated)
        month_rows
    | None ->
      if List.is_empty listing.pages
      then ""
      else "<h2>Documents</h2>" ^ page_list listing.pages
  in
  let overview =
    List.find listing.pages ~f:(fun (d : Catalog.doc_entry) ->
      List.mem [ "index.md"; "README.md" ] (Filename.basename d.path) ~equal:String.equal)
    |> Option.value_map ~default:"" ~f:(fun (d : Catalog.doc_entry) ->
      sprintf
        "<p>Overview: <a href=\"%s\">%s</a></p>"
        (view_href d.path)
        (html_escape d.title))
  in
  let body_html =
    sprintf
      "<h1>%s</h1><p class=\"meta\">%d documents%s</p>%s%s%s%s"
      (html_escape heading)
      listing.doc_count
      (match List.length listing.folders with
       | 0 -> ""
       | n -> sprintf " in %d folders" n)
      (scoped_search_form ~within:dir ~query:"")
      overview
      folders_html
      pages_html
  in
  let topbar =
    sprintf "%s<span><a href=\"/api/index\">JSON Index</a></span>" (breadcrumbs ~docs dir)
  in
  shell ~docs ~here:(Some (Nav.Folder dir)) ~page_title:heading ~topbar ~body_html ()
;;

let render_search_page ~docs ~query ~within ~hits =
  let scope_query =
    if String.is_empty within then "" else "&in=" ^ url_encode_query within
  in
  let api_href = "/api/search?q=" ^ url_encode_query query ^ scope_query in
  let topbar =
    sprintf
      "<span>Search results (%d)</span><span><a href=\"%s\">JSON Results</a></span>"
      (List.length hits)
      (html_escape api_href)
  in
  let scope_html =
    if String.is_empty within
    then ""
    else
      sprintf
        "<p class=\"meta\">Only documents under <a href=\"%s\">%s/</a> &middot; <a \
         href=\"/search?q=%s\">Search everywhere</a></p>"
        (browse_href within)
        (html_escape within)
        (url_encode_query query)
  in
  let items =
    if List.is_empty hits
    then "<p>No matching documentation found.</p>"
    else
      List.map hits ~f:(fun (hit : Catalog.search_hit) ->
        sprintf
          "<li><a href=\"/view/%s\"><strong>%s</strong></a> <small>(%s, line \
           %d)</small><br/><code>%s</code></li>"
          (url_encode_path hit.path)
          (html_escape hit.title)
          (html_escape hit.path)
          hit.line_no
          (html_escape hit.snippet))
      |> String.concat ~sep:"\n"
      |> fun ul -> "<ul>" ^ ul ^ "</ul>"
  in
  let body_html =
    sprintf
      "<h1>Search: %s</h1>%s%s%s"
      (html_escape query)
      scope_html
      (if String.is_empty within then "" else scoped_search_form ~within ~query)
      items
  in
  shell ~docs ~here:None ~page_title:("Search: " ^ query) ~topbar ~body_html ~query ()
;;

let render_error_page ~docs ~code ~message =
  let topbar =
    sprintf
      "<span>HTTP %d</span><span><a href=\"/view/wiki/index.md\">Home</a></span>"
      code
  in
  let body_html = sprintf "<h1>HTTP %d</h1><p>%s</p>" code (html_escape message) in
  shell ~docs ~here:None ~page_title:(sprintf "Error %d" code) ~topbar ~body_html ()
;;
