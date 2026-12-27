type weights =
  { issuer : float
  ; batch : float
  ; day : float
  ; sector_day : float
  ; week : float
  ; family : float
  }

let independent =
  { issuer = 0.; batch = 0.; day = 0.; sector_day = 0.; week = 0.; family = 0. }
;;

let planning =
  { issuer = 0.18
  ; batch = 0.05
  ; day = 0.01
  ; sector_day = 0.04
  ; week = 0.003
  ; family = 0.
  }
;;

let adverse =
  { issuer = 0.36
  ; batch = 0.10
  ; day = 0.02
  ; sector_day = 0.08
  ; week = 0.006
  ; family = 0.05
  }
;;

let one_a_day = { independent with day = 1. }

type unknowns =
  | Apart
  | Together

type key =
  | Issuer
  | Family
  | Sector
  | Batch
  | Day
  | Week

let keys = [ Issuer; Family; Sector; Batch; Day; Week ]

let key_name = function
  | Issuer -> "issuer"
  | Family -> "family"
  | Sector -> "sector"
  | Batch -> "shared shock"
  | Day -> "day"
  | Week -> "week"
;;

(* 1970-01-01 was a Thursday; weeks start on Monday. *)
let week day = (day + 3) / 7

let value key (e : Fz_event.t) =
  match key with
  | Issuer -> e.issuer
  | Family -> e.family
  | Sector -> e.sector
  | Batch -> e.batch
  | Day -> Option.map string_of_int e.event
  | Week -> Option.map (fun d -> string_of_int (week d)) e.event
;;

type term =
  { weight : float
  ; label : Fz_event.t -> string option
  ; sums : (string, float) Hashtbl.t
  ; mutable squares : float
  }

type t =
  { terms : term list
  ; unknowns : unknowns
  ; mutable n : int
  ; mutable own : float
  }

let create w unknowns =
  let term weight label = { weight; label; sums = Hashtbl.create 64; squares = 0. } in
  (* An unknown sector can only match events of its own day. *)
  let sector_day (e : Fz_event.t) =
    match e.event, e.sector, unknowns with
    | Some day, Some s, _ -> Some (Printf.sprintf "%d\t=%s" day s)
    | Some day, None, Together -> Some (Printf.sprintf "%d\t?" day)
    | Some _, None, Apart | None, _, _ -> None
  in
  { terms =
      List.filter
        (fun t -> t.weight > 0.)
        [ term w.issuer (value Issuer)
        ; term w.batch (value Batch)
        ; term w.day (value Day)
        ; term w.sector_day sector_day
        ; term w.week (value Week)
        ; term w.family (value Family)
        ]
  ; unknowns
  ; n = 0
  ; own = 0.
  }
;;

let add t e ~s =
  t.n <- t.n + 1;
  t.own <- t.own +. (s *. s);
  List.iter
    (fun term ->
       let grow key =
         let before = Option.value ~default:0. (Hashtbl.find_opt term.sums key) in
         let after = before +. s in
         Hashtbl.replace term.sums key after;
         term.squares <- term.squares +. (after *. after) -. (before *. before)
       in
       match term.label e, t.unknowns with
       | Some key, _ -> grow ("=" ^ key)
       | None, Together -> grow "?"
       | None, Apart -> term.squares <- term.squares +. (s *. s))
    t.terms
;;

let count t = t.n

let total t =
  List.fold_left
    (fun acc term -> acc +. (term.weight *. Float.max 0. (term.squares -. t.own)))
    t.own
    t.terms
;;

let sd_mean t = if t.n = 0 then 0. else sqrt (total t) /. float_of_int t.n
let n_eff t = if t.n = 0 then 0. else float_of_int t.n *. t.own /. total t

type concentration =
  { groups : int
  ; unknown : int
  ; largest : float
  ; top5 : float
  ; effective : float
  }

let concentration key events =
  let sizes = Hashtbl.create 64 in
  let unknown = ref 0 in
  List.iter
    (fun e ->
       match value key e with
       | None -> incr unknown
       | Some k ->
         Hashtbl.replace sizes k (1 + Option.value ~default:0 (Hashtbl.find_opt sizes k)))
    events;
  let sizes =
    List.sort (Fun.flip Int.compare) (Hashtbl.fold (fun _ n acc -> n :: acc) sizes [])
  in
  let n = float_of_int (List.length events) in
  let share k = if n = 0. then 0. else float_of_int k /. n in
  let sum = List.fold_left ( + ) 0 in
  { groups = List.length sizes
  ; unknown = !unknown
  ; largest = share (sum (List.filteri (fun i _ -> i < 1) sizes))
  ; top5 = share (sum (List.filteri (fun i _ -> i < 5) sizes))
  ; effective =
      (if n = 0.
       then 0.
       else n *. n /. float_of_int (!unknown + sum (List.map (fun k -> k * k) sizes)))
  }
;;

let components events =
  let events = Array.of_list events in
  let parent = Array.init (Array.length events) Fun.id in
  let rec root i =
    if parent.(i) = i
    then i
    else (
      parent.(i) <- parent.(parent.(i));
      root parent.(i))
  in
  let first = Hashtbl.create 64 in
  Array.iteri
    (fun i e ->
       List.iter
         (fun key ->
            match value key e with
            | None -> ()
            | Some v ->
              let k = key, v in
              (match Hashtbl.find_opt first k with
               | None -> Hashtbl.add first k i
               | Some j -> parent.(root i) <- root j))
         [ Issuer; Batch ])
    events;
  let sizes = Hashtbl.create 64 in
  Array.iteri
    (fun i _ ->
       let r = root i in
       Hashtbl.replace sizes r (1 + Option.value ~default:0 (Hashtbl.find_opt sizes r)))
    events;
  let largest = Hashtbl.fold (fun _ n m -> max n m) sizes 0 in
  ( Hashtbl.length sizes
  , if Array.length events = 0
    then 0.
    else float_of_int largest /. float_of_int (Array.length events) )
;;
