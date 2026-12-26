(* See forced_measure.mli. *)

open Nport_io
module L = Nport_ledger
module R = Nport_refs

type move =
  | Changed
  | Entered
  | Left

type flow_source =
  | Share_count
  | Cap_identity
  | Median

type difference =
  { event : string
  ; series : string
  ; trade_date : string
  ; sessions : int
  ; security : string
  ; move : move
  ; traded : int
  ; share_of_position : float
  ; flow : float
  ; flow_from : flow_source
  ; both_public : int
  ; units_on : string
  ; as_of : int
  }

type settings =
  { min_names : int
  ; noise : float
  ; split_tolerance : float
  }

let default = { min_names = 10; noise = 0.02; split_tolerance = 0.01 }

type flows = (string * string * string, (int * float) list) Hashtbl.t

let no_flows : flows = Hashtbl.create 1

let load_flows path =
  let tbl : flows = Hashtbl.create 64 in
  let name = "flows" in
  ignore
    (with_file path (fun next ->
       table
         ~name
         ~need:[ "SERIES"; "FROM"; "UNTIL"; "RATIO"; "KNOWN_AT"; "SOURCE" ]
         ~want:[]
         next
         (fun line get ok ->
            let bad c = refuse "%s line %d: unreadable %s" name line c in
            if not ok then bad "row";
            let date c =
              match guarded_date ~name ~line (get c) with
              | Ok d -> d
              | Error () -> bad c
            in
            let ratio =
              match float_of_string_opt (get "RATIO") with
              | Some r when r > 0. && Float.is_finite r -> r
              | _ -> bad "RATIO"
            in
            let k = String.uppercase_ascii (get "SERIES"), date "FROM", date "UNTIL" in
            Hashtbl.replace
              tbl
              k
              ((known_at ~name ~line (get "KNOWN_AT"), ratio)
               :: Option.value ~default:[] (Hashtbl.find_opt tbl k)))));
  tbl
;;

let supplied (t : flows) ~at k =
  match
    List.sort
      (fun a b -> compare b a)
      (List.filter
         (fun (n, _) -> n <= at)
         (Option.value ~default:[] (Hashtbl.find_opt t k)))
  with
  | (n, r) :: rest when List.for_all (fun (n', r') -> n' < n || r' = r) rest -> Some r
  | _ -> None
;;

type report =
  { differences : difference list
  ; pairs : int
  ; measured : int
  ; scheduled : int
  ; out : (string * int) list
  ; unmeasured : (string * string * string) list
  ; spread_hidden : (string * string) list
  }

let flow_code = function
  | Share_count -> "share_count"
  | Cap_identity -> "cap_identity"
  | Median -> "median"
;;

let cap_factor ~cap cut =
  let x = 1. +. (cap *. List.fold_left (fun s r -> s +. (1. /. r) -. 1.) 0. cut) in
  if cap *. float (List.length cut) < 1. && x <= 2. then Some x else None
;;

let median a =
  let a = Array.copy a in
  Array.sort compare a;
  let n = Array.length a in
  if n = 0
  then nan
  else if n land 1 = 1
  then a.(n / 2)
  else (a.((n / 2) - 1) +. a.(n / 2)) /. 2.
;;

let simple_ratios =
  List.concat_map
    (fun r -> [ r; 1. /. r ])
    [ 1.5; 2.; 3.; 4.; 5.; 6.; 7.; 8.; 10.; 15.; 20.; 25.; 30.; 40.; 50.; 100. ]
;;

let simple_ratio tolerance x =
  List.find_opt (fun r -> Float.abs ((x /. r) -. 1.) <= tolerance) simple_ratios
;;

(* A security over one interval between reports. *)
type span = string * string * string

(* One fund between two reports, earlier balances in later units. *)
type matched =
  { series : string
  ; a : L.snapshot
  ; b : L.snapshot
  ; from : string
  ; until : string
  ; before : (string, int) Hashtbl.t
  ; after : (string, int) Hashtbl.t
  ; both : (string * float) list (* names held on both dates, with their share ratio *)
  ; middle : float option (* median ratio, with enough names *)
  ; delisted : int
  ; unclear : int
  }

