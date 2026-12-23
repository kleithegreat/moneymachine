(* The desktop reconciliation needs the adjacent prior quarter and says which rows are the
   named conventions; an original received later never removes an earlier decision.
   Synthetic filings only. *)

open Rt_13f

let failures = ref 0

let check name ok =
  if not ok then incr failures;
  Printf.printf "%s %s\n%!" (if ok then "ok  " else "FAIL") name
;;

(* ---- An original received after another ---- *)

let up c = c, 100, 200
let issuers = [ "XXXXXXXX", "X" ]

(* A second current original of [cik]: filed on [fd] with accession number [k], received
   at [at]. *)
let second (m : R.manager) ~cik ~fd ~k ~at ps =
  let s = sub ~cik ~period:pe ~fd ~k at in
  { m with
    current = m.current @ [ s, List.map (fun (c, _, b) -> row s (c, string_of_int b)) ps ]
  }
;;

let crossing () =
  [ mgr ~cik:1 ~day:3 (up "XXXXXXXX" :: filler 1)
  ; mgr ~cik:2 ~day:4 (up "XXXXXXXX" :: filler 2)
  ; mgr ~cik:3 ~day:10 (up "XXXXXXXX" :: filler 3)
  ]
;;

let events ms convention =
  let s = R.run (input ~issuers ms) convention in
  List.map (fun (e : P.event) -> e.P.issuer, e.P.decided_at) s.R.events
;;

let later_original () =
  let c = { base with original_choice = R.Filing_date_then_accession } in
  let ms = crossing () in
  let clean = events ms c in
  check "two filers make a decision" (List.length clean = 1);
  let at = et "2025-05-20" 10 0 0 in
  List.iter
    (fun (name, fd, k) ->
       let ms' =
         List.map
           (fun (m : R.manager) ->
              if m.cik = Printf.sprintf "%010d" 2
              then second m ~cik:2 ~fd ~k ~at (up "XXXXXXXX" :: filler 2)
              else m)
           ms
       in
       let got =
         try `Events (events ms' c) with
         | Invalid_argument m -> `Refused m
       in
       check
         (Printf.sprintf
            "%s, received in May: April's decision stands, or the convention is refused"
            name)
         (match got with
          | `Events l -> l = clean
          | `Refused _ -> true))
    [ "an original filed the same day with a lower accession", "2025-04-04", 1
    ; "an original filed a day earlier", "2025-04-03", 3
    ; "an original filed later", "2025-05-20", 3
    ]
;;

(* What was decided by an instant may not depend on what was received after it: every
   decision up to [t] on the filings received by [t] is a decision on all of them, and the
   other way round. Random second originals, some filed early and received late. *)
let as_known () =
  let st = Random.State.make [| 23; 12; 2026 |] in
  let int = Random.State.int st in
  let world () =
    let managers, issuers =
      world
        { filers = 24
        ; universe = 30
        ; held = 25
        ; group = 1
        ; copy = 0.
        ; flow = 0.1
        ; seed = int 10_000
        }
      |> fun (m, i) -> m, i
    in
    let again (m : R.manager) =
      let cik = int_of_string m.cik in
      let extra which period =
        if int 2 = 0
        then []
        else (
          let fd = Printf.sprintf "2025-%s-%02d" which (1 + int 28) in
          let at =
            et (Printf.sprintf "2025-%02d-%02d" (4 + int 2) (1 + int 28)) 9 0 0
            + int 20_000
          in
          let _, rows = List.hd (if period = pe then m.current else m.prior) in
          let s = sub ~cik ~period ~fd ~k:(int 9) at in
          let s =
            { s with T.accession = Printf.sprintf "%s%d" s.T.accession (int 1000) }
          in
          [ ( s
            , List.map
                (fun (h : T.holding) -> row s (h.cusip, string_of_int (1 + int 200_000)))
                rows )
          ])
      in
      { m with
        current = m.current @ extra "04" pe
      ; prior = m.prior @ extra "02" prior_pe
      }
    in
    List.map again managers, issuers
  in
  let bad = Hashtbl.create 4
  and decisions = ref 0 in
  for _ = 1 to 40 do
    let ms, issuers = world () in
    let received ((s : T.submission), _) = s.availability.hi in
    let times =
      List.concat_map (fun (m : R.manager) -> List.map received (m.current @ m.prior)) ms
      |> List.sort_uniq compare
    in
    let by t =
      List.map
        (fun (m : R.manager) ->
           let keep = List.filter (fun f -> received f <= t) in
           { m with current = keep m.current; prior = keep m.prior })
        ms
    in
    List.iter
      (fun (name, choice) ->
         let run ms =
           let c = { base with original_choice = choice } in
           List.map
             (fun (e : P.event) -> e.issuer, e.decided_at, e.side)
             (R.run (input ~issuers ms) c).events
         in
         let all = run ms in
         decisions := !decisions + List.length all;
         List.iteri
           (fun i t ->
              if i mod 7 = 0
              then (
                let upto = List.filter (fun (_, at, _) -> at <= t) in
                if upto all <> upto (run (by t))
                then
                  Hashtbl.replace
                    bad
                    name
                    (1 + Option.value ~default:0 (Hashtbl.find_opt bad name))))
           times)
      [ "certain_order", R.Certain_order
      ; "filing_date_then_accession", R.Filing_date_then_accession
      ]
  done;
  List.iter
    (fun name ->
       let n = Option.value ~default:0 (Hashtbl.find_opt bad name) in
       check
         (Printf.sprintf
            "%s, known at: no decision depends on a filing received after it (%d of 40 \
             worlds' cuts differ, %d decisions)"
            name
            n
            !decisions)
         (n = 0 && !decisions > 100))
    [ "certain_order"; "filing_date_then_accession" ]
