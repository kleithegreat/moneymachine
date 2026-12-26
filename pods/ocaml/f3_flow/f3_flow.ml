(* See f3_flow.mli. Invariant: nothing fitted (lag, scale, coefficients) uses a
   row of the judged half. *)

type day = int

(* Civil date arithmetic on a March-based year. *)
let days_of_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = y / 400 in
  let yoe = y - (era * 400) in
  let doy = (((153 * (m + if m > 2 then -3 else 9)) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let civil_of_days z =
  let z = z + 719468 in
  let era = z / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  (yoe + (era * 400) + if m <= 2 then 1 else 0), m, doy - (((153 * mp) + 2) / 5) + 1
;;

let string_of_day z =
  let y, m, d = civil_of_days z in
  Printf.sprintf "%04d-%02d-%02d" y m d
;;

let day_of_string s =
  let bad = Error (Printf.sprintf "bad date %S" s) in
  let digits =
    String.length s = 10
    && s.[4] = '-'
    && s.[7] = '-'
    && String.for_all (fun c -> c = '-' || (c >= '0' && c <= '9')) s
  in
  if not digits
  then bad
  else (
    let part a n = int_of_string_opt (String.sub s a n) in
    match part 0 4, part 5 2, part 8 2 with
    | Some y, Some m, Some d when y >= 1970 && m >= 1 && m <= 12 && d >= 1 ->
      let z = days_of_civil y m d in
      if string_of_day z = s then Ok z else bad
    | _ -> bad)
;;

let window_from = days_of_civil 2026 11 1
let window_until = days_of_civil 2027 1 31

type row =
  { date : day
  ; ticker : string
  ; lev : float
  ; shares : float option
  ; known : day
  ; split : float
  ; distribution : float
  ; nav : float
  ; nav_base : float
  ; under_return : float
  ; volume : float
  ; signed : float
  }

let columns =
  [ "date"
  ; "ticker"
  ; "leverage"
  ; "shares_outstanding"
  ; "shares_published"
  ; "split"
  ; "distribution"
  ; "nav"
  ; "proxy_nav_base"
  ; "underlying_return"
  ; "volume"
  ; "signed_volume"
  ]
;;

let header = String.concat "\t" columns
let ( let* ) = Result.bind

let check_row r =
  let protected d = d >= window_from && d < window_until in
  if protected r.date || protected r.known
  then Error "a date inside the protected window"
  else if r.known < r.date
  then Error "a count published before its session"
  else if String.trim r.ticker = ""
  then Error "no ticker"
  else if
    not
      (List.for_all
         Float.is_finite
         [ r.lev; r.split; r.distribution; r.nav; r.nav_base; r.under_return; r.signed ]
       && Float.is_finite r.volume)
  then Error "a number that is not finite"
  else if r.lev = 0. || r.split <= 0. || r.nav <= 0. || r.nav_base <= 0. || r.volume < 0.
  then Error "a leverage, split, NAV or volume out of range"
  else if r.under_return <= -1. || r.distribution < 0.
  then Error "a return or distribution out of range"
  else if
    Option.fold ~none:false ~some:(fun s -> not (Float.is_finite s && s > 0.)) r.shares
  then Error "a share count out of range"
  else if Float.abs r.signed > r.volume *. (1. +. 1e-9)
  then Error "signed volume above volume"
  else Ok r
;;

let parse_row line =
  let number name s =
    (* [float_of_string] also takes hex, underscores and "nan". *)
    let plain =
      String.for_all (fun c -> (c >= '0' && c <= '9') || String.contains "+-.eE" c) s
    in
    match if plain then float_of_string_opt s else None with
    | Some v -> Ok v
    | None -> Error (Printf.sprintf "bad %s %S" name s)
  in
  match String.split_on_char '\t' line with
  | [ date; ticker; lev; shares; known; split; dist; nav; base; r; volume; signed ] ->
    let* date = day_of_string date in
    let* lev = number "leverage" lev in
    let* shares =
      if shares = ""
      then Ok None
      else Result.map Option.some (number "shares_outstanding" shares)
    in
    let* known = day_of_string known in
    let* split = number "split" split in
    let* distribution = number "distribution" dist in
    let* nav = number "nav" nav in
    let* nav_base = number "proxy_nav_base" base in
    let* under_return = number "underlying_return" r in
    let* volume = number "volume" volume in
    let* signed = number "signed_volume" signed in
    check_row
      { date
      ; ticker
      ; lev
      ; shares
      ; known
      ; split
      ; distribution
      ; nav
      ; nav_base
      ; under_return
      ; volume
      ; signed
      }
  | fields -> Error (Printf.sprintf "%d fields, not 12" (List.length fields))
;;

let read text =
  match String.split_on_char '\n' text with
  | first :: rest when first = header ->
    let rec go n acc = function
      | [] | [ "" ] -> Ok (List.rev acc)
      | line :: tl ->
        (match parse_row line with
         | Ok r -> go (n + 1) (r :: acc) tl
         | Error m -> Error (Printf.sprintf "line %d: %s" n m))
    in
    go 2 [] rest
  | _ -> Error "line 1: not the expected header"
;;

let to_text rows =
  let g = Printf.sprintf "%.17g" in
  let line r =
    String.concat
      "\t"
      [ string_of_day r.date
      ; r.ticker
      ; g r.lev
      ; Option.fold ~none:"" ~some:g r.shares
      ; string_of_day r.known
      ; g r.split
      ; g r.distribution
      ; g r.nav
      ; g r.nav_base
      ; g r.under_return
      ; g r.volume
      ; g r.signed
      ]
  in
  String.concat "\n" (header :: List.map line rows) ^ "\n"
;;

(* {2 Fund-days} *)

type fault =
  | Split_mismatch of string
  | Base_mismatch of string
  | Repeated_nav of string
  | Changed_leverage of string

let fault_name = function
  | Split_mismatch s -> "split_mismatch " ^ s
  | Base_mismatch s -> "base_mismatch " ^ s
  | Repeated_nav s -> "repeated_nav " ^ s
  | Changed_leverage s -> "changed_leverage " ^ s
;;

type point =
  { at : int (* session index *)
  ; day : day
  ; fund : string
  ; c : float
  ; x : float
  ; own : float (* L r *)
  ; reset : float (* L (L - 1) r *)
  }

(* The last published version of each count, in date order. *)
let last_versions rows =
  let t = Hashtbl.create 1024 in
  let replaced = ref 0 in
  let conflict = ref None in
  List.iter
    (fun r ->
       let key = r.ticker, r.date in
       match Hashtbl.find_opt t key with
       | None -> Hashtbl.replace t key r
       | Some o when o.known = r.known ->
         conflict := Some (Printf.sprintf "%s %s twice" r.ticker (string_of_day r.date))
       | Some o ->
         incr replaced;
         if r.known > o.known then Hashtbl.replace t key r)
    rows;
  match !conflict with
  | Some m -> Error m
  | None -> Ok (t, !replaced)
;;

let faults_of p r =
  let where = r.ticker ^ " " ^ string_of_day r.date in
  let base = (p.nav /. r.split) -. r.distribution in
  let moved = r.nav /. (base *. (1. +. (r.lev *. r.under_return))) in
  let add b f acc = if b then f where :: acc else acc in
  []
  |> add (not (moved > 0.8 && moved < 1.25)) (fun s -> Split_mismatch s)
  |> add (Float.abs ((r.nav_base /. base) -. 1.) > 1e-4) (fun s -> Base_mismatch s)
  |> add
       (r.split = 1. && r.nav = p.nav && Float.abs r.under_return > 0.005)
       (fun s -> Repeated_nav s)
  |> add (r.lev <> p.lev) (fun s -> Changed_leverage s)
;;

(* {2 Small statistics} *)

let sum = Array.fold_left ( +. ) 0.
let mean a = sum a /. float_of_int (Array.length a)

let median a =
  let n = Array.length a in
  if n = 0
  then nan
  else (
    let b = Array.copy a in
    Array.sort compare b;
    (b.((n - 1) / 2) +. b.(n / 2)) /. 2.)
;;

let correlation a b =
  let ma = mean a
  and mb = mean b in
  let s f = sum (Array.mapi f a) in
  let ab = s (fun i v -> (v -. ma) *. (b.(i) -. mb))
  and aa = s (fun _ v -> (v -. ma) ** 2.)
  and bb = sum (Array.map (fun v -> (v -. mb) ** 2.) b) in
  if aa = 0. || bb = 0. then 0. else ab /. sqrt (aa *. bb)
;;

(* 95% quantile of Student's t, Cornish-Fisher to third order: within 0.2% from
   4 degrees of freedom. *)
let t95 dof =
  let z = 1.6448536269514722 in
  let n = float_of_int dof in
  let z3 = z ** 3.
  and z5 = z ** 5.
  and z7 = z ** 7. in
  z
  +. ((z3 +. z) /. (4. *. n))
  +. (((5. *. z5) +. (16. *. z3) +. (3. *. z)) /. (96. *. n *. n))
  +. (((3. *. z7) +. (19. *. z5) +. (17. *. z3) -. (15. *. z)) /. (384. *. (n ** 3.)))
;;

(* 1970-01-01 was a Thursday, so weeks start on Monday. *)
let week d = (d + 3) / 7

type bound =
  { estimate : float
  ; lower : float
  ; upper : float
  }

(* [influence] holds each row's first-order effect on the estimate. *)
let clustered estimate points influence =
  let t = Hashtbl.create 64 in
  Array.iteri
    (fun i p ->
       let w = week p.day in
       Hashtbl.replace
         t
         w
         (influence.(i) +. Option.value (Hashtbl.find_opt t w) ~default:0.))
    points;
  let g = Hashtbl.length t in
  if g < 2
  then { estimate; lower = neg_infinity; upper = infinity }
  else (
    let v = Hashtbl.fold (fun _ s a -> a +. (s *. s)) t 0. in
    let half = t95 (g - 1) *. sqrt (v *. float_of_int g /. float_of_int (g - 1)) in
    { estimate; lower = estimate -. half; upper = estimate +. half })
;;

(* 1 - sum loss / sum base, by linearization. *)
let share_removed points ~base ~loss =
  let total = sum base in
  if total <= 0.
  then { estimate = 0.; lower = neg_infinity; upper = infinity }
  else (
    let theta = 1. -. (sum loss /. total) in
    clustered
      theta
      points
      (Array.mapi (fun i b -> (((1. -. theta) *. b) -. loss.(i)) /. total) base))
;;

(* Least squares by normal equations with partial pivoting. A column that adds
   nothing gets coefficient 0. *)
let fit columns y =
  let k = Array.length columns in
  let dot a b = sum (Array.mapi (fun i v -> v *. b.(i)) a) in
  let size = Array.map (fun c -> sqrt (dot c c)) columns in
  let unit =
    Array.mapi
      (fun j c -> if size.(j) = 0. then c else Array.map (fun v -> v /. size.(j)) c)
      columns
  in
  let m =
    Array.init k (fun i ->
      Array.init (k + 1) (fun j ->
        if j = k then dot unit.(i) y else dot unit.(i) unit.(j)))
  in
  let used = Array.make k false in
  let pivot = Array.make k (-1) in
  for col = 0 to k - 1 do
    let best = ref (-1) in
    for i = 0 to k - 1 do
      if (not used.(i)) && (!best < 0 || Float.abs m.(i).(col) > Float.abs m.(!best).(col))
      then best := i
    done;
    if !best >= 0 && Float.abs m.(!best).(col) > 1e-9
    then (
      let p = m.(!best) in
      used.(!best) <- true;
      pivot.(col) <- !best;
      let d = p.(col) in
      Array.iteri (fun j v -> p.(j) <- v /. d) p;
      Array.iteri
        (fun i r ->
           if i <> !best
           then (
             let f = r.(col) in
             Array.iteri (fun j v -> r.(j) <- v -. (f *. p.(j))) r))
        m)
  done;
  Array.init k (fun j ->
    if pivot.(j) < 0 || size.(j) = 0. then 0. else m.(pivot.(j)).(k) /. size.(j))
;;

let predict columns coef i =
  let s = ref 0. in
  Array.iteri (fun j c -> s := !s +. (coef.(j) *. c.(i))) columns;
  !s
;;

(* {2 The comparison} *)

type limits =
  { min_weeks : int
  ; min_each : int
  ; min_gain : float
  }

let provisional = { min_weeks = 10; min_each = 20; min_gain = 0.10 }

type measures =
  { rows : int
  ; weeks : int
  ; lag : int
  ; creations : int
  ; redemptions : int
  ; unchanged : int
  ; sign : bound option
  ; size_ratio : float
  ; scale : float
  ; skill : bound
  ; gain : bound
  ; within_none : float
  ; within_proxy : float
  ; later : float list
  }

type registered =
  | Worse_than_no_flow
  | Better_than_no_flow
  | Size_not_shown

type information =
  | None_worth_using
  | Some_information
  | Information_not_shown

type outcome =
  | Held of fault list
  | Too_little of measures
  | Judged of measures * registered * information

type report =
  { funds : int
  ; sessions : int
  ; gaps : int
  ; revisions : int
  ; median_delay : int
  ; outcome : outcome
  }

let within = 0.01 (* the registered flow box, F3_reset.shock_fraction *)

(* A proxy day matched with the count change [lag] sessions later. *)
type pair =
  { p : point (* the proxy's session *)
  ; target : float
  ; before : float (* the change one session before the target *)
  }

let pairs_at index points lag =
  let change fund at =
    Option.map (fun (q : point) -> q.c) (Hashtbl.find_opt index (fund, at))
  in
  Array.of_list
    (List.filter_map
       (fun p ->
          match change p.fund (p.at + lag), change p.fund (p.at + lag - 1) with
          | Some target, Some before -> Some { p; target; before }
          | _ -> None)
       points)
;;

let balanced_sign points c x =
  let of_side s = Array.map (fun v -> s *. v > 0.) c in
  let side s =
    let mine = of_side s in
    let n = Array.fold_left (fun n b -> if b then n + 1 else n) 0 mine in
    let right = Array.mapi (fun i b -> b && s *. x.(i) > 0.) mine in
    let k = Array.fold_left (fun n b -> if b then n + 1 else n) 0 right in
    let rate = float_of_int k /. float_of_int (max n 1) in
    let shift =
      Array.mapi
        (fun i b ->
           if b
           then ((if right.(i) then 1. else 0.) -. rate) /. float_of_int (max n 1)
           else 0.)
        mine
    in
    n, rate, shift
  in
  let up, a, ea = side 1.
  and down, b, eb = side (-1.) in
  if up = 0 || down = 0
  then None
  else
    Some
      (clustered ((a +. b) /. 2.) points (Array.mapi (fun i v -> (v +. eb.(i)) /. 2.) ea))
;;

let measure index points sessions =
  let half = sessions / 2 in
  let choose lag =
    (* Both ends of a fitted pair lie in the first half. *)
    Array.of_list
      (List.filter
         (fun q -> q.p.at + lag < half)
         (Array.to_list (pairs_at index points lag)))
  in
  let x_of = Array.map (fun q -> q.p.x)
  and c_of = Array.map (fun q -> q.target) in
  let strength lag =
    let q = choose lag in
    if Array.length q < 10 then 0. else Float.abs (correlation (x_of q) (c_of q))
  in
  let lag = if strength 1 > strength 0 then 1 else 0 in
  let first = choose lag in
  let second =
    Array.of_list
      (List.filter (fun q -> q.p.at >= half) (Array.to_list (pairs_at index points lag)))
  in
  let columns with_proxy qs =
    let f g = Array.map g qs in
    Array.append
      [| f (fun _ -> 1.)
       ; f (fun q -> q.p.reset)
       ; f (fun q -> q.p.own)
       ; f (fun q -> q.before)
      |]
      (if with_proxy then [| x_of qs |] else [||])
  in
  let model with_proxy =
    let coef = fit (columns with_proxy first) (c_of first) in
    let cols = columns with_proxy second in
    Array.mapi (fun i q -> (q.target -. predict cols coef i) ** 2.) second
  in
  let c = c_of second
  and x = x_of second
  and days = Array.map (fun q -> q.p) second in
  let square = Array.map (fun v -> v *. v) in
  let count f = Array.fold_left (fun n v -> if f v then n + 1 else n) 0 c in
  let n = Array.length c in
  let share f =
    let k = ref 0 in
    for i = 0 to n - 1 do
      if f i then incr k
    done;
    float_of_int !k /. float_of_int (max n 1)
  in
  let absolute a = Array.map Float.abs a in
  let moved =
    Array.of_list (List.filter (fun v -> v > 0.) (Array.to_list (absolute c)))
  in
  { rows = n
  ; weeks =
      List.length
        (List.sort_uniq compare (List.map (fun p -> week p.day) (Array.to_list days)))
  ; lag
  ; creations = count (fun v -> v > 0.)
  ; redemptions = count (fun v -> v < 0.)
  ; unchanged = count (fun v -> v = 0.)
  ; sign = balanced_sign days c x
  ; size_ratio = median (absolute x) /. median moved
  ; scale = (fit [| x_of first |] (c_of first)).(0)
  ; skill =
      share_removed
        days
        ~base:(square c)
        ~loss:(Array.mapi (fun i v -> (v -. x.(i)) ** 2.) c)
  ; gain = share_removed days ~base:(model false) ~loss:(model true)
  ; within_none = share (fun i -> Float.abs c.(i) <= within)
  ; within_proxy = share (fun i -> Float.abs (c.(i) -. x.(i)) <= within)
  ; later =
      List.init 6 (fun lag ->
        let q = pairs_at index points lag in
        if Array.length q < 10 then 0. else correlation (x_of q) (c_of q))
  }
;;

let judge limits m =
  let enough =
    m.weeks >= limits.min_weeks
    && m.creations >= limits.min_each
    && m.redemptions >= limits.min_each
  in
  match m.sign with
  | Some sign when enough ->
    let registered =
      if m.skill.upper < 0.
      then Worse_than_no_flow
      else if m.skill.lower > 0. && sign.lower > 0.5
      then Better_than_no_flow
      else Size_not_shown
    and information =
      if m.gain.lower > 0.
      then Some_information
      else if m.gain.upper < limits.min_gain
      then None_worth_using
      else Information_not_shown
    in
    Judged (m, registered, information)
  | _ -> Too_little m
;;

let compare_rows ?(checks = true) limits rows =
  let* () =
    List.fold_left
      (fun acc r ->
         let* () = acc in
         Result.map ignore (check_row r))
      (Ok ())
      rows
  in
  let* table, revisions = last_versions rows in
  let all = Hashtbl.fold (fun _ r acc -> r :: acc) table [] in
  let all = List.sort (fun a b -> compare (a.date, a.ticker) (b.date, b.ticker)) all in
  let dates = Array.of_list (List.sort_uniq compare (List.map (fun r -> r.date) all)) in
  let funds = List.sort_uniq compare (List.map (fun r -> r.ticker) all) in
  if Array.length dates < 4
  then Error "fewer than four sessions"
  else (
    let gaps = ref 0
    and faults = ref []
    and points = ref [] in
    List.iter
      (fun fund ->
         Array.iteri
           (fun i d ->
              if i > 0
              then (
                match
                  ( Hashtbl.find_opt table (fund, dates.(i - 1))
                  , Hashtbl.find_opt table (fund, d) )
                with
                | Some p, Some r ->
                  if checks then faults := faults_of p r @ !faults;
                  (match p.shares, r.shares with
                   | Some s0, Some s1 ->
                     let before = s0 *. r.split in
                     points
                     := { at = i
                        ; day = d
                        ; fund
                        ; c = (s1 -. before) /. before
                        ; x = r.signed /. before
                        ; own = r.lev *. r.under_return
                        ; reset = r.lev *. (r.lev -. 1.) *. r.under_return
                        }
                        :: !points
                   | _ -> incr gaps)
                | _ -> incr gaps))
           dates)
      funds;
    let points = List.rev !points in
    let index = Hashtbl.create 4096 in
    List.iter (fun p -> Hashtbl.replace index (p.fund, p.at) p) points;
    let outcome =
      match List.sort (fun a b -> compare (fault_name a) (fault_name b)) !faults with
      | [] -> judge limits (measure index points (Array.length dates))
      | fs -> Held fs
    in
    Ok
      { funds = List.length funds
      ; sessions = Array.length dates
      ; gaps = !gaps
      ; revisions
      ; median_delay =
          int_of_float
            (median
               (Array.of_list
                  (List.filter_map
                     (fun r ->
                        Option.map (fun _ -> float_of_int (r.known - r.date)) r.shares)
                     all)))
      ; outcome
      })
;;

(* {2 Reports} *)

let registered_name = function
  | Worse_than_no_flow -> "worse than assuming no flow"
  | Better_than_no_flow -> "better than assuming no flow"
  | Size_not_shown -> "not shown"
;;

let information_name = function
  | None_worth_using -> "no information worth using"
  | Some_information -> "some information"
  | Information_not_shown -> "not shown"
;;

let scope =
  "Daily totals only. This is not a result about 15:25 to 15:45: the late proxy can be \
   accurate when the daily one is rejected, and wrong when it survives."
;;

let outcome_name = function
  | Held _ -> "HOLD: the file has faults"
  | Too_little _ -> "INCONCLUSIVE: too few flows"
  | Judged (_, Worse_than_no_flow, None_worth_using) -> "REJECT the daily proxy"
  | Judged (_, Worse_than_no_flow, _) -> "REJECT the daily proxy at face value"
  | Judged (_, Better_than_no_flow, Some_information) -> "SURVIVES the daily test"
  | Judged _ -> "INCONCLUSIVE"
;;

let bound_json b =
  let f v = if Float.is_finite v then `Float v else `Null in
  `Assoc [ "estimate", f b.estimate; "lower", f b.lower; "upper", f b.upper ]
;;

let measures_json m =
  let f v = if Float.is_finite v then `Float v else `Null in
  `Assoc
    [ "judged_fund_days", `Int m.rows
    ; "judged_weeks", `Int m.weeks
    ; "lag", `Int m.lag
    ; "creation_days", `Int m.creations
    ; "redemption_days", `Int m.redemptions
    ; "unchanged_days", `Int m.unchanged
    ; "balanced_sign_accuracy", Option.fold ~none:`Null ~some:bound_json m.sign
    ; "size_ratio", f m.size_ratio
    ; "scale", f m.scale
    ; "skill_at_face_value", bound_json m.skill
    ; "gain_over_baseline", bound_json m.gain
    ; "within_1pct_no_flow", f m.within_none
    ; "within_1pct_proxy", f m.within_proxy
    ; "correlation_by_lag", `List (List.map f m.later)
    ]
;;

let to_json limits r =
  let detail =
    match r.outcome with
    | Held fs -> [ "faults", `List (List.map (fun f -> `String (fault_name f)) fs) ]
    | Too_little m -> [ "measures", measures_json m ]
    | Judged (m, a, b) ->
      [ "measures", measures_json m
      ; "face_value", `String (registered_name a)
      ; "information", `String (information_name b)
      ]
  in
  `Assoc
    ([ "schema", `String "mm-f3-flow/2"
     ; ( "provisional_limits"
       , `Assoc
           [ "min_weeks", `Int limits.min_weeks
           ; "min_each", `Int limits.min_each
           ; "min_gain", `Float limits.min_gain
           ] )
     ; "funds", `Int r.funds
     ; "sessions", `Int r.sessions
     ; "gaps", `Int r.gaps
     ; "revisions", `Int r.revisions
     ; "median_publication_delay_days", `Int r.median_delay
     ; "outcome", `String (outcome_name r.outcome)
     ; "scope", `String scope
     ]
     @ detail)
;;

let render limits r =
  let pct v = Printf.sprintf "%.1f%%" (100. *. v) in
  let bound b =
    Printf.sprintf "%s [%s, %s]" (pct b.estimate) (pct b.lower) (pct b.upper)
  in
  let lines m =
    [ Printf.sprintf
        "judged: %d fund-days, %d weeks; %d creations, %d redemptions, %d unchanged"
        m.rows
        m.weeks
        m.creations
        m.redemptions
        m.unchanged
    ; Printf.sprintf "count dated %d session(s) after the trading" m.lag
    ; "balanced sign accuracy: " ^ Option.fold ~none:"n/a" ~some:bound m.sign
    ; Printf.sprintf
        "size: proxy %.1f times the median flow; %.3f shares created per signed share"
        m.size_ratio
        m.scale
    ; "squared error removed at face value: " ^ bound m.skill
    ; "squared error removed beyond the baseline: " ^ bound m.gain
    ; Printf.sprintf
        "within 1%% of the true flow: %s assuming none, %s with the proxy"
        (pct m.within_none)
        (pct m.within_proxy)
    ; "correlation with changes 0 to 5 sessions later: "
      ^ String.concat " " (List.map (Printf.sprintf "%.2f") m.later)
    ]
  in
  [ outcome_name r.outcome
  ; scope
  ; Printf.sprintf
      "%d funds, %d sessions, %d gaps, %d revised counts, published %d day(s) later"
      r.funds
      r.sessions
      r.gaps
      r.revisions
      r.median_delay
  ]
  @ (match r.outcome with
     | Held fs ->
       List.map fault_name (List.filteri (fun i _ -> i < 10) fs)
       @
       if List.length fs > 10 then [ Printf.sprintf "%d faults" (List.length fs) ] else []
     | Too_little m -> lines m
     | Judged (m, a, b) ->
       lines m
       @ [ "at face value: " ^ registered_name a; "information: " ^ information_name b ])
  @ [ Printf.sprintf
        "provisional limits: %d weeks, %d days each way, %s gain"
        limits.min_weeks
        limits.min_each
        (pct limits.min_gain)
    ]
;;
