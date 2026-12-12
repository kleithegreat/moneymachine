let t = 1_700_000_000_000

let line ?(version = 1) event recv =
  let r =
    match recv with
    | None -> "null"
    | Some x -> string_of_int (t + x)
  in
  Printf.sprintf
    {|{"recv":%s,"msg":{"channel":"l2Book","data":{"coin":"TEST","time":%d,"version":%d}}}|}
    r
    (t + event)
    version
;;

let inventory ?(multiplexed = false) lines =
  Mmfabric.Coverage.report
    ~multiplexed
    ~coin:"TEST"
    ~start_ms:t
    ~stop_ms:(t + 100)
    ~gap_ms:25
    (List.to_seq lines)
;;

let%test_unit "receipt order, ambiguous copies, skew and two clocks" =
  let rows =
    [ line 100 None
    ; line 0 (Some 55)
    ; line 0 None
    ; line 0 (Some 40)
    ; line 20 (Some 15)
    ; line 25 (Some 15)
    ; line 40 None
    ; line 60 (Some 65)
    ; line ~version:2 60 (Some 70)
    ; line 75 (Some 100)
    ]
  in
  let r = inventory rows in
  assert (inventory (List.rev rows) = r);
  let open Yojson.Safe.Util in
  let value key obj = member key obj |> to_int in
  List.iter
    (fun (k, n) -> assert (value k r = n))
    [ "rows", 10
    ; "outside_window", 1
    ; "missing_receipt_rows", 2
    ; "duplicate_excess", 3
    ; "conflicting_events", 1
    ; "conflicting_rows", 2
    ; "events_without_receipt", 1
    ; "negative_skew", 2
    ; "out_of_order", 1
    ; "late_known", 1
    ];
  let lag = member "lag_ms" r in
  assert (value "p50" lag = -5 && value "p95" lag = 40);
  let event = member "event_gaps" r
  and known = member "known_gaps" r in
  assert (value "max_gap_ms" event = 35 && value "gaps_over" event = 1);
  assert (value "points" known = 3 && value "max_gap_ms" known = 60)
;;

let%test_unit "multiplexed channel: another coin cannot fill a gap or cause a conflict" =
  let other =
    {|{"recv":1700000000011,"msg":{"channel":"l2Book","data":{"coin":"OTHER","time":1700000000010}}}|}
  in
  let chosen = line 10 (Some 20) in
  let r = inventory ~multiplexed:true [ chosen; other; line 100 None ] in
  let open Yojson.Safe.Util in
  assert (member "other_coins" r = `Int 1);
  assert (member "outside_window" r = `Int 1);
  assert (member "duplicate_excess" r = `Int 0);
  assert (member "known_gaps" r = member "known_gaps" (inventory [ chosen ]))
;;

let%test_unit "no receipts means the whole window is uncovered" =
  let open Yojson.Safe.Util in
  List.iter
    (fun lines ->
       let r = inventory lines in
       assert (member "p95" (member "lag_ms" r) = `Null);
       assert (member "max_gap_ms" (member "known_gaps" r) = `Int 100))
    [ []; [ line 10 None; line 90 None ] ]
;;

let%test_unit "reject invalid clocks, malformed input and mixed streams" =
  let refuses f =
    match f () with
    | _ -> false
    | exception (Invalid_argument _ | Yojson.Json_error _) -> true
  in
  let future_other =
    {|{"recv":1793491200000,"msg":{"channel":"l2Book","data":{"coin":"OTHER","time":1700000000000}}}|}
  in
  assert (refuses (fun () -> inventory ~multiplexed:true [ future_other ]));
  List.iter
    (fun bad -> assert (refuses (fun () -> inventory [ line 0 None; bad ])))
    [ "{"
    ; "{}"
    ; line 1 (Some 100_000_000_000)
    ; line (-t) None
    ; {|{"msg":{"channel":"l2Book","data":{"coin":"OTHER","time":1700000000000}}}|}
    ];
  assert (
    refuses (fun () ->
      Mmfabric.Coverage.report
        ~coin:"TEST"
        ~start_ms:t
        ~stop_ms:1_793_491_200_001
        ~gap_ms:1
        Seq.empty))
;;
