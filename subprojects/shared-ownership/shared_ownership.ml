type kind =
  | Narrow
  | Wide
  | Unclassified

type fund =
  { series : string
  ; family : string option
  ; kind : kind
  }

type security =
  { issuer : string option
  ; sector : string option
  ; outstanding : float option
  }

type t =
  { funds : (string, fund) Hashtbl.t
  ; held : (string, (string * float) list) Hashtbl.t (* security -> series, shares *)
  }

let create () = { funds = Hashtbl.create 256; held = Hashtbl.create 4096 }

let add t (fund : fund) ~security ~shares =
  if not (Float.is_finite shares && shares > 0.)
  then invalid_arg "Shared_ownership.add: shares";
  (match Hashtbl.find_opt t.funds fund.series with
   | None -> Hashtbl.add t.funds fund.series fund
   | Some f when f = fund -> ()
   | Some _ -> invalid_arg "Shared_ownership.add: one fund described two ways");
  match fund.kind with
  | Wide -> ()
  | Narrow | Unclassified ->
    let before = Option.value ~default:[] (Hashtbl.find_opt t.held security) in
    if List.mem_assoc fund.series before
    then invalid_arg "Shared_ownership.add: a fund holds one security twice";
    Hashtbl.replace t.held security ((fund.series, shares) :: before)
;;

type owned =
  { issuer : string
  ; sector : string option
  ; family : string option
  ; least : float
  ; most : float
  }

type cross_section =
  { owned : owned array
  ; unresolved : int
  ; narrow_funds : int
  ; wide_funds : int
  ; unclassified_funds : int
  ; unknown_family : int
  }

(* The largest known family's shares, and the shares that could be anyone's. *)
let split t holders =
  let known = Hashtbl.create 8 in
  let floating =
    List.fold_left
      (fun acc (series, shares) ->
         match Hashtbl.find t.funds series with
         | { kind = Narrow; family = Some f; _ } ->
           Hashtbl.replace
             known
             f
             (shares +. Option.value ~default:0. (Hashtbl.find_opt known f));
           acc
         | { kind = Narrow; family = None; _ } | { kind = Unclassified; _ } ->
           acc +. shares
         | { kind = Wide; _ } -> acc)
      0.
      holders
  in
  let family, top =
    Hashtbl.fold
      (fun f x (best, top) ->
         if x > top || (x = top && Some f < best) then Some f, x else best, top)
      known
      (None, 0.)
  in
  family, top, floating
;;

let total holders = List.fold_left (fun acc (_, x) -> acc +. x) 0. holders

(* [None] when the ownership of a security cannot be stated. *)
let outstanding (s : security) holders =
  match s.outstanding with
  | Some out when out > 0. && total holders <= out -> Some out
  | Some _ | None -> None
;;

let cross_section t ~lookup =
  let best = Hashtbl.create 1024 in
  let unresolved = ref 0 in
  Hashtbl.iter
    (fun security holders ->
       let info : security = lookup security in
       match info.issuer, outstanding info holders with
       | Some issuer, Some out ->
         let family, top, floating = split t holders in
         let least = top /. out
         and most = (top +. floating) /. out in
         let merged =
           match Hashtbl.find_opt best issuer with
           | None -> { issuer; sector = info.sector; family; least; most }
           | Some o ->
             let first =
               least > o.least
               || (least = o.least && Option.compare String.compare family o.family < 0)
             in
             { o with
               family = (if first then family else o.family)
             ; least = Float.max least o.least
             ; most = Float.max most o.most
             }
         in
         Hashtbl.replace best issuer merged
       | _ -> incr unresolved)
    t.held;
  let owned =
    Hashtbl.fold (fun _ o acc -> o :: acc) best []
    |> List.sort (fun a b -> String.compare a.issuer b.issuer)
    |> Array.of_list
  in
  let funds p = Hashtbl.fold (fun _ f n -> if p f then n + 1 else n) t.funds 0 in
  { owned
  ; unresolved = !unresolved
  ; narrow_funds = funds (fun f -> f.kind = Narrow)
  ; wide_funds = funds (fun f -> f.kind = Wide)
  ; unclassified_funds = funds (fun f -> f.kind = Unclassified)
  ; unknown_family = funds (fun f -> f.kind = Narrow && f.family = None)
  }
;;

type count =
  { least : int
  ; most : int
  }

let issuers_above c level =
  let n pick =
    Array.fold_left (fun n o -> if pick o >= level then n + 1 else n) 0 c.owned
  in
  { least = n (fun (o : owned) -> o.least)
  ; most = n (fun (o : owned) -> o.most) + c.unresolved
  }
;;

type gate =
  | Clears
  | Fails
  | Open

let gate c =
  let n = issuers_above c 0.08 in
  if n.least >= 100 then Clears else if n.most < 100 then Fails else Open
;;

type overlap =
  { baskets : int
  ; independent : float
  ; same_family : float
  ; across : float
  }

