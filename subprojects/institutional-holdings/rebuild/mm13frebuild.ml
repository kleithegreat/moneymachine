(* mm13frebuild: the Wave 18 13F recipe rebuilt from its record (wiki/systems/thirteenf-rebuild.md). No network,
   no prices.

   mm13frebuild stages   --data DIR --period YYYY-MM-DD --out DIR [--convention C]... [--set KEY=VALUE]...
   mm13frebuild sweep    --data DIR --period YYYY-MM-DD --out FILE [--set KEY=VALUE]...
   mm13frebuild compare  --left DIR --right DIR --out FILE [--detail FILE]
   mm13frebuild options
   mm13frebuild examples --out DIR
   mm13frebuild market   --out DIR [--seed N] [--managers N] [--rows N] [--cusips N]

   Exit 0 when done, 2 when refused. A disagreement found by compare is a result, not a failure. *)

open Thirteenf_rebuild

let fail m =
  prerr_endline ("mm13frebuild: " ^ m);
  exit 2
;;

let write_json path j =
  Outputs.create path (fun oc -> output_string oc (Yojson.Safe.pretty_to_string j ^ "\n"))
;;

let load data period =
  match Day.of_string period with
  | None -> fail "--period must be YYYY-MM-DD"
  | Some period -> Input.load ~data ~period
;;

let totals_json (t : Core.totals) =
  `Assoc
    [ "events", `Int t.events
    ; "decided", `Int t.decided
    ; "adjusted_correct", `Int t.adjusted_correct
    ; "raw_correct", `Int t.raw_correct
    ; "raw_ties", `Int t.raw_ties
    ]
;;

let options_of sets =
  List.fold_left
    (fun o s ->
       match String.index_opt s '=' with
       | Some i ->
         Recipe.set (String.sub s 0 i) (String.sub s (i + 1) (String.length s - i - 1)) o
       | None -> fail ("--set needs KEY=VALUE, not " ^ s))
    Recipe.reference
    sets
;;

