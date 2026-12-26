module F = Input.Flag

type status =
  | Eligible
  | No_prior
  | Prior_not_earlier
  | Current_rows
  | Prior_rows
  | Few_continuing

let statuses =
  [ Eligible, "eligible"
  ; No_prior, "no_prior"
  ; Prior_not_earlier, "prior_not_earlier"
  ; Current_rows, "current_rows_out_of_range"
  ; Prior_rows, "prior_rows_out_of_range"
  ; Few_continuing, "few_continuing"
  ]
;;

let status_name s = List.assoc s statuses

type position =
  { cusip : int
  ; shares : int
  ; com : bool
  }

type median =
  { low : Exact.ratio
  ; high : Exact.ratio
  }

let median_float m = (Exact.to_float m.low +. Exact.to_float m.high) /. 2.

type manager =
  { cik : string
  ; current : Input.filing
  ; before : Input.filing option
  ; status : status
  ; current_rows : int
  ; prior_rows : int
  ; now : position array
  ; earlier : position array
  ; continuing : int
  ; entries : int
  ; exits : int
  ; median : median option
  ; now_any : int array
  ; earlier_any : int array
  }

type kind =
  | Continuing
  | Entry
  | Exit

type vote =
  { cusip : int
  ; date : Day.t
  ; accession : string
  ; cik : string
  ; kind : kind
  ; adjusted : int
  ; raw : int
  }

type step =
  { cusip : int
  ; date : Day.t
  ; adjusted : int
  ; raw : int
  }

type event =
  { at : step
  ; day : int
  ; imbalance : int
  }

type prepared =
  { input : Input.t
  ; options : Recipe.t
  ; canonical : int array
  ; managers : manager list
  ; exclusions : (string * int) list
  }

type result =
  { prepared : prepared
  ; convention : Recipe.convention
  ; votes : vote array
  ; breadth : step list
  ; events : event list
  }

type totals =
  { events : int
  ; decided : int
  ; adjusted_correct : int
  ; raw_correct : int
  ; raw_ties : int
  }

(* --- Originals ----------------------------------------------------------------------------------------- *)

let by_filing (a : Input.filing) (b : Input.filing) =
  compare (a.filed, a.accession) (b.filed, b.accession)
;;

let originals (input : Input.t) o =
  let is k v = Recipe.is k v o in
  let first, last = Day.archive_window ~prior:input.prior ~period:input.period in
  let says_amendment (f : Input.filing) =
    match String.uppercase_ascii f.cover_amendment with
    | "Y" | "TRUE" | "1" -> true
    | _ -> false
  in
  let reports_holdings (f : Input.filing) =
    match String.uppercase_ascii f.cover_report with
    | "13F HOLDINGS REPORT" | "13F COMBINATION REPORT" -> true
    | _ -> false
  in
  let admitted (f : Input.filing) =
    (if is "original_form" "cover_flag"
     then not (says_amendment f)
     else
       f.form = "13F-HR"
       && (is "original_form" "submission_type"
           || ((not (says_amendment f))
               && (is "original_form" "and_cover" || reports_holdings f))))
    && ((not (is "archives" "window_pair")) || (f.filed >= first && f.filed <= last))
    && ((not (is "early_filing" "reselected")) || f.filed > f.period)
  in
  let better a b =
    if is "original_pick" "latest" then by_filing a b > 0 else by_filing a b < 0
  in
  let table = Hashtbl.create 32768 in
  List.iter
    (fun (f : Input.filing) ->
       if admitted f
       then (
         let key = f.cik, f.period in
         match Hashtbl.find_opt table key with
         | Some g when not (better f g) -> ()
         | _ -> Hashtbl.replace table key f))
    input.filings;
  table
;;

(* --- Holdings ------------------------------------------------------------------------------------------ *)

