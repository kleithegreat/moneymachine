(* The ingestion command line (ingest/__main__.py's commands, in OCaml):
   - [mmingest datalayer-record OUT_DIR [--feeds FILE] [--keys FILE]]: the data layer recorder, until SIGTERM;
   - [mmingest archive-fetch START END COIN... [--hours H...] [--max-dollars X] [--root DIR]]: fetch Hyperliquid
     book archive days [START, END) for the coins and parse them (requester pays; at most $1 unless given);
   - [mmingest license-class SOURCE] and [mmingest allowlist [--source S] [--retrieval] [--license L]...]:
     the terms registry, one answer per line.
   Paths default to the repository layout relative to the working directory, as the image runs in /app/repo. *)

let usage () =
  prerr_endline
    "usage: mmingest datalayer-record OUT_DIR [--feeds FILE] [--keys FILE]\n\
    \       mmingest archive-fetch START END COIN... [--hours H...] [--max-dollars X] \
     [--root DIR]\n\
    \       mmingest license-class SOURCE [--registry FILE]\n\
    \       mmingest allowlist [--source S] [--retrieval] [--license L]... [--registry \
     FILE]";
  exit 2
;;

(* Positional arguments, then each option with the values that follow it up to the next option. *)
let split args =
  let rec go pos opts current = function
    | [] ->
      let opts =
        match current with
        | Some (k, vs) -> (k, List.rev vs) :: opts
        | None -> opts
      in
      List.rev pos, List.rev opts
    | a :: rest when String.starts_with ~prefix:"--" a ->
      let opts =
        match current with
        | Some (k, vs) -> (k, List.rev vs) :: opts
        | None -> opts
      in
      go pos opts (Some (a, [])) rest
    | a :: rest ->
      (match current with
       | Some (k, vs) -> go pos opts (Some (k, a :: vs)) rest
       | None -> go (a :: pos) opts None rest)
  in
  go [] [] None args
;;

let one opts name =
  match List.filter (fun (k, _) -> k = name) opts with
  | [] -> None
  | [ (_, [ v ]) ] -> Some v
  | _ -> usage ()
;;

let check_known opts known =
  List.iter (fun (k, _) -> if not (List.mem k known) then usage ()) opts
;;

let () =
  match Array.to_list Sys.argv |> List.tl with
  | "datalayer-record" :: rest ->
    let pos, opts = split rest in
    check_known opts [ "--feeds"; "--keys" ];
    (match pos with
     | [ out_dir ] ->
       Ingest.Datalayer.main
         ?feeds_path:(one opts "--feeds")
         ?keys_path:(one opts "--keys")
         out_dir
     | _ -> usage ())
  | "archive-fetch" :: rest ->
    let pos, opts = split rest in
    check_known opts [ "--hours"; "--max-dollars"; "--root" ];
    Random.self_init ();
    (match pos with
     | start :: stop :: (_ :: _ as coins) ->
       let hours =
         match List.assoc_opt "--hours" opts with
         | Some (_ :: _ as hs) -> Some (List.map int_of_string hs)
         | Some [] -> usage ()
         | None -> None
       in
       (try
          Ingest.Archive.main
            ?hours
            ?max_dollars:(Option.map float_of_string (one opts "--max-dollars"))
            ?root:(one opts "--root")
            start
            stop
            coins
        with
        | Ingest.Archive.Refused msg ->
          prerr_endline ("refused: " ^ msg);
          exit 1)
     | _ -> usage ())
  | "license-class" :: rest ->
    let pos, opts = split rest in
    check_known opts [ "--registry" ];
    (match pos with
     | [ source ] ->
       print_endline (Ingest.Terms.license_class ?path:(one opts "--registry") source)
     | _ -> usage ())
  | "allowlist" :: rest ->
    let pos, opts = split rest in
    check_known opts [ "--source"; "--retrieval"; "--license"; "--registry" ];
    if pos <> [] then usage ();
    let retrieval =
      match List.assoc_opt "--retrieval" opts with
      | Some [] -> true
      | Some _ -> usage ()
      | None -> false
    in
    let licenses =
      List.concat_map (fun (k, vs) -> if k = "--license" then vs else []) opts
    in
    Ingest.Terms.allowlist
      ?source:(one opts "--source")
      ~retrieval
      ?allowed_licenses:(if List.mem_assoc "--license" opts then Some licenses else None)
      ?path:(one opts "--registry")
      ()
    |> List.iter print_endline
  | _ -> usage ()
;;
