(* See thirteenf_world.mli. *)

module T = Thirteenf

type config =
  { seed : int
  ; families : int
  ; herds : int
  ; securities : int
  ; positions : int
  ; follow_pct : int
  ; lag_jitter : int
  ; quarters : int
  ; irregular : bool
  }

let default =
  { seed = 1
  ; families = 120
  ; herds = 6
  ; securities = 160
  ; positions = 45
  ; follow_pct = 80
  ; lag_jitter = 2
  ; quarters = 5
  ; irregular = true
  }
;;

type set =
  { name : string
  ; members : (string * string) list
  }

type t =
  { sets : set list
  ; receipts : string
  ; planted_families : (string * string) list
  }

(* SplitMix64, one stream per purpose, so adding a draw to one moves no other. *)
type rng = { mutable s : int64 }

let next r =
  r.s <- Int64.add r.s 0x9E3779B97F4A7C15L;
  let z = r.s in
  let z =
    Int64.mul (Int64.logxor z (Int64.shift_right_logical z 30)) 0xBF58476D1CE4E5B9L
  in
  let z =
    Int64.mul (Int64.logxor z (Int64.shift_right_logical z 27)) 0x94D049BB133111EBL
  in
  Int64.logxor z (Int64.shift_right_logical z 31)
;;

let int r n = Int64.to_int (Int64.unsigned_rem (next r) (Int64.of_int n))
let pct r p = int r 100 < p

let stream seed parts =
  let r = { s = Int64.of_int seed } in
  List.iter (fun p -> r.s <- Int64.logxor (next r) (Int64.of_int (p * 1_000_003))) parts;
  ignore (next r);
  r
;;

(* --- Calendar ------------------------------------------------------------------------------------------ *)

let periods =
  [| "2024-03-31"; "2024-06-30"; "2024-09-30"; "2024-12-31"; "2025-03-31"; "2025-06-30" |]
;;

let days_of_month y m =
  match m with
  | 2 -> if y mod 4 = 0 then 29 else 28
  | 4 | 6 | 9 | 11 -> 30
  | _ -> 31
;;

let rec add_days (y, m, d) n =
  if n = 0
  then y, m, d
  else (
    let left = days_of_month y m - d in
    if n <= left
    then y, m, d + n
    else if m = 12
    then add_days (y + 1, 1, 1) (n - left - 1)
    else add_days (y, m + 1, 1) (n - left - 1))
;;

let ymd s = Scanf.sscanf s "%4d-%2d-%2d" (fun y m d -> y, m, d)

let months =
  [| "JAN"; "FEB"; "MAR"; "APR"; "MAY"; "JUN"; "JUL"; "AUG"; "SEP"; "OCT"; "NOV"; "DEC" |]
;;

let sec_date (y, m, d) = Printf.sprintf "%02d-%s-%04d" d months.(m - 1) y

(* The set a filing date falls in: December to February, March to May, and so on. *)
let set_of (y, m, _) =
  match m with
  | 12 -> Printf.sprintf "01dec%d-28feb%d_form13f" y (y + 1), (y, 4)
  | 1 | 2 -> Printf.sprintf "01dec%d-28feb%d_form13f" (y - 1) y, (y - 1, 4)
  | 3 | 4 | 5 -> Printf.sprintf "01mar%d-31may%d_form13f" y y, (y, 1)
  | 6 | 7 | 8 -> Printf.sprintf "01jun%d-31aug%d_form13f" y y, (y, 2)
  | _ -> Printf.sprintf "01sep%d-30nov%d_form13f" y y, (y, 3)
;;

(* --- Identifiers --------------------------------------------------------------------------------------- *)

let check_digit s =
  let sum = ref 0 in
  String.iteri
    (fun i c ->
       let v =
         if c >= '0' && c <= '9'
         then Char.code c - Char.code '0'
         else Char.code c - Char.code 'A' + 10
       in
       let v = if i mod 2 = 1 then 2 * v else v in
       sum := !sum + (v / 10) + (v mod 10))
    s;
  string_of_int ((10 - (!sum mod 10)) mod 10)
;;

let cusip issuer issue =
  let s = Printf.sprintf "%05dX%02d" issuer issue in
  s ^ check_digit s
;;

(* --- World --------------------------------------------------------------------------------------------- *)

type link =
  | Alone
  | Shared_crd
  | Included
  | Notice_to_first
  | Same_portfolio_only

