type tally =
  { right : int
  ; wrong : int
  ; invented : int
  ; missed : int
  ; quiet : int
  }

type miss =
  { doc_id : string
  ; field : string
  ; kind : string
  ; label : string
  ; got : string
  }

let zero = { right = 0; wrong = 0; invented = 0; missed = 0; quiet = 0 }

let answers field v =
  (not (Plan_extract.is_abstention v))
  && v <> "not_stated"
  && v <> "?"
  && v <> "open"
  && not (field = "switch_line_pct" && v = "100")
;;

let add t ~field ~label ~got =
  match answers field label, answers field got with
  | true, true when label = got -> { t with right = t.right + 1 }, "right"
  | true, true -> { t with wrong = t.wrong + 1 }, "wrong"
  | false, true -> { t with invented = t.invented + 1 }, "invented"
  | true, false -> { t with missed = t.missed + 1 }, "missed"
  | false, false -> { t with quiet = t.quiet + 1 }, "quiet"
;;

let run ~docs ~labels ~got =
  let misses = ref [] in
  let value h doc field =
    match Hashtbl.find_opt h (doc, field) with
    | Some v -> v
    | None ->
      (match field with
       | "source" -> "abstain_silent"
       | "doc_class" -> "other"
       | _ -> Option.value (Plan_extract.default field) ~default:"?")
  in
  let table =
    List.map
      (fun field ->
         ( field
         , List.fold_left
             (fun t doc ->
                let label = value labels doc field
                and mine = value got doc field in
                let t, kind = add t ~field ~label ~got:mine in
                if label <> mine
                then misses := { doc_id = doc; field; kind; label; got = mine } :: !misses;
                t)
             zero
             docs ))
      Plan_extract.names
  in
  table, List.rev !misses
;;
