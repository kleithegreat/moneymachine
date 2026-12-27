(* See thirteenf_predict.mli. *)

module T = Thirteenf
module P = Thirteenf_pairs
module SM = Map.Make (String)

type params =
  { min_shared : int
  ; shrink : int
  ; lag_slack : int
  }

type past_report =
  { filer : string
  ; report : T.submission
  ; votes : (string * P.direction) list
  }

type quarter =
  { period : string
  ; reports : past_report list
  }

exception Not_yet_known of string

let unit_ = 1_000_000

type graph =
  { params : params
  ; names : string array
  ; filers : string array array (* node -> its filers, sorted *)
  ; node_of_filer : (string, int) Hashtbl.t
  ; past : (int * int) array array array
    (* quarter (latest first) -> node -> (issuer, +1 or -1), sorted by issuer *)
  ; lags : int array array
    (* node -> days from period end to filing, one per past quarter with a report *)
  ; holders : (string, int array) Hashtbl.t (* issuer -> nodes that held it, sorted *)
  ; holding_filers :
      (int * string, string list) Hashtbl.t (* node, issuer -> filers holding it *)
  ; issuer_index : (string, int) Hashtbl.t
  ; net : (int, int) Hashtbl.t array (* quarter -> issuer -> net node vote *)
  ; majority : int
  ; weight_cache : (int, int) Hashtbl.t
  ; permutations : (int, int array) Hashtbl.t
  }

let day s =
  match T.parse_date s with
  | Some iso ->
    Scanf.sscanf iso "%4d-%2d-%2d" (fun y m d ->
      let y = if m <= 2 then y - 1 else y in
      let era = y / 400 in
      let yoe = y - (era * 400) in
      let doy = (((153 * ((m + 9) mod 12)) + 2) / 5) + d - 1 in
      (era * 146097) + (yoe * 365) + (yoe / 4) - (yoe / 100) + doy - 719468)
  | None -> invalid_arg ("Thirteenf_predict: date " ^ s)
;;

(* Unanimous direction as +1, -1 or 0; a split is 0. *)
let vote = function
  | [] -> 0
  | v :: rest ->
    if List.for_all (( = ) v) rest
    then (
      match v with
      | P.Increase -> 1
      | P.Decrease -> -1
      | P.Unchanged -> 0)
    else 0
;;

(* A node's vote from (filer, direction) rows: rows make a filer's vote and filers the node's, unanimous or
   nothing, as Thirteenf_pairs does. *)
let node_vote rows =
  let by_filer =
    List.fold_left
      (fun m (f, d) -> SM.update f (fun l -> Some (d :: Option.value l ~default:[])) m)
      SM.empty
      rows
  in
  let kinds =
    SM.fold
      (fun _ ds acc ->
         (match ds with
          | d :: rest when List.for_all (( = ) d) rest -> Some d
          | _ -> None)
         :: acc)
      by_filer
      []
  in
  if List.mem None kinds then 0 else vote (List.filter_map Fun.id kinds)
;;

let sorted_uniq l = List.sort_uniq compare l

