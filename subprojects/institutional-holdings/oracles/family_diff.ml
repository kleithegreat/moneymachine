(* Differential test of Thirteenf_family against Family_oracle (Wave 21A) on seeded synthetic facts: invented
   CIKs, CRDs, file numbers and names, all dated in 2025, far from the protected window. Every mismatch is
   shrunk to a minimal fact list and printed with its seed. Hard checks fail the run; reading choices the
   interface leaves open are counted and listed, never silently accepted. Usage: family_diff [--cases N]
   [--seed S] [--self-test]. *)

module F = Thirteenf_family
module O = Family_oracle

let tally : (string, int) Hashtbl.t = Hashtbl.create 64

let bump k =
  Hashtbl.replace tally k (1 + Option.value (Hashtbl.find_opt tally k) ~default:0)
;;

let range st lo hi = lo + Random.State.int st (hi - lo + 1)
let chance st p = Random.State.float st 1.0 < p
let pick st a = a.(Random.State.int st (Array.length a))
let cik n = Printf.sprintf "%010d" n
let ciks = Array.init 5 (fun i -> cik (1001 + i))
let day n = 1735689600 + (n * 86400)
let sort_uniq = O.sort_uniq

(* {1 Generation} *)

let gen_known st =
  let d = day (range st 0 10) + range st 0 2 in
  if chance st 0.7
  then { Thirteenf.basis = Thirteenf.Local_receipt; lo = d; hi = d }
  else
    { Thirteenf.basis = Thirteenf.Filing_date_proxy
    ; lo = d
    ; hi = d + (range st 1 3 * 86400)
    }
;;

let gen_facts st =
  let n = range st 0 12 in
  let facts = ref [] in
  for i = 0 to n - 1 do
    let id = Printf.sprintf "f%02d" i in
    let c () = pick st ciks in
    let two () =
      let a = c () in
      a, pick st (Array.of_list (List.filter (( <> ) a) (Array.to_list ciks)))
    in
    let crd () = pick st [| "C1"; "C2"; "C9" |] in
    let fno () = pick st [| "028-1"; "028-2"; "028-9" |] in
    let bases = List.filter (fun f -> not (O.is_meta f)) !facts in
    let valid_from = day (range st 0 6) in
    let valid_until =
      if chance st 0.6 then None else Some (valid_from + (range st 1 6 * 86400))
    in
    let relation =
      match range st 0 11 with
      | 0 | 1 ->
        if chance st 0.5
        then F.Identifier { cik = c (); scheme = F.Crd; value = crd () }
        else F.Identifier { cik = c (); scheme = F.File_number; value = fno () }
      | 2 -> F.Name { cik = c (); name = pick st [| "Alpha LP"; "Beta LLC"; "Gamma" |] }
      | 3 | 4 ->
        let filer, other = two () in
        F.Other_manager
          { filer
          ; other =
              (match range st 0 2 with
               | 0 -> F.Ref_cik other
               | 1 -> F.Ref_id (F.Crd, crd ())
               | _ -> F.Ref_id (F.File_number, fno ()))
          }
      | 5 | 6 ->
        let a, b = two () in
        F.Shared_discretion { a; b }
      | 7 ->
        let absorbed, successor = two () in
        F.Merger { absorbed; successor }
      | 8 ->
        let a, b = two () in
        F.Separate { a; b }
      | 9 when bases <> [] -> F.Retract { target = (pick st (Array.of_list bases)).id }
      | _ ->
        let endable =
          List.filter
            (fun (f : F.fact) ->
               match f.relation with
               | F.Name _ -> false
               | _ -> f.valid_until = None || f.valid_until > Some (f.valid_from + 1))
            bases
        in
        if endable = []
        then (
          let a, b = two () in
          F.Shared_discretion { a; b })
        else (
          let t = pick st (Array.of_list endable) in
          let hi = Option.value t.valid_until ~default:(t.valid_from + (8 * 86400)) in
          let at =
            if chance st 0.5
            then t.valid_from + 1 + Random.State.int st (hi - t.valid_from - 1)
            else min (hi - 1) (t.valid_from + (range st 1 4 * 86400))
          in
          F.End { target = t.id; at })
    in
    let valid_from, valid_until =
      match relation with
      | F.End { at; _ } -> at, None
      | _ -> valid_from, valid_until
    in
    facts
    := { F.id
       ; relation
       ; valid_from
       ; valid_until
       ; known = gen_known st
       ; source = "synthetic"
       }
       :: !facts
  done;
  let facts = List.rev !facts in
  (* Inject one malformed fact or one protected-window time now and then. *)
  let corrupt (f : F.fact) =
    match range st 0 8 with
    | 0 -> { f with relation = F.Shared_discretion { a = "123"; b = ciks.(0) } }
    | 1 -> { f with known = { f.known with lo = f.known.hi + 1 } }
    | 2 ->
      { f with
        relation = F.Shared_discretion { a = ciks.(1); b = ciks.(1) }
      ; valid_until = None
      }
    | 3 -> { f with relation = F.Name { cik = ciks.(2); name = "" }; valid_until = None }
    | 4 -> { f with relation = F.Retract { target = "missing" } }
    | 5 ->
      { f with
        relation = F.Identifier { cik = ciks.(3); scheme = F.Crd; value = "C1" }
      ; valid_until = Some f.valid_from
      }
    | 6 -> { f with id = "f00" }
    | 7 -> { f with known = { f.known with hi = O.embargo_instant + range st 0 86400 } }
    | _ ->
      { f with
        relation = F.End { target = "f00"; at = day 40 }
      ; valid_from = day 40
      ; valid_until = None
      }
  in
  if facts <> [] && chance st 0.08
  then (
    let k = Random.State.int st (List.length facts) in
    List.mapi (fun i f -> if i = k then corrupt f else f) facts)
  else facts
