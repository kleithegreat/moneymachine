type doc =
  { doc_id : string
  ; issuer : string
  ; accepted : int
  ; fields : (string * string) list
  }

type side =
  | Below
  | At
  | Above

type nav =
  | Side of side
  | Price of float

type dividend =
  { event_id : string
  ; issuer : string
  ; declared : Plan_date.t option
  ; record : Plan_date.t
  ; payment : Plan_date.t
  ; known_at : int
  ; decision : int
  ; nav : (nav * int) option
  }

type answer =
  | Market
  | Issue
  | Cash
  | Abstain of string

type result =
  { answer : answer
  ; governing : doc option
  ; from_ : doc option
  }

let get (d : doc) n =
  match List.assoc_opt n d.fields with
  | Some v -> v
  | None -> Option.value (Plan_extract.default n) ~default:"?"
;;

let reasons =
  [ "dividend_unknown", "the dividend was not public at the decision"
  ; "no_version", "no dated version was in force and public"
  ; "boundary", "the version changes between the record and payment dates"
  ; "declared_unknown", "a version starts by declaration date and that date is missing"
  ; "same_day", "versions with one effective date disagree"
  ; "undated_change", "a later undated document states another source"
  ; "amendment_silent", "an amendment doesn't say whether the old source stands"
  ; "revocable", "the source in use could have changed since the document"
  ; "nav_unknown", "no public price and NAV comparison"
  ; "nav_line", "the side of NAV was settled against another switching line"
  ; "side_open", "the text leaves this side of NAV open"
  ; "source", "the governing text doesn't settle the source"
  ]
;;

let answer_name = function
  | Market -> "market"
  | Issue -> "issue"
  | Cash -> "cash"
  | Abstain _ -> "abstain"
;;

let effective d = Plan_date.of_string (get d "effective_date")

(* The terms that decide a source, for comparing two versions. *)
let terms d =
  if get d "doc_class" = "termination"
  then [ "ended" ]
  else if get d "source" = "switch"
  then
    List.map (get d) [ "source"; "below_nav"; "at_nav"; "above_nav"; "switch_line_pct" ]
  else [ get d "source" ]
;;

let silent d = get d "source" = "abstain_silent" && get d "doc_class" <> "termination"

exception Stop of string

let day_for (v : dividend) ~default d =
  match get d "applies_to" with
  | "payment" -> v.payment
  | "record" -> v.record
  | "declared" ->
    (match v.declared with
     | Some x -> x
     | None -> raise (Stop "declared_unknown"))
  | _ -> default
;;