let canonical_cusips (names : Input.names) (rows : Input.rows) o =
  let normal =
    if Recipe.is "cusip" "as_written" o
    then Fun.id
    else (
      let pad = Recipe.is "cusip" "upper_pad9" o in
      fun s ->
        let n = String.length s in
        String.uppercase_ascii
          (if pad && n > 0 && n < 9 then String.make (9 - n) '0' ^ s else s))
  in
  let top = ref 0 in
  for r = 0 to rows.used - 1 do
    top := max !top rows.cusips.{r}
  done;
  Array.init (!top + 1) (fun i ->
    if rows.used = 0 then i else Input.intern names (normal (Input.name names i)))
;;

let reasons =
  [| "unreadable"
   ; "shares_not_positive"
   ; "not_shares"
   ; "option"
   ; "not_sole"
   ; "other_manager"
   ; "no_usable_cusip"
   ; "title"
  |]
;;

(* The first test a row fails, in the order the record lists them, or -1. *)
let failure o ~com =
  let need bit reason = bit, reason in
  let tests =
    [ need F.readable 0
    ; need F.positive 1
    ; need (if Recipe.is "words" "exact" o then F.sh else F.sh_fold) 2
    ; need F.no_option 3
    ; need (if Recipe.is "words" "exact" o then F.sole else F.sole_fold) 4
    ; need
        (if Recipe.is "other_manager" "blank" o
         then F.no_other
         else F.no_other lor F.zero_other)
        5
    ; need (if Recipe.is "cusip" "well_formed" o then F.well_formed else F.cusip) 6
    ]
    @
    if com
    then [ need (if Recipe.is "title" "exact" o then F.com else F.com_fold) 7 ]
    else []
  in
  fun flags ->
    let rec go = function
      | [] -> -1
      | (bits, reason) :: rest -> if flags land bits = 0 then reason else go rest
    in
    go tests
;;

type report =
  { count : int
  ; positions : position array
  ; any : int array
  }

let empty_report = { count = 0; positions = [||]; any = [||] }

let read_report (input : Input.t) o canonical ~com ~limit counts (f : Input.filing) =
  let rows = input.rows in
  let first, stop =
    Option.value (Hashtbl.find_opt input.spans f.accession) ~default:(0, 0)
  in
  let once = Recipe.is "repeated_rows" "once" o in
  let by_cusip = Recipe.is "count_unit" "cusips" o in
  let com_bit = if Recipe.is "title" "exact" o then F.com else F.com_fold in
  let fails = failure o ~com in
  let count_zero = Recipe.is "zero_rows" "counted" o in
  let seen = Hashtbl.create 16 in
  let count = ref 0
  and taken = ref [] in
  for r = first to stop - 1 do
    match fails rows.flags.{r} with
    | -1 ->
      let key = rows.cusips.{r}, rows.titles.{r}, rows.shares.{r} in
      if not (once && Hashtbl.mem seen key)
      then (
        if once then Hashtbl.replace seen key ();
        incr count;
        (* a report over the row limit is refused whatever it holds, so its positions are not kept *)
        if by_cusip || !count <= limit
        then
          taken
          := { cusip = canonical.(rows.cusips.{r})
             ; shares = rows.shares.{r}
             ; com = rows.flags.{r} land com_bit <> 0
             }
             :: !taken)
    | reason ->
      counts.(reason) <- counts.(reason) + 1;
      if count_zero && reason = 1 && fails (rows.flags.{r} lor F.positive) = -1
      then incr count
  done;
  let sorted =
    List.sort (fun (a : position) (b : position) -> Int.compare a.cusip b.cusip) !taken
  in
  let merged =
    List.fold_left
      (fun acc (p : position) ->
         match acc with
         | (q : position) :: rest when q.cusip = p.cusip ->
           if q.shares > max_int - p.shares
           then
             raise
               (Input.Refused "the shares of one security add up to too large a number");
           { q with shares = q.shares + p.shares; com = q.com || p.com } :: rest
         | _ -> p :: acc)
      []
      sorted
  in
  let any =
    if Recipe.is "presence" "any_row" o
    then
      Array.of_list
        (List.sort_uniq
           Int.compare
           (List.filter_map
              (fun r ->
                 if rows.flags.{r} land F.cusip <> 0
                 then Some canonical.(rows.cusips.{r})
                 else None)
              (List.init (stop - first) (fun i -> first + i))))
    else [||]
  in
  { count = (if by_cusip then List.length merged else !count)
  ; positions = Array.of_list (List.rev merged)
  ; any
  }