let learn params ~freeze_at ~node_of ~quarters ~holdings =
  if params.min_shared < 1 || params.shrink < 0 || params.lag_slack < 0
  then invalid_arg "Thirteenf_predict.learn: parameters";
  List.iter
    (fun q ->
       let filers = List.map (fun r -> r.filer) q.reports in
       if List.length (sorted_uniq filers) <> List.length filers
       then invalid_arg ("Thirteenf_predict.learn: a filer twice in " ^ q.period);
       List.iter
         (fun r ->
            if r.report.availability.hi >= freeze_at
            then
              raise
                (Not_yet_known
                   (Printf.sprintf
                      "accession %s is not certainly known before the freeze"
                      r.report.accession)))
         q.reports)
    quarters;
  let filers =
    sorted_uniq
      (List.map fst holdings
       @ List.concat_map (fun q -> List.map (fun r -> r.filer) q.reports) quarters)
  in
  let assigned =
    List.filter_map (fun f -> Option.map (fun n -> n, f) (node_of f)) filers
  in
  let names = Array.of_list (sorted_uniq (List.map fst assigned)) in
  let index = Hashtbl.create (Array.length names) in
  Array.iteri (fun i n -> Hashtbl.replace index n i) names;
  let members = Array.make (Array.length names) [] in
  let node_of_filer = Hashtbl.create (List.length assigned) in
  List.iter
    (fun (n, f) ->
       let i = Hashtbl.find index n in
       Hashtbl.replace node_of_filer f i;
       members.(i) <- f :: members.(i))
    assigned;
  let issuers =
    sorted_uniq
      (List.concat_map snd holdings
       @ List.concat_map
           (fun q -> List.concat_map (fun r -> List.map fst r.votes) q.reports)
           quarters)
  in
  let issuer_index = Hashtbl.create (List.length issuers) in
  List.iteri (fun i s -> Hashtbl.replace issuer_index s i) issuers;
  let n = Array.length names in
  let past =
    Array.of_list
      (List.map
         (fun q ->
            let rows = Array.init n (fun _ -> Hashtbl.create 16) in
            List.iter
              (fun r ->
                 match Hashtbl.find_opt node_of_filer r.filer with
                 | None -> ()
                 | Some i ->
                   List.iter
                     (fun (issuer, d) ->
                        let k = Hashtbl.find issuer_index issuer in
                        Hashtbl.replace
                          rows.(i)
                          k
                          ((r.filer, d)
                           :: Option.value (Hashtbl.find_opt rows.(i) k) ~default:[]))
                     r.votes)
              q.reports;
            Array.map
              (fun t ->
                 Hashtbl.fold
                   (fun k l acc ->
                      match node_vote l with
                      | 0 -> acc
                      | v -> (k, v) :: acc)
                   t
                   []
                 |> List.sort compare
                 |> Array.of_list)
              rows)
         quarters)
  in
  let lags =
    let l = Array.make n [] in
    List.iter
      (fun q ->
         let pe = day q.period in
         let seen = Hashtbl.create 64 in
         List.iter
           (fun r ->
              match Hashtbl.find_opt node_of_filer r.filer with
              | None -> ()
              | Some i ->
                (* a node's lag is its first filer's: that is when it stops being undisclosed *)
                let d = day r.report.filing_date - pe in
                (match Hashtbl.find_opt seen i with
                 | Some x when x <= d -> ()
                 | _ -> Hashtbl.replace seen i d))
           q.reports;
         Hashtbl.iter (fun i d -> l.(i) <- d :: l.(i)) seen)
      quarters;
    Array.map (fun x -> Array.of_list (List.sort compare x)) l
  in
  let holding_filers = Hashtbl.create 4096 in
  let holders = Hashtbl.create 4096 in
  List.iter
    (fun (f, l) ->
       match Hashtbl.find_opt node_of_filer f with
       | None -> ()
       | Some i ->
         List.iter
           (fun issuer ->
              let old =
                Option.value (Hashtbl.find_opt holding_filers (i, issuer)) ~default:[]
              in
              if old = []
              then
                Hashtbl.replace
                  holders
                  issuer
                  (i :: Option.value (Hashtbl.find_opt holders issuer) ~default:[]);
              Hashtbl.replace holding_filers (i, issuer) (f :: old))
           (sorted_uniq l))
    (List.sort compare holdings);
  let net =
    Array.map
      (fun nodes ->
         let t = Hashtbl.create 1024 in
         Array.iter
           (Array.iter (fun (k, v) ->
              Hashtbl.replace t k (v + Option.value (Hashtbl.find_opt t k) ~default:0)))
           nodes;
         t)
      past
  in
  let majority =
    Array.fold_left (fun a t -> Hashtbl.fold (fun _ v a -> a + compare v 0) t a) 0 net
  in
  { params
  ; names
  ; filers = Array.map (fun l -> Array.of_list (List.sort compare l)) members
  ; node_of_filer
  ; past
  ; lags
  ; holders =
      (let h = Hashtbl.create (Hashtbl.length holders) in
       Hashtbl.iter
         (fun k l -> Hashtbl.replace h k (Array.of_list (List.sort compare l)))
         holders;
       h)
  ; holding_filers
  ; issuer_index
  ; net
  ; majority = compare majority 0
  ; weight_cache = Hashtbl.create 65536
  ; permutations = Hashtbl.create 4
  }
