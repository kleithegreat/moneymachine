(* Point-in-time 13F manager families: thirteenf_family.mli. *)

module T = Thirteenf
module S = Set.Make (String)
module M = Map.Make (String)

type scheme =
  | Crd
  | File_number

type reference =
  | Ref_cik of string
  | Ref_id of scheme * string

type relation =
  | Identifier of
      { cik : string
      ; scheme : scheme
      ; value : string
      }
  | Name of
      { cik : string
      ; name : string
      }
  | Other_manager of
      { filer : string
      ; other : reference
      }
  | Shared_discretion of
      { a : string
      ; b : string
      }
  | Merger of
      { absorbed : string
      ; successor : string
      }
  | Separate of
      { a : string
      ; b : string
      }
  | Retract of { target : string }
  | End of
      { target : string
      ; at : int
      }

type fact =
  { id : string
  ; relation : relation
  ; valid_from : int
  ; valid_until : int option
  ; known : T.availability
  ; source : string
  }

exception Invalid_fact of string

let scheme_code = function
  | Crd -> "crd"
  | File_number -> "file_number"
;;

(* Days since 1970-01-01 of a proleptic Gregorian date (as in Thirteenf). *)
let days_from_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = (if y >= 0 then y else y - 399) / 400 in
  let yoe = y - (era * 400) in
  let doy = (((153 * ((m + 9) mod 12)) + 2) / 5) + d - 1 in
  (era * 146097) + (yoe * 365) + (yoe / 4) - (yoe / 100) + doy - 719468
;;

(* The earliest instant of the embargo date in any zone: its UTC midnight less 14 hours (UTC+14), as
   Thirteenf_pairs computes it. *)
let embargo_utc =
  Scanf.sscanf T.embargo_start "%4d-%2d-%2d" (fun y m d ->
    (days_from_civil y m d * 86400) - (14 * 3600))
;;

let refuse_protected what t =
  if t >= embargo_utc
  then raise (T.Fatal (Printf.sprintf "%s reaches the protected window" what))
;;

let is_cik s = String.length s = 10 && String.for_all (fun c -> c >= '0' && c <= '9') s

let is_meta = function
  | Retract _ | End _ -> true
  | _ -> false
;;

let is_retract = function
  | Retract _ -> true
  | _ -> false
;;

let target_of = function
  | Retract { target } | End { target; _ } -> Some target
  | _ -> None
;;

(* CIKs a fact names directly (a meta fact names none of its own). *)
let direct_ciks = function
  | Identifier { cik; _ } | Name { cik; _ } -> [ cik ]
  | Other_manager { filer; other = Ref_cik c } -> [ filer; c ]
  | Other_manager { filer; other = Ref_id _ } -> [ filer ]
  | Shared_discretion { a; b } | Separate { a; b } -> [ a; b ]
  | Merger { absorbed; successor } -> [ absorbed; successor ]
  | Retract _ | End _ -> []
;;

type t =
  { facts : fact list (* sorted by id *)
  ; by_id : fact M.t
  }

let build facts =
  let bad id fmt = Printf.ksprintf (fun m -> raise (Invalid_fact (id ^ ": " ^ m))) fmt in
  (* Checked in one canonical order (by id, then the whole fact), protected-window times before anything else,
     so the error raised, and the fact it names, never depend on input order. *)
  let facts = List.sort compare facts in
  List.iter
    (fun f ->
       let what = "fact " ^ f.id in
       refuse_protected what f.known.hi;
       refuse_protected what f.valid_from;
       Option.iter (refuse_protected what) f.valid_until;
       match f.relation with
       | End { at; _ } -> refuse_protected what at
       | _ -> ())
    facts;
  let by_id =
    List.fold_left
      (fun m f ->
         if f.id = "" then raise (Invalid_fact "empty fact id");
         if M.mem f.id m then bad f.id "duplicate fact id";
         M.add f.id f m)
      M.empty
      facts
  in
  List.iter
    (fun f ->
       let id = f.id in
       if f.known.lo > f.known.hi then bad id "known interval inverted";
       (match f.valid_until with
        | Some u when u <= f.valid_from -> bad id "empty valid interval"
        | _ -> ());
       List.iter
         (fun c -> if not (is_cik c) then bad id "CIK %S is not ten digits" c)
         (direct_ciks f.relation);
       match f.relation with
       | Identifier { value = ""; _ } -> bad id "empty identifier"
       | Name { name = ""; _ } -> bad id "empty name"
       | Other_manager { other = Ref_id (_, ""); _ } -> bad id "empty reference"
       | Other_manager { filer; other = Ref_cik c } when filer = c -> bad id "self-link"
       | (Shared_discretion { a; b } | Separate { a; b }) when a = b -> bad id "self-link"
       | Merger { absorbed; successor } when absorbed = successor -> bad id "self-link"
       | Retract { target } | End { target; _ } ->
         (match M.find_opt target by_id with
          | None -> bad id "target %S missing" target
          | Some g when is_meta g.relation ->
            bad id "target %S is itself a retraction or end" target
          | Some { relation = Name _; _ } when not (is_retract f.relation) ->
            bad id "target %S is a name: a rename is a new name fact" target
          | Some g ->
            (match f.relation with
             | End { at; _ }
               when at <= g.valid_from
                    || Option.fold g.valid_until ~none:false ~some:(fun u -> at >= u) ->
               bad id "end of %S falls outside its valid interval" target
             | _ -> ()))
       | _ -> ())
    facts;
  { facts = List.map snd (M.bindings by_id); by_id }
