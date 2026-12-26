(* Ranges over what the ledger proves and what it allows; see pref_screen.mli. *)

open Pref_ledger

type config =
  { listing_age : int
  ; status_age : int
  ; notice_age : int
  ; hold : int
  }

let provisional = { listing_age = 140; status_age = 140; notice_age = 30; hold = 5 }

type convention =
  | Any_par
  | Par_25

type reason =
  | Replaced
  | Redeemed
  | Not_listed
  | Not_preferred
  | Converts
  | Bankrupt
  | Suspended
  | Called
  | Other_par

let reason_name = function
  | Replaced -> "replaced by a successor"
  | Redeemed -> "redeemed"
  | Not_listed -> "not on a national exchange"
  | Not_preferred -> "not preferred stock"
  | Converts -> "convertible"
  | Bankrupt -> "issuer in bankruptcy"
  | Suspended -> "dividends suspended"
  | Called -> "redemption announced"
  | Other_par -> "liquidation preference not $25"
;;

type status =
  | Eligible
  | Undecided of (string * gap) list
  | Excluded of reason

let status_name = function
  | Eligible -> "eligible"
  | Excluded r -> "excluded: " ^ reason_name r
  | Undecided gaps ->
    "undecided: "
    ^ String.concat ", " (List.map (fun (f, g) -> f ^ " " ^ gap_name g) gaps)
;;

let answer t entity field ~on =
  match in_force t entity field ~on ~known:(decision on) with
  | None -> Unknown Missing
  | Some s -> s.answer
;;

(* A term stated before the last amendment in force must be restated to count. *)
let term t key field ~on =
  let known = decision on in
  match in_force t (Series key) field ~on ~known with
  | None -> Unknown Missing
  | Some s ->
    (match in_force t (Series key) "terms" ~on ~known with
     | Some a when s.known < a.known -> Unknown Stale
     | _ -> s.answer)
;;

type gate =
  | Pass
  | Fail of reason
  | Open_ of gap

(* A disqualifying statement holds until replaced. A qualifying one expires. *)
let gate t entity field ~on ~max_age judge =
  match in_force t entity field ~on ~known:(decision on) with
  | None -> Open_ Missing
  | Some s ->
    (match s.answer with
     | Unknown g -> Open_ g
     | Known v ->
       (match judge v with
        | Some r -> Fail r
        | None -> if on - s.effective > max_age then Open_ Stale else Pass))
;;

let term_gate t key field ~on judge =
  match term t key field ~on with
  | Unknown g -> Open_ g
  | Known v ->
    (match judge v with
     | Some r -> Fail r
     | None -> Pass)
;;

(* Partial and withdrawn redemptions leave the series outstanding. *)
let redemption_gate t c key ~on =
  let known = decision on in
  let calls = schedule t (Series key) "redemption" ~known in
  let full (s : statement) = s.answer = Known (Redemption Full) in
  let unsettled =
    List.find_map
      (fun (s : statement) ->
         match s.answer with
         | Unknown g -> Some g
         | Known _ -> None)
      calls
  in
  if List.exists (fun (s : statement) -> full s && s.effective <= on) calls
  then Fail Redeemed
  else if List.exists full calls
  then Fail Called
  else (
    match unsettled with
    | Some g -> Open_ g
    | None -> gate t (Series key) "notices" ~on ~max_age:c.notice_age (fun _ -> None))
;;

let issuer t key ~on =
  match answer t (Series key) "issuer" ~on with
  | Known (Issuer i) -> Known i
  | Known _ -> Unknown Unreadable
  | Unknown g -> Unknown g
;;

