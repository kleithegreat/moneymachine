(* CLI over F3_flow. [compare] reads one table; everything else is synthetic. *)

module C = F3_flow
module S = F3_flow_sim

let usage () =
  prerr_endline
    "usage: f3-flow compare FILE [--json FILE]\n\
    \       f3-flow report [--sessions N] [--jobs N]\n\
    \       f3-flow late [--sessions N]\n\
    \       f3-flow sweep [--sessions N] [--jobs N]\n\
    \       f3-flow power [--studies N] [--jobs N]\n\
    \       f3-flow example WORLD SEED SESSIONS   (a synthetic input table)\n\
    \       f3-flow format";
  exit 2
;;

let positive s =
  match int_of_string_opt s with
  | Some n when n > 0 -> n
  | _ -> usage ()
;;

(* Results in the order given; each job is a pure function of its input. *)
let parallel jobs f xs =
  let xs = Array.of_list xs in
  let out = Array.map (fun _ -> None) xs in
  let next = Atomic.make 0 in
  let rec work () =
    let i = Atomic.fetch_and_add next 1 in
    if i < Array.length xs
    then (
      out.(i) <- Some (f xs.(i));
      work ())
  in
  let others = List.init (max 0 (jobs - 1)) (fun _ -> Domain.spawn work) in
  work ();
  List.iter Domain.join others;
  List.map Option.get (Array.to_list out)
;;

let rec options size jobs = function
  | [] -> size, jobs
  | ("--sessions" | "--studies") :: n :: tl -> options (positive n) jobs tl
  | "--jobs" :: n :: tl -> options size (positive n) tl
  | _ -> usage ()
;;

let line widths cells =
  String.concat
    "  "
    (List.mapi
       (fun i c ->
          let w = List.nth widths i in
          if i = 0 then Printf.sprintf "%-*s" w c else Printf.sprintf "%*s" w c)
       cells)
;;

let table rows =
  let columns = List.length (List.hd rows) in
  let widths =
    List.init columns (fun i ->
      List.fold_left (fun w r -> max w (String.length (List.nth r i))) 0 rows)
  in
  List.iter (fun r -> print_endline (line widths r)) rows
;;

let pct v = Printf.sprintf "%.1f%%" (100. *. v)
let ratio a b = if b = 0 then "-" else pct (float_of_int a /. float_of_int b)

(* A fault is measured with the checks off, and its verdict shown with them on. *)
let measured sessions (w, seed) =
  let r = S.run ~seed ~sessions w in
  let get checks = Result.get_ok (C.compare_rows ~checks C.provisional r.rows) in
  w, get true, get false, S.books r, S.late_skill r
;;

let report args =
  let sessions, jobs = options 250 (min 8 (Domain.recommended_domain_count ())) args in
  Printf.printf
    "Synthetic funds only: nothing here is evidence about any market.\n\
     15 funds, %d sessions, the second half judged. Faulty files are measured with the \
     checks off.\n\n"
    sessions;
  let results = parallel jobs (measured sessions) (List.map (fun w -> w, 1) S.worlds) in
  let b (x : C.bound) = pct x.estimate in
  table
    ([ "world"
     ; "sign"
     ; "size"
     ; "per share"
     ; "face value"
     ; "beyond base"
     ; "1% none"
     ; "1% proxy"
     ; "verdict"
     ]
     :: List.map
          (fun ((w : S.world), (on : C.report), (off : C.report), _, _) ->
             match off.outcome with
             | C.Held _ -> [ w.name; ""; ""; ""; ""; ""; ""; ""; "" ]
             | Too_little m | Judged (m, _, _) ->
               [ w.name
               ; Option.fold ~none:"-" ~some:b m.sign
               ; Printf.sprintf "%.1f" m.size_ratio
               ; Printf.sprintf "%.3f" m.scale
               ; b m.skill
               ; b m.gain
               ; pct m.within_none
               ; pct m.within_proxy
               ; C.outcome_name on.outcome
               ])
          results);
  print_newline ();
  table
    ([ "world"
     ; "proxy moves book"
     ; "true flow moves book"
     ; "moved to the true book"
     ; "moved off the true book"
     ; "robust and moved"
     ; "of those true"
     ; "late face value"
     ]
     :: List.map
          (fun ((w : S.world), _, _, (k : S.books), late) ->
             [ w.name
             ; ratio k.proxy_differs k.decided
             ; ratio k.truth_differs k.decided
             ; ratio k.proxy_right k.proxy_differs
             ; ratio k.proxy_wrong k.proxy_differs
             ; ratio k.robust_differs k.decided
             ; ratio k.robust_right k.robust_differs
             ; pct late
             ])
          results)
;;

let late args =
  let sessions, _ = options 120 1 args in
  Printf.printf
    "Synthetic funds only: 5 funds, %d sessions, the second half judged. The late flow \
     and its proxy\n\
     are the same in every row. Only the signed turnover outside the late window \
     differs.\n\n"
    sessions;
  table
    ([ "signed turnover outside 15:25 to 15:45"
     ; "late error removed"
     ; "daily face value"
     ; "daily verdict"
     ]
     :: List.map
          (fun (name, outside) ->
             let d = S.split_day ~seed:1 ~sessions outside in
             let r = Result.get_ok (C.compare_rows C.provisional d.day_rows) in
             let face =
               match r.outcome with
               | C.Held _ -> ""
               | Too_little m | Judged (m, _, _) -> pct m.skill.estimate
             in
             [ name; pct d.late_removed; face; C.outcome_name r.outcome ])
          [ "none", S.Silent
          ; "independent noise, sd 15%", Noise 0.15
          ; "the late proxy reversed, plus noise, sd 3%", Opposing 0.03
          ]);
  print_endline ("\n" ^ C.scope)