;;

(* ---- The commands ---- *)

let ( // ) = Filename.concat

let sh exe args =
  let out = Filename.temp_file "r13" ".out" in
  let code =
    Sys.command (Filename.quote_command exe ~stdout:out ~stderr:(out ^ ".err") args)
  in
  let read p = In_channel.with_open_bin p In_channel.input_all in
  code, read out, read (out ^ ".err")
;;

let commands gen extract reconcile =
  let d = Filename.temp_dir "r13" "" in
  Sys.mkdir (d // "raw") 0o700;
  Sys.mkdir (d // "x") 0o700;
  let must (code, _, err) = if code <> 0 then failwith err in
  must
    (sh
       gen
       [ "--out"
       ; d // "raw"
       ; "--families"
       ; "60"
       ; "--securities"
       ; "100"
       ; "--herds"
       ; "4"
       ; "--folders"
       ]);
  let sets =
    Sys.readdir (d // "raw")
    |> Array.to_list
    |> List.sort compare
    |> List.filter (fun n -> Sys.is_directory (d // "raw" // n))
    |> List.sort (fun a b ->
      let key n =
        ( String.sub n 5 4
        , List.assoc
            (String.sub n 2 3)
            [ "dec", 0; "mar", 3; "jun", 6; "sep", 9; "jan", 1 ] )
      in
      compare (key a) (key b))
    |> List.map (fun n -> d // "raw" // n)
  in
  must
    (sh
       extract
       ([ "--out"; d // "x"; "--receipts"; d // "raw" // "receipts.tsv" ] @ sets));
  let go ?(walk = "desktop_all,desktop_com,desktop_continuing,desktop_both") period prior =
    let j = Filename.temp_file "r13" ".json" in
    Sys.remove j;
    let code, _, err =
      sh
        reconcile
        [ "--data"
        ; d // "x"
        ; "--period"
        ; period
        ; "--prior"
        ; prior
        ; "--walk"
        ; walk
        ; "--issuers"
        ; "cusip"
        ; "--no-isolate"
        ; "--out"
        ; j
        ; "--summary"
        ; j ^ ".md"
        ]
    in
    code, err, j
  in
  let code, _, j = go "2025-06-30" "2025-03-31" in
  check "the adjacent quarter is reconciled" (code = 0 && Sys.file_exists j);
  List.iter
    (fun (p, q) ->
       let code, err, j = go p q in
       check
         (Printf.sprintf "%s against %s is refused and writes nothing" p q)
         (code = 2 && err <> "" && not (Sys.file_exists j || Sys.file_exists (j ^ ".md"))))
    [ "2025-06-30", "2024-12-31"; "2025-06-30", "2025-06-30"; "2025-03-31", "2025-06-30" ];
  let read p = In_channel.with_open_bin p In_channel.input_all in
  let _, _, j = go "2025-06-30" "2025-03-31" in
  let named =
    String.split_on_char '\n' (read (j ^ ".md"))
    |> List.filter_map (fun l ->
      match List.map String.trim (String.split_on_char '|' l) with
      | "" :: step :: name :: _
        when int_of_string_opt step <> None && String.starts_with ~prefix:"desktop" name
        -> Some (step, name)
      | _ -> None)
    |> List.sort_uniq compare
  in
  check
    "the four desktop conventions are rows 0, 1, 3 and 4 by name"
    (named
     = [ "0", "desktop_all"
       ; "1", "desktop_com"
       ; "3", "desktop_continuing"
       ; "4", "desktop_both"
       ])
;;

let () =
  later_original ();
  as_known ();
  commands Sys.argv.(1) Sys.argv.(2) Sys.argv.(3);
  if !failures > 0 then exit 1
;;