let status t c convention ~on key =
  let s = Series key in
  let forever = max_int in
  let gates =
    [ ( "successor"
      , match answer t s "successor" ~on with
        | Known _ -> Fail Replaced
        | Unknown Missing -> Pass
        | Unknown g -> Open_ g )
    ; "redemption", redemption_gate t c key ~on
    ; ( "listing"
      , gate t s "listing" ~on ~max_age:c.listing_age (function
          | Listing (Listed _) -> None
          | _ -> Some Not_listed) )
    ; ( "kind"
      , gate t s "kind" ~on ~max_age:forever (function
          | Kind Preferred -> None
          | _ -> Some Not_preferred) )
    ; ( "conversion"
      , term_gate t key "conversion" ~on (function
          | Conversion (Not_convertible | Change_of_control_only) -> None
          | _ -> Some Converts) )
    ; ( "dividends"
      , gate t s "dividends" ~on ~max_age:c.status_age (function
          | Paying true -> None
          | _ -> Some Suspended) )
    ; ( "bankruptcy"
      , match issuer t key ~on with
        | Unknown g -> Open_ g
        | Known i ->
          gate t (Issuer_entity i) "bankruptcy" ~on ~max_age:c.status_age (function
            | Bankruptcy Petition -> Some Bankrupt
            | _ -> None) )
    ; ( "issuer"
      , match issuer t key ~on with
        | Unknown g -> Open_ g
        | Known _ -> Pass )
    ]
    @
    match convention with
    | Any_par -> []
    | Par_25 ->
      [ ( "liquidation"
        , term_gate t key "liquidation" ~on (function
            | Liquidation 2500 -> None
            | _ -> Some Other_par) )
      ]
  in
  let fail =
    List.find_map
      (function
        | _, Fail r -> Some r
        | _ -> None)
      gates
  in
  match fail with
  | Some r -> Excluded r
  | None ->
    (match
       List.filter_map
         (function
           | f, Open_ g -> Some (f, g)
           | _ -> None)
         gates
     with
     | [] -> Eligible
     | gaps -> Undecided gaps)
;;

let family t ~on key =
  let rec climb seen key =
    match answer t (Issuer_entity key) "parent" ~on with
    | Known (Parent None) -> key, true
    | Known (Parent (Some p)) when List.mem p seen ->
      (* A loop: one unsettled family, named by its least member. *)
      let rec loop = function
        | x :: rest when x <> p -> x :: loop rest
        | _ -> [ p ]
      in
      List.fold_left min p (loop seen), false
    | Known (Parent (Some p)) -> climb (p :: seen) p
    | _ -> key, false
  in
  climb [ key ] key
;;

(* {2 Siblings} *)

let ex_dates t ~on key =
  List.filter_map
    (fun (s : statement) ->
       match s.answer with
       | Known (Ex_dividend None) -> None
       | Unknown Conflict -> Some (s.effective, false)
       | _ -> Some (s.effective, true))
    (schedule t (Series key) "ex_dividend" ~known:(decision on))
;;

let accrued_bp t ~on key =
  let last =
    List.fold_left
      (fun acc (d, _) -> if d <= on then Some d else acc)
      None
      (ex_dates t ~on key)
  in
  match last, term t key "coupon" ~on with
  | Some d, Known (Coupon (Fixed r)) when on - d <= 100 ->
    Some (float_of_int (r * (on - d)) /. 365.)
  | _ -> None
;;

type tier =
  | Equal_rank
  | Comparable
  | Quiet

(* What two siblings must share, as text. Unknown entries match nothing in the low
   count and anything in the high one. *)
let traits t c ~on tier key =
  let text f = function
    | Known v -> Some (f v)
    | Unknown _ -> None
  in
  let same field = text print_value (term t key field ~on) in
  let regime =
    text (function
      | Coupon (Fixed _) -> "fixed"
      | Coupon (Reset _) -> "reset"
      | _ -> "floating")
  in
  let callable =
    text (function
      | First_call (Some d) when d <= on -> "callable"
      | _ -> "protected")
  in
  let window =
    let ex = ex_dates t ~on key in
    let inside = List.filter (fun (d, _) -> d > on && d <= on + c.hold) ex in
    if List.exists (fun (_, settled) -> not settled) inside
    then None
    else if inside <> []
    then Some (String.concat " " (List.map (fun (d, _) -> show_day d) inside))
    else if List.exists (fun (d, settled) -> d > on + c.hold && settled) ex
    then Some "quiet"
    else None
  in
  let rank = [ same "rank" ] in
  let comparable =
    [ regime (term t key "coupon" ~on)
    ; same "cumulative"
    ; same "liquidation"
    ; callable (term t key "first_call" ~on)
    ]
  in
  match tier with
  | Equal_rank -> rank
  | Comparable -> rank @ comparable
  | Quiet -> rank @ comparable @ [ window ]
;;

type range =
  { low : int
  ; high : int
  }

type siblings =
  { issuers : range
  ; pairs : range
  ; disjoint : range
  }

type count =
  { on : day
  ; convention : convention
  ; series : range
  ; families : range
  ; filers : range
  ; siblings : (tier * siblings) list
  ; excluded : (reason * int) list
  ; undecided : ((string * gap) * int) list
  ; unlinked : int
  }

