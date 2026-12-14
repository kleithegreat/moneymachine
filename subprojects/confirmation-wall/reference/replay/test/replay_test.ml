(* Synthetic tests of B4's version-2 reference and its replay harness. Nothing here reads the
   frozen corpus or its markets: the market and the programs are made below.

   Environment (set by reference/default.nix): REFMM_GLIBC (plain refmm), REFMM_MPFR (the
   refmm-mpfr package), REF_SIM and REF_SIMV2 (Ref/Sim.lean and Ref/SimV2.lean). *)

open Replay

let env name =
  match Sys.getenv_opt name with
  | Some v -> v
  | None -> fail "set %s" name
;;

let glibc = env "REFMM_GLIBC"
let mpfr_dir = env "REFMM_MPFR"
let mpfr = path mpfr_dir "bin/refmm"
let tmp = Filename.temp_dir "refreplay-test" ""
let passed = ref 0

let ok what =
  incr passed;
  Printf.printf "ok %d - %s\n%!" !passed what
;;

(* 1. SimV2's step is Sim's, but for the lines the v2 machine needs. *)

let between text first last =
  let find sub from =
    let n = String.length sub in
    let rec go i =
      if i + n > String.length text
      then fail "missing %S" sub
      else if String.sub text i n = sub
      then i
      else go (i + 1)
    in
    go from
  in
  let a = find first 0 in
  String.sub text a (find last a - a)
;;

let replace_once text sub by =
  let n = String.length sub in
  let rec find i acc =
    if i + n > String.length text
    then acc
    else if String.sub text i n = sub
    then find (i + 1) (i :: acc)
    else find (i + 1) acc
  in
  match find 0 [] with
  | [ i ] ->
    String.sub text 0 i ^ by ^ String.sub text (i + n) (String.length text - i - n)
  | hits -> fail "%S occurs %d times" sub (List.length hits)
;;

let () =
  let step =
    between (read (env "REF_SIM")) "def Ctx.step (c" "/-- The step boundaries of a run"
  in
  let step_v2 =
    between
      (read (env "REF_SIMV2"))
      "def Ctx.stepV2 (c"
      "/-- `Ctx.steps` with the v2 machine"
  in
  let expected =
    List.fold_left
      (fun text (sub, by) -> replace_once text sub by)
      step
      [ ( "def Ctx.step (c : Ctx α) (s : SState α) (b : Int) : Except Abort (SState α) \
           := do\n"
        , "def Ctx.stepV2 (c : Ctx α) (s : SState α) (side : Side α) (b : Int) : Except \
           Abort (SState α × Side α) := do\n" )
      ; "  let mut s := s\n", "  let mut s := s\n  let mut side := side\n"
      ; ( "    s := { s with machine := s.machine.tick N p (mask h) h }\n"
        , "    let (mach, side') := tickV2 N p s.machine side (mask h) h\n\
          \    s := { s with machine := mach }\n\
          \    side := side'\n" )
      ; "  return s\n\n", "  return (s, side)\n\n"
      ]
  in
  check "Ctx.stepV2 is Ctx.step with the v2 tick" (expected = step_v2);
  ok "Ctx.stepV2 is Ctx.step's text but for the v2 tick"
;;

(* 2. refmm-mpfr's exp and log are MPFR's; plain refmm's are the C library's. *)

let bits x = Printf.sprintf "%Lu" (Int64.bits_of_float x)

let exp_log exe pairs =
  let input =
    String.concat "" (List.map (fun (op, x) -> Printf.sprintf "%d %s\n" op x) pairs)
  in
  lines (capture ~input exe [ "exp-log" ])
;;