let stages ~data ~period ~out ~conventions ~sets =
  let o = options_of sets in
  let wanted =
    if conventions = []
    then Recipe.conventions
    else
      List.map
        (fun n ->
           match
             List.find_opt (fun (c : Recipe.convention) -> c.name = n) Recipe.conventions
           with
           | Some c -> c
           | None -> fail ("no convention " ^ n))
        conventions
  in
  Outputs.check ~inputs:[ data ] [ "--out", out ];
  let input = load data period in
  let inputs = Stages.inputs_hash data in
  (try Sys.mkdir out 0o755 with
   | Sys_error m -> fail (m ^ " (--out must not exist yet)"));
  let one (c : Recipe.convention) =
    let r = Core.run input o c in
    let files = Stages.write ~dir:(Filename.concat out c.name) ~inputs r in
    ( c.name
    , `Assoc
        [ "counts", totals_json (Core.totals r)
        ; ( "stages"
          , `Assoc
              (List.map
                 (fun (f, n, sha) -> f, `Assoc [ "rows", `Int n; "sha256", `String sha ])
                 files) )
        ] )
  in
  let summary =
    `Assoc
      [ "format", `String "13f-rebuild-summary/2"
      ; "period", `String period
      ; "options", `String (Recipe.to_string o)
      ; "inputs", `String inputs
      ; "submissions_read", `Int input.submissions_read
      ; "submissions_unreadable", `Int input.submissions_unreadable
      ; "submissions_conflicting", `Int input.submissions_conflicting
      ; "holdings_read", `Int input.holdings_read
      ; "conventions", `Assoc (List.map one wanted)
      ]
  in
  write_json (Filename.concat out "summary.json") summary;
  print_endline (Yojson.Safe.pretty_to_string summary)
;;

(* What one option moves, in counts only. Net counts can hide events that swap, so those are listed too. *)
let sweep ~data ~period ~out ~sets =
  let start = options_of sets in
  Outputs.check ~inputs:[ data ] [ "--out", out ];
  let input = load data period in
  let inputs = Stages.inputs_hash data in
  let four o =
    let shared = Hashtbl.create 2 in
    List.map
      (fun (c : Recipe.convention) ->
         let com = Core.com_in_rows o c in
         let p =
           match Hashtbl.find_opt shared com with
           | Some p -> p
           | None ->
             let p = Core.prepare input o ~com in
             Hashtbl.replace shared com p;
             p
         in
         c, Core.evaluate p c)
      Recipe.conventions
  in
  let events (r : Core.result) =
    let t = Hashtbl.create 8192 in
    List.iter
      (fun (e : Core.event) ->
         Hashtbl.replace
           t
           (Core.cusip_name r.prepared e.at.cusip)
           (e.at.date, compare e.at.adjusted 0, compare e.at.raw 0, compare e.imbalance 0))
      r.events;
    t
  in
  let base = List.map (fun (c, r) -> c, events r) (four start) in
  Outputs.create out (fun oc ->
    let line l =
      let l = String.concat "\t" l in
      output_string oc (l ^ "\n");
      print_endline l
    in
    line
      [ "# 13f-rebuild-sweep/2"
      ; period
      ; "inputs " ^ inputs
      ; "base " ^ Recipe.to_string start
      ];
    line
      [ "option"
      ; "value"
      ; "standing"
      ; "convention"
      ; "events"
      ; "decided"
      ; "adjusted_correct"
      ; "raw_correct"
      ; "raw_ties"
      ; "eligible_managers"
      ; "votes"
      ; "events_gained"
      ; "events_lost"
      ; "events_altered"
      ];
    let report key value standing o =
      List.iter
        (fun ((c : Recipe.convention), (r : Core.result)) ->
           let t = Core.totals r in
           let mine = events r
           and reference = List.assoc c base in
           let count f table =
             Hashtbl.fold (fun k v n -> if f k v then n + 1 else n) table 0
           in
           let eligible =
             List.length
               (List.filter
                  (fun (m : Core.manager) -> m.status = Core.Eligible)
                  r.prepared.managers)
           in
           line
             ([ key; value; standing; c.name ]
              @ List.map
                  string_of_int
                  [ t.events
                  ; t.decided
                  ; t.adjusted_correct
                  ; t.raw_correct
                  ; t.raw_ties
                  ; eligible
                  ; Array.length r.votes
                  ; count (fun k _ -> not (Hashtbl.mem reference k)) mine
                  ; count (fun k _ -> not (Hashtbl.mem mine k)) reference
                  ; count
                      (fun k v ->
                         match Hashtbl.find_opt reference k with
                         | Some w -> v <> w
                         | None -> false)
                      mine
                  ]))
        (four o)
    in
    report "base" "-" "-" start;
    List.iter
      (fun (key, value, standing, o) ->
         report
           key
           value
           (match standing with
            | None -> "reference"
            | Some Recipe.Open -> "open"
            | Some Departure -> "departure")
           o)
      (Recipe.changes_from start);
    (* a table without this line was cut short *)
    line [ "# complete" ])
;;

let compare_dirs ~left ~right ~out ~detail =
  Outputs.check
    ~inputs:[ left; right ]
    (("--out", out) :: (if detail = "" then [] else [ "--detail", detail ]));
  let r =
    match detail with
    | "" -> Stages.compare_dirs left right
    | f -> Outputs.create f (fun oc -> Stages.compare_dirs ~detail:oc left right)
  in
  let j = Stages.report_to_json r in
  write_json out j;
  print_endline (Yojson.Safe.pretty_to_string j)
;;

let options () =
  List.iter
    (fun (c : Recipe.choice) ->
       Printf.printf "%s  (record: %s)\n  %s: reference\n" c.key c.record c.reference;
       List.iter
         (fun (v, s, meaning) ->
            Printf.printf
              "  %s: %s%s\n"
              v
              (match s with
               | Recipe.Open -> ""
               | Departure -> "[departure] ")
              meaning)
         c.others)
    Recipe.choices
;;

let examples ~out =
  (try Sys.mkdir out 0o755 with
   | Sys_error m -> fail (m ^ " (--out must not exist yet)"));
  List.iter
    (fun e ->
       let dir = Filename.concat out (Examples.name e) in
       Sys.mkdir dir 0o755;
       Examples.write dir e.Examples.world;
       Printf.printf "%s: %s\n" (Examples.name e) e.story)
    Examples.all
;;

let market ~out ~seed size =
  (try Sys.mkdir out 0o755 with
   | Sys_error m -> fail (m ^ " (--out must not exist yet)"));
  Market.write ~seed ~dir:out size
;;

let () =
  let size = ref { Market.managers = 200; rows = 120; cusips = 1500; decimals = false }
  and seed = ref 1 in
  let data = ref ""
  and period = ref ""
  and out = ref ""
  and left = ref ""
  and right = ref ""
  and detail = ref ""
  and conventions = ref []
  and sets = ref []
  and command = ref "" in
  let push r = Arg.String (fun s -> r := s :: !r) in
  let usage =
    "mm13frebuild (stages|sweep|compare|options|examples|market) [options]; see \
     wiki/systems/thirteenf-rebuild.md"
  in
  Arg.parse
    [ "--data", Arg.Set_string data, "directory with submissions.tsv and holdings.tsv"
    ; "--period", Arg.Set_string period, "quarter end, YYYY-MM-DD"
    ; "--out", Arg.Set_string out, "output, which must not exist"
    ; "--convention", push conventions, "all, com, continuing or both (repeatable)"
    ; "--set", push sets, "KEY=VALUE (repeatable)"
    ; "--left", Arg.Set_string left, "a stage directory"
    ; "--right", Arg.Set_string right, "a stage directory"
    ; ( "--detail"
      , Arg.Set_string detail
      , "every difference with its identifiers; keep it local" )
    ; "--seed", Arg.Set_int seed, "market: seed"
    ; ( "--managers"
      , Arg.Int (fun managers -> size := { !size with managers })
      , "market: managers" )
    ; ( "--rows"
      , Arg.Int (fun rows -> size := { !size with rows })
      , "market: rows per report" )
    ; ( "--cusips"
      , Arg.Int (fun cusips -> size := { !size with cusips })
      , "market: securities" )
    ]
    (fun s -> if !command = "" then command := s else raise (Arg.Bad ("unexpected " ^ s)))
    usage;
  let need name r = if !r = "" then fail ("missing " ^ name) in
  try
    match !command with
    | "stages" ->
      List.iter
        (fun (n, r) -> need n r)
        [ "--data", data; "--period", period; "--out", out ];
      stages
        ~data:!data
        ~period:!period
        ~out:!out
        ~conventions:(List.rev !conventions)
        ~sets:(List.rev !sets)
    | "sweep" ->
      List.iter
        (fun (n, r) -> need n r)
        [ "--data", data; "--period", period; "--out", out ];
      if !conventions <> [] then fail "sweep runs all four conventions";
      sweep ~data:!data ~period:!period ~out:!out ~sets:(List.rev !sets)
    | "compare" ->
      List.iter
        (fun (n, r) -> need n r)
        [ "--left", left; "--right", right; "--out", out ];
      compare_dirs ~left:!left ~right:!right ~out:!out ~detail:!detail
    | "options" -> options ()
    | "examples" ->
      need "--out" out;
      examples ~out:!out
    | "market" ->
      need "--out" out;
      market ~out:!out ~seed:!seed !size
    | _ -> fail usage
  with
  | Input.Refused m
  | Stages.Refused m
  | Outputs.Refused m
  | Invalid_argument m
  | Sys_error m -> fail m
;;
