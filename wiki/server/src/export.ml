open Core

type config =
  { root : string
  ; out : string
  ; repo_url : string
  ; branch : string
  ; base_path : string
  ; excluded : string list
  }

type summary =
  { pages : int
  ; browse_pages : int
  ; assets : int
  ; missing : (string * string) list
  }

type ctx =
  { cfg : config
  ; doc_set : String.Hash_set.t
  ; doc_dirs : String.Hash_set.t (** directories with exported documents, [""] included *)
  ; assets : String.Hash_set.t
  ; mutable missing : (string * string) list
  }

let asset_exts = [ ".png"; ".jpg"; ".jpeg"; ".gif"; ".svg"; ".pdf" ]

let is_asset rel =
  let low = String.lowercase rel in
  List.exists asset_exts ~f:(fun ext -> String.is_suffix low ~suffix:ext)
;;

let is_excluded cfg rel =
  List.exists cfg.excluded ~f:(fun ex ->
    String.equal rel ex || String.is_prefix rel ~prefix:(ex ^ "/"))
;;

let site_of_doc rel = String.drop_suffix rel 3 ^ ".html"

let browse_site dir =
  if String.is_empty dir then "browse/index.html" else "browse/" ^ dir ^ "/index.html"
;;

let dir_of rel =
  match String.rsplit2 rel ~on:'/' with
  | Some (dir, _) -> dir
  | None -> ""
;;

let ancestors rel =
  let parts =
    String.split (dir_of rel) ~on:'/' |> List.filter ~f:(Fn.non String.is_empty)
  in
  "" :: List.mapi parts ~f:(fun i _ -> String.concat ~sep:"/" (List.take parts (i + 1)))
;;

(* [None] when the path climbs above the repository root. *)
let normalize path =
  String.split path ~on:'/'
  |> List.fold ~init:(Some []) ~f:(fun acc seg ->
    match acc, seg with
    | None, _ -> None
    | Some stack, ("" | ".") -> Some stack
    | Some [], ".." -> None
    | Some (_ :: rest), ".." -> Some rest
    | Some stack, seg -> Some (seg :: stack))
  |> Option.map ~f:(fun stack -> String.concat ~sep:"/" (List.rev stack))
;;

let relative_href ~from ~target =
  let split p = String.split p ~on:'/' in
  let from_dir = List.drop_last (split from) |> Option.value ~default:[] in
  let target_parts = split target in
  let target_dir = List.drop_last target_parts |> Option.value ~default:[] in
  let file = List.last target_parts |> Option.value ~default:"" in
  let rec drop a b =
    match a, b with
    | x :: xs, y :: ys when String.equal x y -> drop xs ys
    | _ -> a, b
  in
  let up, down = drop from_dir target_dir in
  String.concat ~sep:"/" (List.map up ~f:(Fn.const "..") @ down @ [ file ])
;;

(* Only %XX escapes: a literal '+' in a path is a plus, not a space. *)
let percent_decode s =
  let buf = Buffer.create (String.length s) in
  let n = String.length s in
  let rec go i =
    if i < n
    then
      if
        Char.equal s.[i] '%'
        && i + 2 < n
        && Char.is_hex_digit s.[i + 1]
        && Char.is_hex_digit s.[i + 2]
      then (
        Buffer.add_char
          buf
          (Char.of_int_exn (Int.of_string ("0x" ^ String.sub s ~pos:(i + 1) ~len:2)));
        go (i + 3))
      else (
        Buffer.add_char buf s.[i];
        go (i + 1))
  in
  go 0;
  Buffer.contents buf
;;

let html_unescape s =
  List.fold
    [ "&quot;", "\""; "&#39;", "'"; "&lt;", "<"; "&gt;", ">"; "&amp;", "&" ]
    ~init:s
    ~f:(fun acc (pattern, with_) -> String.substr_replace_all acc ~pattern ~with_)
;;

let has_scheme url =
  match String.index url ':' with
  | None -> false
  | Some i ->
    i > 0
    && Char.is_alpha url.[0]
    && String.for_all (String.prefix url i) ~f:(fun c ->
      Char.is_alphanum c || Char.equal c '+' || Char.equal c '-' || Char.equal c '.')
;;

type target =
  | Site of string
  | Url of string

let github ctx kind rel =
  sprintf "%s/%s/%s/%s" ctx.cfg.repo_url kind ctx.cfg.branch (Render.url_encode_path rel)
;;