;;

(* --- Managers ------------------------------------------------------------------------------------------ *)

let mem_sorted (a : int array) x =
  let rec go lo hi =
    lo < hi
    &&
    let mid = (lo + hi) / 2 in
    if a.(mid) = x then true else if a.(mid) < x then go (mid + 1) hi else go lo mid
  in
  go 0 (Array.length a)
;;

(* Walks both reports in CUSIP order. *)
let join ~(now : position array) ~(earlier : position array) ~now_any ~earlier_any f =
  let n = Array.length now
  and m = Array.length earlier in
  let rec go i j =
    if i < n || j < m
    then
      if j = m || (i < n && now.(i).cusip < earlier.(j).cusip)
      then (
        if not (mem_sorted earlier_any now.(i).cusip) then f Entry (Some now.(i)) None;
        go (i + 1) j)
      else if i = n || earlier.(j).cusip < now.(i).cusip
      then (
        if not (mem_sorted now_any earlier.(j).cusip) then f Exit None (Some earlier.(j));
        go i (j + 1))
      else (
        f Continuing (Some now.(i)) (Some earlier.(j));
        go (i + 1) (j + 1))
  in
  go 0 0
;;

let median_of o ratios =
  let a = Array.of_list ratios in
  Array.sort Exact.compare_ratio a;
  let n = Array.length a in
  let low = a.((n - 1) / 2)
  and high = a.(n / 2) in
  if Recipe.is "median" "lower" o
  then { low; high = low }
  else if Recipe.is "median" "upper" o
  then { low = high; high }
  else { low; high }
;;

let manager input o canonical ~com table counts (current : Input.filing) =
  let before = Hashtbl.find_opt table (current.cik, input.Input.prior) in
  let read ~limit side f : report =
    read_report input o canonical ~com ~limit counts.(side) f
  in
  let now = read ~limit:300 0 current in
  let earlier = Option.fold ~none:empty_report ~some:(read ~limit:1000 1) before in
  let ordered =
    match before with
    | None -> false
    | Some p ->
      if Recipe.is "prior_order" "any" o
      then true
      else if Recipe.is "prior_order" "day_then_accession" o
      then by_filing p current < 0
      else p.filed < current.filed
  in
  let base =
    { cik = current.cik
    ; current
    ; before
    ; status = Eligible
    ; current_rows = now.count
    ; prior_rows = earlier.count
    ; now = [||]
    ; earlier = [||]
    ; continuing = 0
    ; entries = 0
    ; exits = 0
    ; median = None
    ; now_any = [||]
    ; earlier_any = [||]
    }
  in
  if before = None
  then { base with status = No_prior }
  else if not ordered
  then { base with status = Prior_not_earlier }
  else if now.count < 20 || now.count > 300
  then { base with status = Current_rows }
  else if earlier.count < 1 || earlier.count > 1000
  then { base with status = Prior_rows }
  else (
    let entries = ref 0
    and exits = ref 0
    and ratios = ref [] in
    join
      ~now:now.positions
      ~earlier:earlier.positions
      ~now_any:now.any
      ~earlier_any:earlier.any
      (fun kind a b ->
         match kind, a, b with
         | Continuing, Some a, Some b ->
           ratios := { Exact.num = a.shares; den = b.shares } :: !ratios
         | Entry, _, _ -> incr entries
         | _ -> incr exits);
    let continuing = List.length !ratios in
    { base with
      status = (if continuing >= 15 then Eligible else Few_continuing)
    ; now = now.positions
    ; earlier = earlier.positions
    ; now_any = now.any
    ; earlier_any = earlier.any
    ; continuing
    ; entries = !entries
    ; exits = !exits
    ; median = (if continuing >= 15 then Some (median_of o !ratios) else None)
    })
