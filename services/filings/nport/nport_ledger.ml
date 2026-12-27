(* See nport_ledger.mli. *)

open Nport_io

type basis =
  | Public_receipt
  | Filing_day_floor

type filing =
  { accession : string
  ; cik : string
  ; registrant : string
  ; series : string
  ; series_name : string
  ; amendment : bool
  ; report_date : string
  ; filed : string
  ; accepted_at : int option
  ; known_at : int
  ; basis : basis
  ; clock_conflict : string
  ; final_filing : bool
  ; unreadable_rows : int
  ; content : string
  ; source_sha256 : string
  }

type holding =
  { security : string
  ; shares : int
  ; lots : int
  }

type version =
  { v_filing : filing
  ; v_holdings : holding array
  }

type snapshot =
  { filing : filing
  ; holdings : holding array
  ; alternatives : version list
  ; conflict : bool
  }

type coverage =
  { series : int
  ; snapshots : int
  ; hidden : int
  ; superseded : int
  ; conflicts : int
  ; clock_conflicts : int
  ; missing_quarters : int
  ; under_a_quarter : int
  ; closed : int
  ; vanished : int
  }

let stale_after_days = 190

let basis_code = function
  | Public_receipt -> "public_receipt"
  | Filing_day_floor -> "filing_day_floor"
;;

type segment =
  { dir : string
  ; source : string
  ; files : (string * string * int) list
  ; unplaced : int
  }

type t = segment list

