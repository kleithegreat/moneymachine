(* Read-only cutover audit CLI for SQLite forecast ledgers (wiki/systems/ledger.md). *)

open Ledger

let usage () =
  prerr_endline "usage: ledger-audit [--allow-unsafe] DB_PATH";
  exit 1
;;

let parse_args argv =
  let n = Array.length argv in
  let rec go i allow_unsafe path flags_done =
    if i >= n
    then allow_unsafe, path
    else (
      let arg = argv.(i) in
      if (not flags_done) && arg = "--"
      then go (i + 1) allow_unsafe path true
      else if (not flags_done) && arg = "--allow-unsafe"
      then go (i + 1) true path false
      else if (not flags_done) && String.length arg > 0 && arg.[0] = '-'
      then usage ()
      else (
        match path with
        | None -> go (i + 1) allow_unsafe (Some arg) flags_done
        | Some _ -> usage ()))
  in
  match go 1 false None false with
  | allow_unsafe, Some path when path <> "" -> allow_unsafe, path
  | _ -> usage ()
;;

let () =
  let allow_unsafe, path = parse_args Sys.argv in
  match audit_db path with
  | Ok report ->
    print_endline (Yojson.Safe.pretty_to_string (audit_to_json report));
    if report.cutover_safe || allow_unsafe then exit 0 else exit 2
  | Error err ->
    prerr_endline ("ledger-audit: " ^ error_to_string err);
    exit 1
;;