;;

(* {1 Comparison} *)

let issue_key : F.issue -> O.issue_key = function
  | F.Unresolved_reference { fact; _ } -> O.K_unresolved fact
  | F.Ambiguous_reference { fact; ciks; _ } -> O.K_ambiguous (fact, ciks)
  | F.Identifier_collision { value; ciks; _ } -> O.K_collision (value, ciks)
;;

let show_issue = function
  | O.K_unresolved f -> "unresolved " ^ f
  | O.K_ambiguous (f, cs) -> Printf.sprintf "ambiguous %s [%s]" f (String.concat " " cs)
  | O.K_collision (v, cs) -> Printf.sprintf "collision %s [%s]" v (String.concat " " cs)
;;

let show_error = function
  | O.E_cycle cs -> "cycle [" ^ String.concat " " cs ^ "]"
  | O.E_successor (a, ss) ->
    Printf.sprintf "successors of %s [%s]" a (String.concat " " ss)
  | O.E_separation (f, _, _) -> "separation " ^ f
  | O.E_end (t, es) -> Printf.sprintf "ends of %s [%s]" t (String.concat " " es)
;;

let error_key (s : O.snapshot) : F.error -> O.error_key = function
  | F.Merger_cycle cs -> O.E_cycle cs
  | F.Conflicting_successor { absorbed; successors; _ } ->
    O.E_successor (absorbed, successors)
  | F.Conflicting_separation { separate; _ } ->
    (match List.find_opt (fun (f : F.fact) -> f.id = separate) s.all_facts with
     | Some { relation = F.Separate { a; b }; _ } -> O.E_separation (separate, a, b)
     | _ -> O.E_separation (separate, "?", "?"))
  | F.Conflicting_end { target; ends } -> O.E_end (target, ends)
;;

let sorted l = l = List.sort compare l

