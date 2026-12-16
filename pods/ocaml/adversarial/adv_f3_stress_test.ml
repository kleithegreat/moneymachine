(* Generated hostile selections for the F3 stress certificate (F3_stress): random synthetic
   legs and contracts, permuted, mirrored, rescaled by powers of two and malformed, plus
   nonfinite, subnormal and overflowing legs. Every fund and contract is invented here. *)

open Adv
module S = F3_stress

let names = [ "U0"; "U1"; "U2"; "U3"; "U4" ]
let levs = [ 2.; -1.; -2.; 3.; -3. ]

type leg_spec =
  { name : string
  ; adv : float
  ; r_a : float
  ; r_late : float
  ; funds : F3_reset.fund list
  ; innov : (string * F3_reset.innovation) list
  }

let leg_spec st name =
  let n = 1 + Random.State.int st 3 in
  let funds =
    List.init n (fun i ->
      let lev = pick st levs in
      { F3_reset.ticker = Printf.sprintf "%s_%d" name i
      ; lev
      ; a0 = 10. ** (3. +. Random.State.float st 7.)
      ; beta0 = lev *. (0.95 +. Random.State.float st 0.1)
      })
  in
  let innov =
    List.filter_map
      (fun (f : F3_reset.fund) ->
         if Random.State.int st 3 = 0
         then
           Some
             ( f.ticker
             , { F3_reset.dm = f.a0 *. (Random.State.float st 0.02 -. 0.01)
               ; df = 0.
               ; dk = f.a0 *. (Random.State.float st 0.02 -. 0.01)
               } )
         else None)
      funds
  in
  { name
  ; adv = 10. ** (5. +. Random.State.float st 6.)
  ; r_a = Random.State.float st 0.1 -. 0.05
  ; r_late = Random.State.float st 0.1 -. 0.05
  ; funds
  ; innov
  }
;;

let scored ?(k = 0) s =
  let sc x = Float.ldexp x k in
  S.synthetic
    ~underlying:s.name
    ~adv:(sc s.adv)
    ~r_a:s.r_a
    ~r_late:s.r_late
    ~innov:
      (List.map
         (fun (t, (i : F3_reset.innovation)) ->
            t, { F3_reset.dm = sc i.dm; df = sc i.df; dk = sc i.dk })
         s.innov)
    (List.map (fun (f : F3_reset.fund) -> { f with a0 = sc f.a0 }) s.funds)
;;

(* A valid contract over the legs: distinct unordered pairs, one direction each. *)
let contract st legs =
  let ns = List.map (fun s -> s.name) legs in
  let pairs =
    List.concat_map
      (fun a -> List.filter_map (fun b -> if a < b then Some (a, b) else None) ns)
      ns
  in
  let chosen = List.filter (fun _ -> Random.State.bool st) pairs in
  let chosen = if chosen = [] then [ List.hd pairs ] else chosen in
  let comparisons =
    List.map
      (fun (a, b) ->
         if Random.State.bool st
         then { S.above = a; below = b }
         else { S.above = b; below = a })
      chosen
  in
  let side () =
    List.filter_map
      (fun n ->
         if Random.State.bool st then Some (n, Random.State.int st 7 - 3) else None)
      ns
  in
  { S.selector = "adv"
  ; frozen = Random.State.int st 4 > 0
  ; comparisons
  ; positions =
      (if Random.State.int st 5 = 0
       then None
       else Some { naive_positions = side (); structural_positions = side () })
  }
;;

let world st =
  let n = 2 + Random.State.int st 4 in
  let legs = List.map (leg_spec st) (List.filteri (fun i _ -> i < n) names) in
  legs, contract st legs
;;

let outcomes (c : S.certificate) =
  match c.status with
  | S.Evaluated os -> os
  | _ -> []
;;

let bits x = Int64.bits_of_float x

(* Execution reasons follow contract order; compare them as a set. *)
let exec_key = function
  | S.Executable -> 0, []
  | S.Not_executable rs -> 1, List.sort compare rs
  | S.Execution_unresolved rs -> 2, List.sort compare rs
;;

let cases = 400