(* Mirrors [mmwiki serve]: a directory opens its index.md or README.md, else its
   listing; CLAUDE.md is an alias of AGENTS.md. *)
let repo_target ctx ~page rel =
  let rel = if String.equal rel "CLAUDE.md" then "AGENTS.md" else rel in
  let index_of dir =
    List.find_map [ "index.md"; "README.md" ] ~f:(fun name ->
      let candidate = if String.is_empty dir then name else dir ^ "/" ^ name in
      Option.some_if (Hash_set.mem ctx.doc_set candidate) candidate)
  in
  if Hash_set.mem ctx.doc_set rel
  then Site (site_of_doc rel)
  else (
    let abs =
      if String.is_empty rel then ctx.cfg.root else Filename.concat ctx.cfg.root rel
    in
    match Sys_unix.is_directory ~follow_symlinks:false abs with
    | `Yes ->
      (match index_of rel with
       | Some doc when not (String.is_empty rel) -> Site (site_of_doc doc)
       | Some _ | None ->
         if Hash_set.mem ctx.doc_dirs rel
         then Site (browse_site rel)
         else Url (github ctx "tree" rel))
    | `No | `Unknown ->
      (match Sys_unix.file_exists ~follow_symlinks:false abs with
       | `Yes ->
         let copyable =
           is_asset rel
           && (not (is_excluded ctx.cfg rel))
           && Result.is_ok (Catalog.sanitize_rel_path rel)
           && [%equal: [ `Yes | `No | `Unknown ]]
                (Sys_unix.is_file ~follow_symlinks:false abs)
                `Yes
         in
         if copyable
         then (
           Hash_set.add ctx.assets rel;
           Site rel)
         else Url (github ctx "blob" rel)
       | `No | `Unknown ->
         ctx.missing <- (page, rel) :: ctx.missing;
         Url (github ctx "blob" rel)))
;;

let strip_slashes s = String.strip s ~drop:(Char.equal '/')

(* [None] leaves the attribute as written: fragments, external URLs, and
   anything that does not name a repository path. *)
let resolve ctx ~page ~page_dir url =
  if
    String.is_empty url
    || Char.equal url.[0] '#'
    || has_scheme url
    || String.is_prefix url ~prefix:"//"
  then None
  else (
    let before_frag, frag =
      match String.lsplit2 url ~on:'#' with
      | Some (a, b) -> a, "#" ^ b
      | None -> url, ""
    in
    let path, query =
      match String.lsplit2 before_frag ~on:'?' with
      | Some (a, b) -> a, "?" ^ b
      | None -> before_frag, ""
    in
    let route =
      if String.is_empty path
      then None
      else if Char.equal path.[0] '/'
      then (
        match String.split (String.drop_prefix path 1) ~on:'/' with
        | [ "" ] -> Some (repo_target ctx ~page "wiki/index.md", "")
        | "view" :: rest ->
          normalize (percent_decode (String.concat ~sep:"/" rest))
          |> Option.map ~f:(fun rel -> repo_target ctx ~page rel, "")
        | "raw" :: rest ->
          Some (Url (github ctx "blob" (percent_decode (String.concat ~sep:"/" rest))), "")
        | "browse" :: rest ->
          let dir = strip_slashes (percent_decode (String.concat ~sep:"/" rest)) in
          (* Month views exist only for directories past 100 documents; the
             exported catalog has none, so they fall back to the full listing. *)
          Some
            ( (if Hash_set.mem ctx.doc_dirs dir
               then Site (browse_site dir)
               else Url (github ctx "tree" dir))
            , "" )
        | [ "search" ] | [ "api"; "search" ] -> Some (Site "search.html", query)
        | [ "api"; "index" ] -> Some (Site "api/index.json", "")
        | _ -> None)
      else
        normalize (page_dir ^ "/" ^ percent_decode path)
        |> Option.map ~f:(fun rel -> repo_target ctx ~page rel, "")
    in
    Option.map route ~f:(fun (target, query) ->
      match target with
      | Url u -> u ^ frag
      | Site p ->
        Render.url_encode_path (relative_href ~from:page ~target:p) ^ query ^ frag))
;;

let attr_patterns = [ " href=\""; " src=\""; " action=\"" ]

let rewrite ctx ~page ~page_dir html =
  let n = String.length html in
  let buf = Buffer.create (n + 1024) in
  let next_attr pos =
    List.filter_map attr_patterns ~f:(fun pattern ->
      String.substr_index html ~pos ~pattern
      |> Option.map ~f:(fun i -> i + String.length pattern))
    |> List.min_elt ~compare:Int.compare
  in
  let rec loop pos =
    match next_attr pos with
    | None -> Buffer.add_substring buf html ~pos ~len:(n - pos)
    | Some value_start ->
      (match String.index_from html value_start '"' with
       | None -> Buffer.add_substring buf html ~pos ~len:(n - pos)
       | Some value_end ->
         Buffer.add_substring buf html ~pos ~len:(value_start - pos);
         let raw = String.sub html ~pos:value_start ~len:(value_end - value_start) in
         (match resolve ctx ~page ~page_dir (html_unescape raw) with
          | Some url -> Buffer.add_string buf (Render.html_escape url)
          | None -> Buffer.add_string buf raw);
         loop value_end)
  in
  loop 0;
  Buffer.contents buf
;;

let make_ctx cfg ~docs =
  let doc_set =
    String.Hash_set.of_list (List.map docs ~f:(fun (d : Catalog.doc_entry) -> d.path))
  in
  let doc_dirs =
    String.Hash_set.of_list
      (List.concat_map docs ~f:(fun (d : Catalog.doc_entry) -> ancestors d.path))
  in
  { cfg; doc_set; doc_dirs; assets = String.Hash_set.create (); missing = [] }
;;

let rewrite_page cfg ~docs ~page ~page_dir html =
  rewrite (make_ctx cfg ~docs) ~page ~page_dir html
;;

let write_file ~out rel data =
  let abs = Filename.concat out rel in
  Core_unix.mkdir_p (Filename.dirname abs);
  Out_channel.write_all abs ~data
;;

(* Same scoring as [Catalog.search_in]; documents arrive in catalog order, so
   the array index breaks ties the way category rank does on the server. *)
let search_script =
  {|<script>
(function () {
  var params = new URLSearchParams(location.search);
  var q = (params.get("q") || "").trim();
  var within = (params.get("in") || "").replace(/^\/+|\/+$/g, "");
  var status = document.getElementById("search-status");
  var list = document.getElementById("search-results");
  document.getElementById("search-title").textContent = q ? "Search: " + q : "Search";
  document.querySelectorAll("form.search input[name=q]").forEach(function (box) { box.value = q; });
  if (!q) { status.textContent = "Type a query in the search box."; return; }
  fetch("search-index.json").then(function (r) { return r.json(); }).then(function (docs) {
    var toks = q.toLowerCase().split(/\s+/).filter(Boolean);
    var hits = [];
    docs.forEach(function (d, rank) {
      if (within && d.path.indexOf(within + "/") !== 0) return;
      var tl = d.title.toLowerCase(), pl = d.path.toLowerCase(), header = 0;
      toks.forEach(function (t) {
        if (tl.indexOf(t) >= 0) header += 10;
        if (pl.indexOf(t) >= 0) header += 5;
      });
      var need = header > 0 ? 1 : toks.length, best = null;
      d.lines.forEach(function (line, i) {
        var low = line.toLowerCase();
        var c = toks.filter(function (t) { return low.indexOf(t) >= 0; }).length;
        if (c >= need && c > 0) {
          var s = c * 4 + header;
          if (!best || s > best.score) best = { score: s, line: i + 1, snippet: line.trim() };
        }
      });
      if (!best && header > 0 && toks.every(function (t) { return tl.indexOf(t) >= 0 || pl.indexOf(t) >= 0; }))
        best = { score: header, line: 1, snippet: d.title };
      if (best) { best.doc = d; best.rank = rank; hits.push(best); }
    });
    hits.sort(function (a, b) {
      if (!within && a.doc.historical !== b.doc.historical) return a.doc.historical ? 1 : -1;
      return b.score - a.score || a.rank - b.rank;
    });
    hits = hits.slice(0, 50);
    status.textContent = hits.length + (hits.length === 1 ? " result" : " results") + (within ? " under " + within + "/" : "");
    hits.forEach(function (h) {
      var li = document.createElement("li"), a = document.createElement("a"), strong = document.createElement("strong");
      a.href = h.doc.href; strong.textContent = h.doc.title; a.appendChild(strong); li.appendChild(a);
      var small = document.createElement("small");
      small.textContent = " (" + h.doc.path + ", line " + h.line + ")";
      li.appendChild(small); li.appendChild(document.createElement("br"));
      var code = document.createElement("code");
      code.textContent = h.snippet.length > 180 ? h.snippet.slice(0, 177) + "..." : h.snippet;
      li.appendChild(code); list.appendChild(li);
    });
  }).catch(function () { status.textContent = "Could not load the search index."; });
})();
</script>|}
;;

let search_body =
  {|<h1 id="search-title">Search</h1>
<p class="meta" id="search-status">Searching...</p>
<noscript><p>Search needs JavaScript. <a href="/browse">Browse all documents</a> instead.</p></noscript>
<ul class="search-results" id="search-results"></ul>
|}
  ^ search_script
;;

let redirect_page =
  {|<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8"/>
<meta http-equiv="refresh" content="0; url=wiki/index.html"/>
<title>moneymachine wiki</title>
</head>
<body><p><a href="wiki/index.html">moneymachine wiki</a></p></body>
</html>
|}
;;

let ensure_empty_out out =
  match Sys_unix.is_directory out with
  | `Yes when not (List.is_empty (Sys_unix.ls_dir out)) ->
    failwithf "export: output directory %s is not empty" out ()
  | `Yes | `No | `Unknown -> Core_unix.mkdir_p out
;;

let export cfg =
  ensure_empty_out cfg.out;
  let docs =
    Catalog.discover_docs ~root:cfg.root
    |> List.filter ~f:(fun (d : Catalog.doc_entry) ->
      (not (is_excluded cfg d.path)) && not (String.equal d.path "CLAUDE.md"))
  in
  let ctx = make_ctx cfg ~docs in
  let emit ~page ~page_dir html =
    write_file ~out:cfg.out page (rewrite ctx ~page ~page_dir html)
  in
  let index_rows =
    List.map docs ~f:(fun (d : Catalog.doc_entry) ->
      let markdown = In_channel.read_all (Filename.concat cfg.root d.path) in
      let page = site_of_doc d.path in
      emit
        ~page
        ~page_dir:(dir_of d.path)
        (Render.render_doc_page ~docs ~rel_path:d.path ~title:d.title ~markdown);
      `Assoc
        [ "path", `String d.path
        ; "historical", `Bool (Catalog.is_historical d.path)
        ; "href", `String (Render.url_encode_path page)
        ; "title", `String d.title
        ; "lines", `List (List.map (String.split_lines markdown) ~f:(fun l -> `String l))
        ])
  in
  let dirs = Hash_set.to_list ctx.doc_dirs |> List.sort ~compare:String.compare in
  List.iter dirs ~f:(fun dir ->
    emit
      ~page:(browse_site dir)
      ~page_dir:dir
      (Render.render_browse_page ~docs ~dir ~month:None));
  emit
    ~page:"search.html"
    ~page_dir:""
    (Render.render_page
       ~docs
       ~here:None
       ~page_title:"Search"
       ~topbar_left:"<span>Search</span>"
       ~topbar_right:{|<a href="/api/index">JSON Index</a>|}
       ~body_html:search_body);
  (* GitHub Pages serves 404.html at any depth, so its links resolve from the
     site root through <base>, added after rewriting so the base itself is
     never taken for a server route. *)
  write_file
    ~out:cfg.out
    "404.html"
    (String.substr_replace_first
       (rewrite
          ctx
          ~page:"404.html"
          ~page_dir:""
          (Render.render_error_page ~docs ~code:404 ~message:"page not found"))
       ~pattern:"<head>\n"
       ~with_:(sprintf "<head>\n<base href=\"%s\"/>\n" (Render.html_escape cfg.base_path)));
  write_file ~out:cfg.out "index.html" redirect_page;
  write_file ~out:cfg.out ".nojekyll" "";
  write_file
    ~out:cfg.out
    "api/index.json"
    (Yojson.Safe.pretty_to_string (Catalog.index_to_yojson docs) ^ "\n");
  write_file ~out:cfg.out "search-index.json" (Yojson.Safe.to_string (`List index_rows));
  let assets = Hash_set.to_list ctx.assets |> List.sort ~compare:String.compare in
  List.iter assets ~f:(fun rel ->
    write_file ~out:cfg.out rel (In_channel.read_all (Filename.concat cfg.root rel)));
  { pages = List.length docs
  ; browse_pages = List.length dirs
  ; assets = List.length assets
  ; missing =
      List.rev ctx.missing |> List.dedup_and_sort ~compare:[%compare: string * string]
  }
;;
