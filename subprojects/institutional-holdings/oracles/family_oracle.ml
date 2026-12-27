(* A deliberately simple reference for Thirteenf_family's point-in-time families (Wave 21A), written from
   thirteenf_family.mli and audit/context/2026-12-15-astra-run3-nonkalshi.md (Rank 3, step 1) without reading
   thirteenf_family.ml. Everything is recomputed from the fact list on every query: quadratic and slow on
   purpose, so that it shares no indexing or traversal with the module. Synthetic facts only. *)

module F = Thirteenf_family

(* Boundary mutants for the self-test: each reverses one rule so a differential run that cannot catch it is
   visibly too weak. *)
let mutant = ref ""
let is name = !mutant = name

let ten_digits s =
  String.length s = 10 && String.for_all (fun c -> c >= '0' && c <= '9') s
;;

(* The protected window starts at the earliest instant of the embargo date anywhere: midnight at UTC+14. *)
let embargo_instant =
  match F.parse_utc (Thirteenf.embargo_start ^ "T00:00:00Z") with
  | Some x -> x - (14 * 3600)
  | None -> failwith "embargo_start does not parse"
;;

let is_meta (f : F.fact) =
  match f.relation with
  | F.Retract _ | F.End _ -> true
  | _ -> false
;;

(* CIK fields a relation names directly. *)
let relation_ciks = function
  | F.Identifier { cik; _ } | F.Name { cik; _ } -> [ cik ]
  | F.Other_manager { filer; other = F.Ref_cik c } -> [ filer; c ]
  | F.Other_manager { filer; other = F.Ref_id _ } -> [ filer ]
  | F.Shared_discretion { a; b } | F.Separate { a; b } -> [ a; b ]
  | F.Merger { absorbed; successor } -> [ absorbed; successor ]
  | F.Retract _ | F.End _ -> []
;;

let fact_times (f : F.fact) =
  [ f.known.lo; f.known.hi ]
  @
  match f.relation with
  | F.End { at; _ } -> [ at ]
  | _ -> f.valid_from :: Option.to_list f.valid_until
;;

type built =
  | Fatal
  | Invalid
  | Built

(* What {!F.build} should do with these facts. *)
let build_verdict (facts : F.fact list) =
  if
    List.exists
      (fun f -> List.exists (fun x -> x >= embargo_instant) (fact_times f))
      facts
  then Fatal
  else (
    let find id = List.find_opt (fun (g : F.fact) -> g.id = id) facts in
    let dup (f : F.fact) =
      List.length (List.filter (fun (g : F.fact) -> g.id = f.id) facts) > 1
    in
    let bad (f : F.fact) =
      dup f
      || List.exists (fun c -> not (ten_digits c)) (relation_ciks f.relation)
      || f.known.lo > f.known.hi
      || ((not (is_meta f))
          &&
          match f.valid_until with
          | Some u -> u <= f.valid_from
          | None -> false)
      ||
      match f.relation with
      | F.Shared_discretion { a; b } -> a = b
      | F.Merger { absorbed; successor } -> absorbed = successor
      | F.Identifier { value; _ } -> value = ""
      | F.Name { name; _ } -> name = ""
      | F.Other_manager { other = F.Ref_id (_, v); _ } -> v = ""
      | F.Retract { target } ->
        (match find target with
         | None -> true
         | Some t -> is_meta t)
      | F.End { target; at } ->
        (match find target with
         | None -> true
         | Some t when is_meta t -> true
         | Some { relation = F.Name _; _ } -> true
         | Some t ->
           not
             (t.valid_from < at
              &&
              match t.valid_until with
              | None -> true
              | Some u -> at < u))
      | _ -> false
    in
    if List.exists bad facts then Invalid else Built)
;;

(* {1 One query} *)

let known t (f : F.fact) = if is "k_lo" then f.known.lo <= t else f.known.hi <= t
let possibly t (f : F.fact) = f.known.lo <= t && t < f.known.hi

type link =
  { x : string
  ; y : string
  ; core : string list (** the relation facts that make the link *)
  ; extra : string list
    (** identifier facts a resolved reference or a shared CRD rests on *)
  }

type issue_key =
  | K_unresolved of string (** the referring fact *)
  | K_ambiguous of string * string list (** the referring fact and the holders *)
  | K_collision of string * string list (** the file number and its holders *)

type error_key =
  | E_cycle of string list
  | E_successor of string * string list (** absorbed, successors *)
  | E_separation of string * string * string (** the Separate fact and its two CIKs *)
  | E_end of string * string list (** target, applied ends *)

