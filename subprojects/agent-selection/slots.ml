(* S4b reply slots: pure parsing of one 4-slot proposer packet into grammar
   indices of Readiness. No I/O, no draws, raw answers are never returned. A
   packet is a strict JSON array of exactly 4 strings, at most 1024 bytes;
   outside strings only JSON whitespace, brackets and commas are allowed, and
   strings hold printable ASCII without escapes. Anything else fails the whole
   packet as 4 Invalid. Timeout and Failure are for the caller. *)
type slot =
  | Add of int
  | Base
  | Duplicate
  | Invalid
  | Pass
  | Timeout
  | Failure

let limit = 1024

(* Lexical gate run before Yojson, rejecting its extensions (comments, NaN,
   variants, tuples, raw control bytes in strings) and all non-ASCII. *)
let clean s =
  let n = String.length s in
  let rec go i inside =
    if i = n
    then not inside
    else (
      match s.[i], inside with
      | '"', _ -> go (i + 1) (not inside)
      | '\\', _ -> false
      | ' ' .. '~', true -> go (i + 1) true
      | (' ' | '\t' | '\n' | '\r' | '[' | ']' | ','), false -> go (i + 1) false
      | _ -> false)
  in
  n <= limit && go 0 false
;;

(* Canonical [-]L, [-]LL, [-]LLL or [-]M(LLL), letters A-H strictly ascending *)
let index s =
  let neg = String.length s > 0 && s.[0] = '-' in
  let b = if neg then String.sub s 1 (String.length s - 1) else s in
  let maj = String.length b = 6 && String.sub b 0 2 = "M(" && b.[5] = ')' in
  let l = if maj then String.sub b 2 3 else b in
  let k = String.length l in
  let rec bits j prev m =
    if j = k
    then Some m
    else (
      let i = Char.code l.[j] - Char.code 'A' in
      if i > prev && i < 8 then bits (j + 1) i (m lor (1 lsl i)) else None)
  in
  let rec find e i =
    if i = Readiness.size
    then None
    else if Readiness.grammar.(i) = e
    then Some i
    else find e (i + 1)
  in
  if k < 1 || k > 3
  then None
  else Option.bind (bits 0 (-1) 0) (fun mask -> find { Readiness.neg; maj; mask } 0)
;;

let classify xs =
  let step (seen, acc) x =
    if x = "PASS"
    then seen, Pass :: acc
    else (
      match index x with
      | None -> seen, Invalid :: acc
      | Some i when i < 8 -> seen, Base :: acc
      | Some i when List.mem i seen -> seen, Duplicate :: acc
      | Some i -> i :: seen, Add i :: acc)
  in
  List.rev (snd (List.fold_left step ([], []) xs))
;;

let invalid = List.init 4 (fun _ -> Invalid)

