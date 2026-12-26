module D = Thirteenf_data
module V = Thirteenf_develop
module R = Thirteenf_reconcile
module P = Thirteenf_pairs
module S = Thirteenf_rebuild.Stages
module Day = Thirteenf_rebuild.Day

type loaded =
  { data : D.t
  ; prepared : V.prepared
  ; period : Day.t
  }

let load ~data ~period =
  let prior = D.previous_quarter period in
  let data = D.load data ~periods:[ period; prior ] in
  { data
  ; prepared = V.prepare data ~period ~prior ~issuers:V.Security ~families:None
  ; period = Option.get (Day.of_string period)
  }
;;

let set_aside l = l.data.D.excluded

type screened =
  { cik : string
  ; status : string
  ; filing : Thirteenf.submission option
  ; positions : (string * R.position_change) list (** kind *)
  ; continuing : int
  ; entries : int
  ; exits : int
  }

let screen (l : loaded) (c : R.convention) =
  let run entries_exits =
    R.screen_managers { c with entries_exits } l.prepared.input.managers
  in
  let continuing = run R.Continuing_only
  and entries = run R.Entries_only
  and exits = run R.Exits_only in
  (* Its prior row count is tested before the current one, ours after; the test without the former tells a
     manager that fails both. *)
  let any_prior =
    R.screen_managers { c with prior_rows = R.Any_prior_rows } l.prepared.input.managers
  in
  let count (s : R.screened_manager) =
    match s.result with
    | Ok (_, p) -> p
    | Error _ -> []
  in
  List.map2
    (fun (cont : R.screened_manager)
      ((e : R.screened_manager), (x, (a : R.screened_manager))) ->
       let base = count cont in
       let kept = Hashtbl.create 64 in
       List.iter (fun (p : R.position_change) -> Hashtbl.replace kept p.p_cusip ()) base;
       let extra s =
         List.filter
           (fun (p : R.position_change) -> not (Hashtbl.mem kept p.p_cusip))
           (count s)
       in
       let ins = extra e
       and outs = extra x in
       let status =
         match cont.result with
         | Ok _ -> "eligible"
         | Error R.No_current_original -> ""
         | Error No_prior -> "no_prior"
         | Error Prior_not_yet_known -> "prior_not_earlier"
         | Error (Too_few_rows | Too_many_rows) -> "current_rows_out_of_range"
         | Error Too_few_continuing -> "few_continuing"
         | Error Prior_rows_out_of_bounds ->
           (match a.result with
            | Error (Too_few_rows | Too_many_rows) -> "current_rows_out_of_range"
            | _ -> "prior_rows_out_of_range")
         | Error r -> R.manager_reason_code r
       in
       { cik = cont.s_cik
       ; status
       ; filing =
           (match cont.result with
            | Ok (s, _) -> Some s
            | Error _ -> None)
       ; positions =
           (List.map (fun p -> "continuing", p) base
            @
            if c.entries_exits = R.Continuing_only
            then []
            else List.map (fun p -> "entry", p) ins @ List.map (fun p -> "exit", p) outs)
       ; continuing = List.length base
       ; entries = List.length ins
       ; exits = List.length outs
       })
    continuing
    (List.combine entries (List.combine exits any_prior))
;;

let sign = function
  | P.Increase -> 1
  | P.Decrease -> -1
  | P.Unchanged -> 0
;;

let write l ~convention ~inputs ~dir =
  let c =
    match V.profile ("desktop_" ^ convention) with
    | Some c -> c
    | None -> invalid_arg ("no convention " ^ convention)
  in
  let managers = List.filter (fun m -> m.status <> "") (screen l c) in
  let step = R.run l.prepared.input c in
  (try Sys.mkdir dir 0o755 with
   | Sys_error m -> raise (S.Refused m));
  S.write_about
    dir
    { producer = "mm13freconcile"
    ; period = Day.to_string l.period
    ; convention
    ; options = "desktop_" ^ convention
    ; inputs
    };
  let write file fill =
    S.write_stage
      dir
      (List.find (fun (s : S.stage) -> s.file = file) S.stages)
      (fun emit -> List.iter emit (List.sort compare (fill ())))
  in
  let int = string_of_int in
  write "1-managers" (fun () ->
    List.map
      (fun m ->
         let accession, filed =
           match m.filing with
           | Some s -> s.accession, s.filing_date
           | None -> S.hidden, S.hidden
         in
         [ m.cik; m.status; accession; filed; S.hidden; S.hidden; S.hidden; S.hidden ])
      managers);
  write "3-positions" (fun () ->
    List.filter_map
      (fun m ->
         match m.status with
         | "eligible" -> Some [ m.cik; int m.continuing; int m.entries; int m.exits ]
         | "few_continuing" -> Some [ m.cik; S.hidden; S.hidden; S.hidden ]
         | _ -> None)
      managers);
  write "5-votes" (fun () ->
    List.concat_map
      (fun m ->
         match m.filing with
         | None -> []
         | Some s ->
           let day = Option.get (Day.of_string s.filing_date) - l.period in
           if day < 1 || day > 49
           then []
           else
             List.filter_map
               (fun (kind, (p : R.position_change)) ->
                  let adjusted = sign p.p_adjusted
                  and raw = sign p.p_raw in
                  if adjusted = 0 && raw = 0
                  then None
                  else
                    Some [ p.p_cusip; s.filing_date; m.cik; kind; int adjusted; int raw ])
               m.positions)
      managers);
  let raw = Hashtbl.create 8192 in
  List.iter (fun (i, p) -> Hashtbl.replace raw i p) (List.assoc "raw_breadth" step.arms);
  write "7-crossings" (fun () ->
    List.map
      (fun (e : P.event) ->
         let date = e.decided_at / 86400 in
         [ e.issuer
         ; Day.to_string date
         ; int (date - l.period)
         ; int (e.breadth.up - e.breadth.down)
         ; S.hidden
         ])
      step.events);
  write "8-outcomes" (fun () ->
    List.map
      (fun (e : P.event) ->
         let prediction = Hashtbl.find raw e.issuer in
         let right up =
           match e.outcome with
           | P.Positive -> if up then "yes" else "no"
           | Negative -> if up then "no" else "yes"
           | Zero -> "undecided"
           | Uncertain -> "uncertain"
         in
         let tie = prediction = P.Abstain in
         [ e.issuer
         ; int (e.outcome_votes.up - e.outcome_votes.down)
         ; right (e.side = P.Up)
         ; (if tie && (e.outcome = P.Positive || e.outcome = Negative)
            then "no"
            else right (prediction = P.Predict_up))
         ; (if tie then "yes" else "no")
         ])
      step.events);
  let sum f = List.fold_left (fun n (s : P.stratum) -> n + f s) 0 step.report.strata in
  let totals =
    ( sum (fun s -> s.events)
    , sum (fun s -> s.positive + s.negative)
    , sum (fun s -> s.a.correct)
    , sum (fun s -> s.b.correct)
    , sum (fun s -> s.b.abstain) )
  in
  let events, decided, adjusted, raw_correct, ties = totals in
  write "9-totals" (fun () ->
    [ [ "events"; int events ]
    ; [ "decided"; int decided ]
    ; [ "adjusted_correct"; int adjusted ]
    ; [ "raw_correct"; int raw_correct ]
    ; [ "raw_ties"; int ties ]
    ]);
  totals
;;