;;

let com_in_rows o (c : Recipe.convention) = c.com_only && Recipe.is "title_step" "rows" o

let prepare (input : Input.t) o ~com =
  let canonical = canonical_cusips input.cusip_names input.rows o in
  let table = originals input o in
  let currents =
    Hashtbl.fold
      (fun (_, period) f acc -> if period = input.period then f :: acc else acc)
      table
      []
    |> List.sort (fun (a : Input.filing) (b : Input.filing) -> compare a.cik b.cik)
  in
  let counts = Array.init 2 (fun _ -> Array.make (Array.length reasons) 0) in
  let managers = List.map (manager input o canonical ~com table counts) currents in
  let exclusions =
    List.concat
      (List.mapi
         (fun side label ->
            Array.to_list
              (Array.mapi (fun i r -> label ^ "." ^ r, counts.(side).(i)) reasons))
         [ "rows.current"; "rows.prior" ])
  in
  { input; options = o; canonical; managers; exclusions }
;;

(* --- Votes --------------------------------------------------------------------------------------------- *)

let direction o ~scale median (now : position) (earlier : position) =
  let inclusive = Recipe.is "cuts" "inclusive" o in
  let sign above below =
    (* [above] and [below] order the change against its two cuts *)
    if above > 0 || (inclusive && above = 0)
    then 1
    else if below < 0 || (inclusive && below = 0)
    then -1
    else 0
  in
  let r = { Exact.num = now.shares; den = earlier.shares } in
  if Recipe.is "arithmetic" "exact" o
  then (
    let against tenths = Exact.compare_scaled_mean r ~tenths (median.low, median.high) in
    sign (against 11) (against 9))
  else (
    let m = median_float median
    and x = Exact.to_float r in
    if Recipe.is "arithmetic" "float_product" o
    then sign (Float.compare x (1.1 *. m)) (Float.compare x (0.9 *. m))
    else if Recipe.is "arithmetic" "float_quotient" o
    then sign (Float.compare (x /. m) 1.1) (Float.compare (x /. m) 0.9)
    else (
      let shares = float_of_int now.shares /. scale
      and base = float_of_int earlier.shares /. scale in
      sign
        (Float.compare shares (1.1 *. m *. base))
        (Float.compare shares (0.9 *. m *. base))))
;;

let day_number p date =
  let n = date - p.input.Input.period in
  if Recipe.is "day_one" "second_day_after" p.options then n - 1 else n
;;

let last_day = 49

let votes p (c : Recipe.convention) =
  let o = p.options in
  let vote_com = c.com_only && not (com_in_rows o c) in
  let one = { Exact.num = 1; den = 1 } in
  let flat = { low = one; high = one }
  and scale = float_of_int p.input.scale in
  let carried = Recipe.is "early_filing" "carried" o in
  let out = ref [] in
  List.iter
    (fun m ->
       let day = day_number p m.current.filed in
       match m.median with
       | Some median when m.status = Eligible && day <= last_day && (day >= 1 || carried)
         ->
         join
           ~now:m.now
           ~earlier:m.earlier
           ~now_any:m.now_any
           ~earlier_any:m.earlier_any
           (fun kind now earlier ->
              let held =
                match now, earlier with
                | Some x, _ | None, Some x -> x
                | None, None -> assert false
              in
              let adjusted, raw =
                match kind, now, earlier with
                | Continuing, Some a, Some b ->
                  direction o ~scale median a b, direction o ~scale flat a b
                | Entry, _, _ -> 1, 1
                | _ -> -1, -1
              in
              if
                (adjusted <> 0 || raw <> 0)
                && (kind = Continuing || not c.continuing_only)
                && ((not vote_com) || held.com)
              then
                out
                := { cusip = held.cusip
                   ; date = m.current.filed
                   ; accession = m.current.accession
                   ; cik = m.cik
                   ; kind
                   ; adjusted
                   ; raw
                   }
                   :: !out)
       | _ -> ())
    p.managers;
  let a = Array.of_list !out in
  Array.stable_sort
    (fun (x : vote) (y : vote) ->
       match Int.compare x.cusip y.cusip with
       | 0 ->
         (match Int.compare x.date y.date with
          | 0 -> String.compare x.accession y.accession
          | c -> c)
       | c -> c)
    a;
  a
