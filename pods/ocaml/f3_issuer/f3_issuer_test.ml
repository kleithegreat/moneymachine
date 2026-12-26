(* Synthetic tests of the issuer-file translation. No row is a real holding. *)

open F3_issuer

let checks = ref 0

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  incr checks
;;

let day d : date = { year = 2025; month = 7; day = d }

let calendar =
  { next_session = (fun (x : date) -> { x with day = x.day + 1 })
  ; previous_session = (fun (x : date) -> { x with day = x.day - 1 })
  }
;;

let swap_row ?(ticker = "NVDA") ~shares ~price mv =
  { stock_ticker = ticker
  ; description = "NVDA SWAP GOLDMAN"
  ; shares
  ; row_price = price
  ; market_value = mv
  }
;;

(* $100M net assets, 2x: $10M of stock, $190M of swaps whose fair value is $4M. *)
let nvdu ~notional =
  { dx_ticker = "NVDU"
  ; trade_date = day 22
  ; dx_shares_outstanding = 1e6
  ; dx_nav = 100.
  ; dx_rows =
      [ { stock_ticker = "NVDA"
        ; description = "NVIDIA CORP"
        ; shares = 1e5
        ; row_price = 100.
        ; market_value = 1e7
        }
      ; swap_row ~shares:1e6 ~price:100. (if notional then 1e8 else 3e6)
      ; swap_row ~ticker:"" ~shares:9e5 ~price:100. (if notional then 9e7 else 1e6)
      ; { stock_ticker = ""
        ; description = "CASH"
        ; shares = 1e8
        ; row_price = 1.
        ; market_value = 1e8
        }
      ]
  }
;;

let nvdl rows =
  { gs_ticker = "NVDL"
  ; position_date = day 23
  ; file_date = day 22
  ; gs_shares_outstanding = 2e6
  ; gs_nav = 50.
  ; gs_rows = rows
  }
;;

let sw u v =
  { asset_group = "SW"; identifier = u; shares_par = v /. 100.; market_notional = v }
;;

let version ?(id = "v") content = { id; received = Some 1; content }
let one c v = records c calendar [ v ]

let holdings = function
  | Ok ([ (h : F3_pit.holdings_record) ], [ _ ]) ->
    (match h.body with
     | F3_pit.Value v -> h, v
     | Retraction -> failwith "FAIL retraction")
  | _ -> failwith "FAIL one record expected"
;;

let is_error = function
  | Error (_ :: _) -> true
  | _ -> false
;;

let test_graniteshares () =
  let h, v =
    holdings
      (one
         unresolved
         (version
            (Published
               (Gs
                  (nvdl
                     [ sw "NVDA" 1.5e8
                     ; sw "NVDA" 5e7
                     ; { (sw "USD" 1e8) with asset_group = "CU" }
                     ])))))
  in
  expect "two swap lines, cash left out" (List.length v.swaps = 2);
  expect "marked exposure field" ((List.hd v.swaps).field = Gs_daily_market_notional);
  expect "dates" (h.dating = As_of (day 22) && v.effective = day 23);
  let bad rows = is_error (one unresolved (version (Published (Gs (nvdl rows))))) in
  expect "swap on another stock" (bad [ sw "TSLA" 1e8 ]);
  expect "unknown asset group" (bad [ { (sw "NVDA" 1e8) with asset_group = "OP" } ]);
  expect
    "wrong issuer's file"
    (is_error
       (one
          unresolved
          (version (Published (Gs { (nvdl [ sw "NVDA" 2e8 ]) with gs_ticker = "NVDU" })))));
  expect
    "unknown fund"
    (is_error (one unresolved (version (Withdrawn { ticker = "NVDX"; close = day 22 }))))
;;

let test_direxion () =
  let read c f = holdings (one c (version (Published (Dx f)))) in
  let h, v = read unresolved (nvdu ~notional:true) in
  expect
    "open semantics stay in the refused field"
    (List.for_all
       (fun (s : F3_input.swap_amount) -> s.field = Dx_daily_market_value)
       v.swaps);
  expect
    "open dating stays unverified"
    (match h.dating with
     | Unverified { claimed; _ } -> claimed = day 22
     | As_of _ -> false);
  let total (v : F3_pit.holdings) =
    List.fold_left
      (fun a (s : F3_input.swap_amount) -> a +. s.amount)
      v.direct_equity
      v.swaps
  in
  let c exposure dating = { exposure; dating } in
  let h, v =
    read (c Assume_shares_times_price Assume_trade_date_is_close) (nvdu ~notional:false)
  in
  expect "shares times price" (total v = 2e8);
  expect "close dating" (h.dating = As_of (day 22) && v.effective = day 23);
  let h, v =
    read
      (c Assume_market_value_is_notional Assume_trade_date_is_next_session)
      (nvdu ~notional:true)
  in
  expect "market value as notional" (total v = 2e8);
  expect "next-session dating" (h.dating = As_of (day 21) && v.effective = day 22);
  let bad row =
    is_error
      (one
         unresolved
         (version (Published (Dx { (nvdu ~notional:true) with dx_rows = [ row ] }))))
  in
  expect "swap on another stock" (bad (swap_row ~ticker:"TSLA" ~shares:1. ~price:1. 1.));
  expect
    "unknown row"
    (bad
       { (swap_row ~shares:1. ~price:1. 1.) with
         stock_ticker = "XYZ"
       ; description = "BOND"
       });
  let e f =
    match dx_evidence f with
    | Ok e -> e
    | Error m -> failwith ("FAIL " ^ m)
  in
  let a = e (nvdu ~notional:true)
  and b = e (nvdu ~notional:false) in
  expect
    "both readings fit a notional file"
    (a.from_market_value = 2. && a.from_shares_times_price = 2.);
  expect
    "only shares times price fits a fair-value file"
    (b.from_shares_times_price = 2. && b.from_market_value = 0.14)
;;

let test_nport () =
  let swaps =
    [ { inception_notional = 1.2e8; unrealized = 3e7 }
    ; { inception_notional = 6e7; unrealized = -1e7 }
    ]
  in
  List.iter
    (fun issuer ->
       expect
         "both encodings give the same exposure ratio"
         (F3_reset.beta_of
            ~issuer
            ~net_assets:1e8
            ~direct_equity:0.
            (List.map (nport_line issuer) swaps)
          = 2.))
    [ F3_reset.Graniteshares; Direxion ];
  let mixed issuer =
    List.fold_left (fun a s -> a +. (nport_line issuer s).F3_reset.val_usd) 0. swaps
  in
  expect "one field across issuers does not" (mixed Graniteshares <> mixed Direxion)
;;

let () =
  test_graniteshares ();
  test_direxion ();
  test_nport ();
  Printf.printf "f3_issuer: %d checks passed\n" !checks
;;
