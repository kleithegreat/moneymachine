(* Generated hostile archives for F3 point-in-time selection (F3_pit): random version
   histories with revisions, retractions, equal-receipt conflicts, untimed and unverified
   records and exact copies, permuted; plus nonfinite and overflowing values, bad dates,
   bad windows and receipt clock edges. Every record is invented here; dates are 2025. *)

open Adv
module P = F3_pit

let fcheck = P.check
let check = Adv.check
let d year month day = { P.year; month; day }
let session = d 2025 7 23
let prior = d 2025 7 22
let at = 1753298700 (* 2025-07-23 15:25 EDT *)

let decision =
  match P.decision_at_1525_et ~session ~prior_close:prior with
  | Ok x -> x
  | Error m -> failwith m
;;

let window = [ d 2025 7 16; d 2025 7 17; d 2025 7 18; d 2025 7 21; prior ]
let roster = F3_input.frozen_roster

let holdings_body (e : F3_input.roster_entry) a0 =
  let field : F3_input.swap_field =
    match e.issuer with
    | Graniteshares -> Gs_daily_market_notional
    | Direxion -> Nport_notional_amt
  in
  P.Value
    { P.issuer = e.issuer
    ; underlying = e.underlying
    ; lev = e.lev
    ; direct_equity = 0.
    ; swaps = [ { field; amount = e.lev *. a0 } ]
    ; effective = session
    }
;;

let fresh = ref 0

let id p =
  incr fresh;
  Printf.sprintf "%s%d" p !fresh
;;

(* Receipts strictly before the decision, from a day earlier up to the decision itself. *)
let before st = Some (at - Random.State.int st 86_400)

(* For one subject: a base version at the prior close, then with small probability an
   older close, a revision at a later visible receipt, a retraction, a second version at
   the same receipt, an untimed version or an unverified-dated one. *)
let history st ~subject ~value ~dating =
  let k0 = at - 86_400 - Random.State.int st 86_400 in
  let base =
    { P.id = id "b"; subject; dating; known = Some k0; body = P.Value (value ()) }
  in
  let extra =
    match Random.State.int st 16 with
    | 0 ->
      [ { base with
          id = id "o"
        ; dating = P.As_of (d 2025 7 21)
        ; known = Some (k0 - 86_400)
        }
      ]
    | 1 | 2 -> [ { base with id = id "r"; known = before st; body = P.Value (value ()) } ]
    | 3 -> [ { base with id = id "x"; known = before st; body = P.Retraction } ]
    | 4 -> [ { base with id = id "c"; body = P.Value (value ()) } ]
    | 5 -> [ { base with id = id "u"; known = None } ]
    | 6 ->
      [ { base with
          id = id "v"
        ; dating = P.Unverified { claimed = prior; note = "TradeDate" }
        ; known = before st
        }
      ]
    | _ -> []
  in
  base :: extra
;;

let archive st =
  let h =
    List.concat_map
      (fun (e : F3_input.roster_entry) ->
         let a0 = 10. ** (3. +. Random.State.float st 7.) in
         history
           st
           ~subject:e.ticker
           ~value:(fun () ->
             match holdings_body e a0 with
             | P.Value v -> v
             | P.Retraction -> assert false)
           ~dating:(P.As_of prior))
      roster
  in
  let a =
    List.concat_map
      (fun (e : F3_input.roster_entry) ->
         history
           st
           ~subject:e.ticker
           ~value:(fun () -> 10. ** (3. +. Random.State.float st 7.))
           ~dating:(P.As_of prior))
      roster
  in
  let v =
    List.concat_map
      (fun u ->
         List.concat_map
           (fun w ->
              history
                st
                ~subject:u
                ~value:(fun () -> 10. ** (5. +. Random.State.float st 6.))
                ~dating:(P.As_of w))
           window)
      F3_input.roster_underlyings
  in
  h, a, v
;;

let select ?(w = window) (h, a, v) =
  P.select decision ~adv_window:w ~holdings:h ~aum:a ~volume:v
;;

