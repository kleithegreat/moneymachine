(* See thirteenf_data.mli. *)

module T = Thirteenf
module Rel = Thirteenf_relations

let reserved_from = "2025-12-31"

exception Refused of string

type filing = T.submission * T.holding list

type t =
  { submissions : T.submission list
  ; other_managers : Rel.row list
  ; shared : string -> int list
  ; digests : (string * string) list
  ; excluded : (string * int) list
  ; kept_rows : int
  ; by_period : (string, (string, filing list) Hashtbl.t) Hashtbl.t
  }

let sha256 path =
  let module H = Digestif.SHA256 in
  In_channel.with_open_bin path (fun ic ->
    let buf = Bytes.create 65536 in
    let rec go ctx =
      match In_channel.input ic buf 0 65536 with
      | 0 -> H.to_hex (H.get ctx)
      | n -> go (H.feed_bytes ctx ~len:n buf)
    in
    go H.empty)
;;

let previous_quarter p =
  match Scanf.sscanf_opt p "%4d-%2d-%2d%!" (fun y m d -> y, m, d) with
  | Some (y, 3, 31) -> Printf.sprintf "%04d-12-31" (y - 1)
  | Some (y, 6, 30) -> Printf.sprintf "%04d-03-31" y
  | Some (y, 9, 30) -> Printf.sprintf "%04d-06-30" y
  | Some (y, 12, 31) -> Printf.sprintf "%04d-09-30" y
  | _ -> raise (Refused (p ^ " is not a quarter end"))
;;

let require_adjacent ~period ~prior =
  let expected = previous_quarter period in
  if prior <> expected
  then
    raise
      (Refused
         (Printf.sprintf "the prior period of %s is %s, not %s" period expected prior))
;;

let load dir ~periods =
  let refuse fmt = Printf.ksprintf (fun m -> raise (Refused m)) fmt in
  List.iter
    (fun p ->
       if T.parse_date p <> Some p then refuse "period %S is not YYYY-MM-DD" p;
       if p >= reserved_from
       then
         refuse
           "period %s is reserved for the 2026 validation windows (from %s): freeze the \
            conventions first"
           p
           reserved_from)
    periods;
  let path f =
    let p = Filename.concat dir f in
    if not (Sys.file_exists p) then refuse "no %s in %s" f dir;
    p
  in
  let files = [ "submissions.tsv"; "holdings.tsv"; "other_managers.tsv" ] in
  let paths = List.map path files in
  let excluded = Hashtbl.create 32 in
  let on_exclusion (x : T.exclusion) =
    let k = x.stage ^ ":" ^ T.reason_code x.reason in
    Hashtbl.replace excluded k (1 + Option.value (Hashtbl.find_opt excluded k) ~default:0)
  in
  let source name f =
    In_channel.with_open_bin
      (List.assoc name (List.combine files paths))
      (fun ic -> f (T.source_of_channel ic))
  in
  let subs = source "submissions.tsv" (T.load_submissions ~on_exclusion) in
  let submissions = T.submission_list subs in
  (* Late amendments of a quarter whose own archive is missing would otherwise pass for a market with no filers. *)
  List.iter
    (fun p ->
       if
         not
           (List.exists
              (fun (s : T.submission) ->
                 s.period = p && s.amendment = T.Original && s.report_type <> T.Notice)
              submissions)
       then refuse "no original holdings report for %s: an archive is missing" p)
    periods;
  let strings = Hashtbl.create 65536 in
  let share s =
    match Hashtbl.find_opt strings s with
    | Some x -> x
    | None ->
      Hashtbl.replace strings s s;
      s
  in
  let shared = Hashtbl.create 1024 in
  let rows = Hashtbl.create 16384 in
  let kept = ref 0 in
  ignore
    (source "holdings.tsv" (fun src ->
       T.stream_holdings subs src ~on_exclusion ~on_holding:(fun h ->
         let acc = h.sub.accession in
         (match h.discretion, h.other_managers with
          | T.Sole, _ | _, (None | Some []) -> ()
          | (T.Defined | T.Other), Some l ->
            let old = Option.value (Hashtbl.find_opt shared acc) ~default:[] in
            if List.exists (fun n -> not (List.mem n old)) l
            then Hashtbl.replace shared acc (List.sort_uniq compare (l @ old)));
         if List.mem h.sub.period periods
         then (
           incr kept;
           let h =
             { h with
               row_sk = ""
             ; line = 0
             ; issuer = share h.issuer
             ; class_title = share h.class_title
             ; cusip = share h.cusip
             ; figi = share h.figi
             ; shares = share h.shares
             ; other_managers_raw = share h.other_managers_raw
             ; other_managers = Some []
             ; flags = []
             }
           in
           Hashtbl.replace
             rows
             acc
             (h :: Option.value (Hashtbl.find_opt rows acc) ~default:[])))));
  let by_period = Hashtbl.create 8 in
  List.iter (fun p -> Hashtbl.replace by_period p (Hashtbl.create 8192)) periods;
  List.iter
    (fun (s : T.submission) ->
       match Hashtbl.find_opt by_period s.period with
       | None -> ()
       | Some t ->
         let r =
           List.rev (Option.value (Hashtbl.find_opt rows s.accession) ~default:[])
         in
         Hashtbl.replace
           t
           s.cik
           ((s, r) :: Option.value (Hashtbl.find_opt t s.cik) ~default:[]))
    submissions;
  let other_managers =
    try source "other_managers.tsv" Rel.load_rows with
    | Rel.Invalid_row m -> refuse "%s" m
  in
  { submissions
  ; other_managers
  ; shared = (fun acc -> Option.value (Hashtbl.find_opt shared acc) ~default:[])
  ; digests = List.map2 (fun f p -> f, sha256 p) files paths
  ; excluded = List.sort compare (Hashtbl.fold (fun k n l -> (k, n) :: l) excluded [])
  ; kept_rows = !kept
  ; by_period
  }
;;

let filings t period =
  match Hashtbl.find_opt t.by_period period with
  | None -> raise (Refused ("period " ^ period ^ " was not loaded"))
  | Some h ->
    Hashtbl.fold (fun cik l acc -> (cik, l) :: acc) h []
    |> List.map (fun (cik, l) ->
      ( cik
      , List.sort
          (fun ((a : T.submission), _) ((b : T.submission), _) ->
             compare
               (a.availability.lo, a.availability.hi, a.accession)
               (b.availability.lo, b.availability.hi, b.accession))
          l ))
    |> List.sort (fun (a, _) (b, _) -> compare a b)
;;

let known_by t at =
  let keep (s : T.submission) = s.availability.hi <= at in
  let by_period = Hashtbl.create 8 in
  Hashtbl.iter
    (fun p h ->
       let h' = Hashtbl.create (Hashtbl.length h) in
       Hashtbl.iter
         (fun cik l ->
            match List.filter (fun (s, _) -> keep s) l with
            | [] -> ()
            | l -> Hashtbl.replace h' cik l)
         h;
       Hashtbl.replace by_period p h')
    t.by_period;
  { t with
    submissions = List.filter keep t.submissions
  ; other_managers =
      (let kept = Hashtbl.create 1024 in
       List.iter
         (fun (s : T.submission) -> if keep s then Hashtbl.replace kept s.accession ())
         t.submissions;
       List.filter (fun (r : Rel.row) -> Hashtbl.mem kept r.accession) t.other_managers)
  ; by_period
  }
;;