let tally xs =
  List.map
    (fun x -> x, List.length (List.filter (( = ) x) xs))
    (List.sort_uniq compare xs)
;;

let group key xs =
  let t = Hashtbl.create 64 in
  List.iter
    (fun x ->
       let k = key x in
       Hashtbl.replace t k (x :: Option.value ~default:[] (Hashtbl.find_opt t k)))
    xs;
  List.sort compare (Hashtbl.fold (fun k v acc -> (k, List.rev v) :: acc) t [])
;;

let rec combinations = function
  | [] -> []
  | x :: rest -> List.map (fun y -> x, y) rest @ combinations rest
;;

let certain a b = List.for_all2 (fun x y -> Option.is_some x && x = y) a b
let possible a b = List.for_all2 (fun x y -> x = None || y = None || x = y) a b

(* One issuer's pairs under a relation, and the series that take part. *)
let matched relation members =
  List.filter (fun ((_, a), (_, b)) -> relation a b) (combinations members)
;;

let touched ps =
  List.length
    (List.sort_uniq compare (List.concat_map (fun ((a, _), (b, _)) -> [ a; b ]) ps))
;;

(* Eligible and possible series with a settled issuer, by issuer. *)
let linked t ~on members =
  group
    fst
    (List.filter_map
       (fun k ->
          match issuer t k ~on with
          | Known i -> Some (i, k)
          | Unknown _ -> None)
       members)
;;

let sort_members t c convention ~on =
  let all =
    List.map
      (fun k -> k, status t c convention ~on k)
      (Pref_ledger.series t ~known:(decision on))
  in
  let pick f = List.filter_map (fun (k, s) -> if f s then Some k else None) all in
  ( all
  , pick (fun s -> s = Eligible)
  , pick (function
      | Eligible | Undecided _ -> true
      | Excluded _ -> false) )
;;

let sum = List.fold_left ( + ) 0

let siblings t c ~on ~unlinked eligible possible_set tier =
  let traits_of (_, k) = k, traits t c ~on tier k in
  let low =
    List.map
      (fun (_, ks) ->
         let ks = List.map traits_of ks in
         (* Certain matching is an equivalence, so each class pairs off freely. *)
         let classes =
           group snd (List.filter (fun (_, tr) -> List.for_all Option.is_some tr) ks)
         in
         ( List.length (matched certain ks)
         , sum (List.map (fun (_, xs) -> List.length xs / 2) classes) ))
      (linked t ~on eligible)
  in
  let high =
    List.map
      (fun (_, ks) ->
         let ps = matched possible (List.map traits_of ks) in
         List.length ps, touched ps / 2)
      (linked t ~on possible_set)
  in
  let positive xs = List.length (List.filter (fun (n, _) -> n > 0) xs) in
  { issuers = { low = positive low; high = positive high + unlinked }
  ; pairs = { low = sum (List.map fst low); high = sum (List.map fst high) }
  ; disjoint = { low = sum (List.map snd low); high = sum (List.map snd high) }
  }
;;

let count t c convention ~on =
  let all, eligible, possible_set = sort_members t c convention ~on in
  let issuers ks = List.map fst (linked t ~on ks) in
  let unlinked =
    List.length
      (List.filter
         (fun k ->
            match issuer t k ~on with
            | Unknown _ -> true
            | Known _ -> false)
         possible_set)
  in
  let proven =
    List.filter_map
      (fun i ->
         match family t ~on i with
         | root, true -> Some root
         | _ -> None)
      (issuers eligible)
  in
  let allowed = List.map (fun i -> fst (family t ~on i)) (issuers possible_set) in
  let distinct xs = List.length (List.sort_uniq compare xs) in
  { on
  ; convention
  ; series = { low = List.length eligible; high = List.length possible_set }
  ; families = { low = distinct proven; high = distinct allowed + unlinked }
  ; filers =
      { low = distinct (issuers eligible)
      ; high = distinct (issuers possible_set) + unlinked
      }
  ; siblings =
      List.map
        (fun tier -> tier, siblings t c ~on ~unlinked eligible possible_set tier)
        [ Equal_rank; Comparable; Quiet ]
  ; excluded =
      tally
        (List.filter_map
           (function
             | _, Excluded r -> Some r
             | _ -> None)
           all)
  ; undecided =
      tally
        (List.concat_map
           (function
             | _, Undecided gaps -> gaps
             | _ -> [])
           all)
  ; unlinked
  }
;;

let pairs t c convention ~on tier =
  let _, eligible, _ = sort_members t c convention ~on in
  List.concat_map
    (fun (_, ks) ->
       List.map
         (fun ((a, _), (b, _)) -> a, b)
         (matched certain (List.map (fun (_, k) -> k, traits t c ~on tier k) ks)))
    (linked t ~on eligible)
;;

let worklist t c convention ~on =
  let all, _, _ = sort_members t c convention ~on in
  List.filter_map
    (function
      | k, Undecided gaps ->
        let issuer =
          match issuer t k ~on with
          | Known i -> Some i
          | Unknown _ -> None
        in
        Some (k, issuer, gaps)
      | _ -> None)
    all
;;

type verdict =
  | Below
  | Unresolved
  | At_or_above

let screen ~threshold r =
  if r.high < threshold
  then Below
  else if r.low >= threshold
  then At_or_above
  else Unresolved
;;

let verdict_name = function
  | Below -> "BELOW"
  | Unresolved -> "UNRESOLVED"
  | At_or_above -> "AT_OR_ABOVE"
;;

let convention_name = function
  | Any_par -> "any_par"
  | Par_25 -> "par_25"
;;

let tier_name = function
  | Equal_rank -> "equal_rank"
  | Comparable -> "comparable"
  | Quiet -> "quiet"
;;

let meaning ~source_complete = function
  | Below when source_complete ->
    "even the generous count is too small, if the sources do list every issuer"
  | Below -> "too few issuers in these files, which are not declared complete"
  | Unresolved -> "the unsettled fields decide it, so this neither passes nor fails"
  | At_or_above ->
    "enough issuers. This says nothing about pairs, costs or whether gaps close"
;;

let to_text ~threshold ~source_complete c =
  let r { low; high } =
    if low = high then string_of_int low else Printf.sprintf "%d to %d" low high
  in
  let v = screen ~threshold c.families in
  let line name n = Printf.sprintf "  %-34s %s" name n in
  String.concat
    "\n"
    ([ Printf.sprintf "%s %s" (show_day c.on) (convention_name c.convention)
     ; line "eligible series" (r c.series)
     ; line "issuer keys" (r c.filers)
     ; line "independent issuers" (r c.families)
     ; Printf.sprintf
         "  provisional screen at %d: %s (%s)"
         threshold
         (verdict_name v)
         (meaning ~source_complete v)
     ]
     @ List.map
         (fun (tier, s) ->
            Printf.sprintf
              "  %-10s siblings: %s issuers, %s pairs, %s without overlap"
              (tier_name tier)
              (r s.issuers)
              (r s.pairs)
              (r s.disjoint))
         c.siblings
     @ List.map
         (fun (x, n) -> line ("excluded, " ^ reason_name x) (string_of_int n))
         c.excluded
     @ List.map
         (fun ((f, g), n) ->
            line (Printf.sprintf "undecided, %s %s" f (gap_name g)) (string_of_int n))
         c.undecided
     @ [ line "series with no settled issuer" (string_of_int c.unlinked); "" ])
;;

let to_json ~threshold ~source_complete c =
  let r { low; high } = `Assoc [ "low", `Int low; "high", `Int high ] in
  `Assoc
    [ "date", `String (show_day c.on)
    ; "convention", `String (convention_name c.convention)
    ; "series", r c.series
    ; "filers", r c.filers
    ; "independent_issuers", r c.families
    ; "provisional_threshold", `Int threshold
    ; "source_declared_complete", `Bool source_complete
    ; "screen", `String (verdict_name (screen ~threshold c.families))
    ; ( "siblings"
      , `Assoc
          (List.map
             (fun (tier, s) ->
                ( tier_name tier
                , `Assoc
                    [ "issuers", r s.issuers
                    ; "pairs", r s.pairs
                    ; "disjoint_pairs", r s.disjoint
                    ] ))
             c.siblings) )
    ; "excluded", `Assoc (List.map (fun (x, n) -> reason_name x, `Int n) c.excluded)
    ; ( "undecided"
      , `Assoc (List.map (fun ((f, g), n) -> f ^ " " ^ gap_name g, `Int n) c.undecided) )
    ; "unlinked_series", `Int c.unlinked
    ]
;;