let assignment_diff (s : O.snapshot) (e : O.expected) c (m : F.assignment) =
  let bad = ref [] in
  let say fmt = Printf.ksprintf (fun x -> bad := x :: !bad) fmt in
  let subset a b = List.for_all (fun x -> List.mem x b) a in
  if m.cik <> c then say "assignment for %s names %s" c m.cik;
  if m.members <> e.members
  then
    say
      "members of %s: oracle [%s], module [%s]"
      c
      (String.concat " " e.members)
      (String.concat " " m.members);
  if m.label <> List.hd (List.sort compare m.members)
  then say "label %s is not the smallest member" m.label;
  if not (sorted m.evidence && sorted m.possibly_known && sorted m.members)
  then say "a list is not sorted";
  let links = e.core_evidence @ e.extra_evidence in
  if not (subset e.core_evidence m.evidence && subset m.evidence links)
  then
    say
      "evidence of %s: oracle link facts [%s] (identifiers [%s]), module [%s]"
      c
      (String.concat " " e.core_evidence)
      (String.concat " " e.extra_evidence)
      (String.concat " " m.evidence);
  if m.evidence = sort_uniq links
  then bump "13F evidence includes identifier facts (exact)"
  else bump "13F evidence omits some identifier facts";
  if List.length e.members = 1 && m.evidence <> [] then say "family of one with evidence";
  if
    not (subset e.possibly_core m.possibly_known && subset m.possibly_known e.possibly_all)
  then
    say
      "possibly known for %s: oracle at least [%s] of [%s], module [%s]"
      c
      (String.concat " " e.possibly_core)
      (String.concat " " e.possibly_all)
      (String.concat " " m.possibly_known);
  if e.possibly_core <> [] then bump "13F possibly-known facts listed";
  ignore s;
  List.rev !bad
;;

let family_diff facts ~t ~v c (fam : F.family) =
  let s = O.snapshot facts ~t ~v in
  let e = O.expect s c in
  bump (Printf.sprintf "13F family size %d" (min 4 (List.length e.members)));
  match fam with
  | F.Invalid errs ->
    let got = sort_uniq (List.map (error_key s) errs) in
    bump "13F invalid";
    List.iter
      (fun k ->
         bump
           ("13F error "
            ^
            match k with
            | O.E_cycle _ -> "merger cycle"
            | O.E_successor _ -> "conflicting successor"
            | O.E_separation _ -> "conflicting separation"
            | O.E_end _ -> "conflicting end"))
      got;
    List.iter
      (function
        | F.Conflicting_separation { separate; path } ->
          let link_facts =
            sort_uniq (List.concat_map (fun (l : O.link) -> l.core @ l.extra) s.links)
          in
          if path = [] || not (List.for_all (fun p -> List.mem p link_facts) path)
          then bump "13F MISMATCH (separation path not made of link facts)"
          else bump "13F separation path made of link facts";
          ignore separate
        | _ -> ())
      errs;
    if got = e.errors
    then []
    else
      [ Printf.sprintf
          "errors of %s: oracle [%s], module [%s]"
          c
          (String.concat "; " (List.map show_error e.errors))
          (String.concat "; " (List.map show_error got))
      ]
  | _ when e.errors <> [] ->
    [ Printf.sprintf
        "%s should be invalid: %s"
        c
        (String.concat "; " (List.map show_error e.errors))
    ]
  | F.Ambiguous { partial; issues } ->
    bump "13F ambiguous";
    let got = sort_uniq (List.map issue_key issues) in
    let refs =
      List.filter
        (function
          | O.K_collision _ -> false
          | _ -> true)
        got
    in
    let cols =
      List.filter
        (function
          | O.K_collision _ -> true
          | _ -> false)
        got
    in
    let ok_refs = refs = e.issues in
    let ok_cols = cols = e.collisions in
    if e.issues = [] && cols <> [] then bump "13F collision alone leaves family ambiguous";
    if cols = e.collisions
    then bump "13F collisions reported as expected"
    else bump "13F collisions differ from oracle";
    List.iter
      (fun k ->
         bump
           ("13F issue "
            ^
            match k with
            | O.K_unresolved _ -> "unresolved reference"
            | O.K_ambiguous _ -> "ambiguous reference"
            | O.K_collision _ -> "identifier collision"))
      got;
    if e.issues = [] && e.collisions = []
    then [ Printf.sprintf "%s ambiguous but oracle assigns it" c ]
    else if not (ok_refs && ok_cols)
    then
      [ Printf.sprintf
          "issues of %s: oracle [%s] (collisions [%s]), module [%s]"
          c
          (String.concat "; " (List.map show_issue e.issues))
          (String.concat "; " (List.map show_issue e.collisions))
          (String.concat "; " (List.map show_issue got))
      ]
    else assignment_diff s e c partial
  | F.Assigned m ->
    bump "13F assigned";
    if e.issues <> []
    then
      [ Printf.sprintf
          "%s assigned but oracle has issues: %s"
          c
          (String.concat "; " (List.map show_issue e.issues))
      ]
    else if e.collisions <> []
    then
      [ Printf.sprintf
          "%s assigned despite collisions: %s"
          c
          (String.concat "; " (List.map show_issue e.collisions))
      ]
    else assignment_diff s e c m
