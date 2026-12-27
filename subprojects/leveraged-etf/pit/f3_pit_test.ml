(* Synthetic tests for F3 point-in-time selection. Dates are 2025 and 2027
   placeholders, outside the protected forward window; no fixture is real
   data. Expected UTC instants come from tzdata (`TZ=America/New_York date`),
   not from the code under test. *)

open F3_pit

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  Printf.printf "  ok %s\n" name
;;

let d year month day = { year; month; day }
let session = d 2025 7 23
let prior = d 2025 7 22

(* 2025-07-23 15:25 EDT. *)
let at = 1753298700

let decision =
  match decision_at_1525_et ~session ~prior_close:prior with
  | Ok x -> x
  | Error m -> failwith m
;;

let window = [ d 2025 7 18; d 2025 7 21; prior ]
let early = at - 3600

let holding
      ?(id = "")
      ?(dating = As_of prior)
      ?(known = Some early)
      ?(a0 = 1.)
      (e : F3_input.roster_entry)
  =
  let field : F3_input.swap_field =
    match e.issuer with
    | Graniteshares -> Gs_daily_market_notional
    | Direxion -> Nport_notional_amt
  in
  { id = (if id = "" then "h-" ^ e.ticker else id)
  ; subject = e.ticker
  ; dating
  ; known
  ; body =
      Value
        { issuer = e.issuer
        ; underlying = e.underlying
        ; lev = e.lev
        ; direct_equity = 0.
        ; swaps = [ { field; amount = e.lev *. a0 } ]
        ; effective = session
        }
  }
;;

let aum_rec ?(dating = As_of prior) ?(known = Some early) ?(body = Value 1.) id ticker =
  { id; subject = ticker; dating; known; body }
;;

let vol ?(known = Some early) ?(body = Value 1.) id u w =
  { id; subject = u; dating = As_of w; known; body }
;;

let roster = F3_input.frozen_roster
let base_h = List.map (fun e -> holding e) roster

let base_a =
  List.map (fun (e : F3_input.roster_entry) -> aum_rec ("a-" ^ e.ticker) e.ticker) roster
;;

let base_v =
  List.concat_map
    (fun u -> List.map (fun w -> vol (Printf.sprintf "v-%s-%d" u w.day) u w) window)
    F3_input.roster_underlyings
;;

let sel ?(h = base_h) ?(a = base_a) ?(v = base_v) ?(w = window) ?(dec = decision) () =
  select dec ~adv_window:w ~holdings:h ~aum:a ~volume:v
;;

let gaps (s : selection) = List.map gap_to_tsv s.gaps
let issues (s : selection) = List.map issue_to_tsv s.issues

let same name got want =
  if got <> want
  then
    failwith
      (Printf.sprintf
         "FAIL %s:\n got [%s]\n want [%s]"
         name
         (String.concat "; " got)
         (String.concat "; " want));
  Printf.printf "  ok %s\n" name
;;

let net_assets_of s t =
  match List.find_opt (fun (f : F3_input.fund_input) -> f.f_ticker = t) s.funds with
  | Some f -> Some f.net_assets
  | None -> None
;;

let has_fund s t = net_assets_of s t <> None

let has_adv s u =
  List.exists (fun (a : F3_input.adv_input) -> a.adv_underlying = u) s.advs
;;