;;

type size =
  { nodes : int
  ; with_history : int
  ; past_votes : int
  }

let size g =
  let n = Array.length g.names in
  let votes i = Array.fold_left (fun a q -> a + Array.length q.(i)) 0 g.past in
  let per = List.init n votes in
  { nodes = n
  ; with_history = List.length (List.filter (fun v -> v > 0) per)
  ; past_votes = List.fold_left ( + ) 0 per
  }
;;

let digest g =
  let module H = Digestif.SHA256 in
  let ctx = ref H.empty in
  let add fmt = Printf.ksprintf (fun s -> ctx := H.feed_string !ctx s) fmt in
  add "params %d %d %d\n" g.params.min_shared g.params.shrink g.params.lag_slack;
  let issuers =
    Hashtbl.fold (fun s i l -> (i, s) :: l) g.issuer_index [] |> List.sort compare
  in
  List.iter (fun (i, s) -> add "issuer %d %s\n" i s) issuers;
  Array.iteri
    (fun i name ->
       add "node %s:" name;
       Array.iter (add " %s") g.filers.(i);
       add "\nlags";
       Array.iter (add " %d") g.lags.(i);
       add "\n";
       Array.iter
         (fun q ->
            add "votes";
            Array.iter (fun (k, v) -> add " %d:%d" k v) q.(i);
            add "\n")
         g.past)
    g.names;
  Hashtbl.fold (fun k l acc -> (k, List.sort compare l) :: acc) g.holding_filers []
  |> List.sort compare
  |> List.iter (fun ((i, issuer), l) ->
    add "holds %d %s %s\n" i issuer (String.concat "," l));
  H.to_hex (H.get !ctx)
;;

(* --- Prediction ---------------------------------------------------------------------------------------- *)

type view =
  { issuer : string
  ; lag_day : int
  ; known : (string * P.direction) list
  ; reported : string -> bool
  }

type weights =
  | Learned
  | Uniform
  | Permuted of int

type variant =
  { weights : weights
  ; reporting_order : bool
  }

let full = { weights = Learned; reporting_order = true }

type answer =
  { prediction : P.prediction
  ; score : int
  ; candidates : int
  ; informed : int
  }

let learned g u f =
  if u = f
  then 0
  else (
    let a = min u f
    and b = max u f in
    let key = (a * Array.length g.names) + b in
    match Hashtbl.find_opt g.weight_cache key with
    | Some w -> w
    | None ->
      let shared = ref 0
      and agree = ref 0 in
      Array.iter
        (fun q ->
           let x = q.(a)
           and y = q.(b) in
           let nx = Array.length x
           and ny = Array.length y in
           let i = ref 0
           and j = ref 0 in
           while !i < nx && !j < ny do
             let kx, vx = x.(!i)
             and ky, vy = y.(!j) in
             if kx = ky
             then (
               incr shared;
               if vx = vy then incr agree;
               incr i;
               incr j)
             else if kx < ky
             then incr i
             else incr j
           done)
        g.past;
      let w =
        if !shared < g.params.min_shared
        then 0
        else unit_ * ((2 * !agree) - !shared) / (!shared + g.params.shrink)
      in
      Hashtbl.replace g.weight_cache key w;
      w)
;;

(* A permutation of the nodes from a seed: ranks under a mixing hash. *)
let permutation g seed =
  match Hashtbl.find_opt g.permutations seed with
  | Some p -> p
  | None ->
    let n = Array.length g.names in
    let order =
      Array.init n (fun i ->
        ( Digestif.SHA256.(
            to_hex (digest_string (Printf.sprintf "%d/%s" seed g.names.(i))))
        , i ))
    in
    Array.sort compare order;
    (* the node of rank r takes the weights of rank r + 1, so no node keeps its own *)
    let p = Array.make n 0 in
    Array.iteri (fun r (_, i) -> p.(i) <- snd order.((r + 1) mod n)) order;
    Hashtbl.replace g.permutations seed p;
    p
;;