;;

let sweep args =
  let sessions, jobs = options 250 (min 8 (Domain.recommended_domain_count ())) args in
  let base = List.find (fun (w : S.world) -> w.name = "two-way") S.worlds in
  let cells =
    List.concat_map
      (fun drift -> List.map (fun two_way -> drift, two_way) [ 0.02; 0.05; 0.15; 0.4 ])
      [ 0.005; 0.01; 0.02 ]
  in
  let results =
    parallel
      jobs
      (measured sessions)
      (List.map (fun (drift, two_way) -> S.sized ~drift ~two_way base, 1) cells)
  in
  print_endline
    "Synthetic funds only. The two-way world, where every net purchase is created the \
     same day and the premium follows it.\n";
  table
    ([ "net buying"
     ; "two-way"
     ; "sign"
     ; "size"
     ; "face value"
     ; "beyond base"
     ; "proxy moves book"
     ; "true flow moves book"
     ; "moved to the true book"
     ; "moved off it"
     ]
     :: List.map2
          (fun (drift, two_way) (_, _, (off : C.report), (k : S.books), _) ->
             match off.outcome with
             | C.Held _ -> [ pct drift; pct two_way; ""; ""; ""; ""; ""; ""; ""; "" ]
             | Too_little m | Judged (m, _, _) ->
               [ pct drift
               ; pct two_way
               ; Option.fold ~none:"-" ~some:(fun (b : C.bound) -> pct b.estimate) m.sign
               ; Printf.sprintf "%.1f" m.size_ratio
               ; pct m.skill.estimate
               ; pct m.gain.estimate
               ; ratio k.proxy_differs k.decided
               ; ratio k.truth_differs k.decided
               ; ratio k.proxy_right k.proxy_differs
               ; ratio k.proxy_wrong k.proxy_differs
               ])
          cells
          results)
;;

let power args =
  let studies, jobs = options 100 (min 8 (Domain.recommended_domain_count ())) args in
  Printf.printf
    "Synthetic funds only. Share of %d studies with each verdict, by size of the study.\n\n"
    studies;
  let sizes = [ 3, 120; 5, 120; 5, 250; 15, 120 ] in
  let worlds =
    List.filter (fun (w : S.world) -> w.split_every = 0 && not w.stale_base) S.worlds
  in
  let cells = List.concat_map (fun w -> List.map (fun s -> w, s) sizes) worlds in
  let one ((w, (funds, sessions)), seed) =
    let r = S.run ~funds ~seed ~sessions w in
    C.outcome_name (Result.get_ok (C.compare_rows C.provisional r.rows)).outcome
  in
  let results =
    parallel
      jobs
      one
      (List.concat_map (fun c -> List.init studies (fun i -> c, i + 1)) cells)
  in
  let results = Array.of_list results in
  let names =
    [ "REJECT the daily proxy"
    ; "REJECT the daily proxy at face value"
    ; "INCONCLUSIVE"
    ; "INCONCLUSIVE: too few flows"
    ; "SURVIVES the daily test"
    ]
  in
  table
    (("world"
      :: "funds x sessions"
      :: [ "reject"; "reject face value"; "unclear"; "too few"; "survives" ])
     :: List.mapi
          (fun i ((w : S.world), (funds, sessions)) ->
             let mine = Array.sub results (i * studies) studies in
             w.name
             :: Printf.sprintf "%d x %d" funds sessions
             :: List.map
                  (fun n ->
                     ratio
                       (Array.fold_left (fun k r -> if r = n then k + 1 else k) 0 mine)
                       studies)
                  names)
          cells)
;;

let compare_file file json =
  (* A report is never replaced. *)
  Option.iter
    (fun f ->
       if Sys.file_exists f
       then (
         prerr_endline (f ^ ": exists already");
         exit 2))
    json;
  let text =
    try In_channel.with_open_bin file In_channel.input_all with
    | Sys_error m ->
      prerr_endline m;
      exit 1
  in
  match Result.bind (C.read text) (C.compare_rows C.provisional) with
  | Error m ->
    prerr_endline (file ^ ": " ^ m);
    exit 1
  | Ok r ->
    List.iter print_endline (C.render C.provisional r);
    Option.iter
      (fun f ->
         Out_channel.with_open_gen
           [ Open_wronly; Open_creat; Open_excl ]
           0o644
           f
           (fun oc ->
              Yojson.Safe.pretty_to_channel oc (C.to_json C.provisional r);
              output_char oc '\n'))
      json;
    (match r.outcome with
     | Held _ -> exit 3
     | Too_little _ | Judged _ -> ())
;;

let () =
  match List.tl (Array.to_list Sys.argv) with
  | [ "compare"; file ] -> compare_file file None
  | [ "compare"; file; "--json"; out ] -> compare_file file (Some out)
  | "report" :: args -> report args
  | "late" :: args -> late args
  | "sweep" :: args -> sweep args
  | "power" :: args -> power args
  | [ "format" ] -> print_endline C.header
  | [ "example"; world; seed; sessions ] ->
    (match List.find_opt (fun (w : S.world) -> w.name = world) S.worlds with
     | Some w ->
       let r = S.run ~seed:(positive seed) ~sessions:(min 480 (positive sessions)) w in
       print_string (C.to_text r.rows)
     | None ->
       prerr_endline
         ("worlds: "
          ^ String.concat ", " (List.map (fun (w : S.world) -> w.name) S.worlds));
       exit 2)
  | _ -> usage ()
;;