;;

let name_diff g facts ~t ~v c =
  let want = O.name_at facts ~t ~v c in
  match want, F.name_at g ~known_at:t ~valid_at:v c with
  | O.N_unnamed, F.Unnamed -> []
  | O.N_named a, F.Named b when a = b ->
    bump "13F named";
    []
  | O.N_conflict (ns, fs), F.Conflicting_names { names; facts }
    when ns = names && fs = facts ->
    bump "13F conflicting names";
    []
  | _, got ->
    [ Printf.sprintf
        "name of %s: oracle %s, module %s"
        c
        (match want with
         | O.N_unnamed -> "unnamed"
         | O.N_named n -> n
         | O.N_conflict (ns, _) -> "conflict " ^ String.concat "/" ns)
        (match got with
         | F.Unnamed -> "unnamed"
         | F.Named n -> n
         | F.Conflicting_names { names; _ } -> "conflict " ^ String.concat "/" names)
    ]
;;

let refusal facts =
  match F.build facts with
  | _ -> `Built
  | exception F.Invalid_fact m -> `Invalid m
  | exception Thirteenf.Fatal m -> `Fatal m
;;

(* Facts known strictly after [t]: valid copies of existing facts and a late retraction. *)
let later facts t =
  List.concat_map
    (fun (f : F.fact) ->
       let late = { f.known with lo = t + 1 + 86400; hi = t + 1 + 86400 } in
       if O.is_meta f
       then []
       else
         [ { f with id = f.id ^ "L"; known = late }
         ; { f with
             id = f.id ^ "R"
           ; relation = F.Retract { target = f.id }
           ; valid_until = None
           ; known = late
           }
         ])
    facts
;;

let query_times st (facts : F.fact list) =
  let edges =
    List.concat_map (fun (f : F.fact) -> [ f.known.lo; f.known.hi; f.known.hi - 1 ]) facts
  in
  let pick_t () =
    if edges <> [] && chance st 0.7
    then pick st (Array.of_list edges)
    else day (range st 0 14)
  in
  List.init 3 (fun _ ->
    let t = pick_t () in
    let v =
      if chance st 0.5
      then t
      else (
        let vs =
          List.concat_map
            (fun (f : F.fact) -> f.valid_from :: Option.to_list f.valid_until)
            facts
        in
        if vs <> [] && chance st 0.6
        then pick st (Array.of_list vs) - range st 0 1
        else day (range st 0 14))
    in
    t, v)
;;

(* {1 Label epochs and Thirteenf_pairs stretches (PR 30 at 7d3d04e, PR 23 at 8087e1d)} *)

module P = Thirteenf_pairs
module FP = Thirteenf_family_pairs

(* The interface's list: each fact's certain known time, its valid bounds and an end's time. *)
let oracle_change_instants (facts : F.fact list) =
  sort_uniq
    (List.concat_map
       (fun (f : F.fact) ->
          f.known.hi
          ::
          (match f.relation with
           | F.End { at; _ } -> [ at ]
           | _ -> f.valid_from :: Option.to_list f.valid_until))
       facts)
;;

(* The oracle's label at [t] (valid at [t]): only a family with no error, issue or collision has one. *)
let oracle_label facts t c =
  let s = O.snapshot facts ~t ~v:t in
  let e = O.expect s c in
  if e.errors = [] && e.issues = [] && e.collisions = []
  then Some (List.hd e.members)
  else None
;;

let shuffle st l =
  List.map (fun x -> Random.State.bits st, x) l |> List.sort compare |> List.map snd
;;

let epoch_diff st facts =
  let universe = Array.to_list ciks in
  let g = F.build facts in
  let got = F.label_change_instants g in
  let want = oracle_change_instants facts in
  let listed =
    if got = want
    then []
    else
      [ Printf.sprintf
          "label_change_instants: oracle [%s], module [%s]"
          (String.concat " " (List.map string_of_int want))
          (String.concat " " (List.map string_of_int got))
      ]
  in
  if FP.change_instants g <> got
  then failwith "change_instants differs from label_change_instants";
  (* Ask one graph at many instants in a random order, so cached epochs are reused out of order; check each
     answer against the oracle and against family_at on a separately built graph. *)
  let probes =
    List.concat_map (fun x -> [ x - 1; x; x + 1 ]) want
    @ List.init 4 (fun _ -> day (range st 0 14) + range st 0 3)
    |> List.filter (fun x -> x > 0 && x < O.embargo_instant)
    |> sort_uniq
    |> shuffle st
  in
  let g_fresh = F.build facts in
  let answers =
    List.concat_map
      (fun t ->
         List.filter_map
           (fun c ->
              let fam = F.family_at g_fresh ~known_at:t c in
              match F.label_lookup g ~known_at:t c, oracle_label facts t c with
              | F.Label l, Some l' when l = l' -> None
              | F.Unlabeled f, None when f = fam -> None
              | got, want ->
                Some
                  (Printf.sprintf
                     "label_lookup at %d for %s: oracle %s, module %s"
                     t
                     c
                     (Option.value want ~default:"unlabeled")
                     (match got with
                      | F.Label l -> l
                      | F.Unlabeled _ -> "unlabeled")))
           universe)
      probes
  in
  bump "13F label epochs probed";
  (* The interface's claim itself: labels are constant from one listed instant up to the next. *)
  let stretches =
    List.filter_map
      (fun (a, b) ->
         if b - a < 2
         then None
         else (
           let mid = a + 1 + Random.State.int st (b - a - 1) in
           if
             List.for_all
               (fun c -> oracle_label facts a c = oracle_label facts mid c)
               universe
           then None
           else
             Some
               (Printf.sprintf
                  "oracle label changes inside the stretch [%d, %d) at %d"
                  a
                  b
                  mid)))
      (let rec consecutive = function
         | a :: (b :: _ as rest) -> (a, b) :: consecutive rest
         | _ -> []
       in
       consecutive want)
  in
  listed @ answers @ stretches
;;

let gen_disclosures st =
  List.init (range st 1 14) (fun i ->
    let d = range st 0 14 in
    let t = day d + range st 0 50_000 in
    let proxy = chance st 0.3 in
    let cusip = pick st [| "000000AA1"; "000000BB2"; "000000AA1"; "000000CC3" |] in
    let availability =
      if proxy
      then { Thirteenf.basis = Thirteenf.Filing_date_proxy; lo = t - (2 * 86400); hi = t }
      else { Thirteenf.basis = Thirteenf.Local_receipt; lo = t; hi = t }
    in
    let sub =
      { Thirteenf.accession = Printf.sprintf "0000000000-25-%06d" i
      ; cik = pick st ciks
      ; submission_type = "13F-HR"
      ; period = "2024-12-31"
      ; filing_date = Printf.sprintf "2025-01-%02d" (d + 1)
      ; report_type = Thirteenf.Holdings_report
      ; amendment =
          (if chance st 0.1
           then Thirteenf.Amendment { number = Some 1; kind = Thirteenf.New_holdings }
           else Thirteenf.Original)
      ; file_number = ""
      ; crd = ""
      ; availability
      ; edgar_accepted = None
      ; local_received = (if proxy then None else Some t)
      ; s_flags = (if proxy then [ Thirteenf.Unknown_receipt ] else [])
      }
    in
    { P.sub
    ; cusip
    ; issuer =
        (if chance st 0.03
         then None
         else Some (if cusip = "000000CC3" then "I2" else "I1"))
    ; direction =
        pick st [| P.Increase; P.Increase; P.Increase; P.Decrease; P.Unchanged |]
    })
;;

let pairs_result ?family_changes facts config ds =
  (* A fresh graph each time, so no lookup cache is shared between the two builds. *)
  let g = F.build facts in
  match P.build ?family_changes config ~families:(FP.families g) ds with
  | b -> Ok b
  | exception e -> Error (Printexc.to_string e)
;;

let pairs_diff st facts =
  let ds = gen_disclosures st in
  let config =
    { P.clock = (if chance st 0.7 then P.Known_at else P.Filing_day)
    ; threshold = (if chance st 0.2 then 1 else range st 2 3)
    ; decide_from = day 0
    ; decide_until = day 14
    ; outcome_span = range st 1 4 * 86400
    }
  in
  let plain = pairs_result facts config ds in
  (* Mutant p_stale passes no change instants, so the module reuses stale answers: the comparison must notice. *)
  let changes = if O.is "p_stale" then [] else FP.change_instants (F.build facts) in
  let staged = pairs_result ~family_changes:changes facts config ds in
  if (not (O.is "p_stale")) && pairs_result ~family_changes:[] facts config ds <> plain
  then bump "13F pairs build stale change list would differ";
  (match plain with
   | Ok b ->
     bump (Printf.sprintf "13F pairs build %d event(s)" (min 3 (List.length b.events)))
   | Error _ -> bump "13F pairs build raised");
  if plain = staged
  then []
  else
    [ Printf.sprintf
        "Thirteenf_pairs.build differs with ~family_changes (%s clock, threshold %d): %s"
        (if config.clock = P.Known_at then "known-at" else "filing-day")
        config.threshold
        (match plain, staged with
         | Ok a, Ok b ->
           Printf.sprintf
             "%d vs %d events, %d vs %d exclusions"
             (List.length a.events)
             (List.length b.events)
             (List.length a.exclusions)
             (List.length b.exclusions)
         | Error e, _ | _, Error e -> e)
    ]
;;

let case_diff facts queries =
  let want = O.build_verdict facts in
  match want, refusal facts with
  | O.Fatal, `Fatal m | O.Invalid, `Invalid m ->
    bump
      (if want = O.Fatal
       then "13F refused protected window"
       else "13F refused invalid fact");
    (match refusal (List.rev facts) with
     | (`Fatal m' | `Invalid m') when m = m' -> []
     | _ -> [ "refusal depends on input order: " ^ m ])
  | O.Built, `Built ->
    bump "13F built";
    let g = F.build facts in
    let g_rev = F.build (List.rev facts) in
    let st =
      Random.State.make
        [| 0x7d3; List.length facts; List.length queries; fst (List.hd queries) |]
    in
    epoch_diff st facts
    @ pairs_diff st facts
    @ List.concat_map
        (fun (t, v) ->
           let g_late = F.build (facts @ later facts t) in
           let universe = Array.to_list ciks in
           let per =
             List.concat_map
               (fun c ->
                  let fam = F.family_at g ~known_at:t ~valid_at:v c in
                  family_diff facts ~t ~v c fam
                  @ name_diff g facts ~t ~v c
                  @ (if F.family_at g_rev ~known_at:t ~valid_at:v c <> fam
                     then [ "family of " ^ c ^ " depends on input order" ]
                     else [])
                  @ (if F.family_at g_late ~known_at:t ~valid_at:v c <> fam
                     then [ "facts known after the decision change the family of " ^ c ]
                     else [])
                  @
                  let now = F.family_at g ~known_at:t c in
                  match F.label_lookup g ~known_at:t c, now with
                  | F.Label l, F.Assigned m when l = m.label -> []
                  | F.Unlabeled f, (F.Ambiguous _ | F.Invalid _) when f = now -> []
                  | _ -> [ "label_lookup disagrees with family_at for " ^ c ])
               universe
           in
           let all = F.families_at g ~known_at:t ~valid_at:v (List.rev universe) in
           let each =
             List.map (fun c -> c, F.family_at g ~known_at:t ~valid_at:v c) universe
           in
           let labeled, rest = F.labels_at g ~known_at:t ~valid_at:v universe in
           per
           @ (if all <> each then [ "families_at disagrees with family_at" ] else [])
           @
           if
             labeled
             = List.filter_map
                 (fun (c, f) ->
                    match f with
                    | F.Assigned m -> Some (c, m.label)
                    | _ -> None)
                 each
             && rest
                = List.filter
                    (fun (_, f) ->
                       match f with
                       | F.Assigned _ -> false
                       | _ -> true)
                    each
           then []
           else [ "labels_at disagrees with family_at" ])
        queries
  | _, got ->
    let name = function
      | O.Fatal -> "protected-window refusal"
      | O.Invalid -> "invalid fact"
      | O.Built -> "built"
    in
    [ Printf.sprintf
        "build: oracle %s, module %s"
        (name want)
        (match got with
         | `Built -> "built"
         | `Invalid m -> "Invalid_fact " ^ m
         | `Fatal m -> "Fatal " ^ m)
    ]
