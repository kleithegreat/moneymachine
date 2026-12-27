open Core

let write root rel data =
  let abs = Filename.concat root rel in
  Core_unix.mkdir_p (Filename.dirname abs);
  Out_channel.write_all abs ~data
;;

let with_temp_dir f =
  let base =
    Filename.concat
      Filename.temp_dir_name
      (sprintf
         "mmwiki-export-%d-%f"
         (Core_unix.getpid () |> Pid.to_int)
         (Core_unix.gettimeofday ()))
  in
  Core_unix.mkdir_p base;
  Exn.protect
    ~f:(fun () -> f base)
    ~finally:(fun () ->
      ignore
        (Core_unix.system (sprintf "rm -rf %s" (Filename.quote base))
         : Core_unix.Exit_or_signal.t))
;;

(* A synthetic repository: wiki pages, an excluded audit/ archive, source
   files, an image, protected data/ and a dotfile. *)
let with_fixture f =
  with_temp_dir (fun base ->
    let root = Filename.concat base "repo" in
    write
      root
      "wiki/index.md"
      "# Hub\n\n\
       [ADR](adrs/0001-pivot.md#decision) [ADRs](adrs/) [Research](research/)\n\
       [Audit](../audit/log.md) [Code](../ops/tool.ml) [Rules](../CLAUDE.md)\n\
       [Gone](missing.md) [Web](https://example.com/a?b=1&c=2) [Top](#hub)\n\
       ![chart](research/media/chart.png) [Data](../data/holdout/x.md)\n";
    write root "wiki/adrs/0001-pivot.md" "# ADR-0001\n\n## Decision\n\nKeep it.\n";
    write root "wiki/research/notes.md" "# Notes\n\nSee [hub](../index.md).\n";
    write root "wiki/research/media/chart.png" "PNG";
    write root "AGENTS.md" "# Agents\n";
    write root "audit/log.md" "# Audit log\n";
    write root "ops/tool.ml" "let () = ()\n";
    write root "data/holdout/x.md" "# Sealed\n";
    write root ".keys.env" "SECRET=1\n";
    Core_unix.symlink ~target:"AGENTS.md" ~link_name:(Filename.concat root "CLAUDE.md");
    let cfg : Mmwiki.Export.config =
      { root
      ; out = Filename.concat base "site"
      ; repo_url = "https://github.com/o/r"
      ; branch = "main"
      ; base_path = "/r/"
      ; excluded = [ "audit" ]
      }
    in
    f cfg)
;;

let hrefs html =
  List.concat_map [ " href=\""; " src=\""; " action=\"" ] ~f:(fun pattern ->
    String.substr_index_all html ~may_overlap:false ~pattern
    |> List.map ~f:(fun i ->
      let start = i + String.length pattern in
      start, String.sub html ~pos:start ~len:(String.index_from_exn html start '"' - start)))
  |> List.sort ~compare:(fun (a, _) (b, _) -> Int.compare a b)
  |> List.map ~f:snd
;;

let%expect_test "relative_href walks between site directories" =
  List.iter
    [ "wiki/index.html", "wiki/adrs/a.html"
    ; "wiki/adrs/a.html", "wiki/index.html"
    ; "browse/wiki/index.html", "AGENTS.html"
    ; "search.html", "wiki/index.html"
    ; "wiki/a.html", "wiki/a.html"
    ]
    ~f:(fun (from, target) ->
      printf "%s -> %s = %s\n" from target (Mmwiki.Export.relative_href ~from ~target));
  [%expect
    {|
    wiki/index.html -> wiki/adrs/a.html = adrs/a.html
    wiki/adrs/a.html -> wiki/index.html = ../index.html
    browse/wiki/index.html -> AGENTS.html = ../../AGENTS.html
    search.html -> wiki/index.html = wiki/index.html
    wiki/a.html -> wiki/a.html = a.html
    |}]
;;