type snapshot =
  { applied : F.fact list (** known by t, not retracted, holding at v, not metadata *)
  ; links : link list
  ; refs : (string * string * issue_key) list (** filer, fact, issue *)
  ; collisions : (string list * issue_key) list
  ; errors : (string list * error_key) list (** CIKs the error touches *)
  ; end_ciks : (string * string list) list (** a conflicting End's target and its CIKs *)
  ; possibly : F.fact list
  ; all_facts : F.fact list
  }

let sort_uniq l = List.sort_uniq compare l

let snapshot (facts : F.fact list) ~t ~v =
  let kn = List.filter (known t) facts in
  let retracted id =
    (not (is "m_retract"))
    && List.exists
         (fun (f : F.fact) ->
            match f.relation with
            | F.Retract { target } -> target = id
            | _ -> false)
         kn
  in
  let ends id =
    if is "m_end"
    then []
    else
      List.filter_map
        (fun (f : F.fact) ->
           match f.relation with
           | F.End { target; at } when target = id -> Some (f.id, at)
           | _ -> None)
        kn
  in
  let holds (f : F.fact) =
    let until =
      List.fold_left
        (fun u (_, at) ->
           Some
             (match u with
              | None -> at
              | Some u -> min u at))
        f.valid_until
        (ends f.id)
    in
    f.valid_from <= v
    &&
    match until with
    | None -> true
    | Some u -> v < u
  in
  let base = List.filter (fun f -> (not (is_meta f)) && not (retracted f.F.id)) kn in
  let applied = List.filter holds base in
  let end_conflicts =
    List.filter_map
      (fun (f : F.fact) ->
         let es = ends f.id in
         if List.length (sort_uniq (List.map snd es)) > 1
         then Some (relation_ciks f.relation, E_end (f.id, sort_uniq (List.map fst es)))
         else None)
      base
  in
  let holders scheme value =
    List.filter_map
      (fun (f : F.fact) ->
         match f.relation with
         | F.Identifier { cik; scheme = s; value = w } when s = scheme && w = value ->
           Some (cik, f.id)
         | _ -> None)
      applied
  in
  let holder_ciks scheme value = sort_uniq (List.map fst (holders scheme value)) in
  let ids_of scheme value c =
    List.filter_map
      (fun (h, id) -> if h = c then Some id else None)
      (holders scheme value)
  in
  let links = ref []
  and refs = ref [] in
  (* A reference that resolves to the filer itself joins nothing. *)
  let add x y core extra = if x <> y then links := { x; y; core; extra } :: !links in
  List.iter
    (fun (f : F.fact) ->
       match f.relation with
       | F.Shared_discretion { a; b } -> add a b [ f.id ] []
       | F.Merger { absorbed; successor } -> add absorbed successor [ f.id ] []
       | F.Other_manager { filer; other = F.Ref_cik c } -> add filer c [ f.id ] []
       | F.Other_manager { filer; other = F.Ref_id (scheme, value) } ->
         (match holder_ciks scheme value, scheme with
          | [], _ -> refs := (filer, f.id, K_unresolved f.id) :: !refs
          | [ h ], _ -> add filer h [ f.id ] (ids_of scheme value h)
          | hs, F.Crd ->
            List.iter (fun h -> add filer h [ f.id ] (ids_of scheme value h)) hs
          | hs, F.File_number ->
            if is "m_fileno"
            then List.iter (fun h -> add filer h [ f.id ] []) hs
            else refs := (filer, f.id, K_ambiguous (f.id, hs)) :: !refs)
       | F.Identifier { scheme = F.Crd; value; cik } ->
         List.iter
           (fun h ->
              if h <> cik then add cik h [] (ids_of F.Crd value cik @ ids_of F.Crd value h))
           (holder_ciks F.Crd value)
       | _ -> ())
    applied;
  let collisions =
    List.filter_map
      (fun (f : F.fact) ->
         match f.relation with
         | F.Identifier { scheme = F.File_number; value; _ } ->
           let hs = holder_ciks F.File_number value in
           if List.length hs > 1 then Some (hs, K_collision (value, hs)) else None
         | _ -> None)
      applied
    |> sort_uniq
  in
  (* Successions. *)
  let succ =
    List.filter_map
      (fun (f : F.fact) ->
         match f.relation with
         | F.Merger { absorbed; successor } -> Some (absorbed, successor, f.id)
         | _ -> None)
      applied
  in
  let successor_errors =
    sort_uniq (List.map (fun (a, _, _) -> a) succ)
    |> List.filter_map (fun a ->
      let ss =
        sort_uniq (List.filter_map (fun (x, s, _) -> if x = a then Some s else None) succ)
      in
      if List.length ss > 1 then Some (a :: ss, E_successor (a, ss)) else None)
  in
  let nodes = sort_uniq (List.concat_map (fun (a, s, _) -> [ a; s ]) succ) in
  let reach x =
    let rec go seen = function
      | [] -> seen
      | n :: rest ->
        let next =
          List.filter_map
            (fun (a, s, _) -> if a = n && not (List.mem s seen) then Some s else None)
            succ
        in
        go (sort_uniq (seen @ next)) (rest @ next)
    in
    go [] [ x ]
  in
  let on_cycle = List.filter (fun x -> List.mem x (reach x)) nodes in
  let cycle_errors =
    sort_uniq
      (List.map
         (fun x ->
            let scc =
              List.filter (fun y -> List.mem y (reach x) && List.mem x (reach y)) on_cycle
            in
            scc, E_cycle scc)
         on_cycle)
  in
  { applied
  ; links = !links
  ; refs = !refs
  ; collisions
  ; errors = end_conflicts @ successor_errors @ cycle_errors
  ; end_ciks = []
  ; possibly = List.filter (possibly t) facts
  ; all_facts = facts
  }
;;

(* The connected component of [c] over the links. *)
let component s c =
  let rec go members =
    let next =
      List.concat_map
        (fun l ->
           if List.mem l.x members && not (List.mem l.y members)
           then [ l.y ]
           else if List.mem l.y members && not (List.mem l.x members)
           then [ l.x ]
           else [])
        s.links
    in
    if next = [] then sort_uniq members else go (sort_uniq (members @ next))
  in
  go [ c ]
;;

(* Shortest path length (in links) between two CIKs, if joined. *)
let distance s a b =
  let rec go frontier seen d =
    if List.mem b frontier
    then Some d
    else if frontier = []
    then None
    else (
      let next =
        sort_uniq
          (List.concat_map
             (fun n ->
                List.filter_map
                  (fun l ->
                     if l.x = n && not (List.mem l.y seen)
                     then Some l.y
                     else if l.y = n && not (List.mem l.x seen)
                     then Some l.x
                     else None)
                  s.links)
             frontier)
      in
      go next (seen @ next) (d + 1))
  in
  go [ a ] [ a ] 0
;;

type expected =
  { members : string list
  ; core_evidence : string list (** every link fact inside the family *)
  ; extra_evidence : string list (** identifier facts those links rest on *)
  ; issues : issue_key list (** references touching the family *)
  ; collisions : issue_key list (** file-number collisions a member is party to *)
  ; errors : error_key list
  ; possibly_core : string list (** possibly known facts naming a member directly *)
  ; possibly_all : string list
  }

let expect s c =
  let members = component s c in
  let mem x = List.mem x members in
  let inside = List.filter (fun l -> mem l.x && mem l.y) s.links in
  let separations =
    if is "m_sep"
    then []
    else
      List.filter_map
        (fun (f : F.fact) ->
           match f.relation with
           | F.Separate { a; b } when distance s a b <> None ->
             Some ([ a; b ], E_separation (f.id, a, b))
           | _ -> None)
        s.applied
  in
  { members
  ; core_evidence = sort_uniq (List.concat_map (fun l -> l.core) inside)
  ; extra_evidence = sort_uniq (List.concat_map (fun l -> l.extra) inside)
  ; issues =
      sort_uniq
        (List.filter_map (fun (filer, _, k) -> if mem filer then Some k else None) s.refs)
  ; collisions =
      sort_uniq
        (List.filter_map
           (fun (hs, k) -> if List.exists mem hs then Some k else None)
           s.collisions)
  ; errors =
      sort_uniq
        (List.filter_map
           (fun (cs, e) -> if List.exists mem cs then Some e else None)
           (s.errors @ separations))
  ; possibly_core =
      sort_uniq
        (List.filter_map
           (fun (f : F.fact) ->
              if List.exists mem (relation_ciks f.relation) then Some f.id else None)
           s.possibly)
  ; possibly_all = sort_uniq (List.map (fun (f : F.fact) -> f.id) s.possibly)
  }
;;

(* {1 Names} *)

type name_expect =
  | N_unnamed
  | N_named of string
  | N_conflict of string list * string list

let name_at facts ~t ~v c =
  let s = snapshot facts ~t ~v in
  let names =
    List.filter_map
      (fun (f : F.fact) ->
         match f.relation with
         | F.Name { cik; name } when cik = c -> Some (f.valid_from, name, f.id)
         | _ -> None)
      s.applied
  in
  match List.sort (fun (a, _, _) (b, _, _) -> compare b a) names with
  | [] -> N_unnamed
  | (top, _, _) :: _ ->
    let latest = List.filter (fun (vf, _, _) -> vf = top) names in
    (match sort_uniq (List.map (fun (_, n, _) -> n) latest) with
     | [ n ] -> N_named n
     | ns -> N_conflict (ns, sort_uniq (List.map (fun (_, _, id) -> id) latest)))
;;