let test_decision_clock () =
  print_endline "decision clock (DST)";
  let at_of s p =
    match decision_at_1525_et ~session:s ~prior_close:p with
    | Ok x -> Some x.at
    | Error _ -> None
  in
  expect "summer EDT" (decision.at = at);
  expect
    "friday before DST start is EST"
    (at_of (d 2025 3 7) (d 2025 3 6) = Some 1741379100);
  expect "DST start sunday is EDT" (at_of (d 2025 3 9) (d 2025 3 7) = Some 1741548300);
  expect
    "monday after DST start is EDT"
    (at_of (d 2025 3 10) (d 2025 3 7) = Some 1741634700);
  expect
    "friday before DST end is EDT"
    (at_of (d 2025 10 31) (d 2025 10 30) = Some 1761938700);
  expect "DST end sunday is EST" (at_of (d 2025 11 2) (d 2025 10 31) = Some 1762115100);
  expect
    "monday after DST end is EST"
    (at_of (d 2025 11 3) (d 2025 10 31) = Some 1762201500);
  expect
    "2027 friday before DST start"
    (at_of (d 2027 3 12) (d 2027 3 11) = Some 1804883100);
  expect
    "2027 monday after DST start"
    (at_of (d 2027 3 15) (d 2027 3 12) = Some 1805138700);
  expect "winter EST" (at_of (d 2025 1 15) (d 2025 1 14) = Some 1736972700);
  expect "pre-2007 rule refused" (at_of (d 2006 7 5) (d 2006 7 3) = None);
  expect "prior close not before session" (at_of (d 2025 7 23) (d 2025 7 23) = None);
  expect "non-calendar date" (at_of (d 2025 2 29) (d 2025 2 27) = None)
;;

let test_complete () =
  print_endline "complete synthetic archive";
  let s = sel () in
  same "no gaps" (gaps s) [];
  same "no issues" (issues s) [];
  expect "15 rows" (List.length s.funds = 15);
  expect "7 advs" (List.length s.advs = 7);
  (match
     check decision ~adv_window:window ~holdings:base_h ~aum:base_a ~volume:base_v
   with
   | Ok (c, _) ->
     expect "checked AUM" (F3_input.net_assets c "NVDL" = 1.);
     expect "checked ADV" (F3_input.dollar_adv c "NVDA" = 1.)
   | Error f ->
     failwith
       ("unexpected: "
        ^ String.concat "; " (List.map F3_input.issue_to_tsv f.check_issues)
        ^ String.concat "; " (List.map gap_to_tsv f.gaps)));
  (* A fund row is known only when both of its sources are. *)
  let a =
    List.map
      (fun r -> if r.subject = "NVDL" then { r with known = Some (early + 600) } else r)
      base_a
  in
  let s = sel ~a () in
  let f = List.find (fun (f : F3_input.fund_input) -> f.f_ticker = "NVDL") s.funds in
  expect "row receipt is the later source" (f.received = Some (early + 600))
;;

let test_receipt_boundary () =
  print_endline "receipt boundary and revisions";
  let a =
    base_a
    @ [ aum_rec ~known:(Some (at - 60)) ~body:(Value 1.5) "a-NVDL-r1" "NVDL"
      ; aum_rec ~known:(Some at) ~body:(Value 2.) "a-NVDL-r2" "NVDL"
      ; aum_rec ~known:(Some (at + 1)) ~body:(Value 3.) "a-NVDL-r3" "NVDL"
      ]
  in
  let s = sel ~a () in
  expect
    "revision known exactly at the decision is used"
    (net_assets_of s "NVDL" = Some 2.);
  expect
    "provenance names it"
    (List.exists
       (fun (p : provenance) -> p.p_subject = Aum "NVDL" && p.p_ids = [ "a-NVDL-r2" ])
       s.provenance);
  let a = base_a @ [ aum_rec ~known:(Some (at + 1)) ~body:(Value 3.) "late" "NVDL" ] in
  expect "revision one second late is ignored" (net_assets_of (sel ~a ()) "NVDL" = Some 1.);
  (* Receipt order, not list order, decides. *)
  let a =
    aum_rec ~known:(Some (at - 10)) ~body:(Value 4.) "newer" "NVDL"
    :: List.rev (aum_rec ~known:(Some (at - 20)) ~body:(Value 5.) "older" "NVDL" :: base_a)
  in
  expect "latest receipt wins" (net_assets_of (sel ~a ()) "NVDL" = Some 4.)
;;

