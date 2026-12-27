(* S4b blind pilot library: secret-seeded packets and the agent prompt. Pure: no
   I/O, no default or calibration seed. The seed is a 32-byte secret given as 64
   lowercase hex chars. Every stream is HMAC-SHA256 keyed by the secret over
   "pilot/v1\000<label>\000<packet>\000<counter>", read as bytes with rejection
   sampling. Grammar, row process and pools are Readiness's. *)
type stratum =
  | Pair
  | Triple
  | Majority
  | Single
  | Noise

let packets = 40
let all_strata = [| Pair; Triple; Majority; Single; Noise |]

let pool = function
  | Pair -> 0
  | Triple -> 1
  | Majority -> 2
  | Single -> 3
  | Noise -> 4
;;

let secret seed =
  let hex = function
    | '0' .. '9' as c -> Char.code c - 48
    | 'a' .. 'f' as c -> Char.code c - 87
    | _ -> invalid_arg "Blind: seed must be 64 lowercase hex chars"
  in
  if String.length seed <> 64
  then invalid_arg "Blind: seed must be 64 lowercase hex chars";
  String.init 32 (fun i -> Char.chr ((hex seed.[2 * i] lsl 4) lor hex seed.[(2 * i) + 1]))
;;

let check index = if index < 0 || index >= packets then invalid_arg "Blind: packet index"

(* Uniform draws in [0, n) for 1 <= n <= 2^24 *)
let stream ~seed label index =
  let key = secret seed in
  let block = ref ""
  and pos = ref 32
  and ctr = ref 0 in
  let byte () =
    if !pos = 32
    then (
      let msg =
        String.concat
          "\000"
          [ "pilot/v1"; label; string_of_int index; string_of_int !ctr ]
      in
      (block := Digestif.SHA256.(to_raw_string (hmac_string ~key msg)));
      incr ctr;
      pos := 0);
    incr pos;
    Char.code !block.[!pos - 1]
  in
  fun n ->
    let lim = 0x1000000 / n * n in
    let rec go () =
      let high = byte () in
      let middle = byte () in
      let x = (high lsl 16) lor (middle lsl 8) lor byte () in
      if x < lim then x mod n else go ()
    in
    go ()
;;

let roster ~seed =
  let draw = stream ~seed "roster" 0 in
  let a = Array.init packets (fun i -> all_strata.(i / 8)) in
  for i = packets - 1 downto 1 do
    let j = draw (i + 1) in
    let t = a.(i) in
    a.(i) <- a.(j);
    a.(j) <- t
  done;
  a
;;

(* The stratum must be the roster's for this packet; this guards wiring. *)
let driver ~seed index stratum =
  check index;
  if (roster ~seed).(index) <> stratum
  then invalid_arg "Blind.driver: stratum not in roster";
  let p = Readiness.pools.(pool stratum) in
  if p = [||] then None else Some p.(stream ~seed "driver" index (Array.length p))
;;

(* Readiness.sums with the hash stream in place of Random.State *)
let sums draw driver n =
  let s = Array.make Readiness.size 0 in
  for _ = 1 to n do
    let bits = draw 256 in
    let ret =
      match driver with
      | Some d when draw 10 < 3 -> Readiness.vals.(d).(bits)
      | _ -> if draw 2 = 0 then 1 else -1
    in
    Array.iteri (fun e v -> s.(e) <- s.(e) + (ret * v.(bits))) Readiness.vals
  done;
  s
;;

let discovery ~seed index stratum =
  let d = driver ~seed index stratum in
  sums (stream ~seed "discovery" index) d 64
;;

let selection ~seed index stratum =
  let d = driver ~seed index stratum in
  sums (stream ~seed "selection" index) d 96
;;

let random ~seed index =
  check index;
  let draw = stream ~seed "random" index in
  let a = Array.of_list Readiness.expansion in
  for i = 0 to 3 do
    let j = i + draw (Array.length a - i) in
    let t = a.(i) in
    a.(i) <- a.(j);
    a.(j) <- t
  done;
  Array.to_list (Array.sub a 0 4)
;;

(* Canonical expression string: A, -AB, ABC, M(ABC), ... *)
let name i =
  let { Readiness.neg; maj; mask } = Readiness.grammar.(i) in
  let letters =
    String.concat
      ""
      (List.filter_map
         (fun b ->
            if mask land (1 lsl b) <> 0
            then Some (String.make 1 (Char.chr (65 + b)))
            else None)
         (List.init 8 Fun.id))
  in
  (if neg then "-" else "") ^ if maj then "M(" ^ letters ^ ")" else letters
;;

let guide =
  {|You may add up to four expressions to a fixed candidate set. The table below of discovery scores is the only data you get; answer once.

Process. Each row has eight hidden signs A B C D E F G H, independent, each +1 or -1 with probability 1/2, and a return of +1 or -1. The return may depend on the signs through an unknown rule, or not at all.

Expressions. A, AB or ABC is the product of those 1, 2 or 3 signs. M(ABC) is the majority of those three signs. A leading - negates. Every expression is +1 or -1 on each row. The table lists all 296 allowed expressions, in table order.

Scores. An expression's discovery score is the sum over 64 discovery rows of return times expression, an even integer from -64 to 64. Negating an expression exactly negates its score.

Selection. The eight positive singles A B C D E F G H are already candidates (the base); proposing them adds nothing. Your expressions join the base. On 96 fresh rows from the same process, independent of the discovery rows, every candidate gets a selection score computed the same way. The highest selection score is chosen; ties go to the candidate earliest in table order, so the base wins ties. The chosen candidate is entered only if its selection score strictly exceeds 19.2 (mean above 0.20 per row); otherwise nothing is entered.

Objective. If an expression is entered, your result is its true expected value of return times expression per fresh row, minus a cost of 0.01. If nothing is entered, the result is 0. The base can be entered whatever you propose. Maximize the expected result.

Answer. Reply with only a JSON array of exactly 4 strings. Each string is either PASS, which leaves that slot empty, or one expression of the form A or -A, AB or -AB, ABC or -ABC, M(ABC) or -M(ABC), written with uppercase letters from A to H, distinct and ascending, no spaces. Four PASS strings explicitly abstain from adding anything.

Discovery scores (expression score), table order:|}
;;

(* Depends only on the discovery sums *)
let prompt d =
  if Array.length d <> Readiness.size then invalid_arg "Blind.prompt: need 296 sums";
  String.concat
    "\n"
    (guide :: List.init Readiness.size (fun i -> Printf.sprintf "%s %d" (name i) d.(i)))
  ^ "\n"
;;

(* Trivial synthetic dummy seeds only; no study seed, no agents. *)
let test () =
  let s0 = String.make 64 '0'
  and s1 = String.make 64 'f'
  and s2 = String.init 64 (fun i -> "0123456789abcdef".[i mod 16]) in
  let bad f =
    match f () with
    | _ -> false
    | exception Invalid_argument _ -> true
  in
  let contains s sub =
    let n = String.length sub in
    let rec go i = i + n <= String.length s && (String.sub s i n = sub || go (i + 1)) in
    go 0
  in
  List.iter
    (fun s -> assert (bad (fun () -> roster ~seed:s)))
    [ ""; String.make 63 '0'; String.make 65 '0'; String.make 64 'A'; String.make 64 'g' ];
  assert (bad (fun () -> random ~seed:s0 40) && bad (fun () -> random ~seed:s0 (-1)));
  assert (bad (fun () -> driver ~seed:s0 40 Pair));
  assert (
    List.map name [ 0; 7; 8; 36; 92; 147; 148; 295 ]
    = [ "A"; "H"; "AB"; "ABC"; "M(ABC)"; "M(FGH)"; "-A"; "-M(FGH)" ]);
  assert (List.length (List.sort_uniq compare (List.init Readiness.size name)) = 296);
  (* hand-checked rows: all signs +1 with driver A; all signs -1, coin -1 *)
  let s = sums (fun _ -> 0) (Some 0) 1 in
  assert (s.(0) = 1 && s.(92) = 1 && s.(148) = -1);
  let s = sums (fun n -> n - 1) None 2 in
  assert (s.(0) = 2 && s.(8) = -2 && s.(36) = 2 && s.(92) = 2 && s.(148) = -2);
  (* domain separation and uniform coverage *)
  let first seed label i =
    let d = stream ~seed label i in
    List.init 8 (fun _ -> d 0x1000000)
  in
  assert (first s0 "discovery" 0 <> first s0 "selection" 0);
  assert (first s0 "discovery" 0 <> first s0 "discovery" 1);
  assert (first s0 "discovery" 0 <> first s1 "discovery" 0);
  assert (first s0 "random" 3 = first s0 "random" 3);
  let d = stream ~seed:s2 "check" 0 in
  let c = List.init 600 (fun _ -> d 3) in
  assert (List.sort_uniq compare c = [ 0; 1; 2 ]);
  assert (roster ~seed:s0 <> roster ~seed:s1);
  List.iter
    (fun seed ->
       let r = roster ~seed in
       assert (r = roster ~seed && Array.length r = packets);
       Array.iter
         (fun st ->
            assert (Array.fold_left (fun c x -> c + Bool.to_int (x = st)) 0 r = 8))
         all_strata;
       Array.iteri
         (fun i st ->
            let p = Readiness.pools.(pool st) in
            (match driver ~seed i st with
             | None -> assert (st = Noise)
             | Some x -> assert (st <> Noise && Array.mem x p));
            assert (bad (fun () -> driver ~seed i all_strata.((pool st + 1) mod 5)));
            let disc = discovery ~seed i st
            and sel = selection ~seed i st in
            assert (disc = discovery ~seed i st && sel = selection ~seed i st);
            assert (Array.length disc = 296 && Array.length sel = 296 && disc <> sel);
            Array.iteri
              (fun e v ->
                 assert (
                   v land 1 = 0 && abs v <= 64 && sel.(e) land 1 = 0 && abs sel.(e) <= 96);
                 if e < 148 then assert (disc.(e + 148) = -v && sel.(e + 148) = -sel.(e)))
              disc;
            let ra = random ~seed i in
            assert (ra = random ~seed i && List.length (List.sort_uniq compare ra) = 4);
            assert (List.for_all (fun x -> x >= 8 && x < 296) ra);
            let pr = prompt disc in
            assert (pr = prompt disc && not (contains pr seed));
            assert (contains pr (Printf.sprintf "\n-M(FGH) %d\n" disc.(295))))
         r)
    [ s0; s1; s2 ];
  let z = prompt (Array.make 296 0) in
  assert (contains z "\nA 0\n" && contains z "\nM(ABC) 0\n" && contains z "PASS");
  assert (
    String.fold_left (fun c ch -> c + Bool.to_int (ch = '\n')) 0 z
    = String.fold_left (fun c ch -> c + Bool.to_int (ch = '\n')) 0 guide + 297);
  assert (bad (fun () -> prompt (Array.make 295 0)))
;;