(* Versions in force, latest first, grouped by effective date. *)
let in_force dated v ~default =
  List.filter_map
    (fun d ->
       match effective d with
       | Some e when e <= day_for v ~default d -> Some (e, d)
       | _ -> None)
    dated
  |> List.sort (fun (e, a) (e', b) ->
    compare (-e, a.accepted, a.doc_id) (-e', b.accepted, b.doc_id))
;;

(* The document that governs, and the one its source clause comes from. *)
let rec settle = function
  | [] -> raise (Stop "no_version")
  | (e, _) :: _ as l ->
    let same, older = List.partition (fun (e', _) -> e' = e) l in
    let same = List.map snd same in
    (match List.filter (fun d -> not (silent d)) same with
     | first :: rest ->
       if List.exists (fun d -> terms d <> terms first) rest then raise (Stop "same_day");
       first, first
     | [] ->
       let d = List.hd same in
       if get d "doc_class" <> "amendment"
       then d, d
       else if List.for_all (fun d -> get d "other_terms" = "unchanged") same
       then d, snd (settle older)
       else raise (Stop "amendment_silent"))
;;

let public docs (v : dividend) ~by =
  List.filter
    (fun (d : doc) ->
       d.issuer = v.issuer && d.accepted <= by && get d "doc_class" <> "other")
    docs
;;

let line d = float_of_string_opt (get d "switch_line_pct")

let against price line =
  if price < line then Below else if price > line then Above else At
;;

(* A side says nothing without the line it was settled against, and an amendment can move the line
   (or be filed late and move it back in time). The row doesn't name that line, so take every one it
   could have been: those in force and public from the comparison to the decision. The side holds at
   the governing line only if each of them implies the same one there. *)
let side_at docs (v : dividend) src =
  let unknown () = raise (Stop "nav_line") in
  let now =
    match line src with
    | Some l -> l
    | None -> unknown ()
  in
  match v.nav with
  | None -> raise (Stop "nav_unknown")
  | Some (Price p, _) -> against p now
  | Some (Side side, at) ->
    let first = min at v.decision
    and last = max at v.decision in
    let times =
      first
      :: last
      :: List.filter_map
           (fun (d : doc) ->
              if d.accepted > first && d.accepted < last then Some d.accepted else None)
           docs
    in
    let lines_at t =
      let dated = List.filter (fun d -> effective d <> None) (public docs v ~by:t) in
      List.concat_map
        (fun default ->
           match settle (in_force dated v ~default) with
           | _, d when get d "source" = "switch" ->
             (match line d with
              | Some l -> [ l ]
              | None -> unknown ())
           | _ -> []
           | exception Stop "no_version" -> []
           | exception Stop _ -> unknown ())
        [ v.record; v.payment ]
    in
    let implied was =
      if was = now
      then side
      else (
        match side, against was now with
        | (Below | At), Below -> Below
        | (Above | At), Above -> Above
        | _ -> unknown ())
    in
    (match List.sort_uniq compare (List.map implied (List.concat_map lines_at times)) with
     | [ s ] -> s
     | _ -> unknown ())
;;

let resolve every (v : dividend) ~by =
  let docs = public every v ~by in
  let dated, undated = List.partition (fun d -> effective d <> None) docs in
  let governing = ref None
  and from_ = ref None in
  let answer =
    try
      if v.known_at > by then raise (Stop "dividend_unknown");
      let pick default =
        match settle (in_force dated v ~default) with
        | x -> Ok x
        | exception Stop r -> Error r
      in
      let g, src =
        match pick v.record, pick v.payment with
        | Ok (g, s), Ok (g', s') when g.doc_id = g'.doc_id && s.doc_id = s'.doc_id -> g, s
        | Error r, Error r' when r = r' -> raise (Stop r)
        | Error "declared_unknown", _ | _, Error "declared_unknown" ->
          raise (Stop "declared_unknown")
        | _ -> raise (Stop "boundary")
      in
      governing := Some g;
      from_ := Some src;
      if
        List.exists
          (fun d -> d.accepted > g.accepted && (not (silent d)) && terms d <> terms src)
          undated
      then raise (Stop "undated_change");
      let plain = function
        | "market" -> Market
        | "issue" -> Issue
        | _ -> raise (Stop "side_open")
      in
      let now a =
        if v.payment <= Plan_date.day_of_instant src.accepted
        then a
        else raise (Stop "revocable")
      in
      if get src "doc_class" = "termination"
      then Cash
      else (
        match get src "source" with
        | "market" -> Market
        | "issue" -> Issue
        | "market_for_now" -> now Market
        | "issue_for_now" -> now Issue
        | "switch" ->
          (match v.nav with
           | Some (_, at) when at <= by ->
             plain
               (get
                  src
                  (match side_at every v src with
                   | Below -> "below_nav"
                   | At -> "at_nav"
                   | Above -> "above_nav"))
           | _ -> raise (Stop "nav_unknown"))
        | _ -> raise (Stop "source"))
    with
    | Stop r -> Abstain r
  in
  { answer; governing = !governing; from_ = !from_ }
;;

let at_decision docs v = resolve docs v ~by:v.decision
let in_hindsight docs v = resolve docs v ~by:max_int

let bracketed docs (v : dividend) =
  let l =
    List.filter
      (fun (d : doc) ->
         d.issuer = v.issuer
         && get d "doc_class" = "plan"
         && effective d = None
         && not (Plan_extract.is_abstention (get d "source")))
      docs
  in
  let last f l =
    List.fold_left
      (fun m (d : doc) ->
         match m with
         | Some (x : doc) when f x.accepted d.accepted -> m
         | _ -> Some d)
      None
      l
  in
  let before, after =
    List.partition (fun (d : doc) -> Plan_date.day_of_instant d.accepted <= v.payment) l
  in
  match last ( >= ) before, last ( <= ) after with
  | Some a, Some b when terms a = terms b -> Some (get a "source")
  | _ -> None
;;