let () =
  (* Arguments where pinned glibc's exp is not the nearest binary64; expected results checked
     against exp computed to 80 digits and rounded once (two of them subnormal). *)
  let pinned =
    [ "4649399302267846352", "9177979330107713227"
    ; "4612502366092877824", "4622166904195031193"
    ; "4609739410589153792", "4617085747954272926"
    ; "13872819924932272444", "2395875098550001"
    ; "13872831301198310895", "657320759480729"
    ; "4649434600689314766", "9203826444818826699"
    ; "4613074606668599040", "4623896336758841408"
    ; "13831332470872315392", "4599247316593249441"
    ]
  in
  let specials =
    [ 0, bits 0.0, bits 1.0
    ; 0, bits (-0.0), bits 1.0
    ; 1, bits 1.0, bits 0.0
    ; 0, bits 710.0, bits infinity
    ; 0, bits (-746.0), bits 0.0
    ; 0, bits infinity, bits infinity
    ; 0, bits neg_infinity, bits 0.0
    ; 1, bits 0.0, bits neg_infinity
    ; 1, bits infinity, bits infinity
    ; 1, bits (-1.0), "9221120237041090560" (* canonical quiet NaN *)
    ; 1, "1", bits (-744.4400719213812) (* log of the least subnormal *)
    ]
  in
  let got = exp_log mpfr (List.map (fun (a, _) -> 0, a) pinned) in
  List.iter2 (fun (a, want) g -> check ("MPFR exp at " ^ a) (g = want)) pinned got;
  let got = exp_log mpfr (List.map (fun (op, a, _) -> op, a) specials) in
  List.iter2
    (fun (op, a, want) g -> check (Printf.sprintf "special %d %s" op a) (g = want))
    specials
    got;
  ok
    "refmm-mpfr: exp at 8 glibc-misrounded arguments (2 subnormal) and IEEE special cases";
  (* A sample: where the two binaries differ they differ by one unit in the last place, and they
     do differ, so the wrap is in effect. Plain refmm is the C library's: OCaml's own exp. *)
  let st = Random.State.make [| 20261214 |] in
  let xs = List.init 200_000 (fun _ -> -745.2 +. Random.State.float st 1455.0) in
  let pairs = List.map (fun x -> 0, bits x) xs in
  let m = exp_log mpfr pairs
  and g = exp_log glibc pairs in
  List.iter2 (fun x gb -> check "plain refmm is libm" (gb = bits (exp x))) xs g;
  let differ =
    List.fold_left2
      (fun n a b ->
         if a = b
         then n
         else (
           let d = Int64.sub (Int64.of_string ("0u" ^ a)) (Int64.of_string ("0u" ^ b)) in
           check "within one ulp" (Int64.abs d = 1L);
           n + 1))
      0
      m
      g
  in
  check "the MPFR wrap changes some results" (differ > 0);
  check "and few" (differ < 2_000);
  ok (Printf.sprintf "200,000 random exp: %d differ from glibc, each by one ulp" differ)
;;

(* 3. A synthetic market and programs. *)