;;

(* CIKs a fact touches: its own, or its target's. *)
let ciks_of g f =
  match target_of f.relation with
  | Some t -> direct_ciks (M.find t g.by_id).relation
  | None -> direct_ciks f.relation
;;

type error =
  | Merger_cycle of string list
  | Conflicting_successor of
      { absorbed : string
      ; successors : string list
      ; facts : string list
      }
  | Conflicting_separation of
      { separate : string
      ; path : string list
      }
  | Conflicting_end of
      { target : string
      ; ends : string list
      }

type issue =
  | Unresolved_reference of
      { fact : string
      ; reference : reference
      }
  | Ambiguous_reference of
      { fact : string
      ; reference : reference
      ; ciks : string list
      }
  | Identifier_collision of
      { scheme : scheme
      ; value : string
      ; ciks : string list
      ; facts : string list
      }

type assignment =
  { cik : string
  ; label : string
  ; members : string list
  ; evidence : string list
  ; possibly_known : string list
  }

type family =
  | Assigned of assignment
  | Ambiguous of
      { partial : assignment
      ; issues : issue list
      }
  | Invalid of error list

type name =
  | Unnamed
  | Named of string
  | Conflicting_names of
      { names : string list
      ; facts : string list
      }

(* What is known at [t] and holds at [v]. *)
type view =
  { applied : fact list (* known.hi <= t, not retracted, not meta *)
  ; possibly : fact list (* lo <= t < hi, any kind *)
  ; ends : (int * string) list M.t (* applied ends by target *)
  }

let check_times known_at valid_at =
  refuse_protected "query known time" known_at;
  refuse_protected "query valid time" valid_at
;;

let view g ~known_at:t =
  let known f = f.known.hi <= t in
  let possibly = List.filter (fun f -> f.known.lo <= t && t < f.known.hi) g.facts in
  let metas = List.filter (fun f -> known f && is_meta f.relation) g.facts in
  let retracted =
    List.fold_left
      (fun s f ->
         match f.relation with
         | Retract { target } -> S.add target s
         | _ -> s)
      S.empty
      metas
  in
  let ends =
    List.fold_left
      (fun m f ->
         match f.relation with
         | End { target; at } when not (S.mem target retracted) ->
           M.update target (fun l -> Some ((at, f.id) :: Option.value l ~default:[])) m
         | _ -> m)
      M.empty
      metas
  in
  let applied =
    List.filter
      (fun f -> known f && (not (is_meta f.relation)) && not (S.mem f.id retracted))
      g.facts
  in
  let applied_ids = S.of_list (List.map (fun f -> f.id) applied) in
  let ends = M.filter (fun target _ -> S.mem target applied_ids) ends in
  { applied; possibly; ends }
;;

let holds w v f =
  let until =
    match M.find_opt f.id w.ends with
    | None -> f.valid_until
    | Some es ->
      let e = List.fold_left (fun a (at, _) -> min a at) max_int es in
      Some (Option.fold f.valid_until ~none:e ~some:(min e))
  in
  f.valid_from <= v
  &&
  match until with
  | None -> true
  | Some u -> v < u
;;

(* One snapshot: the components and everything attributed to them. *)
type snapshot =
  { root : string -> string
  ; members : string list M.t (* by root *)
  ; evidence : S.t M.t (* by root *)
  ; possibly_by_cik : S.t M.t
  ; errors_by_cik : error list M.t
  ; issues_by_cik : issue list M.t
  }

let add_list k x m = M.update k (fun l -> Some (x :: Option.value l ~default:[])) m
let sorted_uniq l = List.sort_uniq compare l

let snapshot g ~known_at ~valid_at:v =
  check_times known_at v;
  let w = view g ~known_at in
  let live = List.filter (holds w v) w.applied in
  (* Identifier holders at [v]: (scheme, value) -> [(cik, fact)]. *)
  let holders = Hashtbl.create 64 in
  List.iter
    (fun f ->
       match f.relation with
       | Identifier { cik; scheme; value } ->
         Hashtbl.replace
           holders
           (scheme, value)
           ((cik, f.id)
            :: Option.value (Hashtbl.find_opt holders (scheme, value)) ~default:[])
       | _ -> ())
    live;
  let ciks_holding key =
    sorted_uniq (List.map fst (Option.value (Hashtbl.find_opt holders key) ~default:[]))
  in
  (* Links: (a, b, evidence). *)
  let links = ref [] in
  let link a b ev = if a <> b then links := (a, b, ev) :: !links in
  let issues = ref [] in
  let issue ciks i = issues := (ciks, i) :: !issues in
  Hashtbl.iter
    (fun (scheme, value) hs ->
       let ciks = sorted_uniq (List.map fst hs) in
       let facts = sorted_uniq (List.map snd hs) in
       match scheme, ciks with
       | _, ([] | [ _ ]) -> ()
       | Crd, c0 :: rest ->
         (* The holder list grouped by CIK once, so n holders cost n, not n squared. *)
         let ids = Hashtbl.create 16 in
         List.iter
           (fun (h, id) ->
              Hashtbl.replace
                ids
                h
                (id :: Option.value (Hashtbl.find_opt ids h) ~default:[]))
           hs;
         let ids_of c = Option.value (Hashtbl.find_opt ids c) ~default:[] in
         List.iter (fun c -> link c0 c (sorted_uniq (ids_of c0 @ ids_of c))) rest
       | File_number, _ ->
         issue ciks (Identifier_collision { scheme; value; ciks; facts }))
    holders;
  List.iter
    (fun f ->
       match f.relation with
       | Shared_discretion { a; b } | Merger { absorbed = a; successor = b } ->
         link a b [ f.id ]
       | Other_manager { filer; other = Ref_cik c } -> link filer c [ f.id ]
       | Other_manager { filer; other = Ref_id (scheme, value) as reference } ->
         (match scheme, ciks_holding (scheme, value) with
          | _, [] -> issue [ filer ] (Unresolved_reference { fact = f.id; reference })
          | _, [ c ] -> link filer c [ f.id ]
          | Crd, cs -> List.iter (fun c -> link filer c [ f.id ]) cs
          | File_number, ciks ->
            issue [ filer ] (Ambiguous_reference { fact = f.id; reference; ciks }))
       | Identifier _ | Name _ | Separate _ | Retract _ | End _ -> ())
    live;
  let links = !links in
  (* Union-find over the link endpoints. *)
  let parent = Hashtbl.create 64 in
  let rec find x =
    match Hashtbl.find_opt parent x with
    | None -> x
    | Some p when p = x -> x
    | Some p ->
      let r = find p in
      Hashtbl.replace parent x r;
      r
  in
  let union a b =
    let ra = find a
    and rb = find b in
    if ra <> rb
    then if ra < rb then Hashtbl.replace parent rb ra else Hashtbl.replace parent ra rb
  in
  List.iter
    (fun (a, b, _) ->
       if not (Hashtbl.mem parent a) then Hashtbl.replace parent a a;
       if not (Hashtbl.mem parent b) then Hashtbl.replace parent b b;
       union a b)
    links;
  let members =
    Hashtbl.fold (fun c _ m -> add_list (find c) c m) parent M.empty |> M.map sorted_uniq
  in
  let evidence =
    List.fold_left
      (fun m (a, _, ev) ->
         M.update
           (find a)
           (fun s -> Some (S.union (S.of_list ev) (Option.value s ~default:S.empty)))
           m)
      M.empty
      links
  in
  let errors = ref [] in
  let error ciks e = errors := (ciks, e) :: !errors in
  (* Succession: conflicts and cycles among live mergers. *)
  let succ =
    List.fold_left
      (fun m f ->
         match f.relation with
         | Merger { absorbed; successor } -> add_list absorbed (successor, f.id) m
         | _ -> m)
      M.empty
      live
  in
  M.iter
    (fun absorbed ss ->
       let successors = sorted_uniq (List.map fst ss) in
       if List.length successors > 1
       then
         error
           (absorbed :: successors)
           (Conflicting_successor
              { absorbed; successors; facts = sorted_uniq (List.map snd ss) }))
    succ;
  (* Tarjan's strongly connected components; any of two or more CIKs is a cycle (self-mergers are refused). *)
  let index = Hashtbl.create 16
  and low = Hashtbl.create 16
  and on_stack = Hashtbl.create 16
  and stack = ref []
  and counter = ref 0 in
  let rec strong v =
    Hashtbl.replace index v !counter;
    Hashtbl.replace low v !counter;
    incr counter;
    stack := v :: !stack;
    Hashtbl.replace on_stack v ();
    List.iter
      (fun (w, _) ->
         if not (Hashtbl.mem index w)
         then (
           strong w;
           Hashtbl.replace low v (min (Hashtbl.find low v) (Hashtbl.find low w)))
         else if Hashtbl.mem on_stack w
         then Hashtbl.replace low v (min (Hashtbl.find low v) (Hashtbl.find index w)))
      (Option.value (M.find_opt v succ) ~default:[]);
    if Hashtbl.find low v = Hashtbl.find index v
    then (
      let rec pop acc =
        match !stack with
        | [] -> acc
        | x :: rest ->
          stack := rest;
          Hashtbl.remove on_stack x;
          if x = v then x :: acc else pop (x :: acc)
      in
      match pop [] with
      | [ _ ] -> ()
      | cyc ->
        let cyc = sorted_uniq cyc in
        error cyc (Merger_cycle cyc))
  in
  M.iter (fun v _ -> if not (Hashtbl.mem index v) then strong v) succ;
  (* Separations contradicted by links: a shortest path, neighbours visited in CIK order. *)
  let adj =
    List.fold_left
      (fun m (a, b, ev) -> add_list a (b, ev) (add_list b (a, ev) m))
      M.empty
      links
    |> M.map (List.sort compare)
  in
  let path a b =
    let prev = Hashtbl.create 16 in
    Hashtbl.replace prev a None;
    let q = Queue.create () in
    Queue.add a q;
    while (not (Queue.is_empty q)) && not (Hashtbl.mem prev b) do
      let x = Queue.pop q in
      List.iter
        (fun (y, ev) ->
           if not (Hashtbl.mem prev y)
           then (
             Hashtbl.replace prev y (Some (x, ev));
             Queue.add y q))
        (Option.value (M.find_opt x adj) ~default:[])
    done;
    let rec walk y acc =
      match Hashtbl.find_opt prev y with
      | Some (Some (x, ev)) -> walk x (ev @ acc)
      | _ -> acc
    in
    walk b []
  in
  List.iter
    (fun f ->
       match f.relation with
       | Separate { a; b }
         when Hashtbl.mem parent a && Hashtbl.mem parent b && find a = find b ->
         error [ a; b ] (Conflicting_separation { separate = f.id; path = path a b })
       | _ -> ())
    live;
  (* Ends that disagree, on targets still applied. *)
  M.iter
    (fun target es ->
       match sorted_uniq (List.map fst es) with
       | [] | [ _ ] -> ()
       | _ ->
         error
           (ciks_of g (M.find target g.by_id))
           (Conflicting_end { target; ends = sorted_uniq (List.map snd es) }))
    w.ends;
  let by_cik l =
    List.fold_left
      (fun m (ciks, x) -> List.fold_left (fun m c -> add_list c x m) m (sorted_uniq ciks))
      M.empty
      l
  in
  (* A possibly-known fact is listed on every CIK it names and, for an identifier or a reference to one, on the
     current holders of that identifier, whose family it could join. A retraction or end is listed only once its
     target is at least possibly known: a target with [lo > t] is never read. *)
  let possibly_by_cik =
    List.fold_left
      (fun m f ->
         let reaches =
           match f.relation with
           | Retract { target } | End { target; _ } ->
             if (M.find target g.by_id).known.lo <= known_at then ciks_of g f else []
           | Identifier { cik; scheme; value } -> cik :: ciks_holding (scheme, value)
           | Other_manager { filer; other = Ref_id (scheme, value) } ->
             filer :: ciks_holding (scheme, value)
           | _ -> ciks_of g f
         in
         List.fold_left
           (fun m c ->
              M.update c (fun s -> Some (S.add f.id (Option.value s ~default:S.empty))) m)
           m
           reaches)
      M.empty
      w.possibly
  in
  { root = (fun c -> if Hashtbl.mem parent c then find c else c)
  ; members
  ; evidence
  ; possibly_by_cik
  ; errors_by_cik = by_cik !errors
  ; issues_by_cik = by_cik !issues
  }
;;

let family_of s cik =
  let r = s.root cik in
  let members = Option.value (M.find_opt r s.members) ~default:[ cik ] in
  let collect m =
    sorted_uniq
      (List.concat_map (fun c -> Option.value (M.find_opt c m) ~default:[]) members)
  in
  let possibly_known =
    List.fold_left
      (fun acc c ->
         S.union acc (Option.value (M.find_opt c s.possibly_by_cik) ~default:S.empty))
      S.empty
      members
    |> S.elements
  in
  let a =
    { cik
    ; label = List.hd members
    ; members
    ; evidence = S.elements (Option.value (M.find_opt r s.evidence) ~default:S.empty)
    ; possibly_known
    }
  in
  match collect s.errors_by_cik, collect s.issues_by_cik with
  | (_ :: _ as es), _ -> Invalid es
  | [], (_ :: _ as issues) -> Ambiguous { partial = a; issues }
  | [], [] -> Assigned a
;;

let family_at g ~known_at ?(valid_at = known_at) cik =
  if not (is_cik cik) then invalid_arg "Thirteenf_family.family_at: CIK is not ten digits";
  family_of (snapshot g ~known_at ~valid_at) cik
;;

let families_at g ~known_at ?(valid_at = known_at) ciks =
  List.iter
    (fun c ->
       if not (is_cik c)
       then invalid_arg "Thirteenf_family.families_at: CIK is not ten digits")
    ciks;
  let s = snapshot g ~known_at ~valid_at in
  (* One family per component: a large family costs its size once, not once per member. *)
  let by_root = Hashtbl.create 64 in
  List.map
    (fun c ->
       let r = s.root c in
       let f =
         match Hashtbl.find_opt by_root r with
         | Some f -> f
         | None ->
           let f = family_of s c in
           Hashtbl.replace by_root r f;
           f
       in
       ( c
       , match f with
         | Assigned a -> Assigned { a with cik = c }
         | Ambiguous x -> Ambiguous { x with partial = { x.partial with cik = c } }
         | Invalid _ -> f ))
    (sorted_uniq ciks)
;;

type label =
  | Label of string
  | Unlabeled of family

(* A CIK's family, issues, errors and possibly known facts are read only from facts that touch it through some
   chain of links, shared identifiers, references, separations, retractions or ends. So the facts split into
   independent parts (the connected components of that "may ever touch" relation, over CIKs and identifier
   values), and a snapshot of one part answers that part's CIKs exactly as a snapshot of the whole graph would.
   Within a part, a snapshot reads its instant only through comparisons [c <= t] and [t < c] with the part's
   known bounds, valid bounds and end times, so instants with the same count of such times at or before them
   (one epoch of the part) have equal answers. Each (part, epoch) asked is reduced once to a table of the CIKs
   whose answer is not their own CIK as label, and the snapshot is dropped. Each instant is still answered from
   its own epoch, never from a later one; the work is one snapshot of a part per epoch of that part asked, so it
   grows with the parts' sizes, not with the whole graph times the number of epochs. *)
let label_change_instants g =
  List.concat_map
    (fun f ->
       let ends =
         match f.relation with
         | End { at; _ } -> [ at ]
         | _ -> []
       in
       (f.known.hi :: f.valid_from :: Option.to_list f.valid_until) @ ends)
    g.facts
  |> List.sort_uniq compare
;;

type node =
  | Node_cik of string
  | Node_key of scheme * string

(* The nodes a fact touches; a retraction or end touches its target's. *)
let rec nodes_of g f =
  match f.relation with
  | Identifier { cik; scheme; value } -> [ Node_cik cik; Node_key (scheme, value) ]
  | Other_manager { filer; other = Ref_id (scheme, value) } ->
    [ Node_cik filer; Node_key (scheme, value) ]
  | Retract { target } | End { target; _ } -> nodes_of g (M.find target g.by_id)
  | r -> List.map (fun c -> Node_cik c) (direct_ciks r)
;;

let label_lookup g =
  (* Parts: union-find over nodes. *)
  let parent = Hashtbl.create 256 in
  let rec find x =
    match Hashtbl.find_opt parent x with
    | None -> x
    | Some p when p = x -> x
    | Some p ->
      let r = find p in
      Hashtbl.replace parent x r;
      r
  in
  let union a b =
    let ra = find a
    and rb = find b in
    if ra <> rb then Hashtbl.replace parent ra rb
  in
  let touched = List.map (fun f -> f, nodes_of g f) g.facts in
  List.iter
    (fun (_, ns) ->
       match ns with
       | [] -> ()
       | n :: rest ->
         if not (Hashtbl.mem parent n) then Hashtbl.replace parent n n;
         List.iter
           (fun m ->
              if not (Hashtbl.mem parent m) then Hashtbl.replace parent m m;
              union n m)
           rest)
    touched;
  (* Each part's facts, kept in id order, and its sorted epoch times. *)
  let part_facts = Hashtbl.create 64 in
  List.iter
    (fun (f, ns) ->
       match ns with
       | [] -> ()
       | n :: _ ->
         let r = find n in
         Hashtbl.replace
           part_facts
           r
           (f :: Option.value (Hashtbl.find_opt part_facts r) ~default:[]))
    (List.rev touched);
  let parts = Hashtbl.create 64 in
  let part r =
    match Hashtbl.find_opt parts r with
    | Some p -> p
    | None ->
      let facts = Option.value (Hashtbl.find_opt part_facts r) ~default:[] in
      let times =
        List.concat_map
          (fun f ->
             let ends =
               match f.relation with
               | End { at; _ } -> [ at ]
               | _ -> []
             in
             (f.known.lo :: f.known.hi :: f.valid_from :: Option.to_list f.valid_until)
             @ ends)
          facts
        |> List.sort_uniq compare
        |> Array.of_list
      in
      let p = { g with facts }, times, Hashtbl.create 8 in
      Hashtbl.replace parts r p;
      p
  in
  (* The number of [times] at or before [t]. *)
  let epoch times t =
    let lo = ref 0
    and hi = ref (Array.length times) in
    while !lo < !hi do
      let mid = (!lo + !hi) / 2 in
      if times.(mid) <= t then lo := mid + 1 else hi := mid
    done;
    !lo
  in
  let answer c = function
    | Assigned a -> if a.label = c then None else Some (Label a.label)
    | Ambiguous x ->
      Some (Unlabeled (Ambiguous { x with partial = { x.partial with cik = c } }))
    | Invalid _ as f -> Some (Unlabeled f)
  in
  let table sub ~known_at =
    let s = snapshot sub ~known_at ~valid_at:known_at in
    let t = Hashtbl.create 16 in
    let add c f = Option.iter (Hashtbl.replace t c) (answer c f) in
    M.iter
      (fun root members ->
         let f = family_of s root in
         List.iter (fun c -> add c f) members)
      s.members;
    let lone c = if not (M.mem (s.root c) s.members) then add c (family_of s c) in
    M.iter (fun c _ -> lone c) s.issues_by_cik;
    M.iter (fun c _ -> lone c) s.errors_by_cik;
    t
  in
  fun ~known_at cik ->
    if not (is_cik cik)
    then invalid_arg "Thirteenf_family.label_lookup: CIK is not ten digits";
    check_times known_at known_at;
    let n = Node_cik cik in
    if not (Hashtbl.mem parent n)
    then Label cik
    else (
      let sub, times, tables = part (find n) in
      let e = epoch times known_at in
      let t =
        match Hashtbl.find_opt tables e with
        | Some t -> t
        | None ->
          let t = table sub ~known_at in
          Hashtbl.replace tables e t;
          t
      in
      match Hashtbl.find_opt t cik with
      | Some l -> l
      | None -> Label cik)
;;

let labels_at g ~known_at ?valid_at ciks =
  List.fold_right
    (fun (c, f) (ok, other) ->
       match f with
       | Assigned a -> (c, a.label) :: ok, other
       | f -> ok, (c, f) :: other)
    (families_at g ~known_at ?valid_at ciks)
    ([], [])
;;

let name_at g ~known_at ?(valid_at = known_at) cik =
  if not (is_cik cik) then invalid_arg "Thirteenf_family.name_at: CIK is not ten digits";
  check_times known_at valid_at;
  let w = view g ~known_at in
  let names =
    List.filter_map
      (fun f ->
         match f.relation with
         | Name { cik = c; name } when c = cik && holds w valid_at f ->
           Some (f.valid_from, name, f.id)
         | _ -> None)
      w.applied
  in
  match names with
  | [] -> Unnamed
  | _ ->
    let latest = List.fold_left (fun a (v, _, _) -> max a v) min_int names in
    let top = List.filter (fun (v, _, _) -> v = latest) names in
    (match sorted_uniq (List.map (fun (_, n, _) -> n) top) with
     | [ n ] -> Named n
     | names ->
       Conflicting_names
         { names; facts = sorted_uniq (List.map (fun (_, _, id) -> id) top) })
;;

type duplicate =
  { exact : bool
  ; ciks : string list
  ; families : string list
  ; positions : int
  }

let duplicate_portfolios ~family portfolios =
  let seen = Hashtbl.create 64 in
  List.iter
    (fun (c, _) ->
       if Hashtbl.mem seen c
       then invalid_arg "Thirteenf_family.duplicate_portfolios: CIK listed twice";
       Hashtbl.replace seen c ())
    portfolios;
  let rows = List.filter (fun (_, h) -> h <> []) portfolios in
  let exact_key h =
    String.concat "\n" (List.map (fun (c, s) -> c ^ "\t" ^ s) (List.sort compare h))
  in
  let cusips h = sorted_uniq (List.map fst h) in
  let group key =
    List.fold_left (fun m (c, h) -> add_list (key h) c m) M.empty rows
    |> M.map sorted_uniq
  in
  let exact = group exact_key in
  let by_cusips = group (fun h -> String.concat "\n" (cusips h)) in
  let exact_of = Hashtbl.create 64 in
  M.iter (fun k cs -> List.iter (fun c -> Hashtbl.replace exact_of c k) cs) exact;
  let label c =
    match family c with
    | Assigned a -> a.label
    | Ambiguous _ | Invalid _ -> "?" ^ c
  in
  let report is_exact positions ciks =
    let families = sorted_uniq (List.map label ciks) in
    if List.length ciks > 1 && List.length families > 1
    then Some { exact = is_exact; ciks; families; positions }
    else None
  in
  let by_cik = Hashtbl.create 64 in
  List.iter (fun (c, h) -> Hashtbl.replace by_cik c h) rows;
  let holdings c = Hashtbl.find by_cik c in
  let exacts =
    M.fold
      (fun _ ciks acc ->
         match report true (List.length (cusips (holdings (List.hd ciks)))) ciks with
         | Some d -> d :: acc
         | None -> acc)
      exact
      []
  in
  let sets =
    M.fold
      (fun k ciks acc ->
         (* Only when the shares differ somewhere in the group; an exact group says the rest. *)
         let distinct = sorted_uniq (List.map (Hashtbl.find exact_of) ciks) in
         if List.length distinct < 2
         then acc
         else (
           match report false (List.length (String.split_on_char '\n' k)) ciks with
           | Some d -> d :: acc
           | None -> acc))
      by_cusips
      []
  in
  List.sort (fun x y -> compare (x.ciks, x.exact) (y.ciks, y.exact)) (exacts @ sets)
;;

(* Fact TSV. A row that cannot be read is fatal, never skipped: a dropped retraction or end would silently revive
   its target. *)

let fact_columns =
  [ "FACT_ID"
  ; "KIND"
  ; "SUBJECT"
  ; "OBJECT"
  ; "VALID_FROM"
  ; "VALID_UNTIL"
  ; "KNOWN_BASIS"
  ; "KNOWN_LO"
  ; "KNOWN_HI"
  ; "SOURCE"
  ]
;;

let fact_kinds =
  [ "identifier_crd"
  ; "identifier_file_number"
  ; "name"
  ; "other_manager_cik"
  ; "other_manager_crd"
  ; "other_manager_file_number"
  ; "shared_discretion"
  ; "merger"
  ; "separate"
  ; "retract"
  ; "end"
  ]
;;

(* Strictly YYYY-MM-DDTHH:MM:SSZ: every digit position checked by hand, so no sign, underscore or short field
   slips through a numeric conversion. *)
let parse_utc s =
  let digit i = s.[i] >= '0' && s.[i] <= '9' in
  let num i n = int_of_string (String.sub s i n) in
  if
    String.length s = 20
    && List.for_all digit [ 0; 1; 2; 3; 5; 6; 8; 9; 11; 12; 14; 15; 17; 18 ]
    && s.[4] = '-'
    && s.[7] = '-'
    && s.[10] = 'T'
    && s.[13] = ':'
    && s.[16] = ':'
    && s.[19] = 'Z'
    && T.parse_date (String.sub s 0 10) <> None
  then (
    let h = num 11 2
    and mi = num 14 2
    and se = num 17 2 in
    if h < 24 && mi < 60 && se < 60
    then
      Some
        ((days_from_civil (num 0 4) (num 5 2) (num 8 2) * 86400)
         + (h * 3600)
         + (mi * 60)
         + se)
    else None)
  else None
;;

let load_facts (source : T.source) =
  let line = ref 0 in
  let next () =
    let rec go () =
      match source () with
      | None -> None
      | Some l ->
        incr line;
        let l =
          if String.ends_with ~suffix:"\r" l
          then String.sub l 0 (String.length l - 1)
          else l
        in
        if l = "" then go () else Some l
    in
    go ()
  in
  let bad fmt =
    Printf.ksprintf
      (fun m -> raise (Invalid_fact (Printf.sprintf "line %d: %s" !line m)))
      fmt
  in
  let header =
    match next () with
    | None -> bad "empty input, no header"
    | Some h ->
      let h =
        if String.starts_with ~prefix:"\xef\xbb\xbf" h
        then String.sub h 3 (String.length h - 3)
        else h
      in
      String.split_on_char '\t' h |> List.map String.trim
  in
  if List.sort compare header <> List.sort compare fact_columns
  then bad "header must be exactly %s" (String.concat "," fact_columns);
  let rec rows acc =
    match next () with
    | None -> List.rev acc
    | Some l ->
      let fields = String.split_on_char '\t' l |> List.map String.trim in
      if List.length fields <> List.length header
      then bad "%d fields" (List.length fields);
      let get k = List.assoc k (List.combine header fields) in
      let time k =
        match parse_utc (get k) with
        | Some t -> t
        | None -> bad "%s %S is not YYYY-MM-DDTHH:MM:SSZ" k (get k)
      in
      let cik k =
        let v = get k in
        if
          v <> ""
          && String.length v <= 10
          && String.for_all (fun c -> c >= '0' && c <= '9') v
        then Printf.sprintf "%010d" (int_of_string v)
        else bad "%s %S is not a CIK" k v
      in
      let kind = get "KIND" in
      let subject () = cik "SUBJECT" in
      let obj = get "OBJECT" in
      let relation =
        match kind with
        | "identifier_crd" -> Identifier { cik = subject (); scheme = Crd; value = obj }
        | "identifier_file_number" ->
          Identifier { cik = subject (); scheme = File_number; value = obj }
        | "name" -> Name { cik = subject (); name = obj }
        | "other_manager_cik" ->
          Other_manager { filer = subject (); other = Ref_cik (cik "OBJECT") }
        | "other_manager_crd" ->
          Other_manager { filer = subject (); other = Ref_id (Crd, obj) }
        | "other_manager_file_number" ->
          Other_manager { filer = subject (); other = Ref_id (File_number, obj) }
        | "shared_discretion" -> Shared_discretion { a = subject (); b = cik "OBJECT" }
        | "merger" -> Merger { absorbed = subject (); successor = cik "OBJECT" }
        | "separate" -> Separate { a = subject (); b = cik "OBJECT" }
        | ("retract" | "end") when get "SUBJECT" <> "" || get "VALID_UNTIL" <> "" ->
          bad "%s takes no SUBJECT or VALID_UNTIL" kind
        | "retract" -> Retract { target = obj }
        | "end" -> End { target = obj; at = time "VALID_FROM" }
        | k -> bad "KIND %S is not one of %s" k (String.concat "," fact_kinds)
      in
      let basis =
        match get "KNOWN_BASIS" with
        | "local_receipt" -> T.Local_receipt
        | "edgar_acceptance" -> T.Edgar_acceptance
        | "filing_date_proxy" -> T.Filing_date_proxy
        | b -> bad "KNOWN_BASIS %S" b
      in
      let lo = time "KNOWN_LO"
      and hi = time "KNOWN_HI" in
      (match basis with
       | (T.Local_receipt | T.Edgar_acceptance) when lo <> hi ->
         bad "a point basis needs KNOWN_LO = KNOWN_HI"
       | _ -> ());
      let f =
        { id = get "FACT_ID"
        ; relation
        ; valid_from = time "VALID_FROM"
        ; valid_until =
            (if get "VALID_UNTIL" = "" then None else Some (time "VALID_UNTIL"))
        ; known = { basis; lo; hi }
        ; source = get "SOURCE"
        }
      in
      rows (f :: acc)
  in
  rows []
;;

let reference_to_json = function
  | Ref_cik c -> `Assoc [ "cik", `String c ]
  | Ref_id (s, v) -> `Assoc [ "scheme", `String (scheme_code s); "value", `String v ]
;;

let strings l = `List (List.map (fun s -> `String s) l)

let error_to_json = function
  | Merger_cycle ciks -> `Assoc [ "error", `String "merger_cycle"; "ciks", strings ciks ]
  | Conflicting_successor { absorbed; successors; facts } ->
    `Assoc
      [ "error", `String "conflicting_successor"
      ; "absorbed", `String absorbed
      ; "successors", strings successors
      ; "facts", strings facts
      ]
  | Conflicting_separation { separate; path } ->
    `Assoc
      [ "error", `String "conflicting_separation"
      ; "separate", `String separate
      ; "path", strings path
      ]
  | Conflicting_end { target; ends } ->
    `Assoc
      [ "error", `String "conflicting_end"
      ; "target", `String target
      ; "ends", strings ends
      ]
;;

let issue_to_json = function
  | Unresolved_reference { fact; reference } ->
    `Assoc
      [ "issue", `String "unresolved_reference"
      ; "fact", `String fact
      ; "reference", reference_to_json reference
      ]
  | Ambiguous_reference { fact; reference; ciks } ->
    `Assoc
      [ "issue", `String "ambiguous_reference"
      ; "fact", `String fact
      ; "reference", reference_to_json reference
      ; "ciks", strings ciks
      ]
  | Identifier_collision { scheme; value; ciks; facts } ->
    `Assoc
      [ "issue", `String "identifier_collision"
      ; "scheme", `String (scheme_code scheme)
      ; "value", `String value
      ; "ciks", strings ciks
      ; "facts", strings facts
      ]
;;

let assignment_fields a =
  [ "cik", `String a.cik
  ; "label", `String a.label
  ; "members", strings a.members
  ; "evidence", strings a.evidence
  ; "possibly_known", strings a.possibly_known
  ]
;;

let family_to_json = function
  | Assigned a -> `Assoc (("status", `String "assigned") :: assignment_fields a)
  | Ambiguous { partial; issues } ->
    `Assoc
      ((("status", `String "ambiguous") :: assignment_fields partial)
       @ [ "issues", `List (List.map issue_to_json issues) ])
  | Invalid es ->
    `Assoc [ "status", `String "invalid"; "errors", `List (List.map error_to_json es) ]
;;

let duplicate_to_json d =
  `Assoc
    [ "exact", `Bool d.exact
    ; "ciks", strings d.ciks
    ; "families", strings d.families
    ; "positions", `Int d.positions
    ]
;;