type filer =
  { cik : string
  ; family : int
  ; link : link
  ; scale : int (* percent of the family's shares *)
  ; crd : string
  ; file_no : string
  }

let header_submission =
  "ACCESSION_NUMBER\tFILING_DATE\tSUBMISSIONTYPE\tCIK\tPERIODOFREPORT\n"
;;

let header_cover =
  "ACCESSION_NUMBER\tREPORTCALENDARORQUARTER\tISAMENDMENT\tAMENDMENTNO\tAMENDMENTTYPE\tCONFDENIEDEXPIRED\tDATEDENIEDEXPIRED\tDATEREPORTED\tREASONFORNONCONFIDENTIALITY\tFILINGMANAGER_NAME\tFILINGMANAGER_STREET1\tFILINGMANAGER_STREET2\tFILINGMANAGER_CITY\tFILINGMANAGER_STATEORCOUNTRY\tFILINGMANAGER_ZIPCODE\tREPORTTYPE\tFORM13FFILENUMBER\tCRDNUMBER\tSECFILENUMBER\tPROVIDEINFOFORINSTRUCTION5\tADDITIONALINFORMATION\n"
;;

let header_info =
  "ACCESSION_NUMBER\tINFOTABLE_SK\tNAMEOFISSUER\tTITLEOFCLASS\tCUSIP\tFIGI\tVALUE\tSSHPRNAMT\tSSHPRNAMTTYPE\tPUTCALL\tINVESTMENTDISCRETION\tOTHERMANAGER\tVOTING_AUTH_SOLE\tVOTING_AUTH_SHARED\tVOTING_AUTH_NONE\n"
;;

let header_other =
  "ACCESSION_NUMBER\tOTHERMANAGER_SK\tCIK\tFORM13FFILENUMBER\tCRDNUMBER\tSECFILENUMBER\tNAME\n"
;;

let header_other2 =
  "ACCESSION_NUMBER\tSEQUENCENUMBER\tCIK\tFORM13FFILENUMBER\tCRDNUMBER\tSECFILENUMBER\tNAME\n"
;;

type bufs =
  { key : int * int
  ; sub : Buffer.t
  ; cover : Buffer.t
  ; info : Buffer.t
  ; other : Buffer.t
  ; other2 : Buffer.t
  }

let validate c =
  let check ok m = if not ok then invalid_arg ("Thirteenf_world.generate: " ^ m) in
  check (c.families >= 4 && c.families <= 20_000) "families";
  check (c.herds >= 1 && c.herds <= c.families) "herds";
  check (c.positions >= 30 && c.positions <= 250) "positions";
  check (c.securities >= 2 * c.positions && c.securities <= 90_000) "securities";
  check (c.follow_pct >= 0 && c.follow_pct <= 100) "follow_pct";
  check (c.lag_jitter >= 0 && c.lag_jitter <= 10) "lag_jitter";
  check (c.quarters >= 3 && c.quarters <= 6) "quarters"
;;

(* 0 flat, 1 up, 2 down. *)
let draw_direction r =
  match int r 5 with
  | 0 | 1 -> 1
  | 2 | 3 -> 2
  | _ -> 0
;;

let generate c =
  validate c;
  let st parts = stream c.seed parts in
  let n_filers = ref 0 in
  let filers =
    List.concat
      (List.init c.families (fun f ->
         let r = st [ 1; f ] in
         let extra =
           match int r 10 with
           | 0 | 1 -> 1
           | 2 -> 2
           | _ -> 0
         in
         let kind =
           match int r 4 with
           | 0 -> Shared_crd
           | 1 -> Included
           | 2 -> Notice_to_first
           | _ -> Same_portfolio_only
         in
         let base_crd = 100_000 + (f * 10) in
         List.init (1 + extra) (fun i ->
           incr n_filers;
           let cik = Printf.sprintf "%010d" (1_000_000 + (!n_filers * 7)) in
           { cik
           ; family = f
           ; link = (if extra = 0 then Alone else kind)
           ; scale = (if i = 0 then 100 else 30 + int r 60)
           ; crd =
               string_of_int
                 (if kind = Shared_crd || i = 0 then base_crd else base_crd + i)
           ; file_no = Printf.sprintf "028-%05d" !n_filers
           })))
  in
  let by_family = Array.make c.families [] in
  List.iter (fun f -> by_family.(f.family) <- f :: by_family.(f.family)) filers;
  Array.iteri (fun i l -> by_family.(i) <- List.rev l) by_family;
  let herd = Array.init c.families (fun f -> f mod c.herds) in
  let lag =
    (* half the families file by day 25, a third near day 40 to 45 *)
    Array.init c.families (fun f ->
      let r = st [ 2; f ] in
      match int r 6 with
      | 0 | 1 | 2 -> 6 + int r 20
      | 3 -> 26 + int r 12
      | _ -> 38 + int r 6)
  in
  (* One in twenty families acquires the next one in the last two quarters. *)
  let acquired_by = Array.make c.families (-1) in
  if c.irregular
  then
    for f = 0 to c.families - 2 do
      if f mod 20 = 7 then acquired_by.(f + 1) <- f
    done;
  let sec_name s = Printf.sprintf "SYNTHETIC ISSUER %05d" (s / 10 * 10) in
  let sec_cusip s =
    (* every tenth pair of securities is one issuer's two classes *)
    if s mod 10 = 1 then cusip (s - 1) 20 else cusip s 10
  in
  let sec_class s =
    if s mod 10 = 1
    then "CL B"
    else if s mod 10 = 0
    then "CL A"
    else (
      match s mod 7 with
      | 0 -> "COM NEW"
      | 1 -> "ORD SHS"
      | 2 -> "SPONSORED ADS"
      | _ -> "COM")
  in
  let sec_name s =
    if s mod 10 = 1 then sec_name (s - 1) else sec_name s ^ string_of_int (s mod 10)
  in
  let sets : (string, bufs) Hashtbl.t = Hashtbl.create 8 in
  let receipts = Buffer.create 65536 in
  Buffer.add_string receipts "ACCESSION_NUMBER\tACCEPTANCE_DATETIME\tRECEIVED_AT\n";
  let bufs date =
    let name, key = set_of date in
    match Hashtbl.find_opt sets name with
    | Some b -> b
    | None ->
      let mk h =
        let b = Buffer.create 65536 in
        Buffer.add_string b h;
        b
      in
      let b =
        { key
        ; sub = mk header_submission
        ; cover = mk header_cover
        ; info = mk header_info
        ; other = mk header_other
        ; other2 = mk header_other2
        }
      in
      Hashtbl.replace sets name b;
      b
  in
  let seq = ref 0
  and sk = ref 0 in
  (* Writes one filing. [rows] are (security, shares, class override, type, putcall, discretion, others). *)
  let file ~(f : filer) ~crd ~period ~date ~kind ~amend ~cover_other ~included rows =
    incr seq;
    let y, m, d = date in
    let acc = Printf.sprintf "%s-%02d-%06d" f.cik (y mod 100) !seq in
    let b = bufs date in
    let form =
      (if kind = `Notice then "13F-NT" else "13F-HR") ^ if amend = None then "" else "/A"
    in
    let period_s = sec_date (ymd period) in
    Printf.bprintf b.sub "%s\t%s\t%s\t%s\t%s\n" acc (sec_date date) form f.cik period_s;
    let is_a, no, ty =
      match amend with
      | None -> "N", "", ""
      | Some (n, ty) -> "Y", string_of_int n, ty
    in
    let rt =
      match kind with
      | `Notice -> "13F NOTICE"
      | `Holdings -> "13F HOLDINGS REPORT"
      | `Combination -> "13F COMBINATION REPORT"
    in
    Printf.bprintf
      b.cover
      "%s\t%s\t%s\t%s\t%s\t\t\t\t\tSYNTHETIC MANAGER %s\t1 INVENTED \
       WAY\t\tNOWHERE\tDE\t00000\t%s\t%s\t%s\t\tN\t\n"
      acc
      period_s
      is_a
      no
      ty
      f.cik
      rt
      f.file_no
      crd;
    List.iter
      (fun (o : filer) ->
         incr sk;
         Printf.bprintf
           b.other
           "%s\t%d\t%s\t%s\t\t\tSYNTHETIC MANAGER %s\n"
           acc
           !sk
           o.cik
           o.file_no
           o.cik)
      cover_other;
    List.iteri
      (fun i (o : filer) ->
         (* half the listings give only the file number, as real ones often do *)
         Printf.bprintf
           b.other2
           "%s\t%d\t%s\t%s\t\t\tSYNTHETIC MANAGER %s\n"
           acc
           (i + 1)
           (if i mod 2 = 0 then o.cik else "")
           o.file_no
           o.cik)
      included;
    List.iter
      (fun (s, shares, cls, ty, pc, disc, others) ->
         incr sk;
         Printf.bprintf
           b.info
           "%s\t%d\t%s\t%s\t%s\t\t1000\t%d\t%s\t%s\t%s\t%s\t%d\t0\t0\n"
           acc
           !sk
           (sec_name s)
           (Option.value cls ~default:(sec_class s))
           (sec_cusip s)
           shares
           ty
           pc
           disc
           others
           shares)
      rows;
    let r = st [ 9; !seq ] in
    Printf.bprintf
      receipts
      "%s\t%04d-%02d-%02d %02d:%02d:%02d\t\n"
      acc
      y
      m
      d
      (9 + int r 8)
      (int r 60)
      (int r 60)
  in
  let first_q = Array.length periods - c.quarters in
  (* Family holdings: security -> shares, evolved quarter by quarter. *)
  let holdings =
    Array.init c.families (fun f ->
      let r = st [ 3; f ] in
      let target = c.positions - 10 + int r 21 in
      let h = Hashtbl.create 64 in
      while Hashtbl.length h < target do
        (* popularity falls with the index *)
        let a = int r c.securities
        and b = int r c.securities in
        let s = min a b in
        if not (Hashtbl.mem h s) then Hashtbl.replace h s (1_000 + int r 90_000)
      done;
      h)
  in
  let subadviser = List.nth_opt filers 0 in
  for q = 0 to c.quarters - 1 do
    let period = periods.(first_q + q) in
    let herd_dir =
      Array.init c.herds (fun h ->
        Array.init c.securities (fun s -> draw_direction (st [ 4; q; h; s ])))
    in
    for f = 0 to c.families - 1 do
      let r = st [ 5; q; f ] in
      let h = holdings.(f) in
      if q > 0
      then (
        let flow = 85 + int r 36 in
        let held = List.sort compare (Hashtbl.fold (fun s n l -> (s, n) :: l) h []) in
        List.iter
          (fun (s, n) ->
             let dir =
               if pct r c.follow_pct then herd_dir.(herd.(f)).(s) else draw_direction r
             in
             let move =
               match dir with
               | 1 -> 130 + int r 40
               | 2 -> 45 + int r 30
               | _ -> 98 + int r 5
             in
             let n' = n * move * flow / 10_000 in
             if dir = 2 && pct r 15
             then Hashtbl.remove h s
             else Hashtbl.replace h s (max 10 n'))
          held;
        (* entries follow the herd too: a new position is taken where the herd is buying, or at random *)
        let entries = 1 + int r 4 in
        let tries = ref 0 in
        let added = ref 0 in
        while !added < entries && !tries < 200 do
          incr tries;
          let s = min (int r c.securities) (int r c.securities) in
          if
            (not (Hashtbl.mem h s))
            && ((not (pct r c.follow_pct)) || herd_dir.(herd.(f)).(s) = 1)
          then (
            Hashtbl.replace h s (1_000 + int r 90_000);
            incr added)
        done);
      let rows_of scale =
        List.sort
          compare
          (Hashtbl.fold (fun s n l -> (s, max 1 (n * scale / 100)) :: l) h [])
      in
      let fl = by_family.(f) in
      let lead = List.hd fl in
      let jitter =
        if c.lag_jitter = 0 then 0 else int r ((2 * c.lag_jitter) + 1) - c.lag_jitter
      in
      let base = max 1 (min 45 (lag.(f) + jitter)) in
      let acquirer =
        if acquired_by.(f) >= 0 && q >= c.quarters - 2
        then Some (List.hd by_family.(acquired_by.(f)))
        else None
      in
      List.iteri
        (fun i (fr : filer) ->
           let date = add_days (ymd period) (min 45 (base + i)) in
           let crd =
             match acquirer with
             | Some a -> a.crd
             | None -> fr.crd
           in
           let uses_sub = c.irregular && f mod 11 = 3 && i = 0 && Some fr <> subadviser in
           let included =
             (match fr.link with
              | Included -> List.filter (fun (o : filer) -> o.cik <> fr.cik) fl
              | _ -> [])
             @ if uses_sub then Option.to_list subadviser else []
           in
           let sub_seq = List.length included in
           if fr.link = Notice_to_first && i > 0
           then
             file
               ~f:fr
               ~crd
               ~period
               ~date
               ~kind:`Notice
               ~amend:None
               ~cover_other:[ lead ]
               ~included:[]
               []
           else (
             let rows =
               List.mapi
                 (fun j (s, n) ->
                    if uses_sub && j mod 9 = 0
                    then s, n, None, "SH", "", "DFND", string_of_int sub_seq
                    else s, n, None, "SH", "", "SOLE", "")
                 (rows_of fr.scale)
             in
             let odd =
               if not c.irregular
               then []
               else
                 List.filter_map
                   (fun (j, (s, n, _, _, _, _, _)) ->
                      match (j * 13) + f with
                      | k when k mod 41 = 0 ->
                        Some
                          ( s
                          , n
                          , None
                          , "SH"
                          , (if j mod 2 = 0 then "Put" else "Call")
                          , "SOLE"
                          , "" )
                      | k when k mod 43 = 0 ->
                        Some (s, 5000, Some "NOTE 2.5%", "PRN", "", "SOLE", "")
                      | _ -> None)
                   (List.mapi (fun j x -> j, x) rows)
             in
             let kind =
               if included <> [] && fr.link = Included && i = 1
               then `Combination
               else `Holdings
             in
             (* a late prior-period original: filed after the next quarter opened *)
             let date =
               if c.irregular && f mod 37 = 5 && q = c.quarters - 3 && i = 0
               then add_days (ymd period) 95
               else date
             in
             file
               ~f:fr
               ~crd
               ~period
               ~date
               ~kind
               ~amend:None
               ~cover_other:[]
               ~included
               (rows @ odd);
             if c.irregular
             then (
               let am = st [ 6; q; f; i ] in
               match int am 25 with
               | 0 ->
                 (* a restatement a few days later, one position doubled *)
                 file
                   ~f:fr
                   ~crd
                   ~period
                   ~date:(add_days date (2 + int am 5))
                   ~kind
                   ~amend:(Some (1, "RESTATEMENT"))
                   ~cover_other:[]
                   ~included
                   (List.mapi
                      (fun j (s, n, a, b, c, d, e) ->
                         s, (if j = 0 then 2 * n else n), a, b, c, d, e)
                      rows)
               | 1 ->
                 (* a late addition, long after the window *)
                 file
                   ~f:fr
                   ~crd
                   ~period
                   ~date:(add_days date (55 + int am 15))
                   ~kind
                   ~amend:(Some (1, "NEW HOLDINGS"))
                   ~cover_other:[]
                   ~included
                   [ int am c.securities, 1000, None, "SH", "", "SOLE", "" ]
               | 2 when i = 0 && f mod 3 = 0 ->
                 (* a second original for the same period *)
                 file
                   ~f:fr
                   ~crd
                   ~period
                   ~date:(add_days date 3)
                   ~kind
                   ~amend:None
                   ~cover_other:[]
                   ~included
                   rows
               | _ -> ())))
        fl
    done
  done;
  let sets =
    Hashtbl.fold (fun name b l -> (b.key, name, b) :: l) sets []
    |> List.sort (fun (a, _, _) (b, _, _) -> compare a b)
    |> List.map (fun (_, name, b) ->
      { name
      ; members =
          [ "SUBMISSION.tsv", Buffer.contents b.sub
          ; "COVERPAGE.tsv", Buffer.contents b.cover
          ; "INFOTABLE.tsv", Buffer.contents b.info
          ; "OTHERMANAGER.tsv", Buffer.contents b.other
          ; "OTHERMANAGER2.tsv", Buffer.contents b.other2
          ]
      })
  in
  { sets
  ; receipts = Buffer.contents receipts
  ; planted_families =
      List.map (fun f -> f.cik, Printf.sprintf "family-%05d" f.family) filers
  }
;;

let write ?(zip = true) t dir =
  let path p = Filename.concat dir p in
  let fresh p = if Sys.file_exists p then raise (Sys_error (p ^ " already exists")) in
  let targets =
    List.map (fun s -> path (if zip then s.name ^ ".zip" else s.name)) t.sets
  in
  List.iter fresh (path "receipts.tsv" :: targets);
  let save p data = Out_channel.with_open_bin p (fun oc -> output_string oc data) in
  List.iter2
    (fun s target ->
       if zip
       then (
         let z = Zip.open_out target in
         List.iter (fun (n, data) -> Zip.add_entry ~mtime:0. data z n) s.members;
         Zip.close_out z)
       else (
         Unix.mkdir target 0o755;
         List.iter (fun (n, data) -> save (Filename.concat target n) data) s.members))
    t.sets
    targets;
  save (path "receipts.tsv") t.receipts;
  targets
;;