(* Reasons for which ingest leaves out a filing that may be somebody's current report. *)
let unplaced_reasons =
  [ "malformed_row"
  ; "conflicting_submission_rows"
  ; "conflicting_registrant_rows"
  ; "conflicting_fund_rows"
  ; "no_registrant"
  ; "unreadable_date"
  ; "unreadable_cik"
  ; "report_after_filing"
  ]
;;

let open_dir ledger =
  let root = Filename.concat ledger "segments" in
  if not (Sys.file_exists root)
  then refuse "%s holds no ledger" (Filename.basename ledger);
  Sys.readdir root
  |> Array.to_list
  |> List.filter (fun d -> d.[0] <> '.')
  |> List.sort compare
  |> List.map (fun d ->
    let dir = Filename.concat root d in
    let bad why = refuse "segment %s: %s" d why in
    let j =
      match Yojson.Safe.from_file (Filename.concat dir "manifest.json") with
      | j -> j
      | exception (Yojson.Json_error _ | Sys_error _) -> bad "unreadable manifest"
    in
    let open Yojson.Safe.Util in
    match
      if j |> member "schema" |> to_string <> "nport-segment/2" then bad "unknown schema";
      ( j |> member "source_sha256" |> to_string
      , j
        |> member "files"
        |> to_list
        |> List.map (fun f ->
          ( f |> member "name" |> to_string
          , f |> member "sha256" |> to_string
          , f |> member "bytes" |> to_int ))
      , j
        |> member "filings_left_out"
        |> to_assoc
        |> List.fold_left
             (fun n (why, k) -> if List.mem why unplaced_reasons then n + to_int k else n)
             0 )
    with
    | exception Type_error _ -> bad "unreadable manifest"
    | source, files, unplaced ->
      List.iter
        (fun n ->
           match List.find_opt (fun (m, _, _) -> m = n) files with
           | None -> bad (n ^ " is not in the manifest")
           | Some (_, _, bytes) ->
             let p = Filename.concat dir n in
             if (not (Sys.file_exists p)) || (Unix.stat p).st_size <> bytes
             then bad (n ^ " does not have the size in the manifest"))
        [ "filings.tsv"; "holdings.tsv" ];
      { dir; source; files; unplaced })
;;

let segments = List.length
let unplaced t = List.fold_left (fun n s -> n + s.unplaced) 0 t

let verify t =
  List.iter
    (fun s ->
       List.iter
         (fun (n, sha, _) ->
            if sha256_file (Filename.concat s.dir n) <> sha
            then
              refuse "segment %s: %s does not match its hash" (Filename.basename s.dir) n)
         s.files)
    t
;;

(* --- Cursors ------------------------------------------------------------------------------------------- *)

type cursor =
  { seg : segment
  ; fic : in_channel
  ; hic : in_channel
  ; mutable index : int
  ; mutable head : (filing * int) option (* with its row count *)
  }

let bad c why = refuse "segment %s: %s" (Filename.basename c.seg.dir) why

let utc c s =
  match known_at ~name:"filings.tsv" ~line:(c.index + 2) s with
  | t -> t
;;

let advance c =
  c.index <- c.index + 1;
  c.head
  <- (match In_channel.input_line c.fic with
      | None -> None
      | Some l ->
        (match String.split_on_char '\t' l with
         | [ accession
           ; cik
           ; registrant
           ; series
           ; series_name
           ; amendment
           ; report_date
           ; _fiscal_end
           ; filed
           ; accepted
           ; known
           ; basis
           ; clock_conflict
           ; final
           ; rows
           ; unreadable
           ; content
           ] ->
           Some
             ( { accession
               ; cik
               ; registrant
               ; series
               ; series_name
               ; amendment = amendment = "1"
               ; report_date
               ; filed
               ; accepted_at = (if accepted = "" then None else Some (utc c accepted))
               ; known_at = utc c known
               ; basis =
                   (match basis with
                    | "public_receipt" -> Public_receipt
                    | "filing_day_floor" -> Filing_day_floor
                    | _ -> bad c "unknown basis")
               ; clock_conflict
               ; final_filing = final = "1"
               ; unreadable_rows = int_of_string unreadable
               ; content
               ; source_sha256 = c.seg.source
               }
             , int_of_string rows )
         | _ -> bad c "malformed filing"))
;;

let holdings c rows ~keep =
  let one () =
    match In_channel.input_line c.hic with
    | None -> bad c "holdings end early"
    | Some l -> l
  in
  if not keep
  then (
    for _ = 1 to rows do
      ignore (one ())
    done;
    [||])
  else
    Array.init rows (fun _ ->
      match String.split_on_char '\t' (one ()) with
      | [ i; security; shares; lots ] when int_of_string i = c.index ->
        { security; shares = int_of_string shares; lots = int_of_string lots }
      | _ -> bad c "holdings do not follow their filings")
;;

let key (f : filing) =
  f.series, f.report_date, f.known_at, f.amendment, f.filed, f.accession
;;

module Q = Set.Make (struct
    type t = (string * string * int * bool * string * string) * int

    let compare = compare
  end)

(* Is [a] certainly the later word on the report than [b]? Contradictory clocks order nothing. *)
let replaces (a : filing) (b : filing) =
  let accepted f =
    match a.accepted_at, b.accepted_at with
    | Some x, Some y -> Some (f x y)
    | _ -> None
  in
  a.clock_conflict = ""
  && b.clock_conflict = ""
  &&
  match a.amendment, b.amendment with
  | false, _ -> false
  | true, false -> a.filed >= b.filed && accepted (fun x y -> x < y) <> Some true
  | true, true ->
    a.known_at >= b.known_at
    &&
    if a.filed = b.filed
    then accepted (fun x y -> x > y) = Some true
    else a.filed > b.filed && accepted (fun x y -> x <= y) <> Some true
;;

(* One snapshot from the versions nothing replaces: the latest filed amendment, else the first original. *)
let in_force versions =
  let says v = v.v_filing.content, v.v_filing.unreadable_rows, v.v_filing.final_filing in
  let first =
    List.sort (fun a b ->
      let f = a.v_filing
      and g = b.v_filing in
      match f.amendment, g.amendment with
      | true, true ->
        compare (g.filed, g.accepted_at, g.accession) (f.filed, f.accepted_at, f.accession)
      | false, false ->
        compare (f.known_at, f.filed, f.accession) (g.known_at, g.filed, g.accession)
      | a, b -> compare b a)
  in
  match first versions with
  | [] -> None
  | v :: rest ->
    let alternatives =
      List.fold_left
        (fun kept w ->
           if List.exists (fun k -> says k = says w) (v :: kept) then kept else w :: kept)
        []
        rest
      |> List.rev
    in
    Some
      { filing = v.v_filing
      ; holdings = v.v_holdings
      ; alternatives
      ; conflict = alternatives <> []
      }
;;

let iter_as_of t ~at f =
  check_clock at;
  let cursors =
    Array.of_list
      (List.map
         (fun seg ->
            let c =
              { seg
              ; fic = open_in_bin (Filename.concat seg.dir "filings.tsv")
              ; hic = open_in_bin (Filename.concat seg.dir "holdings.tsv")
              ; index = -1
              ; head = None
              }
            in
            ignore (In_channel.input_line c.fic);
            ignore (In_channel.input_line c.hic);
            c)
         t)
  in
  Fun.protect ~finally:(fun () ->
    Array.iter
      (fun c ->
         close_in_noerr c.fic;
         close_in_noerr c.hic)
      cursors)
  @@ fun () ->
  let cov =
    ref
      { series = 0
      ; snapshots = 0
      ; hidden = 0
      ; superseded = 0
      ; conflicts = 0
      ; clock_conflicts = 0
      ; missing_quarters = 0
      ; under_a_quarter = 0
      ; closed = 0
      ; vanished = 0
      }
  in
  let q = ref Q.empty in
  let push i =
    match cursors.(i).head with
    | None -> ()
    | Some (f, _) -> q := Q.add (key f, i) !q
  in
  Array.iteri
    (fun i c ->
       advance c;
       push i)
    cursors;
  let group : filing list ref = ref [] (* visible versions of the current report *)
  and standing : version list ref = ref [] (* those nothing replaces *)
  and newest : filing option ref = ref None in
  let end_series () =
    Option.iter
      (fun (n : filing) ->
         let c = !cov in
         let age = days_between n.report_date (eastern_date at) in
         cov
         := { c with
              series = c.series + 1
            ; closed = (c.closed + if n.final_filing then 1 else 0)
            ; vanished =
                (c.vanished
                 + if (not n.final_filing) && age > stale_after_days then 1 else 0)
            })
      !newest;
    newest := None
  in
  let emit () =
    (match in_force !standing with
     | None -> ()
     | Some s ->
       let c = !cov in
       let since =
         match !newest with
         | Some (n : filing) when n.series = s.filing.series ->
           Some (days_between n.report_date s.filing.report_date)
         | _ ->
           end_series ();
           None
       in
       let one b = if b then 1 else 0 in
       cov
       := { !cov with
            snapshots = c.snapshots + 1
          ; superseded = c.superseded + List.length !group - 1
          ; conflicts = c.conflicts + one s.conflict
          ; missing_quarters =
              c.missing_quarters
              + one (Option.fold ~none:false ~some:(fun d -> d > 100) since)
          ; under_a_quarter =
              c.under_a_quarter
              + one (Option.fold ~none:false ~some:(fun d -> d < 80) since)
          };
       newest := Some s.filing;
       f s);
    group := [];
    standing := []
  in
  while not (Q.is_empty !q) do
    let ((_, i) as top) = Q.min_elt !q in
    q := Q.remove top !q;
    let c = cursors.(i) in
    let filing, rows = Option.get c.head in
    (match !group with
     | (g : filing) :: _
       when g.series <> filing.series || g.report_date <> filing.report_date -> emit ()
     | _ -> ());
    if filing.known_at > at
    then (
      ignore (holdings c rows ~keep:false);
      cov := { !cov with hidden = !cov.hidden + 1 })
    else (
      if List.exists (fun (g : filing) -> g.accession = filing.accession) !group
      then bad c ("accession " ^ filing.accession ^ " is in two segments");
      if filing.clock_conflict <> ""
      then cov := { !cov with clock_conflicts = !cov.clock_conflicts + 1 };
      let replaced = List.exists (fun g -> replaces g filing) !group in
      group := filing :: !group;
      let v_holdings = holdings c rows ~keep:(not replaced) in
      if not replaced
      then
        standing
        := { v_filing = filing; v_holdings }
           :: List.filter (fun v -> not (replaces filing v.v_filing)) !standing);
    advance c;
    push i
  done;
  emit ();
  end_series ();
  !cov
;;

let iter_latest t ~at f =
  let last = ref None in
  let give () =
    Option.iter
      (fun (s : snapshot) ->
         f s ~age_days:(days_between s.filing.report_date (eastern_date at)))
      !last
  in
  let cov =
    iter_as_of t ~at (fun s ->
      (match !last with
       | Some (p : snapshot) when p.filing.series <> s.filing.series -> give ()
       | _ -> ());
      last := Some s)
  in
  give ();
  cov
;;