let test_retraction_conflict () =
  print_endline "retractions, conflicts, duplicates";
  let retract = aum_rec ~known:(Some (at - 10)) ~body:Retraction "a-NVDL-x" "NVDL" in
  let s = sel ~a:(base_a @ [ retract ]) () in
  same "retracted" (gaps s) [ Printf.sprintf "retracted\taum:NVDL\tknown=%d" (at - 10) ];
  expect "no row" (not (has_fund s "NVDL"));
  (match
     check
       decision
       ~adv_window:window
       ~holdings:base_h
       ~aum:(base_a @ [ retract ])
       ~volume:base_v
   with
   | Ok _ -> failwith "FAIL retraction passed check"
   | Error f ->
     expect
       "check reports the missing fund"
       (List.exists (fun i -> F3_input.issue_code i = "missing_fund") f.check_issues));
  let again = aum_rec ~known:(Some (at - 5)) ~body:(Value 6.) "a-NVDL-y" "NVDL" in
  expect
    "republished after retraction"
    (net_assets_of (sel ~a:(base_a @ [ retract; again ]) ()) "NVDL" = Some 6.);
  let c1 = aum_rec ~known:(Some (at - 10)) ~body:(Value 7.) "c1" "NVDL" in
  let c2 = aum_rec ~known:(Some (at - 10)) ~body:(Value 8.) "c2" "NVDL" in
  let s = sel ~a:(base_a @ [ c2; c1 ]) () in
  same
    "conflict is a gap"
    (gaps s)
    [ Printf.sprintf "conflicting_versions\taum:NVDL\tknown=%d ids=c1,c2" (at - 10) ];
  let c3 = aum_rec ~known:(Some (at - 10)) ~body:Retraction "c3" "NVDL" in
  expect
    "value and retraction at one receipt conflict"
    (match (sel ~a:(base_a @ [ c1; c3 ]) ()).gaps with
     | [ Conflicting_versions _ ] -> true
     | _ -> false);
  let dup = aum_rec ~known:(Some (at - 10)) ~body:(Value 7.) "c1-copy" "NVDL" in
  let s = sel ~a:(base_a @ [ c1; dup ]) () in
  expect "identical duplicates collapse" (net_assets_of s "NVDL" = Some 7.);
  expect
    "both ids kept"
    (List.exists (fun (p : provenance) -> p.p_ids = [ "c1"; "c1-copy" ]) s.provenance)
;;