;;

let show_fact (f : F.fact) =
  let r =
    match f.relation with
    | F.Identifier { cik; scheme; value } ->
      Printf.sprintf "id %s %s=%s" cik (F.scheme_code scheme) value
    | F.Name { cik; name } -> Printf.sprintf "name %s %S" cik name
    | F.Other_manager { filer; other = F.Ref_cik c } ->
      Printf.sprintf "other %s -> %s" filer c
    | F.Other_manager { filer; other = F.Ref_id (s, v) } ->
      Printf.sprintf "other %s -> %s=%s" filer (F.scheme_code s) v
    | F.Shared_discretion { a; b } -> Printf.sprintf "shared %s %s" a b
    | F.Merger { absorbed; successor } ->
      Printf.sprintf "merger %s into %s" absorbed successor
    | F.Separate { a; b } -> Printf.sprintf "separate %s %s" a b
    | F.Retract { target } -> "retract " ^ target
    | F.End { target; at } -> Printf.sprintf "end %s at %d" target at
  in
  Printf.sprintf
    "%s: %s valid [%d, %s) known [%d, %d]"
    f.id
    r
    f.valid_from
    (match f.valid_until with
     | None -> "open"
     | Some u -> string_of_int u)
    f.known.lo
    f.known.hi
;;

let rec shrink keep l =
  let rec try_drop pre = function
    | [] -> None
    | x :: post ->
      let l' = List.rev_append pre post in
      if keep l' then Some l' else try_drop (x :: pre) post
  in
  match try_drop [] l with
  | Some l' -> shrink keep l'
  | None -> l