let measure
      ?(settings = default)
      ?(flows = no_flows)
      ledger
      ~rules
      ~actions
      ~fund_events
      ~at
  =
  let renames = R.renames fund_events ~at in
  (* Calls [f] on every pair of consecutive reports. Reports of a renamed fund are not adjacent in series order, so its
     two ends are kept aside; [moved] is its old series. *)
  let consecutive (f : ?moved:string -> L.snapshot -> L.snapshot -> unit) =
    let first = Hashtbl.create 8
    and last = Hashtbl.create 8 in
    let keep tbl (s : L.snapshot) wanted =
      if wanted s.filing.series then Hashtbl.replace tbl s.filing.series s
    in
    let previous = ref None in
    let finish () =
      Option.iter (fun p -> keep last p (fun s -> List.mem_assoc s renames)) !previous
    in
    ignore
      (L.iter_as_of ledger ~at (fun s ->
         (match !previous with
          | Some (p : L.snapshot) when p.filing.series = s.filing.series -> f p s
          | _ ->
            finish ();
            keep first s (fun s -> List.exists (fun (_, n) -> n = s) renames));
         previous := Some s));
    finish ();
    List.iter
      (fun (old, fresh) ->
         match Hashtbl.find_opt last old, Hashtbl.find_opt first fresh with
         | Some (a : L.snapshot), Some (b : L.snapshot)
           when a.filing.report_date < b.filing.report_date -> f ~moved:old a b
         | _ -> ())
      renames
  in
  (* [Error] names what makes the pair unusable. *)
  let compare_reports (a : L.snapshot) (b : L.snapshot) =
    let series = b.filing.series
    and from = a.filing.report_date
    and until = b.filing.report_date in
    let ended s =
      List.exists
        (function
          | R.Closure | R.Absorbed _ -> true
          | R.Renamed _ -> false)
        (R.events fund_events ~at ~from ~until s)
    in
    if days_between from until > 100
    then Error "a_quarter_is_missing"
    else if a.conflict || b.conflict
    then Error "conflicting_versions"
    else if a.filing.clock_conflict <> "" || b.filing.clock_conflict <> ""
    then Error "contradictory_clock"
    else if a.filing.unreadable_rows + b.filing.unreadable_rows > 0
    then Error "unread_rows"
    else if R.absorbed_another fund_events ~at ~from ~until series
    then Error "absorbed_another_fund"
    else if ended series || ended a.filing.series || b.filing.final_filing
    then Error "fund_closed"
    else (
      let before = Hashtbl.create 64
      and after = Hashtbl.create 64
      and doubtful = Hashtbl.create 4 in
      let delisted = ref 0
      and unclear = ref 0 in
      Array.iter
        (fun (h : L.holding) ->
           match R.carry actions ~at ~from ~until h.security h.shares with
           | Carried { security; shares; _ } ->
             Hashtbl.replace
               before
               security
               (shares + Option.value ~default:0 (Hashtbl.find_opt before security))
           | Gone -> incr delisted
           | Unclear _ ->
             Hashtbl.replace doubtful h.security ();
             incr unclear)
        a.holdings;
      Array.iter
        (fun (h : L.holding) ->
           if not (Hashtbl.mem doubtful h.security)
           then Hashtbl.replace after h.security h.shares)
        b.holdings;
      let both =
        List.sort
          compare
          (Hashtbl.fold
             (fun s x acc ->
                match Hashtbl.find_opt after s with
                | Some y when x > 0 -> (s, float y /. float x) :: acc
                | _ -> acc)
             before
             [])
      in
      Ok
        { series
        ; a
        ; b
        ; from
        ; until
        ; before
        ; after
        ; both
        ; middle =
            (if List.length both < settings.min_names
             then None
             else Some (median (Array.of_list (List.map snd both))))
        ; delisted = !delisted
        ; unclear = !unclear
        })
  in
  (* 1. Unlisted splits, before anything is measured: a halved name would otherwise read as a cut and lend the cap
     identity a purchase of everything else. A split shows as one simple ratio in at least half of the funds that held
     the name on both dates. With one holder a real halving looks the same, and is left out with it. The second pass
     counts holders of the few names in doubt, so ratios of every holding never have to be kept. *)
  let alike : (span * float, int) Hashtbl.t = Hashtbl.create 64 in
  let near_simple m (s, r) =
    Option.map
      (fun simple -> (s, m.from, m.until), simple)
      (Option.bind m.middle (fun x -> simple_ratio settings.split_tolerance (r /. x)))
  in
  let add tbl k =
    Hashtbl.replace tbl k (1 + Option.value ~default:0 (Hashtbl.find_opt tbl k))
  in
  consecutive (fun ?moved:_ a b ->
    match compare_reports a b with
    | Error _ -> ()
    | Ok m -> List.iter (fun x -> Option.iter (add alike) (near_simple m x)) m.both);
  let holders : (span, int) Hashtbl.t = Hashtbl.create 64 in
  Hashtbl.iter (fun (span, _) _ -> Hashtbl.replace holders span 0) alike;
  if Hashtbl.length holders > 0
  then
    consecutive (fun ?moved:_ a b ->
      match compare_reports a b with
      | Error _ -> ()
      | Ok m ->
        List.iter
          (fun (s, _) ->
             let span = s, m.from, m.until in
             if Hashtbl.mem holders span then add holders span)
          m.both);
  let suspected m x =
    match near_simple m x with
    | Some ((span, _) as k) -> 2 * Hashtbl.find alike k >= Hashtbl.find holders span
    | None -> false
  in
  (* 2. The measurement. *)
  let out = Hashtbl.create 32 in
  let count ?(n = 1) why =
    if n > 0
    then Hashtbl.replace out why (n + Option.value ~default:0 (Hashtbl.find_opt out why))
  in
  let notices = Hashtbl.create 256
  and fate = Hashtbl.create 256 in
  List.iter
    (fun (n : Forced_rules.notice) ->
       if end_of_day n.trade_date <= at
       then (
         Hashtbl.add notices n.series n;
         Hashtbl.replace fate (n.series, n.event) "no_pair_of_reports"))
    (Forced_rules.in_force rules ~at);
  let found = ref []
  and pairs = ref 0
  and hidden = ref [] in
  let event (n : Forced_rules.notice) m =
    let given = supplied flows ~at (m.series, m.from, m.until) in
    match given, m.middle with
    | None, None -> Error "too_few_names"
    | _ ->
      let split, sound = List.partition (suspected m) m.both in
      let flow, flow_from =
        match given, m.middle, n.method_ with
        | Some r, _, _ -> r, Share_count
        | None, Some x, Cap cap ->
          let cut =
            List.filter_map
              (fun (_, r) ->
                 if r /. x <= 1. -. settings.noise then Some (r /. x) else None)
              sound
          in
          (match cap_factor ~cap cut with
           | Some f -> x /. f, Cap_identity
           | None -> x, Median)
        | None, Some x, _ -> x, Median
        | None, None, _ -> assert false
      in
      (match flow_from, n.method_ with
       | Median, (Cap _ | Reconstitution _ | Unstated) ->
         hidden := (n.series, n.event) :: !hidden
       | _ -> ());
      let give security move traded share_of_position =
        found
        := { event = n.event
           ; series = n.series
           ; trade_date = n.trade_date
           ; sessions = n.sessions
           ; security
           ; move
           ; traded = Float.to_int (Float.round traded)
           ; share_of_position
           ; flow
           ; flow_from
           ; both_public = max n.known_at (max m.a.filing.known_at m.b.filing.known_at)
           ; units_on = m.until
           ; as_of = at
           }
           :: !found
      in
      count ~n:(List.length split) "holding_split_suspected";
      List.iter
        (fun (s, r) ->
           let expected = flow *. float (Hashtbl.find m.before s) in
           let share = (r /. flow) -. 1. in
           if Float.abs share < settings.noise
           then count "holding_unchanged"
           else give s Changed (share *. expected) share)
        sound;
      let missing_from other tbl =
        List.sort
          compare
          (Hashtbl.fold
             (fun s x acc -> if Hashtbl.mem other s then acc else (s, float x) :: acc)
             tbl
             [])
      in
      let left = List.map (fun (s, x) -> s, x *. flow) (missing_from m.after m.before) in
      (* An unlisted new identifier: one name goes and another comes with the same balance. *)
      let entered =
        List.fold_left
          (fun entered (s, x) ->
             match
               List.find_opt
                 (fun (_, y) -> Float.abs ((y /. x) -. 1.) <= settings.split_tolerance)
                 entered
             with
             | Some e ->
               count "holding_identifier_change_suspected";
               List.filter (( <> ) e) entered
             | None ->
               give s Left (-.x) (-1.);
               entered)
          (missing_from m.before m.after)
          left
      in
      if m.unclear > 0
      then count ~n:(List.length entered) "holding_entry_beside_unclear_action"
      else List.iter (fun (s, y) -> give s Entered y 1.) entered;
      Ok ()
  in
  consecutive (fun ?moved a b ->
    incr pairs;
    let due =
      (* A notice may name either series of a renamed fund. *)
      List.filter
        (fun (n : Forced_rules.notice) ->
           n.trade_date > a.filing.report_date && n.trade_date <= b.filing.report_date)
        (Hashtbl.find_all notices b.filing.series
         @ Option.fold ~none:[] ~some:(Hashtbl.find_all notices) moved)
    in
    let result =
      match compare_reports a b, due with
      | Error why, _ -> Error why
      | Ok _, [] -> Error "no_announced_rebalance"
      | Ok _, _ :: _ :: _ -> Error "several_rebalances"
      | Ok _, [ n ] when Forced_rules.announced_late n ->
        Error "announced_after_the_trade"
      | Ok m, [ n ] ->
        count ~n:m.delisted "holding_delisted";
        count ~n:m.unclear "holding_action_unclear";
        event n m
    in
    let state =
      match result with
      | Ok () -> "measured"
      | Error why ->
        count why;
        why
    in
    List.iter
      (fun (n : Forced_rules.notice) -> Hashtbl.replace fate (n.series, n.event) state)
      due);
  let fates =
    List.sort compare (Hashtbl.fold (fun (s, e) w acc -> (s, e, w) :: acc) fate [])
  in
  let unmeasured = List.filter (fun (_, _, w) -> w <> "measured") fates in
  { differences =
      List.sort
        (fun (x : difference) (y : difference) ->
           compare
             (x.trade_date, x.series, x.security, x.event)
             (y.trade_date, y.series, y.security, y.event))
        !found
  ; pairs = !pairs
  ; measured = List.length fates - List.length unmeasured
  ; scheduled = List.length fates
  ; out = List.sort compare (Hashtbl.fold (fun k n acc -> (k, n) :: acc) out [])
  ; unmeasured
  ; spread_hidden = List.sort compare !hidden
  }
;;