;;

(* --- Events -------------------------------------------------------------------------------------------- *)

(* Runs of a sorted list with equal keys. *)
let rec group same = function
  | [] -> []
  | x :: rest ->
    let rec take acc = function
      | y :: more when same x y -> take (y :: acc) more
      | more -> List.rev acc, more
    in
    let run, more = take [ x ] rest in
    run :: group same more
;;

let accumulate runs =
  let _, _, steps =
    List.fold_left
      (fun (adjusted, raw, out) run ->
         let v : vote = List.hd run in
         let adjusted = List.fold_left (fun s (v : vote) -> s + v.adjusted) adjusted run
         and raw = List.fold_left (fun s (v : vote) -> s + v.raw) raw run in
         adjusted, raw, { cusip = v.cusip; date = v.date; adjusted; raw } :: out)
      (0, 0, [])
      runs
  in
  List.rev steps
;;

let event p (votes : vote list) daily =
  let o = p.options in
  let steps =
    if Recipe.is "crossing" "within_day" o
    then accumulate (group (fun (a : vote) (b : vote) -> a.accession = b.accession) votes)
    else daily
  in
  match List.find_opt (fun s -> abs s.adjusted >= 2) steps with
  | None -> None
  | Some at ->
    let day = day_number p at.date in
    if day < 1 || day > 42
    then None
    else (
      let first, last =
        if Recipe.is "outcome" "with_crossing_day" o
        then day, day + 6
        else if Recipe.is "outcome" "to_day_42" o
        then day + 1, min 42 (day + 7)
        else day + 1, day + 7
      in
      let imbalance =
        List.fold_left
          (fun s (v : vote) ->
             let d = day_number p v.date in
             if d >= first && d <= last then s + v.adjusted else s)
          0
          votes
      in
      Some { at; day; imbalance })
;;

let evaluate p convention =
  let votes = votes p convention in
  let n = Array.length votes in
  let rec go i breadth events =
    if i = n
    then List.concat (List.rev breadth), List.rev events
    else (
      let rec stop j =
        if j < n && votes.(j).cusip = votes.(i).cusip then stop (j + 1) else j
      in
      let j = stop i in
      let mine = Array.to_list (Array.sub votes i (j - i)) in
      let daily =
        accumulate (group (fun (a : vote) (b : vote) -> a.date = b.date) mine)
      in
      go
        j
        (daily :: breadth)
        (match event p mine daily with
         | Some e -> e :: events
         | None -> events))
  in
  let breadth, events = go 0 [] [] in
  { prepared = p; convention; votes; breadth; events }
;;

let run input o (c : Recipe.convention) =
  evaluate (prepare input o ~com:(com_in_rows o c)) c
;;

let score e =
  if e.imbalance = 0
  then `Undecided
  else (
    let right x = x * e.imbalance > 0 in
    `Decided (right e.at.adjusted, right e.at.raw, e.at.raw = 0))
;;

let totals (r : result) =
  List.fold_left
    (fun t e ->
       let t = { t with events = t.events + 1 } in
       match score e with
       | `Undecided -> t
       | `Decided (adjusted, raw, tie) ->
         let bump b n = if b then n + 1 else n in
         { t with
           decided = t.decided + 1
         ; adjusted_correct = bump adjusted t.adjusted_correct
         ; raw_correct = bump raw t.raw_correct
         ; raw_ties = bump tie t.raw_ties
         })
    { events = 0; decided = 0; adjusted_correct = 0; raw_correct = 0; raw_ties = 0 }
    r.events
;;

let cusip_name p i = Input.name p.input.Input.cusip_names i