;;

let mismatches = ref 0

let run ~seed ~cases ~quiet =
  for i = 0 to cases - 1 do
    let s = seed + i in
    let st = Random.State.make [| 0x13f; s |] in
    let facts = gen_facts st in
    let queries = query_times st facts in
    match case_diff facts queries with
    | [] -> ()
    | d ->
      incr mismatches;
      if not quiet
      then (
        let small = shrink (fun fs -> case_diff fs queries <> []) facts in
        Printf.printf "MISMATCH 13F family (seed %d)\n" s;
        List.iter (fun f -> Printf.printf "  %s\n" (show_fact f)) small;
        List.iter
          (fun (t, v) -> Printf.printf "  query known_at %d valid_at %d\n" t v)
          queries;
        List.iter (fun m -> Printf.printf "  %s\n" m) (case_diff small queries);
        Printf.printf "  (full case: %s)\n" (List.hd d))
  done
;;

let () =
  let cases = ref 3000
  and seed = ref 1
  and self = ref false in
  Arg.parse
    [ "--cases", Arg.Set_int cases, "N  fact lists (default 3000)"
    ; "--seed", Arg.Set_int seed, "S  first seed (default 1)"
    ; "--self-test", Arg.Set self, "  check every oracle boundary mutant is caught"
    ]
    (fun _ -> ())
    "family_diff";
  run ~seed:!seed ~cases:!cases ~quiet:false;
  Hashtbl.fold (fun k v acc -> (k, v) :: acc) tally []
  |> List.sort compare
  |> List.iter (fun (k, v) -> Printf.printf "coverage %-48s %d\n" k v);
  Printf.printf "family_diff: %d fact lists, %d mismatch(es)\n" !cases !mismatches;
  let ok =
    ref
      (!mismatches = 0
       && not (Hashtbl.mem tally "13F MISMATCH (separation path not made of link facts)")
      )
  in
  if !self
  then
    List.iter
      (fun m ->
         O.mutant := m;
         mismatches := 0;
         run ~seed:!seed ~cases:1000 ~quiet:true;
         let caught = !mismatches > 0 in
         Printf.printf "mutant %-10s %s\n" m (if caught then "caught" else "NOT CAUGHT");
         if not caught then ok := false;
         O.mutant := "")
      [ "k_lo"; "m_retract"; "m_end"; "m_fileno"; "m_sep"; "p_stale" ];
  if not !ok then exit 1
;;