let test_missing_stale () =
  print_endline "incomplete roster, stale holdings, ADV gaps";
  let h = List.filter (fun r -> r.subject <> "AAPD") base_h in
  let s = sel ~h () in
  same "missing holdings" (gaps s) [ "missing\tholdings:AAPD\t" ];
  expect "only 14 rows" (List.length s.funds = 14);
  let old = holding ~id:"h-AAPD-old" ~dating:(As_of (d 2025 7 21)) (List.nth roster 8) in
  same
    "only an earlier close"
    (gaps (sel ~h:(old :: h) ()))
    [ "stale_only\tholdings:AAPD\tlatest_as_of=2025-07-21" ];
  let v = List.filter (fun r -> r.id <> "v-NVDA-21") base_v in
  let s = sel ~v () in
  same "missing volume day" (gaps s) [ "missing\tvolume:NVDA:2025-07-21\t" ];
  expect "no NVDA ADV" (not (has_adv s "NVDA"));
  expect "others built" (List.length s.advs = 6);
  (* The prior close's volume is not filled from the day before. *)
  let v = List.filter (fun r -> r.id <> "v-COIN-22") base_v in
  same
    "missing prior-close volume"
    (gaps (sel ~v ()))
    [ "missing\tvolume:COIN:2025-07-22\t" ];
  (* Same-session volume known before 15:25 is a dating error, not ADV. *)
  let v = base_v @ [ vol "today" "NVDA" session ] in
  same
    "session volume rejected"
    (issues (sel ~v ()))
    [ "dated_after_prior_close\ttoday\t2025-07-23" ]
;;

let test_untimed_unverified () =
  print_endline "untimed and unverified records";
  let u = aum_rec ~known:None ~body:(Value 9.) "a-NVDL-untimed" "NVDL" in
  let s = sel ~a:(base_a @ [ u ]) () in
  same "untimed blocks" (gaps s) [ "untimed\taum:NVDL\tids=a-NVDL-untimed" ];
  expect "no imputed row" (not (has_fund s "NVDL"));
  let u_old = aum_rec ~known:None ~dating:(As_of (d 2025 7 21)) "a-NVDL-old" "NVDL" in
  same "untimed earlier close is irrelevant" (gaps (sel ~a:(base_a @ [ u_old ]) ())) [];
  let unv claimed =
    holding
      ~id:("h-NVDU-" ^ string_of_int claimed.day)
      ~dating:(Unverified { claimed; note = "TradeDate D or D+1" })
      (List.nth roster 3)
  in
  same
    "unverified D blocks"
    (gaps (sel ~h:(base_h @ [ unv prior ]) ()))
    [ "unverified_dating\tholdings:NVDU\tids=h-NVDU-22 notes=TradeDate D or D+1" ];
  same
    "unverified D+1 blocks"
    (gaps (sel ~h:(base_h @ [ unv session ]) ()))
    [ "unverified_dating\tholdings:NVDU\tids=h-NVDU-23 notes=TradeDate D or D+1" ];
  same
    "unverified older date is irrelevant"
    (gaps (sel ~h:(base_h @ [ unv (d 2025 7 18) ]) ()))
    [];
  same
    "unverified only: one reason"
    (gaps (sel ~h:(List.filter (fun r -> r.subject <> "NVDU") base_h @ [ unv prior ]) ()))
    [ "unverified_dating\tholdings:NVDU\tids=h-NVDU-22 notes=TradeDate D or D+1" ]
;;

let test_issues () =
  print_endline "typed issues";
  let x = aum_rec "a-XYZ" "XYZU" in
  same
    "unknown ticker"
    (issues (sel ~a:(base_a @ [ x ]) ()))
    [ "unknown_ticker\ta-XYZ\tXYZU" ];
  let x = vol "v-XYZ" "XYZ" prior in
  same
    "unknown underlying"
    (issues (sel ~v:(base_v @ [ x ]) ()))
    [ "unknown_underlying\tv-XYZ\tXYZ" ];
  let x = aum_rec ~dating:(As_of (d 2025 2 30)) "bad" "NVDL" in
  same
    "bad date"
    (issues (sel ~a:(base_a @ [ x ]) ()))
    [ "invalid_record_date\tbad\t2025-02-30" ];
  let w = [ d 2025 7 18; d 2025 7 21 ] in
  let s = sel ~w () in
  same
    "window must end at prior close"
    (issues s)
    [ "invalid_window\t\tadv window ends at 2025-07-21, not the prior close" ];
  expect "no ADV from a bad window" (s.advs = []);
  same "empty window" (issues (sel ~w:[] ())) [ "invalid_window\t\tadv window is empty" ];
  same
    "unordered window"
    (issues (sel ~w:[ d 2025 7 21; d 2025 7 18; prior ] ()))
    [ "invalid_window\t\tadv window is not strictly increasing" ];
  let v =
    List.map
      (fun r -> if r.id = "v-TSLA-21" then { r with body = Value (-1.) } else r)
      base_v
  in
  let s = sel ~v () in
  same "negative volume" (issues s) [ "invalid_volume\tv-TSLA-21\tTSLA 2025-07-21 -1" ];
  expect "no TSLA ADV" (not (has_adv s "TSLA"));
  let bad = { decision with prior_close = session } in
  same
    "invalid decision"
    (issues (sel ~dec:bad ()))
    [ "invalid_decision\t\tprior_close is not before session" ]
;;

let test_adv_mean () =
  print_endline "ADV mean and bound";
  let vals = [ 0.1; 0.2; 0.7 ] in
  let v =
    List.filter (fun r -> r.subject <> "MSFT") base_v
    @ List.map2
        (fun w x -> vol ("m" ^ string_of_int w.day) "MSFT" w ~body:(Value x))
        window
        vals
  in
  let s = sel ~v () in
  let a = List.find (fun (a : F3_input.adv_input) -> a.adv_underlying = "MSFT") s.advs in
  let g = List.assoc "MSFT" s.adv_guarded in
  expect "mean in window order" (a.adv = (0.1 +. 0.2 +. 0.7) /. 3.);
  expect
    "guarded value is the passed float"
    (Int64.bits_of_float g.value = Int64.bits_of_float a.adv);
  expect "window ends at prior close" (a.adv_window_end = prior);
  (* The mean's bound exceeds a single decimal conversion's u|x|. *)
  expect "bound exceeds one conversion" (g.err > (F3_guard.input a.adv).err)
;;

let test_dst_visibility () =
  print_endline "DST and visibility";
  (* 19:30 UTC is 14:30 EST (visible) in January, 15:30 EDT (late) in July. *)
  let winter =
    match decision_at_1525_et ~session:(d 2025 1 15) ~prior_close:(d 2025 1 14) with
    | Ok x -> x
    | Error m -> failwith m
  in
  let t1930 day_at = day_at - (55 * 60) in
  let rec_at known =
    aum_rec ~dating:(As_of winter.prior_close) ~known:(Some known) "w" "NVDL"
  in
  let s =
    select
      winter
      ~adv_window:[ d 2025 1 14 ]
      ~holdings:[]
      ~aum:[ rec_at (t1930 winter.at) ]
      ~volume:[]
  in
  expect
    "winter 19:30Z visible"
    (List.exists (fun (p : provenance) -> p.p_subject = Aum "NVDL") s.provenance);
  let summer_1930 = at + (5 * 60) in
  let a =
    List.filter (fun r -> r.subject <> "NVDL") base_a
    @ [ aum_rec ~known:(Some summer_1930) "s" "NVDL" ]
  in
  same "summer 19:30Z is after 15:25 EDT" (gaps (sel ~a ())) [ "missing\taum:NVDL\t" ]
;;

(* Daily dollar volumes, each a multiple of 2^-20, whose exact mean is $1B but
   whose float mean rounds below it (same construction as PR 18's
   f3_input_test.ml; synthetic and adversarial). *)
let adversarial_volumes n =
  let q = ldexp 1. (-20) in
  let base = 1_000_000_000 lsl 20 in
  let to_float k = ldexp (float_of_int k) (-20) in
  let s = ref 0.
  and exact = ref 0
  and acc = ref [] in
  for _ = 1 to n - 1 do
    let s_q = int_of_float (!s /. q) in
    let ulp = int_of_float ((Float.succ (!s +. 1e9) -. (!s +. 1e9)) /. q) in
    let d =
      if ulp >= 4 then ((ulp / 2) - 1 - ((s_q + base) mod ulp) + ulp) mod ulp else 0
    in
    let v = base + d in
    acc := to_float v :: !acc;
    exact := !exact + v;
    s := !s +. to_float v
  done;
  List.rev (to_float ((n * base) - !exact) :: !acc)
;;

let prev_day x =
  if x.day > 1
  then { x with day = x.day - 1 }
  else if x.month > 1
  then (
    let m = x.month - 1 in
    let last =
      match m with
      | 2 -> if x.year mod 4 = 0 then 29 else 28
      | 4 | 6 | 9 | 11 -> 30
      | _ -> 31
    in
    { x with month = m; day = last })
  else { year = x.year - 1; month = 12; day = 31 }
;;

(* AAPL +40 bp against COIN -170 bp at $100M AUM is an exact tie when both
   ADVs are exactly $1B. COIN's ADV is the mean of 1,000 adversarial days, so
   its float is below $1B; the adapter must carry the mean's bound into
   F3_input.check so the tie is not read as a strict pass. *)
let test_adv_mean_near_tie () =
  print_endline "ADV mean near-tie through the adapter";
  let n = 1000 in
  let w =
    let rec back k x acc = if k = 0 then acc else back (k - 1) (prev_day x) (x :: acc) in
    back n prior []
  in
  let coin = adversarial_volumes n in
  let v =
    List.concat_map
      (fun u ->
         if u = "COIN"
         then
           List.map2
             (fun day x ->
                vol
                  ~body:(Value x)
                  (Printf.sprintf "c-%04d-%02d-%02d" day.year day.month day.day)
                  u
                  day)
             w
             coin
         else List.map (fun day -> vol ~body:(Value 1e9) "flat" u day) w)
      F3_input.roster_underlyings
  in
  let h = List.map (fun e -> holding ~a0:1e8 e) roster in
  let a = List.map (fun (r : aum_record) -> { r with body = Value 1e8 }) base_a in
  let x = { F3_input.leg_underlying = "AAPL"; r_a = 0.; r_late = 0.004 }
  and y = { F3_input.leg_underlying = "COIN"; r_a = 0.; r_late = -0.017 }
  and y' = { F3_input.leg_underlying = "COIN"; r_a = 0.; r_late = -0.0171 } in
  match check decision ~adv_window:w ~holdings:h ~aum:a ~volume:v with
  | Error f ->
    failwith
      ("unexpected: "
       ^ String.concat "; " (List.map F3_input.issue_to_tsv f.check_issues)
       ^ String.concat "; " (List.map gap_to_tsv f.gaps))
  | Ok (c, s) ->
    let g = List.assoc "COIN" s.adv_guarded in
    expect "COIN float mean is below the exact $1B" (F3_input.dollar_adv c "COIN" < 1e9);
    expect "mean bound covers the true error" (1e9 -. g.value <= g.err);
    (match F3_input.check decision s.funds s.advs with
     | Ok plain ->
       expect
         "control: without the bound the tie reads as strict"
         (F3_input.rank_survives plain ~x ~y)
     | Error _ -> failwith "FAIL plain check");
    expect
      "with the bound the tie is within the guard"
      (F3_guard.sign (F3_input.rank_gap c ~x ~y) = Within_guard);
    expect "the tie does not survive" (not (F3_input.rank_survives c ~x ~y));
    expect "a clear separation still survives" (F3_input.rank_survives c ~x ~y:y')
;;

(* W21C audit (PR 36): a decision whose instant is a day late must not move the
   visibility cutoff. Records received at 16:25 ET are selected by nothing. *)
let test_decision_must_match_clock () =
  print_endline "decision instant tied to its session";
  let late = Some (at + 3600) in
  let h = List.map (fun e -> holding ~known:late e) roster in
  let a = List.map (fun (r : aum_record) -> { r with known = late }) base_a in
  expect "real decision excludes 16:25 ET receipts" (not (has_fund (sel ~h ~a ()) "NVDL"));
  let shifted = { decision with at = at + 86_400 } in
  let s = sel ~h ~a ~dec:shifted () in
  expect
    "shifted decision selects nothing"
    (s.funds = [] && s.advs = [] && s.provenance = []);
  same
    "shifted decision is reported"
    (issues s)
    [ "invalid_decision\t\tat is not 15:25 America/New_York on session" ];
  expect
    "check refuses it too"
    (match check shifted ~adv_window:window ~holdings:h ~aum:a ~volume:base_v with
     | Ok _ -> false
     | Error f -> f.issues <> []);
  let one_second = { decision with at = at - 1 } in
  expect "an instant one second early is refused" ((sel ~dec:one_second ()).issues <> []);
  expect
    "protected-window session refused by the shared clock"
    (Result.is_error
       (decision_at_1525_et ~session:(d 2026 12 1) ~prior_close:(d 2026 11 30)));
  expect
    "same clock as F3_input"
    (decision_at_1525_et ~session ~prior_close:prior
     = F3_input.decision_at_1525_et ~session ~prior_close:prior)
;;

(* Deterministic generators for invariance checks. *)

let pick st xs = List.nth xs (Random.State.int st (List.length xs))

let random_future st =
  let after = at + 1 + Random.State.int st 100_000 in
  let e = pick st roster in
  let dates = [ prior; session; d 2025 7 21; d 2025 7 18; d 2025 2 30; d 2025 8 1 ] in
  let dating =
    if Random.State.bool st
    then As_of (pick st dates)
    else Unverified { claimed = pick st dates; note = "n" }
  in
  let id = Printf.sprintf "f%d" (Random.State.int st 1_000_000) in
  let body x = if Random.State.int st 4 = 0 then Retraction else Value x in
  let tick = if Random.State.int st 5 = 0 then "ZZZ" else e.ticker in
  match Random.State.int st 3 with
  | 0 ->
    let h = holding ~id ~dating ~known:(Some after) e in
    `H
      { h with
        subject = tick
      ; body =
          (match body 0. with
           | Retraction -> Retraction
           | Value _ -> h.body)
      }
  | 1 ->
    `A
      { id
      ; subject = tick
      ; dating
      ; known = Some after
      ; body = body (Random.State.float st 5.)
      }
  | _ ->
    let u = if Random.State.int st 5 = 0 then "ZZZ" else e.underlying in
    `V
      { id
      ; subject = u
      ; dating
      ; known = Some after
      ; body = body (Random.State.float st 5. -. 1.)
      }
;;

let shuffle st xs =
  List.map (fun x -> Random.State.bits st, x) xs
  |> List.sort (fun (a, _) (b, _) -> compare a b)
  |> List.map snd
;;

let test_invariance () =
  print_endline "future mutation and permutation invariance";
  let st = Random.State.make [| 20 |] in
  (* Bases with and without gaps, so gap reporting is covered too. *)
  let bases =
    [ base_h, base_a, base_v
    ; List.filter (fun r -> r.subject <> "AAPD") base_h, base_a, base_v
    ; ( base_h
      , base_a @ [ aum_rec ~known:None "u" "NVDL" ]
      , List.filter (fun r -> r.id <> "v-NVDA-21") base_v )
    ]
  in
  List.iteri
    (fun bi (h, a, v) ->
       let base = sel ~h ~a ~v () in
       for trial = 1 to 200 do
         let extra = List.init (1 + Random.State.int st 20) (fun _ -> random_future st) in
         let h' =
           h
           @ List.filter_map
               (function
                 | `H r -> Some r
                 | _ -> None)
               extra
         in
         let a' =
           a
           @ List.filter_map
               (function
                 | `A r -> Some r
                 | _ -> None)
               extra
         in
         let v' =
           v
           @ List.filter_map
               (function
                 | `V r -> Some r
                 | _ -> None)
               extra
         in
         let got = sel ~h:(shuffle st h') ~a:(shuffle st a') ~v:(shuffle st v') () in
         if compare got base <> 0
         then failwith (Printf.sprintf "FAIL invariance base %d trial %d" bi trial)
       done;
       Printf.printf "  ok base %d: 200 future mutations and shuffles\n" bi)
    bases;
  (* Positive control: the same mutations known one second before the
     decision must be able to change the result. *)
  let changed = ref false in
  for _ = 1 to 50 do
    let r =
      aum_rec ~known:(Some (at - 1)) ~body:(Value (Random.State.float st 5.)) "p" "NVDL"
    in
    if compare (sel ~a:(base_a @ [ r ]) ()) (sel ()) <> 0 then changed := true
  done;
  expect "positive control: pre-decision revision changes the result" !changed
;;

let () =
  test_decision_clock ();
  test_complete ();
  test_receipt_boundary ();
  test_retraction_conflict ();
  test_missing_stale ();
  test_untimed_unverified ();
  test_issues ();
  test_adv_mean ();
  test_dst_visibility ();
  test_adv_mean_near_tie ();
  test_decision_must_match_clock ();
  test_invariance ();
  print_endline "f3_pit: all tests passed"
;;