let overlap t ~lookup =
  let norms = Hashtbl.create 64
  and dots = Hashtbl.create 1024 in
  let bump table key x =
    Hashtbl.replace table key (x +. Option.value ~default:0. (Hashtbl.find_opt table key))
  in
  (* Sorted, so that float sums do not depend on hashing order. *)
  let securities =
    List.sort String.compare (Hashtbl.fold (fun s _ acc -> s :: acc) t.held [])
  in
  List.iter
    (fun security ->
       let holders = Hashtbl.find t.held security in
       match outstanding (lookup security) holders with
       | None -> ()
       | Some out ->
         let mine =
           List.filter_map
             (fun (series, shares) ->
                match Hashtbl.find t.funds series with
                | { kind = Narrow; _ } -> Some (series, shares /. out)
                | _ -> None)
             holders
           |> List.sort compare
         in
         List.iteri
           (fun i (a, x) ->
              bump norms a (x *. x);
              List.iteri (fun j (b, y) -> if j > i then bump dots (a, b) (x *. y)) mine)
           mine)
    securities;
  let n = Hashtbl.length norms in
  let family s = (Hashtbl.find t.funds s).family in
  let squares = ref 0.
  and inside = ref 0.
  and outside = ref 0. in
  Hashtbl.fold (fun k v acc -> (k, v) :: acc) dots []
  |> List.sort compare
  |> List.iter (fun ((a, b), dot) ->
    let cos = dot /. sqrt (Hashtbl.find norms a *. Hashtbl.find norms b) in
    squares := !squares +. (cos *. cos);
    match family a, family b with
    | Some f, Some g when String.equal f g -> inside := !inside +. cos
    | Some _, Some _ -> outside := !outside +. cos
    | _ -> ());
  (* Pairs that share nothing never reach [dots] but still count in a mean. *)
  let sizes = Hashtbl.create 16 in
  Hashtbl.iter
    (fun s _ ->
       Option.iter
         (fun f ->
            Hashtbl.replace
              sizes
              f
              (1 + Option.value ~default:0 (Hashtbl.find_opt sizes f)))
         (family s))
    norms;
  let pairs k = k * (k - 1) / 2 in
  let known = Hashtbl.fold (fun _ k acc -> acc + k) sizes 0
  and within = Hashtbl.fold (fun _ k acc -> acc + pairs k) sizes 0 in
  let mean sum k = if k = 0 then 0. else sum /. float_of_int k in
  let fn = float_of_int n in
  { baskets = n
  ; independent = (if n = 0 then 0. else fn *. fn /. (fn +. (2. *. !squares)))
  ; same_family = mean !inside within
  ; across = mean !outside (pairs known - within)
  }
;;

let independent_families c level =
  let sizes = Hashtbl.create 16 in
  let n = ref 0 in
  Array.iter
    (fun (o : owned) ->
       match o.family with
       | Some f when o.least >= level ->
         incr n;
         Hashtbl.replace sizes f (1 + Option.value ~default:0 (Hashtbl.find_opt sizes f))
       | _ -> ())
    c.owned;
  if !n = 0
  then 0.
  else
    float_of_int (!n * !n)
    /. float_of_int (Hashtbl.fold (fun _ k acc -> acc + (k * k)) sizes 0)
;;

type assumption =
  { flow : float
  ; turnover : float
  ; sigma : float
  ; capture : float
  ; cost : float
  ; hold : int
  ; n_eff : float
  }

let wave24 ~capture ~n_eff =
  { flow = 0.02; turnover = 0.008; sigma = 200.; capture; cost = 30.; hold = 3; n_eff }
;;

(* flow x ownership / turnover = Q / V, and impact = sigma sqrt (Q / V). *)
let ownership a gross = ((gross /. (a.capture *. a.sigma)) ** 2.) *. a.turnover /. a.flow
let to_pay a = ownership a a.cost

let to_confirm a =
  let wall = 3.4095967997295 *. a.sigma *. sqrt (float_of_int a.hold /. a.n_eff) in
  ownership a (a.cost +. wall)
;;

let matching_trade ~turnover ~level = 0.22 *. turnover /. level

type beyond =
  { shared : int
  ; only_here : int
  }

let beyond c ~level ~theirs =
  Array.fold_left
    (fun b (o : owned) ->
       if o.least < level
       then b
       else if theirs o.issuer
       then { b with shared = b.shared + 1 }
       else { b with only_here = b.only_here + 1 })
    { shared = 0; only_here = 0 }
    c.owned
;;

let event_header =
  String.concat
    "\t"
    [ "event_id"
    ; "hypothesis"
    ; "issuer_key"
    ; "family_key"
    ; "sector"
    ; "batch_key"
    ; "known_at"
    ; "entry_date"
    ; "event_date"
    ; "hold_sessions"
    ; "size_over_volume_low"
    ; "size_over_volume_high"
    ; "ceiling_bp_low"
    ; "ceiling_bp_high"
    ; "fill_low"
    ; "fill_high"
    ; "cost_bp_low"
    ; "cost_bp_high"
    ; "executable"
    ; "synthetic"
    ]
;;

let event_rows c ~label ~flow_days ~next_session ~flow ~turnover ~cost ~level =
  let f_low, f_high = flow
  and t_low, t_high = turnover
  and c_low, c_high = cost in
  let or_unknown = Option.value ~default:"?" in
  List.concat_map
    (fun day ->
       let entry = next_session day in
       Array.to_list c.owned
       |> List.filter (fun (o : owned) -> o.most >= level)
       |> List.map (fun (o : owned) ->
         String.concat
           "\t"
           [ Printf.sprintf "%s-%s-%s" label day o.issuer
           ; "24F"
           ; o.issuer
           ; or_unknown o.family
           ; or_unknown o.sector
           ; (match o.family with
              | None -> "?"
              | Some f -> Printf.sprintf "%s-%s-%s" label f day)
           ; day
           ; entry
           ; day
           ; "3"
           ; Printf.sprintf "%.6f" (f_low *. o.least /. t_high)
           ; Printf.sprintf "%.6f" (f_high *. o.most /. t_low)
           ; "?"
           ; "?"
           ; "1"
           ; "1"
           ; Printf.sprintf "%.1f" c_low
           ; Printf.sprintf "%.1f" c_high
           ; "yes"
           ; "yes"
           ]))
    flow_days
;;