(* Known node votes, and the nodes still undisclosed that held the issuer through a filer yet to report. *)
let situation g v =
  let rows = Hashtbl.create 16 in
  List.iter
    (fun (f, d) ->
       match Hashtbl.find_opt g.node_of_filer f with
       | None -> ()
       | Some i ->
         Hashtbl.replace
           rows
           i
           ((f, d) :: Option.value (Hashtbl.find_opt rows i) ~default:[]))
    v.known;
  let disclosed =
    Hashtbl.fold (fun i l acc -> (i, node_vote l) :: acc) rows []
    |> List.filter (fun (_, x) -> x <> 0)
    |> List.sort compare
  in
  let waiting =
    match Hashtbl.find_opt g.holders v.issuer with
    | None -> []
    | Some a ->
      List.filter
        (fun i ->
           (not (Hashtbl.mem rows i))
           && List.exists
                (fun f -> not (v.reported f))
                (Hashtbl.find g.holding_filers (i, v.issuer)))
        (Array.to_list a)
  in
  disclosed, waiting
;;

(* How often the node's past reports fell in the seven days after the decision (widened by the slack), in
   millionths; nothing for a node with no past report. *)
let due g i lag_day =
  let l = g.lags.(i) in
  let n = Array.length l in
  if n = 0
  then 0
  else (
    let s = g.params.lag_slack in
    let k = ref 0 in
    Array.iter (fun d -> if d > lag_day - s && d <= lag_day + 7 + s then incr k) l;
    unit_ * !k / n)
;;

let sign n = if n > 0 then P.Predict_up else if n < 0 then P.Predict_down else P.Abstain

let predict g variant v =
  let disclosed, waiting = situation g v in
  let weight =
    match variant.weights with
    | Uniform -> fun _ _ -> unit_
    | Learned -> learned g
    | Permuted seed ->
      let p = permutation g seed in
      fun u f -> learned g p.(u) f
  in
  let score, candidates, informed =
    List.fold_left
      (fun (score, candidates, informed) u ->
         let r = if variant.reporting_order then due g u v.lag_day else unit_ in
         if r = 0
         then score, candidates, informed
         else (
           let pull, mass =
             List.fold_left
               (fun (pull, mass) (f, x) ->
                  let w = weight u f in
                  pull + (w * x), mass + abs w)
               (0, 0)
               disclosed
           in
           (* the expected vote, in thousandths and at most one in size, times the chance of reporting, likewise *)
           let e = pull * 1000 / max unit_ mass in
           ( score + (r / 1000 * e)
           , candidates + 1
           , if e = 0 then informed else informed + 1 )))
      (0, 0, 0)
      waiting
  in
  { prediction = sign score; score; candidates; informed }
;;

(* --- Controls ------------------------------------------------------------------------------------------ *)

type control =
  | Always_up
  | Always_down
  | Past_majority
  | Issuer_persistence
  | Undisclosed_persistence

let controls =
  [ "always_up", Always_up
  ; "always_down", Always_down
  ; "past_majority", Past_majority
  ; "issuer_persistence", Issuer_persistence
  ; "undisclosed_persistence", Undisclosed_persistence
  ]
;;

let past_vote g quarter node issuer =
  let a = g.past.(quarter).(node) in
  let rec go lo hi =
    if lo >= hi
    then 0
    else (
      let mid = (lo + hi) / 2 in
      let k, x = a.(mid) in
      if k = issuer then x else if k < issuer then go (mid + 1) hi else go lo mid)
  in
  go 0 (Array.length a)
;;

let control g c v =
  match c with
  | Always_up -> P.Predict_up
  | Always_down -> P.Predict_down
  | Past_majority -> sign g.majority
  | Issuer_persistence ->
    (match Hashtbl.find_opt g.issuer_index v.issuer with
     | None -> P.Abstain
     | Some k ->
       Array.fold_left
         (fun acc t ->
            match acc with
            | Some _ -> acc
            | None -> Hashtbl.find_opt t k)
         None
         g.net
       |> Option.value ~default:0
       |> sign)
  | Undisclosed_persistence ->
    (match Hashtbl.find_opt g.issuer_index v.issuer with
     | None -> P.Abstain
     | Some k ->
       if Array.length g.past = 0
       then P.Abstain
       else (
         let _, waiting = situation g v in
         sign (List.fold_left (fun a i -> a + past_vote g 0 i k) 0 waiting)))
;;
