(* The optional exclusion of the archive's leading legs, and retransmissions that arrive
   days later. The oracle for exclusion is the same archive with those fills never
   written: every derived row must be the same. Synthetic lines only. *)

open Repair_kit
module R = Ibit_replay

let exe = Sys.argv.(1)
let first = date 2026 4 3
let midnight = first * day_ms
let days = [ first; first + 1; first + 2; first + 3 ]
let monday = first + 3
let hour0 = { R.kind = R.Fills; date = first; hour = 0 }

let go ?(form = Plain) ?(flags = []) ?(days = days) ?(candidates = [ monday ]) lines =
  let out = temp () in
  let r =
    run exe (store form days lines @ identity ~sessions:(sessions candidates) ~out @ flags)
  in
  r, outputs out
;;

let exclude = [ "--leading-legs"; "exclude" ]

let file name outs =
  match List.assoc name outs with
  | Some s -> s
  | None -> ""
;;

let report outs =
  match file "report.json" outs with
  | "" -> `Null
  | s -> Yojson.Safe.from_string s
;;

let hold name (r : ended) = contains r.out ("hold " ^ name ^ ":")

(* What the run derived: the manifest without its input hashes and the exclusion counts,
   and the report without the manifest digests and the same counts. *)
let derived outs =
  let rows =
    String.split_on_char '\n' (file "manifest.txt" outs)
    |> List.filter (fun l -> not (contains l "leading"))
  in
  let rec from_config = function
    | l :: rest when contains l "section config" -> List.map (fun _ -> "") [] @ rest
    | _ :: rest -> from_config rest
    | [] -> []
  in
  let rows =
    List.filter
      (fun l -> not (String.starts_with ~prefix:"section " l))
      (from_config rows)
  in
  let rec strip = function
    | `Assoc l ->
      `Assoc
        (List.filter_map
           (fun (k, v) ->
              if
                contains k "leading"
                || contains k "sha256"
                || List.mem k [ "manifest"; "bytes"; "inputs" ]
              then None
              else Some (k, strip v))
           l)
    | `List l -> `List (List.map strip l)
    | j -> j
  in
  rows, strip (report outs)
;;

let same a b =
  let ra, ja = derived a
  and rb, jb = derived b in
  if not (ra = rb && ja = jb)
  then (
    List.iter
      (fun l -> if not (List.mem l rb) then Printf.printf "     only left:  %s\n" l)
      ra;
    List.iter
      (fun l -> if not (List.mem l ra) then Printf.printf "     only right: %s\n" l)
      rb;
    let sub k = at ja [ k ] = at jb [ k ] in
    List.iter
      (fun k ->
         if not (sub k)
         then
           Printf.printf
             "     report %s: %s\n       vs %s\n"
             k
             (Yojson.Safe.to_string (at ja [ k ]))
             (Yojson.Safe.to_string (at jb [ k ])))
      [ "witness"; "replay"; "admissions"; "sessions"; "support"; "holds" ]);
  ra <> [] && ra = rb && ja = jb
;;

let count outs = int_at (report outs) [ "witness"; "leading_legs_excluded" ]

(* ---- The reported case ---- *)

(* A block of April 2 received on April 3, then an April 3 fill that uses its tid. *)
let reported leading =
  let tid = 77 in
  fun h ->
    if h = hour0
    then
      [ block
          ~k:(midnight + 40)
          ~e:(midnight - 300)
          (if leading then [ trade (midnight - 300) tid ] else [])
      ; block
          ~number:8
          ~k:(midnight + 900)
          ~e:(midnight + 700)
          [ trade (midnight + 700) tid ]
      ]
    else []
;;

let reported_case form =
  let name s = Printf.sprintf "%s: %s" (input_name form) s in
  let r, _ = go ~form (reported true) in
  check
    (name "by default the leading block is a HOLD")
    (r.code = 3 && hold "witness_outside_archive" r);
  let r, outs = go ~form ~flags:exclude (reported true) in
  Printf.printf
    "     %s\n"
    (Yojson.Safe.to_string (at (report outs) [ "replay"; "ingest" ]));
  check (name "exclusion counts two legs") (count outs = Some 2);
  check
    (name "an excluded tid does not clash with a later fill")
    (not (hold "replay_invalid" r));
  let _, never = go ~form ~flags:exclude (reported false) in
  check
    (name "and everything derived is as if it had never been written")
    (same outs never)
;;

(* ---- The detector's state ---- *)

(* $3.2M bought on April 2 and received at 00:00:00.040. A small April 3 fill one minute
   later finds it still inside the 60 s window, beside a thin book of April 3: a trigger,
   then a depleted check. Without the excluded fill there is none. *)
let signal leading h =
  let u = midnight + 60_030 in
  if h = hour0
  then
    [ block
        ~k:(midnight + 40)
        ~e:(midnight - 300)
        (if leading then [ trade (midnight - 300) 77 ] else [])
    ; block ~number:8 ~k:u ~e:(u - 20) [ trade ~sz:"0.1" (u - 20) 78 ]
    ]
  else if h = { hour0 with kind = R.Books }
  then
    [ book ~k:(midnight + 10) ~e:midnight ~bid:1. ~ask:0.3
    ; book ~k:(u + 11_000) ~e:(u + 10_500) ~bid:1. ~ask:0.1
    ]
  else []
;;

let signals outs = int_at (report outs) [ "replay"; "signals" ]

let signal_case form =
  let name s = Printf.sprintf "%s: %s" (input_name form) s in
  let _, refuse = go ~form (signal true) in
  let _, outs = go ~form ~flags:exclude (signal true) in
  let _, never = go ~form ~flags:exclude (signal false) in
  check (name "the leading fill would make a signal") (signals refuse = Some 1);
  check (name "excluded, it makes none") (signals outs = Some 0 && signals never = Some 0);
  check (name "and leaves no trace in the derived rows") (same outs never)
;;

(* ---- Mixed blocks ---- *)

let mixed leading h =
  if h = hour0
  then
    [ block
        ~k:(midnight + 40)
        ~e:(midnight - 300)
        ((if leading
          then [ trade (midnight - 300) 77; trade ~buy:false (midnight - 1) 79 ]
          else [])
         @ [ trade midnight 80; trade ~coin:"ETH" (midnight - 300) 81 ])
    ; block
        ~number:8
        ~k:(midnight + 900)
        ~e:(midnight + 700)
        [ trade (midnight + 700) 82 ]
    ]
  else []
;;

let mixed_case form =
  let name s = Printf.sprintf "%s: %s" (input_name form) s in
  let _, outs = go ~form ~flags:exclude (mixed true) in
  let _, never = go ~form ~flags:exclude (mixed false) in
  check (name "a mixed block loses exactly its four April 2 legs") (count outs = Some 4);
  check
    (name "and keeps the fill at midnight")
    (int_at (report outs) [ "witness"; "legs" ] = Some 4
     && int_at (report outs) [ "replay"; "ingest"; "records" ] = Some 2);
  check (name "the rest is as if they had never been written") (same outs never)
;;

(* ---- What exclusion must not forgive ---- *)

let refusals () =
  let with_line l h = if h = hour0 then l else [] in
  let good =
    block ~number:8 ~k:(midnight + 900) ~e:(midnight + 700) [ trade (midnight + 700) 82 ]
  in
  let leading = trade (midnight - 300) 77 in
  let embargoed = date 2026 11 1 * day_ms in
  let still what want lines =
    let r, outs = go ~flags:exclude lines in
    let r', _ = go lines in
    if not (want r)
    then
      Printf.printf
        "     exclude: exit %d %s%s\n     refuse: exit %d %s%s\n"
        r.code
        r.out
        r.err
        r'.code
        r'.out
        r'.err;
    check what (want r);
    outs
  in
  let both r = hold "witness_rejected_lines" r && hold "replay_invalid" r in
  let line trades = block ~k:(midnight + 40) ~e:(midnight - 300) trades in
  ignore
    (still
       "a protected time in a leading block still fails both readers"
       both
       (with_line [ line [ leading; trade ~coin:"ETH" embargoed 5 ]; good ]));
  let broken =
    let l = line [ leading ] in
    String.sub l 0 (String.length l - 40)
  in
  ignore
    (still
       "a cut leading line still fails both readers"
       both
       (with_line [ broken; good ]));
  let no_side =
    let l = line [ leading ] in
    let key = {|"side":"B",|} in
    let n = String.length key in
    let rec at i = if String.sub l i n = key then i else at (i + 1) in
    let i = at 0 in
    String.sub l 0 i ^ String.sub l (i + n) (String.length l - i - n)
  in
  ignore
    (still
       "a leading leg without its side still fails both readers"
       both
       (with_line [ no_side; good ]));
  ignore
    (still
       "a leg from March is not a leading leg"
       (hold "witness_outside_archive")
       (with_line [ line [ leading; trade (date 2026 3 31 * day_ms) 5 ]; good ]));
  ignore
    (still
       "an April 2 leg in the next hour is not a leading leg"
       (hold "witness_outside_archive")
       (fun h ->
          if h = { hour0 with hour = 1 }
          then [ block ~k:(midnight + 3_600_040) ~e:(midnight - 300) [ leading ] ]
          else if h = hour0
          then [ good ]
          else []));
  ignore
    (still
       "a leading block received before its file's hour still stops the run"
       (fun r -> r.code = 1)
       (with_line [ block ~k:(midnight - 100) ~e:(midnight - 300) [ leading ]; good ]))
;;

(* ---- Restart ---- *)

(* Killed at many instants in a row, the excluded run must end in the same bytes. *)
let restart form =
  let input = store form days (signal true) in
  let sessions = sessions [ monday ] in
  let args out = input @ identity ~sessions ~out @ exclude in
  let want =
    let out = temp () in
    ignore (run exe (args out));
    outputs out
  in
  let kills = ref 0 in
  let ok = ref true in
  List.iter
    (fun delay ->
       let out = temp ()
       and work = temp () in
       let d = temp () in
       let a = args out @ [ "--work"; work; "--checkpoint-hours"; "1"; "--spill"; "2" ] in
       let pid = start exe a ~out:(d // "o") ~err:(d // "e") in
       Unix.sleepf delay;
       (try Unix.kill pid Sys.sigkill with
        | Unix.Unix_error _ -> ());
       (match snd (Unix.waitpid [] pid) with
        | WSIGNALED _ -> incr kills
        | _ -> ());
       if Sys.file_exists (work // "checkpoint")
       then (
         let r = run exe (a @ [ "--resume" ]) in
         if not (r.code = 3 && outputs out = want)
         then (
           ok := false;
           Printf.printf "     killed after %.3f s: exit %d %s\n" delay r.code r.err)))
    [ 0.01; 0.02; 0.03; 0.05; 0.08; 0.12; 0.2 ];
  check
    (Printf.sprintf
       "%s: an excluded run killed %d times ends in the same bytes"
       (input_name form)
       !kills)
    (!ok && !kills > 0)
;;

(* ---- Hashes and positions ---- *)

let provenance () =
  let _, a = go ~flags:exclude (reported true) in
  let _, b = go (reported true) in
  let inputs outs =
    String.split_on_char '\n' (file "manifest.txt" outs)
    |> List.filter (fun l -> contains l "fills/20260403/00.jsonl")
  in
  check
    "the input hash is of the bytes as stored, in both modes"
    (inputs a <> [] && inputs a = inputs b)
;;

(* ---- A documented retransmission days later ---- *)

let copies ~gap h =
  let e = midnight + (10 * 3_600_000) in
  let later = e + (gap * day_ms) in
  let b k = block ~number:4_242 ~k ~e [ trade e 91 ] in
  if h = { hour0 with hour = 10 }
  then [ b (e + 300) ]
  else if h = { hour0 with date = first + gap; hour = 10 }
  then [ b (later + 300) ]
  else []
;;

let documented_at e =
  let p = temp () // "documented" in
  write p (Printf.sprintf "4242\t%s\n" (iso e));
  [ "--documented"; p ]
;;

let late_copies () =
  let flags = documented_at (midnight + (10 * 3_600_000)) in
  List.iter
    (fun gap ->
       let r, outs = go ~flags (copies ~gap) in
       let records = int_at (report outs) [ "replay"; "ingest"; "records" ] in
       let explained = int_at (report outs) [ "witness"; "explained_retransmissions" ] in
       let kinds =
         String.split_on_char '\n' r.out
         |> List.filter_map (fun l ->
           if String.starts_with ~prefix:"hold " l
           then Some (List.hd (String.split_on_char ':' l))
           else None)
       in
       Printf.printf
         "     %d days later: %s records, %s explained, %s\n"
         gap
         (Option.fold ~none:"?" ~some:string_of_int records)
         (Option.fold ~none:"?" ~some:string_of_int explained)
         (String.concat ", " kinds);
       check
         (Printf.sprintf
            "a documented copy %d days later is counted once or named in a HOLD"
            gap)
         (records = Some 1 || hold "replay_invalid" r || contains r.out "retransmi"))
    [ 1; 2; 3 ]
;;

(* A documented block of the Friday, sent again inside Monday's session at a size that would
   trigger by itself. Flow, tape, grids and matches must be those of an archive without the
   copy, in both witnesses, both forms and across a kill. *)
let monday_copy copy h =
  let e = midnight + (10 * 3_600_000) in
  let open_ = (monday * day_ms) + (14 * 3_600_000) in
  let b k = block ~number:4_242 ~k ~e [ trade e 91 ] in
  let tick i =
    block
      ~number:(9_000 + i)
      ~k:(open_ + (i * 60_000) + 50)
      ~e:(open_ + (i * 60_000))
      [ trade ~sz:"0.1" ~buy:(i mod 2 = 0) (open_ + (i * 60_000)) (500 + i) ]
  in
  if h = { hour0 with hour = 10 }
  then [ b (e + 300) ]
  else if h = { hour0 with date = monday; hour = 14 }
  then
    List.init 20 tick
    @ (if copy then [ b (open_ + (20 * 60_000)) ] else [])
    @ List.init 20 (fun i -> tick (21 + i))
  else if h = { R.kind = R.Books; date = monday; hour = 14 }
  then
    List.init 600 (fun i ->
      book
        ~k:(open_ + (i * 5_000) + 60)
        ~e:(open_ + (i * 5_000))
        ~bid:1.
        ~ask:(if i > 241 then 0.1 else 0.3))
  else []
;;

let session_copy () =
  let flags = documented_at (midnight + (10 * 3_600_000)) in
  let _, never = go ~flags (monday_copy false) in
  let less outs =
    match report outs with
    | `Assoc l ->
      let replay =
        match List.assoc "replay" l with
        | `Assoc r ->
          `Assoc
            (List.filter
               (fun (k, _) ->
                  not (List.mem k [ "ingest"; "late_copies"; "max_buffered" ]))
               r)
        | j -> j
      in
      `Assoc
        (("replay", replay)
         :: List.filter
              (fun (k, _) ->
                 List.mem k [ "admissions"; "sessions"; "policies"; "support"; "shadow" ])
              l)
    | j -> j
  in
  let rows outs =
    fst (derived outs)
    |> List.filter (fun l -> not (contains l "documented" || contains l "late"))
  in
  let seen = ref [] in
  List.iter
    (fun (form, w) ->
       let r, outs = go ~form ~flags:(flags @ [ "--witness"; w ]) (monday_copy true) in
       seen := List.map snd (List.filter (fun (n, _) -> n <> "source.json") outs) :: !seen;
       check
         (Printf.sprintf
            "%s, %s witness: a copy sent again on Monday moves no row of flow, tape or \
             match"
            (input_name form)
            w)
         ((not (hold "replay_invalid" r || hold "session_error" r))
          && rows outs = rows never
          && less outs = less never))
    [ Plain, "bounded"; Plain, "memory"; Compressed, "bounded"; Compressed, "memory" ];
  check
    "and the four runs agree on every byte"
    (List.for_all (( = ) (List.hd !seen)) !seen);
  let r, _ = go (monday_copy true) in
  check
    "undocumented, the same copy is a HOLD"
    (hold "witness_hold" r
     && contains r.out "unexplained="
     && not (contains r.out "unexplained=0"));
  (* A second documented copy, and one of only half the block. *)
  let e = midnight + (10 * 3_600_000) in
  let twice h =
    monday_copy true h
    @
    if h = { hour0 with date = first + 1; hour = 2 }
    then [ block ~number:4_242 ~k:(((first + 1) * day_ms) + 7_200_100) ~e [ trade e 91 ] ]
    else []
  in
  let r, outs = go ~flags twice in
  check
    "three copies on three dates count once"
    ((not (hold "replay_invalid" r)) && less outs = less never)
;;

(* Random first files: leading and April 3 trades that share tids, sizes that trigger,
   other coins, repeated blocks and mixed blocks. Against the same lines without the April 2
   BTC fills, nothing derived may differ. *)
let random_files () =
  let st = Random.State.make [| 23; 4; 3 |] in
  let int = Random.State.int st in
  let bad = ref 0
  and legs = ref 0
  and signals_seen = ref 0 in
  for i = 1 to 30 do
    let lines =
      List.init 12 (fun n ->
        let k = midnight + if n < 6 then 1 + int 900 else 60_000 + int 900 in
        let e = if n < 6 then midnight - 1 - int 600 else k - 1 - int 20 in
        let one () =
          let early = n < 6 && int 3 > 0 in
          let time =
            if early
            then midnight - 1 - int 600
            else max midnight (min k (midnight + int (k - midnight + 1)))
          in
          trade
            ~buy:(int 4 > 0)
            ~sz:[| "0.1"; "32.0"; "8.5" |].(int 3)
            ~coin:(if int 5 = 0 then "ETH" else "BTC")
            time
            (if early then 1 + int 6 else 1 + int 40)
        in
        k, e, n, List.init (1 + int 3) (fun _ -> one ()))
      |> List.sort compare
    in
    let file strip h =
      if h = hour0
      then
        List.map
          (fun (k, e, number, l) ->
             block
               ~number
               ~k
               ~e
               (if strip
                then List.filter (fun t -> t.coin <> "BTC" || t.time >= midnight) l
                else l))
          lines
      else if h = { hour0 with kind = R.Books }
      then
        [ book ~k:(midnight + 1) ~e:midnight ~bid:1. ~ask:0.3
        ; book ~k:(midnight + 71_500) ~e:(midnight + 71_000) ~bid:1. ~ask:0.1
        ]
      else []
    in
    let form = if i mod 2 = 0 then Plain else Compressed in
    let _, a = go ~form ~flags:exclude (file false) in
    let _, b = go ~form ~flags:exclude (file true) in
    legs := !legs + Option.value ~default:0 (count a);
    let _, refuse = go ~form (file false) in
    if signals refuse <> signals a then incr signals_seen;
    if not (same a b && count b = Some 0) then incr bad
  done;
  check
    (Printf.sprintf
       "30 random first files, %d legs left out, %d with another number of signals had \
        they stayed: nothing else moves"
       !legs
       !signals_seen)
    (!bad = 0 && !legs > 200 && !signals_seen > 0)
;;

let () =
  List.iter
    (fun form ->
       reported_case form;
       signal_case form;
       mixed_case form;
       restart form)
    [ Plain; Compressed ];
  refusals ();
  provenance ();
  late_copies ();
  session_copy ();
  random_files ();
  finish ()
;;