let parse s =
  if not (clean s)
  then invalid
  else (
    match Yojson.Safe.from_string s with
    | `List [ `String a; `String b; `String c; `String d ] -> classify [ a; b; c; d ]
    | _ -> invalid
    | exception Yojson.Json_error _ -> invalid)
;;

let additions =
  List.filter_map (function
    | Add i -> Some i
    | _ -> None)
;;

(* Independent formatter, hand boundaries, malformed packets, and exhaustive
   checks over all 296 expressions and every short string on a hostile
   alphabet. Silent on success. *)
let test () =
  let show (e : Readiness.expr) =
    let l =
      String.concat
        ""
        (List.filter_map
           (fun i ->
              if e.mask land (1 lsl i) <> 0
              then Some (String.make 1 (Char.chr (65 + i)))
              else None)
           (List.init 8 Fun.id))
    in
    (if e.neg then "-" else "") ^ if e.maj then "M(" ^ l ^ ")" else l
  in
  let pk a b c d = Printf.sprintf {|["%s","%s","%s","%s"]|} a b c d in
  let one x = List.hd (parse (pk x "PASS" "PASS" "PASS")) in
  (* hand boundaries *)
  assert (parse (pk "A" "-A" "AB" "PASS") = [ Base; Add 148; Add 8; Pass ]);
  assert (parse (pk "H" "-H" "AE" "ABC") = [ Base; Add 155; Add 11; Add 36 ]);
  assert (
    parse (pk "M(ABC)" "-M(ABC)" "-M(FGH)" "GH") = [ Add 92; Add 240; Add 295; Add 35 ]);
  assert (parse (pk "AB" "AB" "-AB" "AB") = [ Add 8; Duplicate; Add 156; Duplicate ]);
  assert (parse (pk "A" "A" "PASS" "PASS") = [ Base; Base; Pass; Pass ]);
  assert (
    parse (pk "ABC" "M(ABC)" "-ABC" "-M(ABC)") = [ Add 36; Add 92; Add 184; Add 240 ]);
  assert (
    parse " \n\t[ \"A\" ,\r\n\"PASS\" ,\"-M(FGH)\",\"AE\" ]\n "
    = [ Base; Pass; Add 295; Add 11 ]);
  List.iter
    (fun x -> assert (one x = Invalid))
    [ ""
    ; " "
    ; "-"
    ; "--A"
    ; "+A"
    ; " A"
    ; "A "
    ; "a"
    ; "I"
    ; "@"
    ; "BA"
    ; "AA"
    ; "ABCD"
    ; "ACB"
    ; "M(AB)"
    ; "M(ABCD)"
    ; "M(ACB)"
    ; "M(AAB)"
    ; "m(ABC)"
    ; "M (ABC)"
    ; "M(ABC))"
    ; "(ABC)"
    ; "MABC"
    ; "M(ABC"
    ; "-M(AB)"
    ; "M(-ABC)"
    ; "M"
    ; "-PASS"
    ; "pass"
    ; "Pass"
    ; "PASS "
    ; "A,B"
    ; "A-B"
    ; "null"
    ; "-0"
    ; "1"
    ];
  assert (
    additions [ Base; Add 9; Duplicate; Add 8; Pass; Timeout; Failure; Invalid ]
    = [ 9; 8 ]);
  assert (additions invalid = [] && additions (parse (pk "A" "B" "PASS" "C")) = []);
  (* size boundary *)
  let pad k =
    let p = pk "A" "B" "C" "D" in
    p ^ String.make (k - String.length p) ' '
  in
  assert (
    parse (pad limit) = [ Base; Base; Base; Base ] && parse (pad (limit + 1)) = invalid);
  assert (parse (pk (String.make 1010 'A') "B" "C" "D") = invalid);
  assert (parse (pk (String.make 990 'A') "B" "C" "D") = [ Invalid; Base; Base; Base ]);
  (* malformed packets fail whole *)
  List.iter
    (fun s -> assert (parse s = invalid))
    [ ""
    ; " "
    ; "\n"
    ; "null"
    ; "[]"
    ; {|"A"|}
    ; {|{"a":"A"}|}
    ; {|["A","B","C"]|}
    ; {|["A","B","C","D","E"]|}
    ; {|[["A"],"B","C","D"]|}
    ; {|["A","B","C",1]|}
    ; {|["A","B","C",null]|}
    ; {|["A","B","C",true]|}
    ; {|["A","B","C","D"]x|}
    ; {|["A","B","C","D"] []|}
    ; {|["A","B","C","D"]]|}
    ; {|["A","B","C","D"|}
    ; {|["A","B","C","D",]|}
    ; {|[,"A","B","C","D"]|}
    ; {|["A" "B","C","D"]|}
    ; {|["A",,"B","C","D"]|}
    ; {|["A","B","C","D"]//|}
    ; {|/*c*/["A","B","C","D"]|}
    ; {|['A','B','C','D']|}
    ; {|["A","B","C",NaN]|}
    ; {|["A","B","C",<"D">]|}
    ; {|("A","B","C","D")|}
    ; {|["A","B","C","\u0044"]|}
    ; {|["A","B","C","\x"]|}
    ; {|["A","B","C","D\"]|}
    ; {|["A","B","C","D\""]|}
    ; "[\"A\",\"B\",\"C\",\"D\n\"]"
    ; "[\"A\",\"B\",\"C\",\"D\t\"]"
    ; "[\"A\",\"B\",\"C\",\"D\000\"]"
    ; "[\"A\",\"B\",\"C\",\"D\127\"]"
    ; "\xef\xbb\xbf[\"A\",\"B\",\"C\",\"D\"]"
    ; "[\"A\",\"B\",\"C\",\"\xc3\x84\"]"
    ; "[\"A\",\"B\",\"C\",\"D\"]\000"
    ; "\x0c[\"A\",\"B\",\"C\",\"D\"]"
    ; {|["A","B","C","D"]["A","B","C","D"]|}
    ];
  (* all 296 expressions: distinct, canonical, every position, duplicates *)
  let tbl = Hashtbl.create Readiness.size in
  Array.iteri (fun i e -> Hashtbl.replace tbl (show e) i) Readiness.grammar;
  assert (Hashtbl.length tbl = 296);
  Array.iteri
    (fun i e ->
       let x = show e in
       assert (String.length x <= 7);
       if i < 8
       then (
         assert (parse (pk x "PASS" x x) = [ Base; Pass; Base; Base ]);
         assert (parse (pk "PASS" "PASS" "PASS" x) = [ Pass; Pass; Pass; Base ]))
       else (
         assert (parse (pk x "PASS" x x) = [ Add i; Pass; Duplicate; Duplicate ]);
         assert (parse (pk "PASS" "Q" "PASS" x) = [ Pass; Invalid; Pass; Add i ]);
         assert (additions (parse (pk x x "A" x)) = [ i ])))
    Readiness.grammar;
  let expect x =
    match Hashtbl.find_opt tbl x with
    | Some i -> if i < 8 then Base else Add i
    | None -> Invalid
  in
  (* every string of length <= 4 over a hostile alphabet *)
  let alpha = "-ABCDEFGHIM()a @" in
  let rec strings k =
    if k = 0
    then [ "" ]
    else
      List.concat_map
        (fun p -> List.init (String.length alpha) (fun j -> p ^ String.make 1 alpha.[j]))
        (strings (k - 1))
  in
  for k = 0 to 4 do
    List.iter (fun x -> assert (one x = expect x)) (strings k)
  done;
  (* every [-]M(xyz) with x, y, z in @..I *)
  let cs = "@ABCDEFGHI" in
  String.iter
    (fun x ->
       String.iter
         (fun y ->
            String.iter
              (fun z ->
                 let ok = x >= 'A' && x < y && y < z && z <= 'H' in
                 List.iter
                   (fun p ->
                      let s = Printf.sprintf "%sM(%c%c%c)" p x y z in
                      assert (Hashtbl.mem tbl s = ok && one s = expect s))
                   [ ""; "-" ])
              cs)
         cs)
    cs
;;