let hour = 3_600_000
let bar = 4 * hour
let delta = 120_000
let w_start = 1_700_006_400_000 (* a multiple of BAR *)
let stop = w_start + (12 * 24 * hour)
let coins = 3
let delist = stop - (5 * 24 * hour) (* coin 2's listing ends early *)
let interval c = if c = 2 then w_start, delist else w_start, stop
let fb x = `Intlit (Printf.sprintf "%Lu" (Int64.bits_of_float x))
let int x = `Int x

let market () =
  let st = Random.State.make [| 7; 42 |] in
  let gauss () =
    let u = Random.State.float st 1.0 +. 1e-12
    and v = Random.State.float st 1.0 in
    sqrt (-2.0 *. log u) *. cos (2.0 *. Float.pi *. v)
  in
  let funding =
    List.concat_map
      (fun c ->
         List.init
           (((stop - w_start) / hour) + 9)
           (fun k ->
              let h = w_start - (8 * hour) + (k * hour) in
              `List
                [ int c
                ; int h
                ; int (h + delta)
                ; fb ((Random.State.float st 1e-3 -. 5e-4) /. 8.0)
                ; fb (Random.State.float st 2e-3 -. 1e-3)
                ]))
      (List.init coins Fun.id)
  in
  let bars =
    List.concat_map
      (fun c ->
         let price = ref (Float.of_int (100 / (c + 1))) in
         List.init
           (((stop - w_start) / bar) + 2)
           (fun k ->
              let o = w_start - (2 * bar) + (k * bar) in
              let op = !price in
              let cl = op *. (1.0 +. (0.01 *. gauss ())) in
              price := cl;
              let hi = Float.max op cl *. (1.0 +. Random.State.float st 0.005)
              and lo = Float.min op cl *. (1.0 -. Random.State.float st 0.005) in
              (* coin 0's first bar seen (it closes at w_start) is 1e20: A17's eviction vector *)
              let volume =
                if c = 0 && o = w_start - bar
                then 1e20
                else Float.of_int (1 + Random.State.int st 1000)
              in
              let trades =
                if Random.State.int st 10 = 0 then 0 else 1 + Random.State.int st 50
              in
              `List
                [ int c
                ; int o
                ; int (o + bar)
                ; int (o + bar + delta)
                ; fb op
                ; fb hi
                ; fb lo
                ; fb cl
                ; fb volume
                ; int trades
                ]))
      (List.init coins Fun.id)
  in
  let events =
    List.concat_map
      (fun k ->
         let h = w_start + (k * hour) in
         let row slot c =
           `List
             [ int slot
             ; int c
             ; int h
             ; int (h + delta)
             ; fb (Float.of_int (Random.State.int st 6))
             ]
         in
         (* forum_posts: every hour for coin 0, every third for coin 1; governance: every fifth *)
         [ Some (row 0 0)
         ; (if k mod 3 = 0 then Some (row 0 1) else None)
         ; (if k mod 5 = 0 then Some (row 1 1) else None)
         ]
         |> List.filter_map Fun.id)
      (List.init ((stop - w_start) / hour) Fun.id)
  in
  `Assoc
    [ "funding", `List funding
    ; "bars", `List bars
    ; "events", `List events
    ; "present", `List [ int 0; int 1 ]
    ; ( "intervals"
      , `List
          (List.init coins (fun c ->
             let a, b = interval c in
             `List [ int a; int b ])) )
    ; ( "venue"
      , `Assoc
          [ "taker_fee", fb 0.00035
          ; "min_notional", fb 10.0
          ; "sz_decimals", `List [ int 2; int 1; int 0 ]
          ; "min_tier_leverage", `List [ fb 20.0; fb 10.0; fb 5.0 ]
          ; ( "cost_bps"
            , `List
                (List.init coins (fun c ->
                   let b = Float.of_int (c + 1) in
                   `List [ `List [ fb b; fb (2.0 *. b) ]; `List [ fb b; fb (2.0 *. b) ] ]))
            )
          ] )
    ; "policy", `Assoc [ "delta", int delta; "w_start", int w_start; "end", int stop ]
    ]
;;

let program lets weight =
  Printf.sprintf
    {|{"dsl":1,"name":"rule","mechanism":{"counterparty":"-","predictions":[],"capacity":"-"},"let":{%s},"weight":%s}|}
    (String.concat "," (List.map (fun (k, v) -> Printf.sprintf "%S:%s" k v) lets))
    weight
;;

let c x u = Printf.sprintf {|{"const":%s,"unit":%S}|} x u
let i name = Printf.sprintf {|{"input":%S}|} name
let r name = Printf.sprintf {|{"ref":%S}|} name
let op name args = Printf.sprintf {|{"op":%S,"args":[%s]}|} name (String.concat "," args)
let win name h arg = Printf.sprintf {|{"op":%S,"args":[%s],"hours":%d}|} name arg h
let clip x = op "clip" [ x; c "-1.0" "1"; c "1.0" "1" ]

(* Name, program, whether it has exp or log. A window's argument is node 0 and the window node 1
   where the oracle below reads them. *)
let programs =
  [ ( "plain-explog"
    , program
        [ "a", op "log" [ op "div" [ i "close"; i "open" ] ]
        ; "b", op "exp" [ op "mul" [ i "premium"; c "10.0" "1" ] ]
        ]
        (op
           "mul"
           [ clip
               (op
                  "mul"
                  [ op "add" [ r "a"; op "sub" [ r "b"; c "1.0" "1" ] ]; c "40.0" "1" ])
           ; c "0.5" "1"
           ])
    , true )
  ; ( "plain-windows"
    , program
        [ "l", win "lag" 5 (i "close")
        ; "mn", win "min_over" 12 (i "low")
        ; "mx", win "max_over" 12 (i "high")
        ; "e", win "ema" 6 (i "volume")
        ]
        (op
           "mul"
           [ clip
               (op
                  "add"
                  [ op
                      "div"
                      [ op "sub" [ i "close"; r "l" ]; op "sub" [ r "mx"; r "mn" ] ]
                  ; op "mul" [ op "div" [ i "volume"; r "e" ]; c "0.01" "1" ]
                  ])
           ; c "0.5" "1"
           ])
    , false )
  ; ( "plain-xs"
    , program
        [ "q", op "xs_rank" [ op "div" [ i "close"; i "open" ] ]
        ; "hs", op "hours_since" [ op "gt" [ i "forum_posts"; c "2.0" "ev" ] ]
        ]
        (op
           "mul"
           [ op "sub" [ r "q"; c "0.5" "1" ]
           ; op "if" [ op "lt" [ r "hs"; c "10.0" "h" ]; c "1.0" "1"; c "0.5" "1" ]
           ])
    , false )
  ; ( "swag-sum"
    , program
        [ "s", win "sum" 100 (i "volume") ]
        (op
           "mul"
           [ clip
               (op
                  "sub"
                  [ op "div" [ r "s"; op "mul" [ i "volume"; c "100.0" "1" ] ]
                  ; c "1.0" "1"
                  ])
           ; c "0.5" "1"
           ])
    , false )
  ; ( "swag-events"
    , program
        [ "ev", win "sum" 6 (i "forum_posts") ]
        (clip (op "mul" [ op "sub" [ r "ev"; c "12.0" "ev" ]; c "0.05" "1/ev" ]))
    , false )
  ; ( "swag-mean-std"
    , program
        [ "m", win "mean" 24 (i "close"); "sd", win "std" 24 (i "close") ]
        (op
           "mul"
           [ clip (op "div" [ op "sub" [ i "close"; r "m" ]; r "sd" ]); c "0.2" "1" ])
    , false )
  ; "rejected", program [] (op "add" [ i "close"; c "1.0" "1" ]), false
  ]
;;

let mdir = path tmp "markets/S1"
let mk = path mdir "mk-S1.json"

let () =
  mkdir_p mdir;
  write mk (Yojson.Safe.to_string (market ()))
;;

(* refmm [command] on one program: (json, bin if any). *)
let run_one exe command name text =
  let label = if exe = glibc then "glibc" else "mpfr" in
  let dir = path tmp (Printf.sprintf "one/%s/%s/%s" label command name) in
  remove_tree dir;
  mkdir_p dir;
  let p = path dir "p.json" in
  write p text;
  write (path dir "list.txt") (p ^ "\n");
  run exe [ command; path dir "list.txt"; mk; dir ];
  let bin = path dir "0.bin" in
  read (path dir "0.json"), if Sys.file_exists bin then Some (read bin) else None
;;

let () =
  List.iter
    (fun (name, text, explog) ->
       let g = run_one glibc "run" name text
       and m = run_one mpfr "run" name text
       and v2 = run_one mpfr "run-v2" name text in
       let json, _ = v2 in
       if name = "rejected"
       then check "rejected" (json = {|{"reject":"E_UNIT"}|})
       else (
         check (name ^ " ran") (String.starts_with ~prefix:{|{"trace":[|} json);
         check (name ^ " has streams") (snd v2 <> None));
       if not explog then check (name ^ ": refmm-mpfr run = refmm run") (m = g);
       if not (uses_swag text) then check (name ^ ": run-v2 = run") (v2 = m))
    programs;
  (* The market exercises the loop, not only the evaluator. *)
  let count sub =
    List.fold_left
      (fun n (name, text, _) ->
         let json, _ = run_one mpfr "run-v2" name text in
         let k = String.length sub in
         let rec go i n =
           if i + k > String.length json
           then n
           else go (i + 1) (if String.sub json i k = sub then n + 1 else n)
         in
         go 0 n)
      0
      programs
  in
  List.iter
    (fun sub -> check ("synthetic runs have " ^ sub) (count sub > 0))
    [ {|["decision"|}
    ; {|["fill","fill"|}
    ; {|["fill","delisting"|}
    ; {|["unfilled"|}
    ; {|["funding"|}
    ; {|["hold"|}
    ];
  ok
    "synthetic market: without exp/log refmm-mpfr = refmm; without sum/mean/std run-v2 = \
     run"
;;

(* 4. The v2 windows through the whole machine: every window output equals the exact sum of the
   last n listed values whenever that sum is exact in binary64 (integers below 2^40). *)

(* A stream: per tick, per node, per coin, 0 or 1 and eight bytes, low first. *)
let parse_streams bin ~nodes =
  let pos = ref 0 in
  let ticks = ref [] in
  while !pos < String.length bin do
    let tick =
      Array.init nodes (fun _ ->
        Array.init coins (fun _ ->
          let tag = bin.[!pos] in
          incr pos;
          if tag = '\000'
          then None
          else (
            let v = Int64.float_of_bits (String.get_int64_le bin !pos) in
            pos := !pos + 8;
            Some v)))
    in
    ticks := tick :: !ticks
  done;
  Array.of_list (List.rev !ticks)
;;

let node_count json =
  List.length (Yojson.Safe.Util.to_list (member "types" (Yojson.Safe.from_string json)))
;;

let tick_hour k = w_start + (k * hour)

let listed coin k =
  let a, b = interval coin in
  a <= tick_hour k && tick_hour k < b
;;

(* Checks window node 1 over argument node 0; returns (exact ticks compared, ticks at which
   [other] (stage 6) differs from the exact sum). *)
let check_sum_window name ~n (json, bin) other =
  let nodes = node_count json in
  let s = parse_streams (Option.get bin) ~nodes in
  let o = parse_streams (Option.get other) ~nodes in
  let compared = ref 0
  and polluted = ref 0 in
  for coin = 0 to coins - 1 do
    let window = Queue.create () in
    Array.iteri
      (fun k tick ->
         if listed coin k
         then (
           Queue.push tick.(0).(coin) window;
           if Queue.length window > n then ignore (Queue.pop window : float option);
           let full = Queue.length window = n in
           let values = List.of_seq (Queue.to_seq window) in
           let defined = List.for_all Option.is_some values in
           let got = tick.(1).(coin) in
           if not (full && defined)
           then check (Printf.sprintf "%s: undefined at %d/%d" name coin k) (got = None)
           else (
             let vs = List.map Option.get values in
             if List.for_all (fun v -> Float.is_integer v && Float.abs v < 0x1p40) vs
             then (
               let exact = List.fold_left ( +. ) 0.0 vs in
               incr compared;
               check
                 (Printf.sprintf "%s: exact sum at coin %d tick %d" name coin k)
                 (got = Some exact);
               if o.(k).(1).(coin) <> Some exact then incr polluted)))
         else
           check
             (Printf.sprintf "%s: unlisted at %d/%d" name coin k)
             (tick.(1).(coin) = None))
      s
  done;
  !compared, !polluted
;;

let () =
  let find name = List.find (fun (n, _, _) -> n = name) programs in
  let _, sum, _ = find "swag-sum" in
  let compared, polluted =
    check_sum_window
      "swag-sum"
      ~n:100
      (run_one mpfr "run-v2" "swag-sum" sum)
      (snd (run_one mpfr "run" "swag-sum" sum))
  in
  check "sum(volume, 100) compared" (compared > 300);
  check "stage 6's running sum is polluted by the evicted 1e20" (polluted > 0);
  let _, ev, _ = find "swag-events" in
  let compared_ev, _ =
    check_sum_window
      "swag-events"
      ~n:6
      (run_one mpfr "run-v2" "swag-events" ev)
      (snd (run_one mpfr "run" "swag-events" ev))
  in
  check "sum(forum_posts, 6) compared" (compared_ev > 100);
  ok
    (Printf.sprintf
       "run-v2 windows = exact sums at %d ticks (stage 6 differs at %d after 1e20's \
        eviction); undefined and unlisted ticks undefined"
       (compared + compared_ev)
       polluted)
;;

(* 5. The harness end to end: run, shard + seal, verify against a stage 6 + MPFR reference. *)

let () =
  let audit = path tmp "audit" in
  mkdir_p audit;
  let corpus_text =
    String.concat
      ""
      (List.map
         (fun (name, text, _) ->
            Yojson.Safe.to_string
              (`Assoc
                  [ "name", `String name
                  ; "program", `String text
                  ; "markets", `List [ `String "S1" ]
                  ])
            ^ "\n")
         programs)
  in
  write (path audit "c64-corpus.jsonl") corpus_text;
  write
    (path audit "c64-manifest.json")
    (Yojson.Safe.to_string
       (`Assoc [ "corpus_sha256", `String (sha256_string corpus_text) ]));
  let markets_dir = path tmp "markets" in
  let refreplay = env "REFREPLAY" in
  let _, items = corpus audit in
  (* Stage 6's stored glibc reference, in the layout of data/stage6/c64-reference. *)
  let stage6 = path tmp "stage6" in
  replay
    ~exe:glibc
    ~command:"run"
    ~markets_dir
    ~out:stage6
    (jobs items [ "S1" ] ~shard:0 ~count:1);
  write_sums stage6 (List.map (path "out") (files (path stage6 "out")));
  let one = path tmp "v2-one" in
  (match
     run
       refreplay
       [ "run"; mpfr_dir; audit; markets_dir; path tmp "no-stage6"; path tmp "x" ]
   with
   | () -> fail "run sealed without stage 6's SHA256SUMS"
   | exception Failure _ -> ());
  run refreplay [ "run"; mpfr_dir; audit; markets_dir; stage6; one ];
  let pinned =
    to_string
      (member "old_reference_sha256" (Yojson.Safe.from_file (path one "manifest.json")))
  in
  check
    "manifest pins stage 6's SHA256SUMS"
    (pinned = sha256_file (path stage6 "SHA256SUMS"));
  ok
    "manifest.json records old_reference_sha256, stage 6's SHA256SUMS; run refuses \
     without it";
  let sums = read (path one "SHA256SUMS") in
  check "every item stored" (List.length (lines sums) = (List.length programs * 2) - 1 + 2);
  (* Two shards into one directory, then sealed: the same bytes. *)
  let two = path tmp "v2-two" in
  run refreplay [ "run"; mpfr_dir; audit; markets_dir; stage6; two; "1"; "2" ];
  run refreplay [ "run"; mpfr_dir; audit; markets_dir; stage6; two; "0"; "2" ];
  run refreplay [ "seal"; mpfr_dir; audit; markets_dir; stage6; two ];
  check "sharded = single run" (read (path two "SHA256SUMS") = sums);
  ok "refreplay run, and two shards sealed, give the same SHA256SUMS";
  (* A stage 6 + MPFR reference in the same layout, as x4_reference_local stores it. *)
  let old = path tmp "v1-mpfr" in
  replay
    ~exe:mpfr
    ~command:"run"
    ~markets_dir
    ~out:old
    (jobs items [ "S1" ] ~shard:0 ~count:1);
  write_sums old (List.map (path "out") (files (path old "out")));
  let verify = capture refreplay [ "verify"; one; old; audit ] in
  Scanf.sscanf
    verify
    "without sum/mean/std: %d identical, %d differ; with sum/mean/std: %d identical, %d \
     differ"
    (fun plain moved swag_same swag_moved ->
       check "verify: 4 plain items identical" (plain = 4 && moved = 0);
       check "verify: 3 sum/mean/std items" (swag_same + swag_moved = 3);
       check "verify: some sum/mean/std item moved" (swag_moved >= 1));
  ok ("verify: " ^ String.trim verify);
  (* A changed byte is caught by SHA256SUMS; a moved plain item by the comparison. *)
  let victim = path one "out/S1/plain-xs.json.zst" in
  let saved = read victim in
  write victim (saved ^ "x");
  (match run refreplay [ "verify"; one; old; audit ] with
   | () -> fail "verify passed a changed file"
   | exception Failure _ -> ());
  write victim saved;
  let plain_old = path old "out/S1/plain-xs.json.zst" in
  let other = path old "out/S1/plain-windows.json.zst" in
  write plain_old (read other);
  write_sums old (List.map (path "out") (files (path old "out")));
  (match run refreplay [ "verify"; one; old; audit ] with
   | () -> fail "verify passed a moved item"
   | exception Failure _ -> ());
  ok "verify fails on a changed byte and on a plain item that moved"
;;

let () =
  remove_tree tmp;
  Printf.printf "refreplay tests: %d passed\n" !passed
;;
