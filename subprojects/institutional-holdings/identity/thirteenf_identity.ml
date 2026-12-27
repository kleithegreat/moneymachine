(* See thirteenf_identity.mli. *)

module P = Thirteenf_pairs
module G = Thirteenf_gates
module SM = Map.Make (String)
module SS = Set.Make (String)

type basis =
  | Label_at_decision
  | Snapshot of int
  | Lineage

let basis_code = function
  | Label_at_decision -> "label_at_decision"
  | Snapshot t -> "snapshot@" ^ Thirteenf.iso_of_utc t
  | Lineage -> "lineage"
;;

type instability = G.label_instability =
  { split_labels : (string * string list list) list
  ; moved_ciks : (string * string list) list
  }

let instability = G.label_instability
let add k v m = SM.update k (fun l -> Some (v :: Option.value l ~default:[])) m
let uniq l = List.sort_uniq compare l

type attributed =
  { basis : basis
  ; attribution : G.attribution list
  ; families : (string * string list) list
  ; later_knowledge : bool
  }

type problem =
  | Unstable_labels of instability
  | No_family_at_snapshot of
      { issuer : string
      ; ciks : string list
      }

(* [identify e f]: the identities of one event's family [f] (a snapshot may split it). *)
let assemble basis ~later_knowledge identify (events : P.event list) =
  let members = ref SM.empty in
  let attribution =
    List.map
      (fun (e : P.event) ->
         let ids =
           List.concat_map
             (fun (f : P.family_vote) ->
                List.map
                  (fun (id, cik) ->
                     members := add id cik !members;
                     id)
                  (identify e f))
             e.families
         in
         { G.a_issuer = e.issuer; families = uniq ids; day = e.filing_day })
      events
  in
  { basis; attribution; families = SM.bindings (SM.map uniq !members); later_knowledge }
;;

let is_cik s = String.length s = 10 && String.for_all (fun c -> c >= '0' && c <= '9') s

let attribute
      ?(label_is_cik = true)
      basis
      ~(families : P.families)
      (events : P.event list)
  =
  match basis with
  | Label_at_decision ->
    let i = instability events in
    if i.split_labels <> [] || i.moved_ciks <> []
    then Error (Unstable_labels i)
    else
      Ok
        (assemble
           basis
           ~later_knowledge:false
           (fun _ (f : P.family_vote) -> List.map (fun c -> f.f_label, c) f.f_ciks)
           events)
  | Snapshot at ->
    let label = Hashtbl.create 64 in
    let find cik =
      match Hashtbl.find_opt label cik with
      | Some l -> l
      | None ->
        let l = families ~known_at:at cik in
        Hashtbl.replace label cik l;
        l
    in
    let unlabelled =
      List.filter_map
        (fun (e : P.event) ->
           match
             List.concat_map
               (fun (f : P.family_vote) ->
                  List.filter
                    (fun c ->
                       match find c with
                       | P.Family _ -> false
                       | P.Unlabeled | P.Conflicting -> true)
                    f.f_ciks)
               e.families
           with
           | [] -> None
           | ciks -> Some (No_family_at_snapshot { issuer = e.issuer; ciks = uniq ciks }))
        events
    in
    (match unlabelled with
     | p :: _ -> Error p
     | [] ->
       Ok
         (assemble
            basis
            ~later_knowledge:(List.exists (fun (e : P.event) -> e.decided_at < at) events)
            (fun _ (f : P.family_vote) ->
               List.map
                 (fun c ->
                    match find c with
                    | P.Family l -> l, c
                    | P.Unlabeled | P.Conflicting -> assert false)
                 f.f_ciks)
            events))
  | Lineage ->
    let parent = Hashtbl.create 64 in
    let rec root x =
      match Hashtbl.find_opt parent x with
      | None ->
        Hashtbl.replace parent x x;
        x
      | Some p when p = x -> x
      | Some p ->
        let r = root p in
        Hashtbl.replace parent x r;
        r
    in
    let join a b =
      let a = root a
      and b = root b in
      if a <> b then Hashtbl.replace parent (max a b) (min a b)
    in
    let nodes (f : P.family_vote) =
      if label_is_cik && is_cik f.f_label then f.f_label :: f.f_ciks else f.f_ciks
    in
    let each g =
      List.iter
        (fun (e : P.event) ->
           List.iter
             (fun f ->
                match nodes f with
                | [] -> ()
                | x :: rest -> g x rest)
             e.families)
        events
    in
    each (fun x rest -> List.iter (join x) rest);
    (* A family wider at one decision than what that decision alone showed was joined by another one. *)
    let widened =
      let own = Hashtbl.create 64 in
      List.exists
        (fun (e : P.event) ->
           List.exists
             (fun (f : P.family_vote) ->
                let r = root (List.hd f.f_ciks) in
                match Hashtbl.find_opt own r with
                | None ->
                  Hashtbl.replace own r f.f_label;
                  false
                | Some l -> l <> f.f_label)
             e.families)
        events
    in
    Ok
      (assemble
         basis
         ~later_knowledge:widened
         (fun _ (f : P.family_vote) -> List.map (fun c -> root c, c) f.f_ciks)
         events)
;;

(* --- Size ---------------------------------------------------------------------------------------------- *)

type measure =
  | Decisions
  | Voting_filers
  | Rows
  | Pivotal_decisions

let measures = [ Decisions; Voting_filers; Rows; Pivotal_decisions ]

let measure_code = function
  | Decisions -> "decisions"
  | Voting_filers -> "voting_filers"
  | Rows -> "rows"
  | Pivotal_decisions -> "pivotal_decisions"
;;

type ranking =
  { measure : measure
  ; order : (string * int) list
  ; top : string list
  ; tied_at_cutoff : bool
  }

let rankings ~threshold a (events : P.event list) =
  if threshold < 1 then invalid_arg "Thirteenf_identity.rankings: threshold";
  let identity =
    List.fold_left
      (fun m (id, ciks) -> List.fold_left (fun m c -> add c id m) m ciks)
      SM.empty
      a.families
  in
  let by_event =
    List.fold_left
      (fun m (x : G.attribution) -> SM.add x.a_issuer x.families m)
      SM.empty
      a.attribution
  in
  let sum count =
    let t = Hashtbl.create 64 in
    List.iter (fun (id, _) -> Hashtbl.replace t id 0) a.families;
    List.iter
      (fun e ->
         List.iter
           (fun (id, n) ->
              Hashtbl.replace t id (n + Option.value (Hashtbl.find_opt t id) ~default:0))
           (count e))
      events;
    Hashtbl.fold (fun id n l -> (id, n) :: l) t []
  in
  (* An event family's identities: those of its CIKs that the event was attributed to. *)
  let ids (e : P.event) (f : P.family_vote) =
    let here = SM.find e.issuer by_event in
    uniq
      (List.concat_map
         (fun c ->
            List.filter
              (fun id -> List.mem id here)
              (Option.value (SM.find_opt c identity) ~default:[]))
         f.f_ciks)
  in
  let score = function
    | Decisions -> sum (fun e -> List.map (fun id -> id, 1) (SM.find e.issuer by_event))
    | Voting_filers -> List.map (fun (id, ciks) -> id, List.length ciks) a.families
    | Rows ->
      sum (fun e ->
        List.concat_map
          (fun (f : P.family_vote) -> List.map (fun id -> id, f.f_rows) (ids e f))
          e.families)
    | Pivotal_decisions ->
      sum (fun e ->
        let net = e.breadth.up - e.breadth.down in
        let value (f : P.family_vote) =
          match f.f_vote with
          | P.Vote_up -> 1
          | P.Vote_down -> -1
          | P.Vote_zero | P.Vote_split -> 0
        in
        let per =
          List.fold_left
            (fun m f ->
               List.fold_left
                 (fun m id ->
                    SM.update id (fun v -> Some (value f + Option.value v ~default:0)) m)
                 m
                 (ids e f))
            SM.empty
            e.families
        in
        SM.bindings per
        |> List.filter_map (fun (id, v) ->
          if abs (net - v) < threshold then Some (id, 1) else None))
  in
  List.map
    (fun measure ->
       let order =
         List.sort (fun (a, x) (b, y) -> compare (y, a) (x, b)) (score measure)
       in
       let n = G.removed_families in
       { measure
       ; order
       ; top = List.filteri (fun i _ -> i < n) (List.map fst order)
       ; tied_at_cutoff =
           (match List.nth_opt order (n - 1), List.nth_opt order n with
            | Some (_, x), Some (_, y) -> x = y
            | _ -> false)
       })
    measures
;;

(* --- JSON ---------------------------------------------------------------------------------------------- *)

let strings l = `List (List.map (fun s -> `String s) l)

