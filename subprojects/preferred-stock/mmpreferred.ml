(* Command line for the preferred-stock ledger and counter; see
   wiki/systems/preferred-eligibility.md. Reads local files, opens no connection. *)

open Pref_ledger

let usage =
  {|usage:
  mmpreferred cover --sub SUB --txt TXT [--sub SUB --txt TXT ...] --out LEDGER
  mmpreferred count --facts LEDGER [--facts LEDGER ...] --at DAY [--at DAY ...]
      [--threshold N] [--source-complete] [--json FILE] [--worklist FILE]
  mmpreferred cases                 run the event cases
  mmpreferred case NAME             print one case as a ledger
  mmpreferred study                 universes that pass the screen
  mmpreferred ledger UNIVERSE       print a universe as a ledger
  mmpreferred events UNIVERSE       print its events for the shared diagnostic
  mmpreferred arithmetic            cost and sample-size tables|}
;;

let bad fmt =
  Printf.ksprintf
    (fun s ->
       prerr_endline ("mmpreferred: " ^ s);
       exit 2)
    fmt
;;

let refuse fmt =
  Printf.ksprintf
    (fun s ->
       prerr_endline ("mmpreferred: " ^ s);
       exit 1)
    fmt
;;

let sha256 path =
  let ic = open_in_bin path in
  let buf = Bytes.create 65536 in
  let rec go ctx =
    match input ic buf 0 65536 with
    | 0 -> ctx
    | n -> go (Digestif.SHA256.feed_bytes ctx buf ~off:0 ~len:n)
  in
  let ctx = go Digestif.SHA256.empty in
  close_in ic;
  Digestif.SHA256.(to_hex (get ctx))
;;

let write_new path f =
  match open_out_gen [ Open_wronly; Open_creat; Open_excl; Open_binary ] 0o644 path with
  | exception Sys_error e -> refuse "%s" e
  | oc ->
    f oc;
    close_out oc
;;

let lines path = In_channel.with_open_bin path In_channel.input_lines

let print_facts oc facts =
  output_string oc (header ^ "\n");
  List.iter (fun f -> output_string oc (print f ^ "\n")) facts
;;

let cover args =
  let rec parse sets out = function
    | "--sub" :: sub :: "--txt" :: txt :: rest -> parse ((sub, txt) :: sets) out rest
    | "--out" :: o :: rest when out = None -> parse sets (Some o) rest
    | [] -> List.rev sets, out
    | a :: _ -> bad "unexpected %s\n%s" a usage
  in
  match parse [] None args with
  | [], _ | _, None -> bad "cover needs --sub, --txt and --out\n%s" usage
  | sets, Some out ->
    let file path =
      let sha256 = sha256 path in
      let ic = open_in_bin path in
      { Pref_cover.name = path; sha256; next = (fun () -> In_channel.input_line ic) }
    in
    (match Pref_cover.read (List.map (fun (s, t) -> file s, file t) sets) with
     | Error e -> refuse "%s" e
     | Ok (facts, s) ->
       write_new out (fun oc -> print_facts oc facts);
       Printf.printf
         "reports %d, with tagged titles %d, amendments ignored %d, after the cutoff %d\n\
          preferred entries %d, unclear titles %d, facts %d\n"
         s.reports
         s.reports_with_titles
         s.amendments
         s.after_cutoff
         s.preferred
         s.unclear
         (List.length facts))
;;

