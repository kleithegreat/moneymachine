(* Brief 3, Step 5a. All data are synthetic; compare words, never tolerances. *)
open Events_support

let hex x = Printf.sprintf "%016Lx" (Int64.bits_of_float x)

let word = function
  | None -> "-"
  | Some x -> hex x
;;

let program_for ?(slots = "") probes =
  Printf.sprintf
    {|{"version":2,"tick":1,"decide_every":1,"leverage":1,"sources":[{"name":"vol","unit":"1"},{"name":"flow","unit":"1"}],"params":[],"let":[],"slots":[%s],"probes":[%s]}|}
    slots
    (String.concat "," probes)
;;

let run_program program market events =
  let s, rows = M.feed (get (M.start program market)) (chunk events) in
  let last, summary = M.finish s in
  if field "ok" (json summary) <> `Bool true then failwith summary;
  s, append rows last, summary
;;

let windows ops n xs =
  let probe op =
    Printf.sprintf
      {|{"name":"p_%s","is":{"op":"%s","ticks":%d,"args":[{"input":"flow"}]}}|}
      op
      op
      n
  in
  let events =
    Array.to_list xs
    |> List.mapi (fun i -> Option.map (observation ~source:1 (at (1000 * i))))
    |> List.filter_map Fun.id
  in
  let _, rows, _ =
    run_program
      (program_for (List.map probe ops))
      (header ~last:(at (Array.length xs * 1000)) ())
      events
  in
  let got =
    lines rows.trace
    |> List.filter_map (fun line ->
      match String.split_on_char '\t' line with
      | "tick" :: _ :: "A" :: _ :: _ :: _ :: values -> Some values
      | _ -> None)
    |> Array.of_list
  in
  check "one row per tick" (Array.length got = Array.length xs);
  got
;;

let expect label n i got want =
  if got <> want
  then
    failwith
      (Printf.sprintf
         "%s n=%d tick=%d: %s, expected %s"
         label
         n
         i
         (String.concat "," got)
         (String.concat "," want))
;;

let sums = windows [ "sum"; "mean"; "std" ]
let zero = "0000000000000000"
let negzero = "8000000000000000"
let one = "3ff0000000000000"

let vectors () =
  let last n xs want =
    let i = Array.length xs - 1 in
    expect "vector" n i (sums n (Array.map Option.some xs)).(i) want
  in
  List.iter
    (fun big ->
       let got = sums 100 (Array.init 199 (fun i -> Some (if i = 0 then big else 1.))) in
       for i = 100 to 198 do
         expect "eviction" 100 i got.(i) [ "4059000000000000"; one; zero ]
       done)
    [ 1e20; 1e200 ];
  let alt n = Array.init n (fun i -> 1e9 +. float_of_int (i mod 2)) in
  last 100 (alt 100) [ "42374876e8320000"; "41cdcd6500400000"; "3fe0000000211616" ];
  last 2 (alt 2) [ hex 2000000001.; "41cdcd6500400000"; "3fe0000000000000" ];
  last 100 (Array.make 100 1e200) [ "69e0548b68a044cf"; "6974e718d7d7625a"; zero ];
  last 2 [| 1e308; -1e308 |] [ zero; zero; "-" ];
  last 1 [| -0. |] [ negzero; negzero; zero ];
  last 2 [| -0.; -0. |] [ negzero; zero; zero ];
  List.iter
    (fun (xs, want) ->
       let got = windows [ "sum"; "mean" ] 3 (Array.map Option.some xs) in
       let i = Array.length xs - 1 in
       expect "split" 3 i got.(i) want)
    [ [| 1.; 1e20; -1e20 |], [ zero; zero ]
    ; [| 0.; 1.; 1e20; -1e20 |], [ one; "3fd5555555555556" ]
    ]
;;

(* All inputs are integer eighths. Keep the exact numerators for the mean
   and centered second pass; n and 8 are powers of two. *)
let oracle n xs =
  let sum = List.fold_left ( + ) 0 xs in
  let centered =
    List.fold_left
      (fun a x ->
         let d = (n * x) - sum in
         a + (d * d))
      0
      xs
  in
  let ratio p q = float_of_int p /. float_of_int q in
  [ hex (ratio sum 8)
  ; hex (ratio sum (8 * n))
  ; hex (sqrt (ratio centered (64 * n * n * n)))
  ]
;;

let exact n =
  let rand = Random.State.make [| 51; n |] in
  let draw () = Random.State.int rand 31 - 15 in
  (* Clear the odd denominators of every possible sub-block mean. Balanced
     blocks give an exact square variance; vary the gaps to move the split. *)
  let scale =
    match n with
    | 1 | 2 -> 1
    | 4 -> 3
    | 8 -> 105
    | _ -> 45045
  in
  let xs =
    List.init 40 (fun j ->
      let mid = draw ()
      and d = scale * max 1 ((n - 2) / 2) * (1 lsl Random.State.int rand 2) in
      let block = Array.init n (fun i -> mid + if i mod 2 = 0 then d else -d) in
      for i = n - 1 downto 1 do
        let k = Random.State.int rand (i + 1) in
        let x = block.(i) in
        block.(i) <- block.(k);
        block.(k) <- x
      done;
      (* Change the outgoing value by 4nd/(n-2), toward the opposite
         sign. The new standard deviation is d(n+2)/(n-2), also dyadic. *)
      let next =
        if n <= 2 then draw () else block.(0) + (4 * n * (mid - block.(0)) / (n - 2))
      in
      List.init (3 * n) (fun i -> Some block.(i mod n))
      @ [ Some next ]
      @ List.init (1 + (j mod 3)) (fun _ -> None))
    |> List.concat
    |> Array.of_list
  in
  let got = sums n (Array.map (Option.map (fun x -> float_of_int x /. 8.)) xs) in
  Array.iteri
    (fun i actual ->
       let vals =
         List.init (min n (i + 1)) (fun k -> xs.(i - k)) |> List.filter_map Fun.id
       in
       let want = if List.length vals < n then [ "-"; "-"; "-" ] else oracle n vals in
       expect "two-pass" n i actual want)
    got
;;

(* Unconstrained eighths with gaps. Under A17's flips only sum must match
   the exact window here; mean and std need exact sub-blocks, as [exact]
   builds them (brief 3, corrections, 2026-12-14). *)
let random_sums n =
  let rand = Random.State.make [| 77; n |] in
  let xs =
    Array.init
      ((12 * n) + 7)
      (fun _ ->
         if Random.State.int rand 9 = 0
         then None
         else Some (Random.State.int rand 241 - 120))
  in
  let got = sums n (Array.map (Option.map (fun x -> float_of_int x /. 8.)) xs) in
  Array.iteri
    (fun i actual ->
       let window = List.init (min n (i + 1)) (fun k -> xs.(i - k)) in
       let want =
         if List.length window < n || List.mem None window
         then "-"
         else
           hex (float_of_int (List.fold_left (fun a x -> a + Option.get x) 0 window) /. 8.)
       in
       expect "random sum" n i [ List.hd actual ] [ want ])
    got
;;

let naive n =
  let rng = Random.State.make [| 55; n |] in
  let xs =
    Array.init 600 (fun i ->
      if i < 100
      then Some (float_of_int i)
      else if i < 200
      then Some (float_of_int (200 - i))
      else if i < 300
      then Some (if i mod 2 = 0 then 0. else -0.)
      else if Random.State.int rng 13 = 0
      then None
      else Some (float_of_int (Random.State.int rng 11 - 5)))
  in
  let got = windows [ "lag"; "min_over"; "max_over" ] n xs in
  Array.iteri
    (fun i actual ->
       let lag = if i < n then None else xs.(i - n) in
       let values =
         List.init (min n (i + 1)) (fun k -> xs.(i - k)) |> List.filter_map Fun.id
       in
       let extreme better =
         match values with
         | x :: rest when List.length values = n ->
           Some (List.fold_left (fun a b -> if better b a then b else a) x rest)
         | _ -> None
       in
       expect "list" n i actual [ word lag; word (extreme ( < )); word (extreme ( > )) ])
    got
;;

let market_program =
  let slot name side reduce =
    Printf.sprintf
      {|{"name":"%s","side":"%s","when":{"op":"gt","args":[{"input":"vol"},{"const":0,"unit":"1"}]},"price":{"input":"bid"},"size":{"exact":"1","unit":"coin"},"tif":"gtc","reduce_only":%b}|}
      name
      side
      reduce
  in
  program_for
    ~slots:(slot "entry" "buy" false ^ "," ^ slot "exit" "sell" true)
    (List.map
       (fun name -> Printf.sprintf {|{"name":"%s","is":{"input":"%s"}}|} name name)
       [ "vol"; "flow"; "bid"; "mid"; "high"; "low"; "pos" ])
;;

let mixed () =
  let rng = Random.State.make [| 918 |] in
  List.init 450 (fun i ->
    let t = 100 * i
    and coin = Random.State.int rng 2 in
    let known = at (((i / 10) + 1 + Random.State.int rng 6) * 1000) in
    let bid = string_of_int (91 + Random.State.int rng 9) in
    [ quote ~coin ~bid ~known:(at (t + 1500)) (at t)
    ; observation ~coin ~known (at t) (-1.)
    ; observation ~coin ~known (at t) (float_of_int (i + 1))
    ; observation ~coin ~known ~source:1 (at t) 1e20
    ; observation ~coin ~known ~source:1 (at t) (-1e20)
    ; observation ~coin ~known ~source:1 (at t) 1.
    ])
  |> List.concat
;;

let queued_wishes state =
  let text = M.snapshot state in
  (* The FIFO prints its logical list; only the field name changed. *)
  let (_ : int) = Str.search_forward (Str.regexp {|, \(wishQ\|wishes\) := |}) text 0 in
  let i = Str.match_end () in
  String.sub text i (Str.search_forward (Str.regexp_string ", vage :=") text i - i)
;;

(* SHA-256 of length-framed report, trace, summary and the queued wishes
   in the pre-5a engine at 7182f67. No rolling arithmetic in these programs. *)
let differential label program market events expected =
  let s, rows, summary = run_program program market events in
  let wishes = if program = market_program then queued_wishes s else "" in
  if program = market_program
  then check "pending wishes captured" (String.length wishes > 100);
  let frame x = string_of_int (String.length x) ^ ":" ^ x in
  let digest =
    List.map frame [ rows.report; rows.trace; summary; wishes ]
    |> String.concat ""
    |> Digestif.SHA256.digest_string
    |> Digestif.SHA256.to_hex
  in
  if digest <> expected then failwith (label ^ ": pre-5a differential: " ^ digest)
;;

let () =
  let market lambda =
    let text = header ~delta:1500 ~stale:700 ~last:(at 52_000) () in
    Str.replace_first
      (Str.regexp_string {|"lambda":0|})
      (Printf.sprintf {|"lambda":%d|} lambda)
      text
  in
  differential
    "mixed"
    market_program
    (market 2300)
    (mixed ())
    "6b76c1ac7af24ebc0076281a1906e2ac7eb078b6db0c3a687fafe05f4370bea5";
  (* Advance past the final tick before inspecting the queue. With latency
     beyond the horizon every sent wish remains observable. *)
  differential
    "wishes"
    market_program
    (market 60_000)
    (mixed () @ [ observation (at 51_999) 0. ])
    "a7691c2d4db686e3af3c050c8e8eb740ffc1a277c62c21dd6b2735eb83b48fc7";
  differential
    "burst"
    program
    (header ~delta:1500 ~last:(at 5000) ())
    (List.init 10_000 (fun _ -> quote ~known:(at 1501) (at 1)))
    "e49c51dfa99dafe83ac09761c26eb066ac653ffab257432dcdb9638908251580";
  differential
    "gap"
    program
    (header ~last:(at 10_000_000) ())
    [ quote (at 0) ]
    "6ff4ef7e1bdcec47bc8d7ce01806ad5bb00cb58d6aee18c0be58f298bd27ddcc";
  vectors ();
  List.iter exact [ 1; 2; 4; 8; 16 ];
  List.iter random_sums [ 1; 2; 4; 8; 16 ];
  List.iter naive [ 1; 2; 3; 8; 37; 100 ]
;;