let instability_to_json i =
  `Assoc
    [ ( "split_labels"
      , `Assoc
          (List.map (fun (l, sets) -> l, `List (List.map strings sets)) i.split_labels) )
    ; "moved_ciks", `Assoc (List.map (fun (c, ls) -> c, strings ls) i.moved_ciks)
    ]
;;

let problem_to_json = function
  | Unstable_labels i -> `Assoc [ "unstable_labels", instability_to_json i ]
  | No_family_at_snapshot { issuer; ciks } ->
    `Assoc
      [ "no_family_at_snapshot", `Assoc [ "issuer", `String issuer; "ciks", strings ciks ]
      ]
;;

let attributed_to_json a =
  `Assoc
    [ "basis", `String (basis_code a.basis)
    ; "later_knowledge", `Bool a.later_knowledge
    ; "families", `Int (List.length a.families)
    ; ( "families_with_several_filers"
      , `Assoc
          (List.filter_map
             (fun (id, ciks) ->
                if List.length ciks > 1 then Some (id, strings ciks) else None)
             a.families) )
    ]
;;

let ranking_to_json r =
  `Assoc
    [ "measure", `String (measure_code r.measure)
    ; ( "top"
      , `List
          (List.map
             (fun id ->
                `Assoc [ "family", `String id; "count", `Int (List.assoc id r.order) ])
             r.top) )
    ; "tied_at_cutoff", `Bool r.tied_at_cutoff
    ]
;;
