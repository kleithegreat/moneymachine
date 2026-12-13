(* Complement Lean's environment check with a conservative source scan, including
   modules not imported by Engine. See wiki/research/confirmation-wall/index.md. *)
let allowed =
  Str.regexp {|@\[extern "mm2_mpfr_\(exp\|log\)"\]\|@\[export mm2_[A-Za-z0-9_]+\]|}
;;

let forbidden =
  Str.regexp
    {|implemented_by\|@\[[^]]*extern\|\(^\|[^A-Za-z0-9_]\)\(unsafe\|partial\|axiom\)\([^A-Za-z0-9_]\|$\)|}
;;

(* Keep string contents for the attribute allowlist. Comment delimiters inside
   strings must not hide the following code. Preserve source line numbers. *)
let scan file =
  let depth = ref 0
  and quoted = ref false
  and number = ref 0 in
  let line text =
    incr number;
    let n = String.length text in
    let cleaned = Bytes.of_string text in
    let blank i len = Bytes.fill cleaned i len ' ' in
    let rec walk i =
      if i < n
      then (
        let pair a b = i + 1 < n && text.[i] = a && text.[i + 1] = b in
        if !quoted
        then (
          if text.[i] = '"' then quoted := false;
          walk (i + if text.[i] = '\\' then 2 else 1))
        else if pair '/' '-'
        then (
          incr depth;
          blank i 2;
          walk (i + 2))
        else if !depth > 0
        then
          if pair '-' '/'
          then (
            decr depth;
            blank i 2;
            walk (i + 2))
          else (
            blank i 1;
            walk (i + 1))
        else if pair '-' '-'
        then blank i (n - i)
        else (
          if text.[i] = '"' then quoted := true;
          walk (i + 1)))
    in
    walk 0;
    let code = Str.global_replace allowed "" (Bytes.to_string cleaned) in
    match Str.search_forward forbidden code 0 with
    | exception Not_found -> ()
    | _ ->
      Printf.eprintf "FAIL: forbidden escape hatch in %s:%d: %s\n%!" file !number code;
      exit 1
  in
  In_channel.with_open_text file (In_channel.fold_lines (fun () -> line) ())
;;

let rec scan_tree path =
  if Sys.is_directory path
  then (
    let files = Sys.readdir path in
    Array.sort String.compare files;
    Array.iter (fun name -> scan_tree (Filename.concat path name)) files)
  else if Filename.check_suffix path ".lean"
  then scan path
;;

let lake args =
  let pid =
    Unix.create_process
      "lake"
      (Array.of_list ("lake" :: args))
      Unix.stdin
      Unix.stdout
      Unix.stderr
  in
  match snd (Unix.waitpid [] pid) with
  | Unix.WEXITED 0 -> ()
  | Unix.WEXITED code -> exit code
  | _ -> exit 1
;;

let () =
  match Sys.argv with
  | [| _; "--scan"; file |] -> scan file
  | [| _; dir |] ->
    Unix.chdir dir;
    scan "Engine.lean";
    scan_tree "Engine";
    lake [ "build" ];
    lake [ "env"; "lean"; "Axioms.lean" ]
  | _ -> failwith "usage: proof-check LEAN_DIR | --scan FILE"
;;
