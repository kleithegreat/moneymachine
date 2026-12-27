(* Repository checks. Inspect staged blobs by object id, never the corresponding
   working files. The time convention additionally covers unstaged additions. *)
let fail fmt =
  Printf.ksprintf
    (fun msg ->
       prerr_endline msg;
       exit 1)
    fmt
;;

let git args =
  let channel = Unix.open_process_args_in "git" (Array.of_list ("git" :: args)) in
  let output = In_channel.input_all channel in
  match Unix.close_process_in channel with
  | Unix.WEXITED 0 -> output
  | _ -> fail "git %s failed" (List.hd args)
;;

let items args = git args |> String.split_on_char '\000' |> List.filter (( <> ) "")
let starts s prefix = String.starts_with ~prefix s
let ends s suffix = String.ends_with ~suffix s

let category path =
  let under = List.exists (starts path) in
  let is = List.mem path in
  if
    under [ "audit/"; "docs/research/"; "wiki/research/library/" ]
    || is [ "docs/findings.md"; "wiki/research/findings.md" ]
    || (starts path "subprojects/"
        && List.exists (ends path) [ "/whitepaper.tex"; "/whitepaper.pdf" ])
  then "evidence"
  else if
    is [ "AGENTS.md"; "CLAUDE.md"; "GEMINI.md" ]
    || ends path "/SKILL.md"
    || under [ ".cursor"; ".claude/"; ".agents/"; ".github/instructions/" ]
  then "instructions"
  else if is [ "PROGRESS.md"; "wiki/progress.md"; "wiki/coordinator.md" ]
  then "handoff"
  else if
    starts path "docs/"
    || (under [ "subprojects/"; "wiki/research/" ]
        && List.exists (ends path) [ "/proposal.md"; "/feasibility.md" ])
  then "proposal"
  else if starts path "wiki/systems/"
  then "contract"
  else if starts path "wiki/" || path = "README.md" || ends path "/README.md"
  then "reference"
  else "contract"
;;

let inventory revision =
  let emit row =
    let tab = String.index row '\t' in
    let path = String.sub row (tab + 1) (String.length row - tab - 1) in
    if
      List.exists (ends path) [ ".md"; ".txt"; ".tex"; ".pdf"; ".mdc"; ".rst" ]
      || path = ".cursorrules"
      || List.exists
           (starts path)
           [ ".cursor/rules/"; ".claude/"; ".agents/"; ".github/instructions/" ]
    then (
      let size = String.rindex_from row tab ' ' + 1 in
      let kind = if starts row "120000 " then "alias" else category path in
      Printf.printf "%s\t%s\t%s\n" kind (String.sub row size (tab - size)) path)
  in
  List.iter emit (items [ "ls-tree"; "-rlz"; "--end-of-options"; revision ])
;;

let staged () = String.trim (git [ "write-tree" ])
let blob tree path = git [ "cat-file"; "blob"; tree ^ ":" ^ path ]

let check tree base =
  let mode path = git [ "ls-tree"; tree; "--"; path ] in
  if
    not
      (starts (mode "CLAUDE.md") "120000 "
       && blob tree "CLAUDE.md" = "AGENTS.md"
       && starts (mode "AGENTS.md") "100644 ")
  then fail "CLAUDE.md must link to AGENTS.md";
  if
    git [ "ls-files"; "-z"; "--"; "data"; ".keys.env"; ".CLAUDE_CODE_OAUTH_TOKEN_*" ]
    <> ""
  then fail "Do not commit captures or credentials";
  let base =
    String.trim (git [ "rev-parse"; "--verify"; "--end-of-options"; base ^ "^{tree}" ])
  in
  let changes =
    items
      [ "diff"
      ; "--no-renames"
      ; "--name-only"
      ; "-z"
      ; "--diff-filter=MDT"
      ; base
      ; tree
      ; "--"
      ; "audit"
      ]
  in
  (* A deleted [audit/X] is allowed only as a move: [audit/archive/X] holds the
     same mode and blob. Archived paths are under [audit/] too, so they stay
     append-only, and nothing leaves the archive (wiki/adrs/0010-*.md). *)
  let entry rev path =
    let row = git [ "ls-tree"; rev; "--"; path ] in
    match String.index_opt row '\t' with
    | Some tab -> Some (String.sub row 0 tab)
    | None -> None
  in
  let archived path =
    let rest = String.sub path 6 (String.length path - 6) in
    (not (starts path "audit/archive/"))
    && Option.is_some (entry base path)
    && entry tree ("audit/archive/" ^ rest) = entry base path
  in
  List.iter
    (fun path ->
       let kept = mode path <> "" in
       if
         (kept && not (starts (blob tree path) (blob base path)))
         || ((not kept) && not (archived path))
       then fail "%s: append corrections, never replace evidence" path)
    changes
;;

let since = "a71111fa92aee5acb33f73ec5c448d387020d6fd"

let time zone =
  Str.regexp
    ({|\b[0-9][0-9]?:[0-9][0-9]\(:[0-9][0-9]\)?|} ^ "[ \t\r\011\012]*" ^ zone ^ {|\b|})
;;

let utc = time "UTC"
let eastern = time "E[DS]T"

let count regex line =
  let rec loop i n =
    match Str.search_forward regex line i with
    | _ -> loop (Str.match_end ()) (n + 1)
    | exception Not_found -> n
  in
  loop 0 0
;;

let inspect line =
  if String.contains line 'U' && count utc line > count eastern line
  then fail "UTC time without its Eastern time: %s" line
;;

let file ~comments path =
  In_channel.with_open_bin path (fun channel ->
    In_channel.fold_lines
      (fun () line -> if not (comments && starts line "#") then inspect line)
      ()
      channel)
;;

let times () =
  Sys.chdir (String.trim (git [ "rev-parse"; "--show-toplevel" ]));
  let paths = [ "audit"; ":!audit/reviews" ] in
  let diff =
    git
      ([ "diff"
       ; "--no-color"
       ; "--no-ext-diff"
       ; "--find-renames"
       ; since
       ; "--"
       ; "wiki/progress.md"
       ]
       @ paths)
  in
  String.split_on_char '\n' diff
  |> List.iter (fun line ->
    if starts line "+" && not (starts line "+++ ")
    then inspect (String.sub line 1 (String.length line - 1)));
  items ([ "ls-files"; "--others"; "--exclude-standard"; "-z"; "--" ] @ paths)
  |> List.iter (file ~comments:false)
;;

let () =
  match Array.to_list Sys.argv with
  | [ _; "inventory" ] -> inventory "HEAD"
  | [ _; "inventory"; rev ] -> inventory rev
  | [ _; "check" ] -> check (staged ()) "HEAD"
  | [ _; "check"; base ] -> check (staged ()) base
  | [ _; "message"; path ] -> file ~comments:true path
  | [ _; "times"; path ] -> file ~comments:false path
  | [ _; "times" ] -> times ()
  | [ _; "pre-commit" ] ->
    let tree = staged () in
    check tree "HEAD";
    if String.length (blob tree "wiki/progress.md") > 12288
    then fail "wiki/progress.md is over 12 KiB";
    times ()
  | _ ->
    fail
      "usage: guard inventory [rev] | check [base] | times [file] | message file | \
       pre-commit"
;;