let test_metamorphic () =
  let st = rng "f3-stress" in
  let ws = List.init cases (fun _ -> world st) in
  let evaluated =
    List.filter
      (fun (legs, (sel : S.selection)) ->
         outcomes (S.certify (Some sel) (List.map scored legs)) <> [])
      ws
  in
  Printf.printf
    "info %d of %d generated contracts evaluated\n"
    (List.length evaluated)
    cases;
  check "every valid generated contract is evaluated" (List.length evaluated = cases);
  check
    "permuting the legs changes no certificate"
    (List.for_all
       (fun (legs, (sel : S.selection)) ->
          let sc = List.map scored legs in
          S.certify (Some sel) sc = S.certify (Some sel) (shuffle st sc))
       ws);
  check
    "permuting the comparisons permutes the outcomes and changes the execution verdict \
     not at all"
    (List.for_all
       (fun (legs, (sel : S.selection)) ->
          let sc = List.map scored legs in
          let a = S.certify (Some sel) sc in
          let b =
            S.certify (Some { sel with comparisons = shuffle st sel.comparisons }) sc
          in
          let key os =
            List.sort
              compare
              (List.map
                 (fun (o : S.outcome) -> o.comparison, bits o.worst_gap, o.verdict)
                 os)
          in
          key (outcomes a) = key (outcomes b)
          && exec_key a.execution = exec_key b.execution)
       ws);
  check
    "mirroring a comparison negates its separation, keeps its radius, and never lets \
     both directions survive"
    (List.for_all
       (fun (legs, (sel : S.selection)) ->
          let sc = List.map scored legs in
          let flip =
            List.map
              (fun (c : S.comparison) -> { S.above = c.below; below = c.above })
              sel.comparisons
          in
          List.for_all2
            (fun (o : S.outcome) (m : S.outcome) ->
               bits o.separation = bits (-.m.separation)
               && bits o.radius = bits m.radius
               && not (o.verdict = S.Survives && m.verdict = S.Survives))
            (outcomes (S.certify (Some sel) sc))
            (outcomes (S.certify (Some { sel with comparisons = flip }) sc)))
       ws);
  check
    "rescaling every AUM, ADV and innovation by 2^k (k in -40..40) gives bit-identical \
     scores"
    (List.for_all
       (fun (legs, _) ->
          let k = Random.State.int st 81 - 40 in
          List.for_all
            (fun s ->
               let a = scored s
               and b = scored ~k s in
               bits (S.delta_s a) = bits (S.delta_s b)
               && bits (S.stress_radius a) = bits (S.stress_radius b)
               && bits (S.naive a) = bits (S.naive b))
            legs)
       ws);
  check
    "Executable only with a frozen selector, differing positions and every comparison \
     surviving"
    (List.for_all
       (fun (legs, (sel : S.selection)) ->
          let c = S.certify (Some sel) (List.map scored legs) in
          match c.execution with
          | S.Executable ->
            let norm side = List.sort compare (List.filter (fun (_, q) -> q <> 0) side) in
            sel.frozen
            && S.all_survive c
            &&
              (match sel.positions with
              | Some p -> norm p.naive_positions <> norm p.structural_positions
              | None -> false)
          | _ -> true)
       ws);
  check
    "permuting positions and writing absent underlyings as explicit zeros change no \
     execution verdict"
    (List.for_all
       (fun (legs, (sel : S.selection)) ->
          let sc = List.map scored legs in
          let pad side =
            shuffle
              st
              (side
               @ List.filter_map
                   (fun s ->
                      if List.mem_assoc s.name side then None else Some (s.name, 0))
                   legs)
          in
          let sel' =
            { sel with
              positions =
                Option.map
                  (fun (p : S.position_pair) ->
                     { S.naive_positions = pad p.naive_positions
                     ; structural_positions = pad p.structural_positions
                     })
                  sel.positions
            }
          in
          (S.certify (Some sel) sc).execution = (S.certify (Some sel') sc).execution)
       ws);
  check
    "a synthetic certificate never reads as checked"
    (List.for_all
       (fun (legs, (sel : S.selection)) ->
          (S.certify (Some sel) (List.map scored legs)).provenance = S.Synthetic)
       ws)
;;

(* One malformation per contract: the issue list is sorted, so order cannot change it. *)
let test_malformed () =
  let st = rng "f3-stress-malformed" in
  let results =
    List.map
      (fun _ ->
         let legs, (sel : S.selection) = world st in
         let sc = List.map scored legs in
         let c0 = List.hd sel.comparisons in
         let sel, sc =
           match Random.State.int st 7 with
           | 0 -> { sel with comparisons = c0 :: sel.comparisons }, sc
           | 1 ->
             ( { sel with
                 comparisons = { S.above = c0.below; below = c0.above } :: sel.comparisons
               }
             , sc )
           | 2 ->
             ( { sel with
                 comparisons = { S.above = c0.above; below = c0.above } :: sel.comparisons
               }
             , sc )
           | 3 ->
             ( { sel with
                 comparisons = { S.above = "ZZ"; below = c0.below } :: sel.comparisons
               }
             , sc )
           | 4 -> { sel with selector = pick st [ ""; " "; "\t" ] }, sc
           | 5 -> sel, List.hd sc :: sc
           | _ ->
             ( { sel with
                 positions =
                   Some
                     { naive_positions = [ "U0", 1; "U0", 2 ]
                     ; structural_positions = [ "U1", 1 ]
                     }
               }
             , sc )
         in
         let run s l =
           try Some (S.certify (Some s) l) with
           | _ -> None
         in
         ( run sel sc
         , run { sel with comparisons = shuffle st sel.comparisons } (shuffle st sc) ))
      (List.init 600 Fun.id)
  in
  let invalid = function
    | Some { S.status = S.Invalid is; _ } -> Some is
    | _ -> None
  in
  check
    "600 malformed contracts: every one invalid, none raised"
    (List.for_all (fun (a, b) -> invalid a <> None && invalid b <> None) results);
  known
    ~pr:"PR22 f3-stress"
    "malformed contracts: the sorted issue list does not depend on comparison order"
    (List.for_all (fun (a, b) -> invalid a = invalid b) results)
;;

let test_hostile () =
  let st = rng "f3-stress-hostile" in
  let base = leg_spec st "U0" in
  let raises_invalid f =
    match f () with
    | _ -> false
    | exception Invalid_argument _ -> true
    | exception _ -> false
  in
  List.iter
    (fun (what, s) ->
       check
         (Printf.sprintf "synthetic leg with %s: Invalid_argument, nothing else" what)
         (raises_invalid (fun () -> scored s)))
    [ "NaN ADV", { base with adv = nan }
    ; "infinite ADV", { base with adv = infinity }
    ; "zero ADV", { base with adv = 0. }
    ; "negative ADV", { base with adv = -1. }
    ; "NaN late return", { base with r_late = nan }
    ; "infinite 15:25 return", { base with r_a = infinity }
    ; ( "NaN net assets"
      , { base with funds = List.map (fun f -> { f with F3_reset.a0 = nan }) base.funds }
      )
    ; ( "zero net assets"
      , { base with funds = List.map (fun f -> { f with F3_reset.a0 = 0. }) base.funds } )
    ; ( "infinite leverage"
      , { base with
          funds = List.map (fun f -> { f with F3_reset.lev = infinity }) base.funds
        } )
    ; ( "NaN innovation"
      , { base with
          innov = [ (List.hd base.funds).ticker, { F3_reset.dm = nan; df = 0.; dk = 0. } ]
        } )
    ; ( "innovation for a ticker it does not hold"
      , { base with innov = [ "NOPE", { F3_reset.dm = 1.; df = 0.; dk = 0. } ] } )
    ; "duplicate tickers", { base with funds = List.hd base.funds :: base.funds }
    ; "no funds", { base with funds = [] }
    ];
  (* Finite but extreme legs: scores may overflow, but a gap that is not finite never
     survives and no call raises. *)
  let extreme =
    [ ( "net assets 1e300, leverage 3"
      , { base with
          funds = [ { F3_reset.ticker = "X"; lev = 3.; a0 = 1e300; beta0 = 3. } ]
        } )
    ; "subnormal ADV", { base with adv = 5e-324 }
    ; "ADV 1e-300", { base with adv = 1e-300 }
    ; ( "net assets max_float"
      , { base with
          funds = [ { F3_reset.ticker = "X"; lev = -2.; a0 = max_float; beta0 = -2. } ]
        } )
    ]
  in
  List.iter
    (fun (what, s) ->
       let other = { (leg_spec st "U1") with name = "U1" } in
       let ok =
         match scored s, scored other with
         | a, b ->
           List.for_all
             (fun c ->
                match
                  S.certify
                    (Some
                       { S.selector = "adv"
                       ; frozen = true
                       ; comparisons = [ c ]
                       ; positions = None
                       })
                    [ a; b ]
                with
                | { status = S.Evaluated os; _ } ->
                  List.for_all
                    (fun (o : S.outcome) ->
                       Float.is_finite o.worst_gap || o.verdict <> S.Survives)
                    os
                | _ -> true
                | exception _ -> false)
             [ { S.above = "U0"; below = "U1" }; { S.above = "U1"; below = "U0" } ]
         | exception Invalid_argument _ -> true
       in
       check (Printf.sprintf "%s: refused, or no nonfinite gap survives" what) ok)
    extreme
;;

let () =
  test_metamorphic ();
  test_malformed ();
  test_hostile ();
  finish "adv_f3_stress"
;;