let%expect_test "export writes the site and rewrites every link off the server" =
  with_fixture (fun cfg ->
    let summary = Mmwiki.Export.export cfg in
    printf
      "pages=%d browse=%d assets=%d missing=%s\n"
      summary.pages
      summary.browse_pages
      summary.assets
      (Sexp.to_string [%sexp (summary.missing : (string * string) list)]);
    let rec files dir =
      Sys_unix.ls_dir (Filename.concat cfg.out dir)
      |> List.concat_map ~f:(fun name ->
        let path = Filename.concat dir name in
        match
          Sys_unix.is_directory ~follow_symlinks:false (Filename.concat cfg.out path)
        with
        | `Yes -> files path
        | `No -> [ path ]
        | `Unknown -> failwith path)
    in
    files "." |> List.sort ~compare:String.compare |> List.iter ~f:print_endline;
    let index = In_channel.read_all (Filename.concat cfg.out "wiki/index.html") in
    let body_start = String.substr_index_exn index ~pattern:"<h1" in
    hrefs (String.drop_prefix index body_start) |> List.iter ~f:print_endline;
    let leaks =
      List.filter (hrefs index) ~f:(fun h ->
        List.exists [ "/view/"; "/raw/"; "/browse"; "/search"; "/api/" ] ~f:(fun p ->
          String.is_prefix h ~prefix:p))
    in
    printf "server routes left: %d\n" (List.length leaks));
  [%expect
    {|
    pages=4 browse=4 assets=1 missing=((wiki/index.html wiki/missing.md))
    ./.nojekyll
    ./404.html
    ./AGENTS.html
    ./api/index.json
    ./browse/index.html
    ./browse/wiki/adrs/index.html
    ./browse/wiki/index.html
    ./browse/wiki/research/index.html
    ./index.html
    ./search-index.json
    ./search.html
    ./wiki/adrs/0001-pivot.html
    ./wiki/index.html
    ./wiki/research/media/chart.png
    ./wiki/research/notes.html
    #hub
    adrs/0001-pivot.html#decision
    ../browse/wiki/adrs/index.html
    ../browse/wiki/research/index.html
    https://github.com/o/r/blob/main/audit/log.md
    https://github.com/o/r/blob/main/ops/tool.ml
    ../AGENTS.html
    https://github.com/o/r/blob/main/wiki/missing.md
    https://example.com/a?b=1&amp;c=2
    #hub
    research/media/chart.png
    https://github.com/o/r/blob/main/data/holdout/x.md
    server routes left: 0
    |}]
;;

let%expect_test "history ranks last globally and stays searchable by folder" =
  with_fixture (fun cfg ->
    write cfg.root "wiki/progress.md" "# Today\n\nReview buybacks.\n";
    write cfg.root "wiki/research/agenda.md" "# Queue\n\nScreen buybacks.\n";
    write cfg.root "wiki/research/library/buybacks.md" "# Buybacks\n";
    write cfg.root "audit/buybacks.md" "# Buybacks\n";
    let search within =
      Mmwiki.Catalog.search_in ~root:cfg.root ~query:"buybacks" ~within
      |> List.iter ~f:(fun hit -> print_endline hit.path)
    in
    search "";
    search "wiki/research";
    search "audit";
    ignore (Mmwiki.Export.export cfg : Mmwiki.Export.summary);
    let open Yojson.Safe.Util in
    Yojson.Safe.from_file (Filename.concat cfg.out "search-index.json")
    |> to_list
    |> List.iter ~f:(fun row ->
      if to_bool (member "historical" row)
      then print_endline (to_string (member "path" row))));
  [%expect
    {|
    wiki/progress.md
    wiki/research/agenda.md
    wiki/research/library/buybacks.md
    audit/buybacks.md
    wiki/research/library/buybacks.md
    wiki/research/agenda.md
    audit/buybacks.md
    wiki/research/library/buybacks.md
    |}]
;;

let%expect_test "the 404 page resolves from the site root and refuses a dirty output" =
  List.iter [ "/r/"; "/" ] ~f:(fun base_path ->
    with_fixture (fun cfg ->
      let cfg = { cfg with base_path } in
      ignore (Mmwiki.Export.export cfg : Mmwiki.Export.summary);
      let page = In_channel.read_all (Filename.concat cfg.out "404.html") in
      let base = List.hd_exn (hrefs page) in
      let home =
        List.find_exn (hrefs page) ~f:(String.is_suffix ~suffix:"wiki/index.html")
      in
      printf "base_path=%s base=%s home=%s\n" base_path base home;
      match Mmwiki.Export.export cfg with
      | _ -> print_endline "second export overwrote the site"
      | exception Failure msg ->
        print_endline (String.substr_replace_all msg ~pattern:cfg.out ~with_:"OUT")));
  [%expect
    {|
    base_path=/r/ base=/r/ home=wiki/index.html
    export: output directory OUT is not empty
    base_path=/ base=/ home=wiki/index.html
    export: output directory OUT is not empty
    |}]
;;
