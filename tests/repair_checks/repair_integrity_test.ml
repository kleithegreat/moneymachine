(* An output edited in place is not ibit_handoff's own, however well the edit keeps its
   form. The first three edits are the ones reported on December 24; the rest change one
   character of one value. Alone or beside the other two outputs, the file must survive a
   plain run, --resume and --restart. *)

open Repair_kit

let exe = Sys.argv.(1)
let day = date 2026 4 6
let days = [ day; day + 1 ]
let sessions = sessions [ day ]
let names = [ "report.json"; "manifest.txt"; "source.json" ]

let input =
  store Plain days (fun h ->
    if h.kind = Ibit_replay.Fills && h.hour > 0
    then (
      let start = (h.date * day_ms) + (h.hour * 3_600_000) in
      List.init 200 (fun i ->
        let e = start + (i * 15_000) in
        block ~number:(e / 1000) ~k:(e + 100) ~e [ trade ~sz:"0.1" e ((e / 1000) + i) ]))
    else [])
;;

let args out = input @ identity ~sessions ~out

let whole =
  let out = temp () in
  let r = run exe (args out) in
  if r.code <> 3 then failwith r.err;
  List.map (fun n -> n, read (out // n)) names
;;

let own n = List.assoc n whole
let member = Yojson.Safe.Util.member
let canonical j = Yojson.Safe.pretty_to_string j ^ "\n"

(* [f] applied to the value at a path, field order and layout kept. *)
let rec at keys f j =
  match keys, j with
  | [], _ -> f j
  | k :: tl, `Assoc l ->
    `Assoc (List.map (fun (k', v) -> k', if k' = k then at tl f v else v) l)
  | _ -> failwith "no such field"
;;

let digit s =
  let i = ref 0 in
  while
    not
      (match s.[!i] with
       | '0' .. '9' -> true
       | _ -> false)
  do
    incr i
  done;
  String.mapi (fun j c -> if j <> !i then c else if c = '9' then '8' else '9') s
;;

let edited n keys f =
  let j = Yojson.Safe.from_string (own n) in
  let s = canonical (at keys f j) in
  if s = own n then failwith "nothing was edited";
  s
;;

let first_empty = function
  | `List l ->
    let seen = ref false in
    `List
      (List.map
         (fun h ->
            if
              (not !seen)
              && Yojson.Safe.Util.to_int (member "bytes" (member "logical" h)) = 0
            then (
              seen := true;
              at [ "logical"; "bytes" ] (Fun.const (`Int 1)) h)
            else h)
         l)
  | _ -> failwith "hours"
;;

let reported =
  [ ( "report.json"
    , "its license changed"
    , edited "report.json" [ "options"; "license" ] (Fun.const (`String "local-use")) )
  ; ( "source.json"
    , "a digit of its match digest changed"
    , edited "source.json" [ "witness"; "match_digest" ] (function
        | `String s -> `String (digit s)
        | _ -> failwith "digest") )
  ; ( "source.json"
    , "a byte count changed from 0 to 1"
    , edited "source.json" [ "hours" ] first_empty )
  ]
;;

(* One letter or digit replaced by another inside a value; the text stays canonical. *)
let random n count =
  let r = Random.State.make [| 1224; String.length n |] in
  let s = own n in
  let rec go k acc =
    if k = 0
    then List.rev acc
    else (
      let i = Random.State.int r (String.length s) in
      let c =
        match s.[i] with
        | '1' .. '8' as c -> Some (Char.chr (Char.code c + 1))
        | 'a' .. 'y' as c -> Some (Char.chr (Char.code c + 1))
        | _ -> None
      in
      match c with
      | None -> go k acc
      | Some c ->
        let e = String.mapi (fun j c' -> if j = i then c else c') s in
        (match if n = "manifest.txt" then `Null else Yojson.Safe.from_string e with
         | j when n = "manifest.txt" || canonical j = e ->
           go (k - 1) ((n, Printf.sprintf "byte %d changed" i, e) :: acc)
         | _ | (exception _) -> go k acc))
  in
  go count []
;;

(* A checkpoint of this very input, to resume or discard. *)
let interrupted () =
  let out = temp ()
  and work = temp ()
  and d = temp () in
  let flags = [ "--work"; work; "--checkpoint-hours"; "1" ] in
  let pid = start exe (args out @ flags) ~out:(d // "o") ~err:(d // "e") in
  while not (Sys.file_exists (work // "checkpoint")) do
    Unix.sleepf 0.001
  done;
  Unix.kill pid Sys.sigkill;
  if snd (Unix.waitpid [] pid) <> WSIGNALED Sys.sigkill then failwith "ended too soon";
  work, flags
;;

let holding files =
  let d = temp () in
  List.iter (fun (n, s) -> write (d // n) s) files;
  d
;;

let kept what files =
  let try_mode mode =
    let d = holding files in
    let work, extra =
      match mode with
      | "plain" -> [], []
      | mode ->
        let w, flags = interrupted () in
        [ w ], flags @ [ mode ]
    in
    let shot () = List.map snapshot (d :: work) in
    let before = shot () in
    let r = run exe (args d @ extra) in
    let same = shot () = before in
    if not (r.code = 2 && same)
    then
      Printf.printf
        "     exit %d, %s\n"
        r.code
        (if same then "nothing changed" else "files changed");
    r.code = 2 && same
  in
  List.map (fun mode ->
    check (what ^ ", " ^ mode ^ ": exit 2, nothing changed") (try_mode mode))
;;

let () =
  let all n s = (n, s) :: List.remove_assoc n whole in
  List.iter
    (fun (n, what, s) ->
       ignore (kept (Printf.sprintf "%s with %s, alone" n what) [ n, s ] [ "plain" ]);
       ignore
         (kept
            (Printf.sprintf "%s with %s, in a whole set" n what)
            (all n s)
            [ "plain"; "--resume"; "--restart" ]))
    reported;
  (* All of the reported edits at once, and both JSON files consistently off. *)
  ignore
    (kept
       "both files edited, in a whole set"
       (List.map
          (fun (n, s) ->
             match List.find_opt (fun (n', _, _) -> n' = n) reported with
             | Some (_, _, e) -> n, e
             | None -> n, s)
          whole)
       [ "plain" ]);
  let renamed n key =
    edited n key (function
      | `String s -> `String (digit s)
      | _ -> failwith "digest")
  in
  ignore
    (kept
       "both files given the same other manifest digest, no manifest"
       [ "report.json", renamed "report.json" [ "manifest"; "digest" ]
       ; "source.json", renamed "source.json" [ "manifest" ]
       ]
       [ "plain" ]);
  let lost n around =
    List.length
      (List.filter
         (fun (n, _, s) ->
            let d = holding (around n s) in
            let before = snapshot d in
            let r = run exe (args d) in
            not (r.code = 2 && snapshot d = before))
         (random n 15))
  in
  let alone n s = [ n, s ] in
  let check_lost n where around =
    let k = lost n around in
    check
      (Printf.sprintf
         "%s %s: 15 random one-character edits, %d of them replaced"
         n
         where
         k)
      (k = 0)
  in
  List.iter
    (fun n ->
       check_lost n "alone" alone;
       check_lost n "in a whole set" all)
    [ "report.json"; "source.json" ];
  check_lost "manifest.txt" "in a whole set" all;
  (* A manifest names no hash of its own. With neither JSON file beside it, an edit that
     still parses cannot be told from an interrupted publication; shown, not judged. *)
  Printf.printf
    "note manifest.txt alone: 15 random one-character edits, %d of them replaced\n"
    (lost "manifest.txt" alone);
  (* What must keep working: whole sets and what an interrupted publication leaves. *)
  List.iter
    (fun (what, gone) ->
       let d = holding (List.filter (fun (n, _) -> not (List.mem n gone)) whole) in
       let r = run exe (args d) in
       check
         ("own outputs, " ^ what ^ ": replaced by the same bytes")
         (r.code = 3 && List.for_all (fun (n, s) -> read_opt (d // n) = Some s) whole))
    [ "whole", []
    ; "no report", [ "report.json" ]
    ; "only source.json", [ "report.json"; "manifest.txt" ]
    ; "only report.json", [ "source.json"; "manifest.txt" ]
    ];
  let work, flags = interrupted () in
  let d = holding (List.remove_assoc "report.json" whole) in
  let r = run exe (args d @ flags @ [ "--resume" ]) in
  check
    "--resume over an interrupted publication: the same bytes, the checkpoint gone"
    (r.code = 3
     && List.for_all (fun (n, s) -> read_opt (d // n) = Some s) whole
     && not (Sys.file_exists (work // "checkpoint")));
  finish ()
;;