let count args =
  let rec parse (files, days, threshold, complete, json, work) = function
    | "--facts" :: f :: rest ->
      parse (f :: files, days, threshold, complete, json, work) rest
    | "--at" :: d :: rest ->
      (match day d with
       | d when decision d < Hl_flow_shock.embargo_ms ->
         parse (files, d :: days, threshold, complete, json, work) rest
       | _ -> refuse "--at %s is inside or after the protected window" d
       | exception Invalid_argument _ -> bad "--at %s is not a day" d)
    | "--threshold" :: n :: rest ->
      (match int_of_string_opt n with
       | Some n when n > 0 -> parse (files, days, n, complete, json, work) rest
       | _ -> bad "--threshold %s" n)
    | "--source-complete" :: rest -> parse (files, days, threshold, true, json, work) rest
    | "--json" :: j :: rest -> parse (files, days, threshold, complete, Some j, work) rest
    | "--worklist" :: w :: rest ->
      parse (files, days, threshold, complete, json, Some w) rest
    | [] -> List.rev files, List.rev days, threshold, complete, json, work
    | a :: _ -> bad "unexpected %s\n%s" a usage
  in
  let files, days, threshold, source_complete, json, work =
    parse ([], [], 105, false, None, None) args
  in
  if files = [] || days = [] then bad "count needs --facts and --at\n%s" usage;
  let facts =
    List.concat_map
      (fun f ->
         match of_lines (lines f) with
         | Ok facts -> facts
         | Error e -> refuse "%s %s" f e)
      files
  in
  let t = of_facts facts in
  let counts =
    List.concat_map
      (fun on ->
         List.map
           (fun convention -> Pref_screen.(count t provisional convention ~on))
           [ Pref_screen.Any_par; Par_25 ])
      days
  in
  List.iter
    (fun c -> print_endline (Pref_screen.to_text ~threshold ~source_complete c))
    counts;
  Option.iter
    (fun path ->
       let c = Pref_screen.provisional in
       write_new path (fun oc ->
         Yojson.Safe.pretty_to_channel
           oc
           (`Assoc
               [ "note", `String "Every threshold and age limit here is provisional."
               ; ( "limits_in_days"
                 , `Assoc
                     [ "listing", `Int c.listing_age
                     ; "status", `Int c.status_age
                     ; "notice_search", `Int c.notice_age
                     ; "hold", `Int c.hold
                     ] )
               ; ( "inputs"
                 , `Assoc
                     (List.map (fun f -> Filename.basename f, `String (sha256 f)) files) )
               ; ( "counts"
                 , `List
                     (List.map (Pref_screen.to_json ~threshold ~source_complete) counts) )
               ]);
         output_char oc '\n'))
    json;
  Option.iter
    (fun path ->
       write_new path (fun oc ->
         output_string oc "date\tseries\tissuer\tundecided\n";
         List.iter
           (fun on ->
              List.iter
                (fun (k, issuer, gaps) ->
                   Printf.fprintf
                     oc
                     "%s\t%s\t%s\t%s\n"
                     (show_day on)
                     k
                     (Option.value ~default:"?" issuer)
                     (String.concat
                        ", "
                        (List.map (fun (f, g) -> f ^ " " ^ gap_name g) gaps)))
                Pref_screen.(worklist t provisional Any_par ~on))
           days))
    work
;;

let cases () =
  let failed =
    List.filter
      (fun c ->
         let f = Pref_cases.failures c in
         Printf.printf
           "%s %s: %s\n"
           (if f = [] then "ok  " else "FAIL")
           c.Pref_cases.name
           c.about;
         List.iter (Printf.printf "       %s\n") f;
         f <> [])
      Pref_cases.all
  in
  Printf.printf "%d cases, %d failed\n" (List.length Pref_cases.all) (List.length failed);
  if failed <> [] then exit 1
;;

let study () =
  print_endline
    "Synthetic universes. Every gap, cost and volume is planted, and none describes a \
     market.\n";
  Printf.printf
    "%-11s %8s %10s %6s %6s %6s %6s %6s %6s %6s %8s %8s\n"
    "universe"
    "issuers"
    "screen"
    "paired"
    "slots"
    "quoted"
    "clean"
    "close"
    "pay"
    "trade"
    "N_eff"
    "N_eff*";
  List.iter
    (fun u ->
       let s = Pref_world.study u in
       let n = function
         | None -> "-"
         | Some x -> Printf.sprintf "%.0f" x
       in
       Printf.printf
         "%-11s %8d %10s %6d %6d %6d %6d %6d %6d %6d %8s %8s\n"
         (Pref_world.name u)
         s.count.families.low
         (Pref_screen.verdict_name (Pref_screen.screen ~threshold:105 s.count.families))
         s.with_pair
         s.slots
         s.quoted
         s.screened
         s.closing
         s.paying
         s.tradable
         (n s.n_eff)
         (n s.n_eff_shared))
    Pref_world.all;
  print_endline "\nN_eff* treats each entry date as one shared rate or credit shock."
;;

let arithmetic () =
  let open Pref_economics in
  let half_lives = [ 1.; 3.; 5.; 10.; 20. ] in
  print_endline "Gap that only covers cost after three sessions, bp";
  Printf.printf "%6s" "cost";
  List.iter (Printf.printf " %6.0fd") half_lives;
  print_newline ();
  List.iter
    (fun cost ->
       Printf.printf "%6.0f" cost;
       List.iter
         (fun half_life ->
            Printf.printf " %7.0f" (required_gap ~cost ~half_life ~hold:3.))
         half_lives;
       print_newline ())
    [ 40.; 60.; 85. ];
  print_endline "\nEffective observations from 1,092 events over 20 entry dates";
  Printf.printf "%8s %8s %14s\n" "issuers" "N_eff" "shared shock";
  List.iter
    (fun issuers ->
       let m = memo ~issuers in
       Printf.printf
         "%8.0f %8.0f %14.0f\n"
         issuers
         (n_eff m)
         (n_eff { m with shared_shock = true }))
    [ 60.; 80.; 105.; 130. ];
  print_endline "\nIssuers needed for 582 effective observations";
  Printf.printf
    "%18s %10s %18s %14s\n"
    "events per issuer"
    "spread"
    "issuer term only"
    "all terms";
  List.iter
    (fun (per_issuer, chance) ->
       let d = { (memo ~issuers:105.) with per_issuer; chance } in
       let alone =
         (* Only the issuer term: G e / (1 + .18 (e - chance)) >= 582. *)
         ceil (582. *. (1. +. (0.18 *. (per_issuer -. chance))) /. per_issuer)
       in
       Printf.printf
         "%18.1f %10s %18.0f %14s\n"
         per_issuer
         (if chance = 1. then "even" else Printf.sprintf "%.0f%% random" (100. *. chance))
         alone
         (match issuers_needed d ~target:582. with
          | None -> "none"
          | Some n -> string_of_int n))
    [ 5.2, 1.; 5.2, 0.26; 10.4, 1.; 10.4, 0.26; 20., 1. ];
  let d = memo ~issuers:105. in
  Printf.printf
    "\nLimit with endless issuers: %.0f, or %.0f if each entry date is one shared shock\n"
    (n_eff_limit d)
    (n_eff_limit { d with shared_shock = true })
;;

let universe s =
  match Pref_world.of_name s with
  | Some u -> u
  | None ->
    bad
      "universe %s, want one of %s"
      s
      (String.concat " " (List.map Pref_world.name Pref_world.all))
;;

let run = function
  | "cover" :: args -> cover args
  | "count" :: args -> count args
  | [ "cases" ] -> cases ()
  | [ "case"; n ] ->
    (match List.find_opt (fun c -> c.Pref_cases.name = n) Pref_cases.all with
     | Some c -> print_facts stdout c.facts
     | None -> bad "no case %s" n)
  | [ "study" ] -> study ()
  | [ "ledger"; u ] -> print_facts stdout (Pref_world.ledger (universe u))
  | [ "events"; u ] -> List.iter print_endline (Pref_world.events (universe u))
  | [ "arithmetic" ] -> arithmetic ()
  | _ -> bad "unknown command\n%s" usage
;;

let () =
  try run (List.tl (Array.to_list Sys.argv)) with
  | Sys_error e -> refuse "%s" e
;;
