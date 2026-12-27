type spec =
  { families : int
  ; funds_per_family : int
  ; stocks : int
  ; concentrated : int
  ; stake : float
  ; seed : int
  }

let small =
  { families = 8
  ; funds_per_family = 3
  ; stocks = 300
  ; concentrated = 40
  ; stake = 0.10
  ; seed = 1
  }
;;

let large =
  { families = 100
  ; funds_per_family = 10
  ; stocks = 4000
  ; concentrated = 150
  ; stake = 0.10
  ; seed = 3
  }
;;

let ( // ) = Filename.concat
let cusip i = Printf.sprintf "%07dA%d" i (i mod 10)
let series f k = Printf.sprintf "S%09d" ((f * 100) + k + 1)
let wide_series f = Printf.sprintf "S%09d" ((f * 100) + 99)
let outstanding i = 10_000_000 + (i * 137_000)

(* Each stock has a home family. The home family's funds split its stake; every
   other family holds a sliver of one stock in five. *)
let plan spec =
  let state = Random.State.make [| spec.seed |] in
  Array.init spec.stocks (fun i ->
    let home = i mod spec.families in
    let stake =
      if i < spec.concentrated then spec.stake else 0.001 +. Random.State.float state 0.02
    in
    let weights =
      Array.init spec.funds_per_family (fun _ -> 0.2 +. Random.State.float state 1.)
    in
    let sum = Array.fold_left ( +. ) 0. weights in
    let narrow =
      Array.map
        (fun w ->
           int_of_float (Float.ceil (stake *. w /. sum *. float_of_int (outstanding i))))
        weights
    in
    let slivers =
      List.init spec.families Fun.id
      |> List.filter (fun f -> f <> home && Random.State.int state 5 = 0)
      |> List.map (fun f -> f, outstanding i / 1000)
    in
    home, narrow, slivers)
;;

let truth spec level =
  Array.to_list (plan spec)
  |> List.filteri (fun i (_, narrow, _) ->
    float_of_int (Array.fold_left ( + ) 0 narrow) /. float_of_int (outstanding i) >= level)
  |> List.length
;;

let table path header rows =
  Out_channel.with_open_bin path (fun oc ->
    List.iter
      (fun row -> Out_channel.output_string oc (String.concat "\t" row ^ "\n"))
      (header :: rows))
;;

let write ~dir spec =
  let plan = plan spec in
  Sys.mkdir dir 0o755;
  Sys.mkdir (dir // "refs") 0o755;
  let families = List.init spec.families Fun.id
  and stocks = List.init spec.stocks Fun.id in
  let quarters =
    [ "2023-12-31", "2024-02-28"; "2024-03-31", "2024-05-30"; "2024-06-30", "2024-08-29" ]
  in
  List.iteri
    (fun q (report_date, filed) ->
       let report n series holdings : Nport_world.report =
         { accession = Printf.sprintf "%010d-24-%06d" (q + 1) n
         ; form = "NPORT-P"
         ; filed
         ; report_date
         ; series
         ; cik = "77"
         ; final = false
         ; holdings
         }
       in
       (* Everyone's holdings grow one percent a quarter, a plain inflow. *)
       let shares n = string_of_int (n * (100 + q) / 102) in
       let narrow f k =
         List.filter_map
           (fun i ->
              let home, own, slivers = plan.(i) in
              if home = f
              then Some (Nport_world.stock (cusip i) (shares own.(k)))
              else if k = 0
              then
                Option.map
                  (fun n -> Nport_world.stock (cusip i) (shares n))
                  (List.assoc_opt f slivers)
              else None)
           stocks
       and wide =
         List.map
           (fun i -> Nport_world.stock (cusip i) (shares (outstanding i / 20)))
           stocks
       in
       let reports =
         List.concat_map
           (fun f ->
              report ((f * 100) + 99) (wide_series f) wide
              :: List.init spec.funds_per_family (fun k ->
                report ((f * 100) + k + 1) (series f k) (narrow f k)))
           families
       in
       let archive = dir // Printf.sprintf "archive%d" q in
       Nport_world.write ~dir:archive (List.to_seq reports);
       ignore (Nport_ingest.run ~ledger:(dir // "ledger") archive : Yojson.Safe.t))
    quarters;
  let refs = dir // "refs" in
  let known = "2023-12-01"
  and source = "synthetic" in
  table
    (refs // "funds.tsv")
    [ "series"; "family"; "kind"; "known_at"; "source" ]
    (List.concat_map
       (fun f ->
          let family = Printf.sprintf "family%d" f in
          [ wide_series f; family; "broad"; known; source ]
          :: List.init spec.funds_per_family (fun k ->
            [ series f k
            ; family
            ; (if k = 0 then "sector" else "thematic")
            ; known
            ; source
            ]))
       families);
  table
    (refs // "securities.tsv")
    [ "security"; "issuer"; "sector"; "known_at"; "source" ]
    (List.map
       (fun i ->
          [ cusip i
          ; Printf.sprintf "issuer%03d" i
          ; Printf.sprintf "sector%d" (i mod 7)
          ; known
          ; source
          ])
       stocks);
  table
    (refs // "shares_out.tsv")
    [ "security"; "as_of"; "shares"; "known_at"; "source" ]
    (List.map
       (fun i ->
          [ cusip i; "2023-12-15"; string_of_int (outstanding i); "2023-12-20"; source ])
       stocks)
;;
