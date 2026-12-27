(* The freeze takes report.json and source.json only as ibit_handoff closed them: before it
   seals, and again in every command that opens a sealed freeze. Most fields of the two are
   compared with nothing else, so an edit there shows in the closing hash alone. A freeze
   sealed over such an edit is written here by hand, with a record, an approval, a
   provenance and a signature that all name it. *)

open Repair_kit
open Repair_path

let m = Fx.build Fx.default

(* ---- The two files, closed as ibit_handoff closes them ---- *)

let hash = "output_sha256"
let str s = `String s
let text l = Yojson.Safe.pretty_to_string (`Assoc l) ^ "\n"
let closed l = text (l @ [ hash, str (sha (text l)) ])
let assoc s = Yojson.Safe.Util.to_assoc (Yojson.Safe.from_string s)
let fields s = List.remove_assoc hash (assoc s)
let hash_of s = List.assoc hash (assoc s)

(* The fixture's files, with the fields a real run has and nothing compares. *)
let intact =
  let f = source_run m in
  let add k more = function
    | k', `Assoc l when k' = k -> k', `Assoc (l @ more)
    | x -> x
  in
  let report =
    List.map
      (add "witness" [ "legs", `Int 24_000; "tid_reuse", `Int 0 ])
      (fields f.report)
    @ [ "options", `Assoc [ "license", str "synthetic"; "rev", str (String.make 40 'b') ]
      ; "files", `Assoc [ "fills", `Int 5_088; "bytes", `Int 2_001_154_511 ]
      ]
  and source =
    List.map
      (function
        | "hours", `List l ->
          ( "hours"
          , `List
              (List.mapi
                 (fun i -> function
                    | `Assoc h ->
                      `Assoc
                        (h
                         @ [ "lines", `Int (10 + (i mod 50))
                           ; ( "compressed"
                             , `Assoc
                                 [ "sha256", str (sha (string_of_int i))
                                 ; "bytes", `Int (4_000 + i)
                                 ] )
                           ])
                    | _ -> assert false)
                 l) )
        | x -> x)
      (fields f.source)
  in
  { f with report = closed report; source = closed source }
;;

let get (f : Ibit_pretarget.files) = function
  | `Report -> f.report
  | `Source -> f.source
;;

let set (f : Ibit_pretarget.files) w s =
  match w with
  | `Report -> { f with report = s }
  | `Source -> { f with source = s }
;;

let name = function
  | `Report -> "report.json"
  | `Source -> "source.json"
;;

(* ---- Edits ---- *)

(* A list step takes the first entry. *)
let rec at keys v j =
  match keys, j with
  | [], _ -> v
  | k :: tl, `Assoc l when List.mem_assoc k l ->
    `Assoc (List.map (fun (k', x) -> k', if k' = k then at tl v x else x) l)
  | keys, `List l -> `List (List.mapi (fun i x -> if i = 0 then at keys v x else x) l)
  | _ -> failwith "no such field"
;;

(* The value changed, the closing hash left as it was. *)
let edit w what keys v =
  let s = get intact w in
  let e = text (Yojson.Safe.Util.to_assoc (at keys v (Yojson.Safe.from_string s))) in
  if e = s then failwith ("nothing was edited: " ^ what);
  w, what, e
;;

(* Compared with nothing but the hash. *)
let unseen =
  [ edit `Report "another license" [ "options"; "license" ] (str "local-use")
  ; edit `Report "another count of witness legs" [ "witness"; "legs" ] (`Int 23_999)
  ; edit `Report "a reused trade number counted" [ "witness"; "tid_reuse" ] (`Int 1)
  ; edit `Report "another total of bytes" [ "files"; "bytes" ] (`Int 1)
  ; edit `Report "another commit" [ "options"; "rev" ] (str (String.make 40 'c'))
  ; edit
      `Source
      "another hash of a compressed file"
      [ "hours"; "compressed"; "sha256" ]
      (str (sha "x"))
  ; edit
      `Source
      "another size of a compressed file"
      [ "hours"; "compressed"; "bytes" ]
      (`Int 1)
  ; edit `Source "another count of lines" [ "hours"; "lines" ] (`Int 1)
  ]
;;

(* Compared with the manifest as well. *)
let compared =
  [ edit `Report "another count of matches" [ "witness"; "matches" ] (`Int 12_001)
  ; edit `Report "another count of buys" [ "witness"; "buys" ] (`Int 6_001)
  ; edit
      `Source
      "another hash of an hour"
      [ "hours"; "logical"; "sha256" ]
      (str (sha "x"))
  ; edit `Source "another size of an hour" [ "hours"; "logical"; "bytes" ] (`Int 2_345)
  ; edit `Source "another witness digest" [ "witness"; "match_digest" ] (str (sha "x"))
  ; edit `Source "another manifest" [ "manifest" ] (str (sha "x"))
  ]
;;

let hashless w =
  let s = get intact w in
  let l = fields s in
  let h =
    match hash_of s with
    | `String h -> h
    | _ -> assert false
  in
  let other = get intact (if w = `Report then `Source else `Report) in
  let last v = text (l @ [ hash, v ]) in
  List.map
    (fun (what, e) ->
       if e = s then failwith ("nothing was edited: " ^ what);
       w, what, e)
    [ "no hash", text l
    ; "a null hash", last `Null
    ; "an empty hash", last (str "")
    ; "a number for a hash", last (`Int 1)
    ; "a hash cut short", last (str (String.sub h 0 63))
    ; "the hash in capitals", last (str (String.uppercase_ascii h))
    ; ( "a hash with one other digit"
      , last
          (str
             (String.mapi
                (fun i c -> if i > 0 then c else if c = '0' then '1' else '0')
                h)) )
    ; "the hash of the other file", last (hash_of other)
    ; "the hash under another name", text (l @ [ "sha256", str h ])
    ; "the hash first", text ((hash, str h) :: l)
    ; ( "two hashes, a wrong one first"
      , text (((hash, str (sha "x")) :: l) @ [ hash, str h ]) )
    ; "a field after the hash", text (l @ [ hash, str h; "note", str "kept" ])
    ; "a second line end", s ^ "\n"
    ; "a comment in front", "/* note */" ^ s
    ; "the spacing gone", Yojson.Safe.to_string (`Assoc (assoc s)) ^ "\n"
    ]
;;

(* One digit or small letter replaced, the text still JSON. *)
let random w count =
  let r = Random.State.make [| 1224; Hashtbl.hash (name w) |] in
  let s = get intact w in
  let rec go n acc =
    if n = 0
    then acc
    else (
      let i = Random.State.int r (String.length s) in
      match s.[i] with
      | ('1' .. '8' | 'a' .. 'y') as c ->
        let e =
          String.mapi (fun j c' -> if j = i then Char.chr (Char.code c + 1) else c') s
        in
        (match Yojson.Safe.from_string e with
         | _ -> go (n - 1) ((w, Printf.sprintf "byte %d" i, e) :: acc)
         | exception Yojson.Json_error _ -> go n acc)
      | _ -> go n acc)
  in
  go count []
;;

(* ---- Before sealing ---- *)

let sealed_names =
  [ "manifest.txt"; "report.json"; "source.json"; "config.json"; "pretarget.json" ]
;;

let unsealed files =
  let out = temp () in
  let code = seal files ~out in
  code <> 0 && not (List.exists (fun n -> Ibit_outputs.taken (out // n)) sealed_names)
;;

let before_sealing () =
  List.iter
    (fun (w, what, e) ->
       check
         (Printf.sprintf "%s with %s seals nothing" (name w) what)
         (unsealed (set intact w e)))
    (unseen @ compared @ hashless `Report @ hashless `Source);
  List.iter
    (fun w ->
       let bad =
         List.filter (fun (_, _, e) -> not (unsealed (set intact w e))) (random w 40)
       in
       check
         (Printf.sprintf
            "%s: 40 random one-character edits, %d of them sealed"
            (name w)
            (List.length bad))
         (bad = []))
    [ `Report; `Source ];
  check
    "the two files' hashes exchanged seal nothing"
    (unsealed
       { intact with
         report = text (fields intact.report @ [ hash, hash_of intact.source ])
       ; source = text (fields intact.source @ [ hash, hash_of intact.report ])
       });
  (* A good hash is no substitute for the manifest. *)
  List.iter
    (fun (w, what, e) ->
       check
         (Printf.sprintf "%s with %s and its hash made again seals nothing" (name w) what)
         (unsealed (set intact w (closed (fields e)))))
    compared;
  (* A refusal leaves nothing in the way of the right files. *)
  let out = temp () in
  let refused = temp () in
  let _ = seal { intact with source = text (fields intact.source) } ~out:refused in
  check "the right files seal" (seal intact ~out = 0);
  check
    "and seal where the wrong ones were refused, with the same record"
    (seal intact ~out:refused = 0
     && read (refused // "pretarget.json") = read (out // "pretarget.json"))
;;

(* ---- A freeze sealed over an edit ---- *)

let replace_all ~old ~by s =
  let n = String.length old in
  let b = Buffer.create (String.length s) in
  let rec go i =
    if i >= String.length s
    then Buffer.contents b
    else if i + n <= String.length s && String.sub s i n = old
    then (
      Buffer.add_string b by;
      go (i + n))
    else (
      Buffer.add_char b s.[i];
      go (i + 1))
  in
  go 0
;;

let copy t =
  let c = make () in
  List.iter
    (fun (a, b) -> Array.iter (fun f -> write (b // f) (read (a // f))) (Sys.readdir a))
    [ t.freeze, c.freeze; t.normalized, c.normalized ];
  c
;;

(* [t]'s run as it would stand had these files been sealed: every later file names them.
   The log, pages and quotes are [t]'s own. *)
let resealed t (files : Ibit_pretarget.files) =
  let c = copy t in
  write (c.freeze // "report.json") files.report;
  write (c.freeze // "source.json") files.source;
  let witness = List.assoc "witness" (assoc files.report) in
  let record =
    List.map
      (function
        | "report_sha256", _ -> "report_sha256", str (sha files.report)
        | "source_sha256", _ -> "source_sha256", str (sha files.source)
        | "witness", _ -> "witness", witness
        | x -> x)
      (assoc (read (t.freeze // "pretarget.json")))
  in
  write
    (c.freeze // "pretarget.json")
    (Yojson.Safe.pretty_to_string ~std:true (`Assoc record) ^ "\n");
  write c.approval (approval (identity c));
  let p = read (t.normalized // "provenance.txt") in
  let mark = "section output\t1\nsha256\t" in
  let p = String.sub p 0 (String.length p - String.length mark - 65) in
  let p =
    replace_all ~old:(identity t) ~by:(identity c) p
    |> replace_all ~old:(sha (read t.approval)) ~by:(sha (read c.approval))
  in
  let p = p ^ mark ^ sha p ^ "\n" in
  write (c.normalized // "provenance.txt") p;
  write
    (c.normalized // "report.json")
    (closed
       (List.map
          (function
            | "provenance_sha256", _ -> "provenance_sha256", str (sha p)
            | x -> x)
          (fields (read (t.normalized // "report.json")))));
  sign c;
  { c with pages = t.pages; log = t.log; supplement = t.supplement }
;;

(* Exit 3 with nothing opened but the freeze and the approval, and nothing written but the
   judge's HOLD. *)
let refuses c (cmd, run) =
  let events = if cmd = "judge" then c.events else temp () in
  let normalized = if cmd = "normalize" then temp () else c.normalized in
  let c' = { c with events; normalized; planned = temp () } in
  let shot () = List.map snapshot [ c.freeze; c'.normalized; c'.planned; c'.events ] in
  let before = shot () in
  let code, _ = run c' in
  let opened =
    List.filter (fun p -> p <> c.approval && Filename.dirname p <> c.freeze) !seen
  in
  let held =
    cmd <> "judge"
    || (field c [ "verdict" ] = str "HOLD"
        && field c [ "targets_requested" ] = `Bool false)
  in
  if not (code = 3 && opened = [] && shot () = before && held)
  then
    Printf.printf
      "     exit %d, %d other files opened, %s\n"
      code
      (List.length opened)
      (if shot () = before then "nothing written" else "files written");
  code = 3 && opened = [] && shot () = before && held
;;

let after_sealing t =
  (* The hand-made run is as good as the tools' own when nothing was edited. *)
  let same = resealed t intact in
  check
    "the run rebuilt by hand over the right files is byte for byte the tools' own"
    (List.for_all
       (fun (a, b) -> snapshot a = snapshot b)
       [ t.freeze, same.freeze; t.normalized, same.normalized ]
     && read t.approval = read same.approval);
  let pick w what = List.find (fun (_, n, _) -> n = what) (hashless w) in
  let on what files =
    let c = { (resealed t files) with events = t.events } in
    List.iter
      (fun ((cmd, _) as run) ->
         check (Printf.sprintf "sealed over %s: %s stops" what cmd) (refuses c run))
      commands
  in
  List.iter
    (fun (w, what, e) -> on (Printf.sprintf "%s with %s" (name w) what) (set intact w e))
    (unseen
     @ List.concat_map
         (fun w ->
            List.map
              (pick w)
              [ "no hash"
              ; "a null hash"
              ; "a hash with one other digit"
              ; "a second line end"
              ])
         [ `Report; `Source ]);
  List.iter
    (fun (w, what, e) ->
       on
         (Printf.sprintf "%s with %s and its hash made again" (name w) what)
         (set intact w (closed (fields e))))
    compared
;;

let () =
  let own = Ibit_outputs.own_json in
  check
    "the closing hash here is the tools' own"
    (own "mm-ibit-handoff/1" intact.report && own "mm-ibit-source/1" intact.source);
  before_sealing ();
  let t = make () in
  check "a genuine run seals" (seal intact ~out:t.freeze = 0);
  write t.approval (approval (identity t));
  check "plans" (fst (plan t) = 0);
  respond t m ~age_ns:(fun _ _ -> 1_000_000_000);
  check "normalizes" (fst (normalize t) = 0);
  sign t;
  check "exports" (fst (export t) = 0);
  let _, reads = judge t in
  check
    "and is judged on all its 137 sessions"
    (List.length reads = 137 && field t [ "target"; "sessions_refused" ] = `Int 0);
  after_sealing t;
  finish ()
;;