(* Gap and issue lists are sorted; provenance id lists name the winning versions. *)
let key (s : P.selection) =
  ( s.funds
  , s.advs
  , List.map
      (fun (u, (g : F3_guard.t)) ->
         u, Int64.bits_of_float g.value, Int64.bits_of_float g.err)
      s.adv_guarded
  , List.sort
      compare
      (List.map
         (fun (p : P.provenance) -> p.p_subject, List.sort compare p.p_ids, p.p_known)
         s.provenance)
  , List.map P.gap_to_tsv s.gaps
  , List.map P.issue_to_tsv s.issues )
;;

let cases = 200

let test_metamorphic () =
  let st = rng "f3-pit" in
  let arch = List.init cases (fun _ -> archive st) in
  let n_funds, n_gaps =
    List.fold_left
      (fun (f, g) x ->
         let s = select x in
         f + List.length s.funds, g + List.length s.gaps)
      (0, 0)
      arch
  in
  Printf.printf "info %d archives: %d fund rows selected, %d gaps\n" cases n_funds n_gaps;
  check
    "generated archives select some rows and leave some gaps"
    (n_funds > 0 && n_gaps > 0);
  check
    "permuting holdings, AUM and volume records changes nothing"
    (List.for_all
       (fun ((h, a, v) as x) ->
          key (select x) = key (select (shuffle st h, shuffle st a, shuffle st v)))
       arch);
  check
    "an exact copy of every record changes nothing"
    (List.for_all
       (fun ((h, a, v) as x) -> key (select x) = key (select (h @ h, a @ a, v @ v)))
       arch);
  check
    "a fund row is built only from the latest visible version, never filled"
    (List.for_all
       (fun ((_, a, _) as x) ->
          let s = select x in
          List.for_all
            (fun (f : F3_input.fund_input) ->
               let vis =
                 List.filter
                   (fun (r : P.aum_record) ->
                      r.subject = f.f_ticker
                      && r.dating = P.As_of prior
                      &&
                      match r.known with
                      | Some k -> k <= at
                      | None -> false)
                   a
               in
               let latest =
                 List.fold_left
                   (fun m (r : P.aum_record) -> max m (Option.get r.known))
                   min_int
                   vis
               in
               List.exists
                 (fun (r : P.aum_record) ->
                    Option.get r.known = latest && r.body = P.Value f.net_assets)
                 vis)
            s.funds)
       arch);
  check
    "a revision of one fund's AUM at a later visible receipt changes only that fund's row"
    (List.for_all
       (fun ((h, a, v) as x) ->
          let s = select x in
          match s.funds with
          | [] -> true
          | fs ->
            let f = pick st fs in
            let rev =
              { P.id = id "rev"
              ; subject = f.f_ticker
              ; dating = P.As_of prior
              ; known = Some at
              ; body = P.Value (f.net_assets *. 2.)
              }
            in
            let s' = select (h, rev :: a, v) in
            let others l =
              List.filter (fun (g : F3_input.fund_input) -> g.f_ticker <> f.f_ticker) l
            in
            others s'.funds = others s.funds
            && (List.exists
                  (fun (g : F3_input.fund_input) -> g.f_ticker = f.f_ticker)
                  s'.funds
                || List.exists
                     (fun g ->
                        match g with
                        | P.Conflicting_versions _ -> true
                        | _ -> false)
                     s'.gaps))
       arch)
;;

let base_clean st =
  (* Every subject with one version, received a day ahead: a complete clean selection. *)
  let st = Random.State.copy st in
  let h, a, v = archive st in
  let only_base : 'a. 'a P.record list -> 'a P.record list =
    fun l -> List.filter (fun (r : _ P.record) -> r.id.[0] = 'b') l
  in
  only_base h, only_base a, only_base v
;;

let test_hostile () =
  let st = rng "f3-pit-hostile" in
  let h, a, v = base_clean st in
  check
    "the clean base archive passes F3_input.check"
    (match fcheck decision ~adv_window:window ~holdings:h ~aum:a ~volume:v with
     | Ok _ -> true
     | Error _ -> false);
  let set_vol x =
    List.map
      (fun (r : P.volume_record) ->
         if r.subject = "NVDA" then { r with body = P.Value x } else r)
      v
  in
  List.iter
    (fun x ->
       let s = select (h, a, set_vol x) in
       check
         (Printf.sprintf
            "daily volume %g: reported as invalid, no ADV built for that underlying"
            x)
         (List.exists
            (function
              | P.Invalid_volume { underlying = "NVDA"; _ } -> true
              | _ -> false)
            s.issues
          && not
               (List.exists
                  (fun (r : F3_input.adv_input) -> r.adv_underlying = "NVDA")
                  s.advs)))
    [ nan; infinity; neg_infinity; -1.; -.max_float ];
  List.iter
    (fun x ->
       check
         (Printf.sprintf
            "every NVDA daily volume %g: refused without raising, never a nonfinite ADV"
            x)
         (no_raise (fun () ->
            fcheck decision ~adv_window:window ~holdings:h ~aum:a ~volume:(set_vol x))
          &&
          match
            fcheck decision ~adv_window:window ~holdings:h ~aum:a ~volume:(set_vol x)
          with
          | Error _ -> true
          | Ok (c, _) -> Float.is_finite (F3_input.dollar_adv c "NVDA")))
    [ max_float; max_float /. 2.; 5e-324; 0. ];
  let set_aum x =
    List.map
      (fun (r : P.aum_record) ->
         if r.subject = "NVDL" then { r with body = P.Value x } else r)
      a
  in
  List.iter
    (fun x ->
       check
         (Printf.sprintf "AUM %g: the checked path refuses it without raising" x)
         (match
            fcheck decision ~adv_window:window ~holdings:h ~aum:(set_aum x) ~volume:v
          with
          | Error _ -> true
          | Ok _ -> false
          | exception _ -> false))
    [ nan; infinity; 0.; -1.; 5e-324 ];
  (* Receipt clock edges on one fund's AUM. *)
  let at_k k =
    List.map
      (fun (r : P.aum_record) -> if r.subject = "NVDL" then { r with known = k } else r)
      a
  in
  let has s t = List.exists (fun (f : F3_input.fund_input) -> f.f_ticker = t) s.P.funds in
  check
    "AUM received exactly at the decision is visible"
    (has (select (h, at_k (Some at), v)) "NVDL");
  check
    "AUM received one second after the decision is not"
    (not (has (select (h, at_k (Some (at + 1)), v)) "NVDL"));
  check
    "AUM received at max_int is not visible"
    (not (has (select (h, at_k (Some max_int), v)) "NVDL"));
  check
    "AUM with receipt min_int: selected without raising"
    (no_raise (fun () -> select (h, at_k (Some min_int), v)));
  check
    "AUM with unknown receipt: not selected"
    (not (has (select (h, at_k None, v)) "NVDL"));
  (* Hostile dates and windows. *)
  List.iter
    (fun (y, m, dd) ->
       let bad =
         List.map
           (fun (r : P.aum_record) ->
              if r.subject = "NVDL" then { r with dating = P.As_of (d y m dd) } else r)
           a
       in
       check
         (Printf.sprintf "record dated %d-%d-%d: no exception, fund not selected" y m dd)
         (match select (h, bad, v) with
          | s -> not (has s "NVDL")
          | exception _ -> false))
    [ 2025, 2, 30
    ; 2025, 13, 1
    ; 2025, 0, 1
    ; max_int, 1, 1
    ; min_int, 1, 1
    ; 2025, 7, 23
    ; 2026, 11, 1
    ];
  List.iter
    (fun (what, w) ->
       check
         (Printf.sprintf
            "ADV window %s: an invalid-window issue and no ADV, never an exception"
            what)
         (match select ~w (h, a, v) with
          | s ->
            s.advs = []
            && List.exists
                 (function
                   | P.Invalid_window _ -> true
                   | _ -> false)
                 s.issues
          | exception _ -> false))
    [ "empty", []
    ; "reversed", List.rev window
    ; "with a repeated session", window @ [ prior ]
    ; "ending a day early", List.filter (( <> ) prior) window
    ; "ending after the prior close", window @ [ session ]
    ; "with an impossible date", d 2025 2 30 :: window
    ]
;;

let () =
  test_metamorphic ();
  test_hostile ();
  finish "adv_f3_pit"
;;
