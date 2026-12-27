(* See ncen_roster.mli. *)

open Nport_io
module T = Thirteenf

type config =
  { as_of : string
  ; track_from : string
  ; track_until : string
  ; check_series : string list
  ; synthetic : bool
  }

type report =
  { summary : Yojson.Safe.t
  ; roster_tsv : string list
  ; crosscheck_tsv : string list
  }

(* Strict allowlists matching SEC Form N-CEN Readme (ncen_readme.pdf). ETF.TSV is intentionally never opened. *)
let submission_member = "SUBMISSION.TSV"

let submission_need =
  [ "ACCESSION_NUMBER"; "SUBMISSION_TYPE"; "CIK"; "FILING_DATE"; "REPORT_ENDING_PERIOD" ]
;;

let submission_want = [ "IS_REPORT_PERIOD_LT_12MONTH" ]
let registrant_member = "REGISTRANT.TSV"
let registrant_need = [ "ACCESSION_NUMBER"; "REGISTRANT_NAME"; "CIK" ]

let registrant_want =
  [ "IS_FIRST_FILING"; "IS_LAST_FILING"; "COUNTRY"; "INVESTMENT_COMPANY_TYPE" ]
;;

let terminated_member = "TERMINATED_ORGANIZATION.TSV"
let terminated_need = [ "ACCESSION_NUMBER"; "SERIES_ID" ]
let terminated_want = [ "SERIES_NAME"; "TERMINATION_DATE" ]
let fund_member = "FUND_REPORTED_INFO.TSV"
let fund_need = [ "FUND_ID"; "ACCESSION_NUMBER"; "FUND_NAME"; "SERIES_ID" ]

let fund_want =
  [ "IS_FIRST_FILING"; "IS_ETF"; "IS_ETMF"; "IS_INDEX"; "IS_MULTI_INVERSE_INDEX" ]
;;

let shares_member = "SHARES_OUTSTANDING.TSV"
let shares_need = [ "FUND_ID"; "CLASS_ID" ]
let shares_want = [ "CLASS_NAME"; "TICKER" ]
let exchange_member = "SECURITY_EXCHANGE.TSV"
let exchange_need = [ "FUND_ID" ]
let exchange_want = [ "FUND_EXCHANGE"; "FUND_TICKER_SYMBOL" ]

let month_num s =
  match String.uppercase_ascii s with
  | "JAN" -> Some 1
  | "FEB" -> Some 2
  | "MAR" -> Some 3
  | "APR" -> Some 4
  | "MAY" -> Some 5
  | "JUN" -> Some 6
  | "JUL" -> Some 7
  | "AUG" -> Some 8
  | "SEP" -> Some 9
  | "OCT" -> Some 10
  | "NOV" -> Some 11
  | "DEC" -> Some 12
  | _ -> None
;;

let embargo_month = String.sub T.embargo_start 0 7

let check_month ~name ~line ym =
  if ym >= embargo_month
  then
    refuse
      "%s line %d: termination month in the protected forward window (on or after %s)"
      name
      line
      embargo_month
  else Ok ym
;;

let is_digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s

let parse_termination_month ~name ~line raw =
  let s = String.trim raw in
  if s = ""
  then Error ()
  else (
    match T.parse_date s with
    | Some d ->
      if d >= T.embargo_start
      then
        refuse
          "%s line %d: date in the protected forward window (on or after %s)"
          name
          line
          T.embargo_start;
      Ok (String.sub d 0 7)
    | None ->
      (match String.split_on_char '/' s with
       | [ mm; yyyy ] when is_digits mm && is_digits yyyy && String.length yyyy = 4 ->
         let m = int_of_string mm in
         if m >= 1 && m <= 12
         then check_month ~name ~line (Printf.sprintf "%s-%02d" yyyy m)
         else Error ()
       | [ mm; dd; yyyy ]
         when is_digits mm && is_digits dd && is_digits yyyy && String.length yyyy = 4 ->
         let m = int_of_string mm
         and d = int_of_string dd in
         if m >= 1 && m <= 12 && d >= 1 && d <= 31
         then (
           let iso = Printf.sprintf "%s-%02d-%02d" yyyy m d in
           if iso >= T.embargo_start
           then
             refuse
               "%s line %d: date in the protected forward window (on or after %s)"
               name
               line
               T.embargo_start;
           Ok (String.sub iso 0 7))
         else Error ()
       | _ ->
         (match String.split_on_char '-' s with
          | [ yyyy; mm ] when is_digits yyyy && String.length yyyy = 4 && is_digits mm ->
            let m = int_of_string mm in
            if m >= 1 && m <= 12
            then check_month ~name ~line (Printf.sprintf "%s-%02d" yyyy m)
            else Error ()
          | [ mon; yyyy ] when is_digits yyyy && String.length yyyy = 4 ->
            (match month_num mon with
             | Some m -> check_month ~name ~line (Printf.sprintf "%s-%02d" yyyy m)
             | None -> Error ())
          | _ -> Error ())))
;;

let norm_cik raw =
  let s = String.trim raw in
  if s <> "" && is_digits s && String.length s < 10
  then String.make (10 - String.length s) '0' ^ s
  else s
;;

let norm_id raw = String.uppercase_ascii (String.trim raw)

let norm_flag raw =
  match String.uppercase_ascii (String.trim raw) with
  | "Y" | "YES" | "TRUE" | "1" -> "Y"
  | "N" | "NO" | "FALSE" | "0" -> "N"
  | "" -> ""
  | other -> other
;;

let sanitize s =
  String.map
    (fun c -> if c = '\t' || c = '\n' || c = '\r' then ' ' else c)
    (String.trim s)
;;

let is_amendment sub_type =
  let s = String.uppercase_ascii (String.trim sub_type) in
  String.ends_with ~suffix:"/A" s
;;

let is_nt sub_type =
  String.starts_with ~prefix:"NT " (String.uppercase_ascii (String.trim sub_type))
;;

type submission =
  { accession : string
  ; sub_type : string
  ; cik : string
  ; filing_date : string
  ; report_end : string
  ; lt_12m : string
  ; archive_name : string
  }

type registrant =
  { reg_name : string
  ; reg_cik : string
  ; reg_is_first : string
  ; reg_is_last : string
  ; country : string
  ; inv_co_type : string
  }

type fund_obs =
  { f_fund_id : string
  ; f_accession : string
  ; f_sub_type : string
  ; f_filing_date : string
  ; f_report_end : string
  ; f_cik : string
  ; f_reg_name : string
  ; f_country : string
  ; f_inv_co_type : string
  ; f_reg_is_last : string
  ; f_series_id : string
  ; f_fund_name : string
  ; f_is_first : string
  ; f_is_etf : string
  ; f_is_etmf : string
  ; f_is_index : string
  ; f_is_multi_inv : string
  ; f_archive : string
  }

type term_obs =
  { t_accession : string
  ; t_sub_type : string
  ; t_filing_date : string
  ; t_report_end : string
  ; t_cik : string
  ; t_series_id : string
  ; t_series_name : string
  ; t_term_month : string
  ; t_raw_term : string
  ; t_archive : string
  }

let is_etf_obs (o : fund_obs) = o.f_is_etf = "Y" || o.f_is_etmf = "Y"

let is_strict_us c =
  let u = String.uppercase_ascii (String.trim c) in
  u = "US" || u = "USA" || u = "UNITED STATES" || u = "UNITED STATES OF AMERICA"
;;

let compare_obs a b =
  match String.compare a.f_filing_date b.f_filing_date with
  | 0 ->
    (match compare (is_amendment a.f_sub_type) (is_amendment b.f_sub_type) with
     | 0 -> String.compare a.f_accession b.f_accession
     | c -> c)
  | c -> c
;;

let uniq_sorted l = List.sort_uniq String.compare (List.filter (fun s -> s <> "") l)

let median_int xs =
  match List.sort Int.compare xs with
  | [] -> None
  | l ->
    let a = Array.of_list l in
    let n = Array.length a in
    Some a.(n / 2)
;;

let pct_int xs p =
  match List.sort Int.compare xs with
  | [] -> None
  | l ->
    let a = Array.of_list l in
    let n = Array.length a in
    let i = min (n - 1) (int_of_float (Float.floor (p *. float (n - 1)))) in
    Some a.(i)
;;

let opt_int = function
  | None -> `Null
  | Some n -> `Int n
;;

let check_date_arg label d =
  match guarded_date ~name:label ~line:0 d with
  | Ok x -> x
  | Error () -> refuse "%s: unreadable date %s" label d
;;

let run cfg paths =
  let as_of = check_date_arg "--as-of" cfg.as_of in
  let track_from = check_date_arg "--track-from" cfg.track_from in
  let track_until = check_date_arg "--track-until" cfg.track_until in
  let as_of_ym = String.sub as_of 0 7 in
  let track_from_ym = String.sub track_from 0 7 in
  let track_until_ym = String.sub track_until 0 7 in
  let check_set = List.map norm_id cfg.check_series in
  let archives = List.sort String.compare paths in
  if archives = [] then refuse "no N-CEN archives supplied";
  let subs : (string, submission) Hashtbl.t = Hashtbl.create 8192 in
  let fund_obs_by_series : (string, fund_obs list) Hashtbl.t = Hashtbl.create 16384 in
  let term_obs_by_series : (string, term_obs list) Hashtbl.t = Hashtbl.create 4096 in
  let classes_by_fund : (string, (string * string) list) Hashtbl.t =
    Hashtbl.create 16384
  in
  let exchanges_by_fund : (string, (string * string) list) Hashtbl.t =
    Hashtbl.create 16384
  in
  let missing_series_id_rows = ref 0 in
  let missing_term_series_rows = ref 0 in
  let bad_term_date_rows = ref 0 in
  let malformed_rows = ref 0 in
  let bad_date_rows = ref 0 in
  let nt_submissions = ref 0 in
  let ncen_submissions = ref 0 in
  let ncena_submissions = ref 0 in
  let unjoined_fund_rows = ref 0 in
  let unjoined_term_rows = ref 0 in
  let duplicate_submission_accessions = ref 0 in
  let etf_tsv_present_skipped = ref 0 in
  let dropped_cols_by_table : (string, (string, unit) Hashtbl.t) Hashtbl.t =
    Hashtbl.create 8
  in
  let archive_digests = ref [] in
  let record_dropped tbl cols =
    let h =
      match Hashtbl.find_opt dropped_cols_by_table tbl with
      | Some x -> x
      | None ->
        let x = Hashtbl.create 32 in
        Hashtbl.add dropped_cols_by_table tbl x;
        x
    in
    List.iter (fun c -> Hashtbl.replace h c ()) cols
  in
  let read_opt_table arch member ~need ~want f =
    if has_member arch member
    then (
      let (_, dropped), _ =
        read_member arch member (fun next ->
          table ~name:member ~need ~want next (fun line get ok ->
            if not ok then incr malformed_rows;
            f line get))
      in
      record_dropped member dropped)
  in
  List.iter
    (fun path ->
       let aname = Filename.basename path in
       let arch = open_archive path in
       Fun.protect
         ~finally:(fun () -> close_archive arch)
         (fun () ->
            if has_member arch "ETF.TSV" then incr etf_tsv_present_skipped;
            let local_subs : (string, submission) Hashtbl.t = Hashtbl.create 1024 in
            let local_regs : (string, registrant) Hashtbl.t = Hashtbl.create 1024 in
            let (_, sub_dropped), sub_sha =
              read_member arch submission_member (fun next ->
                table
                  ~name:submission_member
                  ~need:submission_need
                  ~want:submission_want
                  next
                  (fun line get ok ->
                     if not ok then incr malformed_rows;
                     let acc = norm_id (get "ACCESSION_NUMBER") in
                     let sub_type = sanitize (get "SUBMISSION_TYPE") in
                     let cik = norm_cik (get "CIK") in
                     let fd =
                       match
                         guarded_date ~name:submission_member ~line (get "FILING_DATE")
                       with
                       | Ok d -> d
                       | Error () -> ""
                     in
                     let rep =
                       match
                         guarded_date
                           ~name:submission_member
                           ~line
                           (get "REPORT_ENDING_PERIOD")
                       with
                       | Ok d -> d
                       | Error () -> ""
                     in
                     if fd = "" || rep = "" then incr bad_date_rows;
                     if acc <> ""
                     then (
                       let s =
                         { accession = acc
                         ; sub_type
                         ; cik
                         ; filing_date = fd
                         ; report_end = rep
                         ; lt_12m = norm_flag (get "IS_REPORT_PERIOD_LT_12MONTH")
                         ; archive_name = aname
                         }
                       in
                       if Hashtbl.mem subs acc
                       then incr duplicate_submission_accessions
                       else (
                         if is_nt sub_type
                         then incr nt_submissions
                         else if is_amendment sub_type
                         then incr ncena_submissions
                         else incr ncen_submissions;
                         Hashtbl.replace subs acc s;
                         Hashtbl.replace local_subs acc s))))
            in
            record_dropped submission_member sub_dropped;
            archive_digests := (aname, sub_sha) :: !archive_digests;
            read_opt_table
              arch
              registrant_member
              ~need:registrant_need
              ~want:registrant_want
              (fun _line get ->
                 let acc = norm_id (get "ACCESSION_NUMBER") in
                 if acc <> ""
                 then (
                   let r =
                     { reg_name = sanitize (get "REGISTRANT_NAME")
                     ; reg_cik = norm_cik (get "CIK")
                     ; reg_is_first = norm_flag (get "IS_FIRST_FILING")
                     ; reg_is_last = norm_flag (get "IS_LAST_FILING")
                     ; country = String.uppercase_ascii (sanitize (get "COUNTRY"))
                     ; inv_co_type = sanitize (get "INVESTMENT_COMPANY_TYPE")
                     }
                   in
                   Hashtbl.replace local_regs acc r));
            let local_fund_ids : (string, string) Hashtbl.t = Hashtbl.create 4096 in
            read_opt_table
              arch
              fund_member
              ~need:fund_need
              ~want:fund_want
              (fun _line get ->
                 let acc = norm_id (get "ACCESSION_NUMBER") in
                 let sid = norm_id (get "SERIES_ID") in
                 let fid = norm_id (get "FUND_ID") in
                 if sid = ""
                 then incr missing_series_id_rows
                 else (
                   match Hashtbl.find_opt local_subs acc with
                   | None -> incr unjoined_fund_rows
                   | Some s ->
                     if fid <> "" then Hashtbl.replace local_fund_ids fid sid;
                     let r = Hashtbl.find_opt local_regs acc in
                     let obs =
                       { f_fund_id = fid
                       ; f_accession = acc
                       ; f_sub_type = s.sub_type
                       ; f_filing_date = s.filing_date
                       ; f_report_end = s.report_end
                       ; f_cik =
                           (match r with
                            | Some x when x.reg_cik <> "" -> x.reg_cik
                            | _ -> s.cik)
                       ; f_reg_name = Option.fold ~none:"" ~some:(fun x -> x.reg_name) r
                       ; f_country = Option.fold ~none:"" ~some:(fun x -> x.country) r
                       ; f_inv_co_type =
                           Option.fold ~none:"" ~some:(fun x -> x.inv_co_type) r
                       ; f_reg_is_last =
                           Option.fold ~none:"" ~some:(fun x -> x.reg_is_last) r
                       ; f_series_id = sid
                       ; f_fund_name = sanitize (get "FUND_NAME")
                       ; f_is_first = norm_flag (get "IS_FIRST_FILING")
                       ; f_is_etf = norm_flag (get "IS_ETF")
                       ; f_is_etmf = norm_flag (get "IS_ETMF")
                       ; f_is_index = norm_flag (get "IS_INDEX")
                       ; f_is_multi_inv = norm_flag (get "IS_MULTI_INVERSE_INDEX")
                       ; f_archive = aname
                       }
                     in
                     let prev =
                       Option.value ~default:[] (Hashtbl.find_opt fund_obs_by_series sid)
                     in
                     Hashtbl.replace fund_obs_by_series sid (obs :: prev)));
            read_opt_table
              arch
              terminated_member
              ~need:terminated_need
              ~want:terminated_want
              (fun line get ->
                 let acc = norm_id (get "ACCESSION_NUMBER") in
                 let sid = norm_id (get "SERIES_ID") in
                 let raw_td = sanitize (get "TERMINATION_DATE") in
                 let tm =
                   if raw_td = ""
                   then ""
                   else (
                     match
                       parse_termination_month ~name:terminated_member ~line raw_td
                     with
                     | Ok m -> m
                     | Error () ->
                       incr bad_term_date_rows;
                       "")
                 in
                 if sid = ""
                 then incr missing_term_series_rows
                 else (
                   match Hashtbl.find_opt local_subs acc with
                   | None -> incr unjoined_term_rows
                   | Some s ->
                     let r = Hashtbl.find_opt local_regs acc in
                     let obs =
                       { t_accession = acc
                       ; t_sub_type = s.sub_type
                       ; t_filing_date = s.filing_date
                       ; t_report_end = s.report_end
                       ; t_cik =
                           (match r with
                            | Some x when x.reg_cik <> "" -> x.reg_cik
                            | _ -> s.cik)
                       ; t_series_id = sid
                       ; t_series_name = sanitize (get "SERIES_NAME")
                       ; t_term_month = tm
                       ; t_raw_term = raw_td
                       ; t_archive = aname
                       }
                     in
                     let prev =
                       Option.value ~default:[] (Hashtbl.find_opt term_obs_by_series sid)
                     in
                     Hashtbl.replace term_obs_by_series sid (obs :: prev)));
            read_opt_table
              arch
              shares_member
              ~need:shares_need
              ~want:shares_want
              (fun _line get ->
                 let fid = norm_id (get "FUND_ID") in
                 if fid <> "" && Hashtbl.mem local_fund_ids fid
                 then (
                   let cid = norm_id (get "CLASS_ID") in
                   let ticker = norm_id (get "TICKER") in
                   let prev =
                     Option.value ~default:[] (Hashtbl.find_opt classes_by_fund fid)
                   in
                   Hashtbl.replace classes_by_fund fid ((cid, ticker) :: prev)));
            read_opt_table
              arch
              exchange_member
              ~need:exchange_need
              ~want:exchange_want
              (fun _line get ->
                 let fid = norm_id (get "FUND_ID") in
                 if fid <> "" && Hashtbl.mem local_fund_ids fid
                 then (
                   let exch = sanitize (get "FUND_EXCHANGE") in
                   let ticker = norm_id (get "FUND_TICKER_SYMBOL") in
                   let prev =
                     Option.value ~default:[] (Hashtbl.find_opt exchanges_by_fund fid)
                   in
                   Hashtbl.replace exchanges_by_fund fid ((exch, ticker) :: prev)))))
    archives;
  (* Collect all series seen in fund_reported_info or terminated_organization. *)
  let all_series_tbl : (string, unit) Hashtbl.t = Hashtbl.create 16384 in
  Hashtbl.iter (fun sid _ -> Hashtbl.replace all_series_tbl sid ()) fund_obs_by_series;
  Hashtbl.iter (fun sid _ -> Hashtbl.replace all_series_tbl sid ()) term_obs_by_series;
  let all_series =
    List.sort String.compare (List.of_seq (Hashtbl.to_seq_keys all_series_tbl))
  in
  let etf_series_any = ref 0 in
  let etmf_series_any = ref 0 in
  let index_etf_series = ref 0 in
  let multi_inv_etf_series = ref 0 in
  let multi_cik_conflicts = ref 0 in
  let etf_flag_flips = ref 0 in
  let non_us_etf_series = ref 0 in
  let roster_known_by_as_of = ref 0 in
  let roster_period_2023_filed_later = ref 0 in
  let roster_first_seen_post_2023_spanning = ref 0 in
  let roster_terminated_before_or_at_as_of = ref 0 in
  let track_terminated_in_window = ref 0 in
  let track_terminated_via_reg_last = ref 0 in
  let track_terminated_after_window = ref 0 in
  let track_continuing_through_window = ref 0 in
  let track_missing_subsequent = ref 0 in
  let track_conflicting_after_term = ref 0 in
  let filing_lags_2023 = ref [] in
  let ticker_to_series : (string, (string, unit) Hashtbl.t) Hashtbl.t =
    Hashtbl.create 8192
  in
  let roster_rows = ref [] in
  let latest_obs obs =
    match List.sort compare_obs obs with
    | [] -> None
    | l -> Some (List.nth l (List.length l - 1))
  in
  let effective_term_month terms =
    List.filter_map
      (fun t -> if t.t_term_month <> "" then Some t.t_term_month else None)
      terms
    |> List.sort String.compare
    |> function
    | m :: _ -> Some m
    | [] -> None
  in
  let tickers_of_obs obs =
    let fids = List.map (fun o -> o.f_fund_id) obs in
    let ts1 =
      List.concat_map
        (fun fid ->
           List.map snd (Option.value ~default:[] (Hashtbl.find_opt classes_by_fund fid)))
        fids
    in
    let ts2 =
      List.concat_map
        (fun fid ->
           List.map
             snd
             (Option.value ~default:[] (Hashtbl.find_opt exchanges_by_fund fid)))
        fids
    in
    uniq_sorted (ts1 @ ts2)
  in
  let exchanges_of_obs obs =
    List.concat_map
      (fun o ->
         List.map
           fst
           (Option.value ~default:[] (Hashtbl.find_opt exchanges_by_fund o.f_fund_id)))
      obs
    |> uniq_sorted
  in
  let class_ids_of_obs obs =
    List.concat_map
      (fun o ->
         List.map
           fst
           (Option.value ~default:[] (Hashtbl.find_opt classes_by_fund o.f_fund_id)))
      obs
    |> uniq_sorted
  in
  List.iter
    (fun sid ->
       let fobs =
         List.sort
           compare_obs
           (Option.value ~default:[] (Hashtbl.find_opt fund_obs_by_series sid))
       in
       let tobs =
         List.sort
           (fun a b ->
              compare (a.t_filing_date, a.t_accession) (b.t_filing_date, b.t_accession))
           (Option.value ~default:[] (Hashtbl.find_opt term_obs_by_series sid))
       in
       let any_etf = List.exists (fun o -> o.f_is_etf = "Y") fobs in
       let any_etmf = List.exists (fun o -> o.f_is_etmf = "Y") fobs in
       if any_etf || any_etmf
       then (
         if any_etf then incr etf_series_any;
         if any_etmf then incr etmf_series_any;
         if List.exists (fun o -> o.f_is_index = "Y") fobs then incr index_etf_series;
         if List.exists (fun o -> o.f_is_multi_inv = "Y") fobs
         then incr multi_inv_etf_series;
         let ciks = uniq_sorted (List.map (fun o -> o.f_cik) fobs) in
         if List.length ciks > 1 then incr multi_cik_conflicts;
         let flags = List.sort_uniq compare (List.map is_etf_obs fobs) in
         if List.length flags > 1 then incr etf_flag_flips;
         let countries = uniq_sorted (List.map (fun o -> o.f_country) fobs) in
         if countries <> [] && not (List.exists is_strict_us countries)
         then incr non_us_etf_series;
         let tickers = tickers_of_obs fobs in
         List.iter
           (fun tk ->
              let h =
                match Hashtbl.find_opt ticker_to_series tk with
                | Some x -> x
                | None ->
                  let x = Hashtbl.create 4 in
                  Hashtbl.add ticker_to_series tk x;
                  x
              in
              Hashtbl.replace h sid ())
           tickers;
         let obs_by_as_of =
           List.filter (fun o -> o.f_filing_date <> "" && o.f_filing_date <= as_of) fobs
         in
         let obs_rep_le_as_of_filed_later =
           List.filter
             (fun o ->
                o.f_filing_date > as_of
                && o.f_report_end <> ""
                && o.f_report_end <= as_of
                && o.f_report_end >= "2023-01-01")
             fobs
         in
         List.iter
           (fun o ->
              if o.f_report_end <> "" && o.f_filing_date <> ""
              then
                filing_lags_2023
                := days_between o.f_report_end o.f_filing_date :: !filing_lags_2023)
           obs_rep_le_as_of_filed_later;
         let obs_spanning_after =
           List.filter
             (fun o -> o.f_report_end > as_of && o.f_report_end <= "2024-12-31")
             fobs
         in
         let terms_known_by_as_of =
           List.filter (fun t -> t.t_filing_date <> "" && t.t_filing_date <= as_of) tobs
         in
         let term_m_by_as_of = effective_term_month terms_known_by_as_of in
         let term_m_all = effective_term_month tobs in
         let terminated_by_as_of =
           match term_m_by_as_of with
           | Some m when m <= as_of_ym -> true
           | _ ->
             (match latest_obs obs_by_as_of with
              | Some o -> o.f_reg_is_last = "Y" && o.f_report_end <= as_of
              | None -> false)
         in
         let cohort =
           match obs_by_as_of, obs_rep_le_as_of_filed_later, obs_spanning_after with
           | _ :: _, _, _ ->
             (match latest_obs obs_by_as_of with
              | Some o when is_etf_obs o && not terminated_by_as_of ->
                incr roster_known_by_as_of;
                Some ("known_by_as_of", o)
              | Some _ when terminated_by_as_of ->
                incr roster_terminated_before_or_at_as_of;
                None
              | _ -> None)
           | [], _ :: _, _ ->
             (match latest_obs obs_rep_le_as_of_filed_later with
              | Some o when is_etf_obs o ->
                let term_at_or_before =
                  match term_m_all with
                  | Some m -> m <= as_of_ym
                  | None -> false
                in
                if term_at_or_before
                then (
                  incr roster_terminated_before_or_at_as_of;
                  None)
                else (
                  incr roster_period_2023_filed_later;
                  Some ("period_ended_2023_filed_later", o))
              | _ -> None)
           | [], [], _ :: _ ->
             (match latest_obs obs_spanning_after with
              | Some o when is_etf_obs o && o.f_is_first <> "Y" ->
                incr roster_first_seen_post_2023_spanning;
                Some ("first_seen_post_as_of_spanning", o)
              | _ -> None)
           | [], [], [] -> None
         in
         match cohort with
         | None -> ()
         | Some (bucket, rep_o) ->
           let max_term_report_end =
             List.filter_map
               (fun t ->
                  if t.t_term_month <> "" && t.t_report_end <> ""
                  then Some t.t_report_end
                  else None)
               tobs
             |> List.sort String.compare
             |> List.rev
             |> function
             | x :: _ -> Some x
             | [] -> None
           in
           (* A fund's own fiscal-year-end report covers the month it terminated; only a later
              fiscal period reporting it in FUND_REPORTED_INFO counts as active after termination. *)
           let term_after_filing =
             match term_m_all, max_term_report_end with
             | Some m, Some tre ->
               List.exists
                 (fun o ->
                    o.f_report_end > tre
                    && o.f_report_end > m ^ "-31"
                    && o.f_is_first <> "Y")
                 fobs
             | _ -> false
           in
           let reg_last_only =
             term_m_all = None
             &&
             match latest_obs fobs with
             | Some o ->
               o.f_reg_is_last = "Y"
               && o.f_report_end >= track_from
               && o.f_report_end <= track_until
             | None -> false
           in
           let has_2025_plus_active =
             List.exists (fun o -> o.f_report_end >= "2025-01-01") fobs
           in
           let status_2024_2025 =
             if term_after_filing
             then (
               incr track_conflicting_after_term;
               "conflicting_active_after_termination")
             else (
               match term_m_all with
               | Some m when m >= track_from_ym && m <= track_until_ym ->
                 incr track_terminated_in_window;
                 "terminated_in_2024_2025"
               | Some m when m > track_until_ym ->
                 incr track_terminated_after_window;
                 "terminated_after_2025"
               | Some _ ->
                 incr roster_terminated_before_or_at_as_of;
                 "terminated_on_or_before_2023"
               | None when reg_last_only ->
                 incr track_terminated_via_reg_last;
                 "terminated_via_reg_last_filing"
               | None when has_2025_plus_active ->
                 incr track_continuing_through_window;
                 "continuing_through_2025"
               | None ->
                 incr track_missing_subsequent;
                 "missing_subsequent_filing")
           in
           let row =
             String.concat
               "\t"
               [ sid
               ; bucket
               ; status_2024_2025
               ; rep_o.f_cik
               ; rep_o.f_reg_name
               ; rep_o.f_country
               ; rep_o.f_inv_co_type
               ; rep_o.f_fund_name
               ; String.concat "," (class_ids_of_obs fobs)
               ; String.concat "," tickers
               ; String.concat "," (exchanges_of_obs fobs)
               ; rep_o.f_filing_date
               ; rep_o.f_report_end
               ; Option.value ~default:"" term_m_all
               ; (if List.length ciks > 1 then "yes" else "no")
               ; (if List.length flags > 1 then "yes" else "no")
               ; rep_o.f_is_index
               ; rep_o.f_is_multi_inv
               ]
           in
           roster_rows := row :: !roster_rows))
    all_series;
  let reused_tickers =
    Hashtbl.fold
      (fun _ h acc -> if Hashtbl.length h > 1 then acc + 1 else acc)
      ticker_to_series
      0
  in
  (* Cross-check timeline for frozen target series, never substituting missing ones. *)
  let crosscheck_header =
    "series_id\tkind\tfiling_date\treport_ending_period\tsubmission_type\taccession\tcik\tregistrant_name\tcountry\tinv_co_type\tfund_name\tis_etf\tis_etmf\tis_index\tis_multi_inverse\tis_first_filing\treg_is_last_filing\tclass_ids\ttickers\texchanges\ttermination_month\tarchive"
  in
  let crosscheck_rows = ref [] in
  let crosscheck_json =
    List.map
      (fun sid ->
         let fobs =
           List.sort
             compare_obs
             (Option.value ~default:[] (Hashtbl.find_opt fund_obs_by_series sid))
         in
         let tobs =
           List.sort
             (fun a b ->
                compare (a.t_filing_date, a.t_accession) (b.t_filing_date, b.t_accession))
             (Option.value ~default:[] (Hashtbl.find_opt term_obs_by_series sid))
         in
         List.iter
           (fun o ->
              crosscheck_rows
              := String.concat
                   "\t"
                   [ sid
                   ; "fund_report"
                   ; o.f_filing_date
                   ; o.f_report_end
                   ; o.f_sub_type
                   ; o.f_accession
                   ; o.f_cik
                   ; o.f_reg_name
                   ; o.f_country
                   ; o.f_inv_co_type
                   ; o.f_fund_name
                   ; o.f_is_etf
                   ; o.f_is_etmf
                   ; o.f_is_index
                   ; o.f_is_multi_inv
                   ; o.f_is_first
                   ; o.f_reg_is_last
                   ; String.concat
                       ","
                       (uniq_sorted
                          (List.map
                             fst
                             (Option.value
                                ~default:[]
                                (Hashtbl.find_opt classes_by_fund o.f_fund_id))))
                   ; String.concat "," (tickers_of_obs [ o ])
                   ; String.concat "," (exchanges_of_obs [ o ])
                   ; ""
                   ; o.f_archive
                   ]
                 :: !crosscheck_rows)
           fobs;
         List.iter
           (fun t ->
              crosscheck_rows
              := String.concat
                   "\t"
                   [ sid
                   ; "terminated_organization"
                   ; t.t_filing_date
                   ; t.t_report_end
                   ; t.t_sub_type
                   ; t.t_accession
                   ; t.t_cik
                   ; ""
                   ; ""
                   ; ""
                   ; t.t_series_name
                   ; ""
                   ; ""
                   ; ""
                   ; ""
                   ; ""
                   ; ""
                   ; ""
                   ; ""
                   ; ""
                   ; t.t_term_month
                   ; t.t_archive
                   ]
                 :: !crosscheck_rows)
           tobs;
         `Assoc
           [ "series_id", `String sid
           ; "fund_report_rows", `Int (List.length fobs)
           ; "termination_rows", `Int (List.length tobs)
           ; "present_in_any_archive", `Bool (fobs <> [] || tobs <> [])
           ; ( "known_by_as_of"
             , `Bool
                 (List.exists (fun o -> o.f_filing_date <= as_of && is_etf_obs o) fobs) )
           ; ( "terminated_months"
             , `List
                 (List.map
                    (fun m -> `String m)
                    (uniq_sorted (List.map (fun t -> t.t_term_month) tobs))) )
           ; ( "ciks"
             , `List
                 (List.map
                    (fun c -> `String c)
                    (uniq_sorted (List.map (fun o -> o.f_cik) fobs))) )
           ; "tickers", `List (List.map (fun tk -> `String tk) (tickers_of_obs fobs))
           ; ( "last_report_end"
             , `String
                 (match latest_obs fobs with
                  | Some o -> o.f_report_end
                  | None -> "") )
           ; ( "last_filing_date"
             , `String
                 (match latest_obs fobs with
                  | Some o -> o.f_filing_date
                  | None -> "") )
           ])
      check_set
  in
  let roster_header =
    "series_id\tavailability_bucket\tstatus_2024_2025\tcik\tregistrant_name\tcountry\tinv_co_type\tfund_name\tclass_ids\ttickers\texchanges\tanchor_filing_date\tanchor_report_end\ttermination_month\tmulti_cik_conflict\tetf_flag_flip\tis_index\tis_multi_inverse"
  in
  let dropped_json =
    `Assoc
      (Hashtbl.to_seq dropped_cols_by_table
       |> List.of_seq
       |> List.sort (fun (a, _) (b, _) -> String.compare a b)
       |> List.map (fun (tbl, h) ->
         ( tbl
         , `List
             (List.of_seq (Hashtbl.to_seq_keys h)
              |> List.sort String.compare
              |> List.map (fun c -> `String c)) )))
  in
  let summary =
    `Assoc
      [ "schema", `String "ncen-roster-v1"
      ; "synthetic", `Bool cfg.synthetic
      ; "as_of", `String as_of
      ; "track_from", `String track_from
      ; "track_until", `String track_until
      ; "protected_from", `String T.embargo_start
      ; "archives_read", `Int (List.length archives)
      ; ( "archive_submission_sha256"
        , `Assoc
            (List.sort compare !archive_digests |> List.map (fun (k, v) -> k, `String v))
        )
      ; "etf_tsv_present_and_skipped", `Int !etf_tsv_present_skipped
      ; ( "submissions"
        , `Assoc
            [ "ncen", `Int !ncen_submissions
            ; "ncen_amendment", `Int !ncena_submissions
            ; "nt_notices", `Int !nt_submissions
            ; "duplicate_accessions_skipped", `Int !duplicate_submission_accessions
            ] )
      ; ( "data_quality"
        , `Assoc
            [ "malformed_rows", `Int !malformed_rows
            ; "bad_date_rows", `Int !bad_date_rows
            ; "bad_term_date_rows", `Int !bad_term_date_rows
            ; "missing_series_id_rows", `Int !missing_series_id_rows
            ; "missing_term_series_rows", `Int !missing_term_series_rows
            ; "unjoined_fund_rows", `Int !unjoined_fund_rows
            ; "unjoined_term_rows", `Int !unjoined_term_rows
            ; "multi_cik_conflicts", `Int !multi_cik_conflicts
            ; "etf_flag_flips", `Int !etf_flag_flips
            ; "reused_tickers_across_series", `Int reused_tickers
            ; "non_us_etf_series", `Int !non_us_etf_series
            ] )
      ; ( "universe_counts"
        , `Assoc
            [ "all_series_seen", `Int (List.length all_series)
            ; "etf_series_any", `Int !etf_series_any
            ; "etmf_series_any", `Int !etmf_series_any
            ; "index_etf_series", `Int !index_etf_series
            ; "multi_inverse_etf_series", `Int !multi_inv_etf_series
            ] )
      ; ( "roster_as_of"
        , `Assoc
            [ "known_by_as_of", `Int !roster_known_by_as_of
            ; "period_2023_filed_after_as_of", `Int !roster_period_2023_filed_later
            ; "first_seen_post_as_of_spanning", `Int !roster_first_seen_post_2023_spanning
            ; "terminated_on_or_before_as_of", `Int !roster_terminated_before_or_at_as_of
            ; ( "filing_lag_days_period_2023_filed_later"
              , `Assoc
                  [ "count", `Int (List.length !filing_lags_2023)
                  ; "median", opt_int (median_int !filing_lags_2023)
                  ; "p90", opt_int (pct_int !filing_lags_2023 0.90)
                  ; "max", opt_int (pct_int !filing_lags_2023 1.0)
                  ] )
            ] )
      ; ( "tracking_2024_2025"
        , `Assoc
            [ "terminated_in_2024_2025", `Int !track_terminated_in_window
            ; "terminated_via_reg_last_filing", `Int !track_terminated_via_reg_last
            ; "terminated_after_2025", `Int !track_terminated_after_window
            ; "continuing_through_2025", `Int !track_continuing_through_window
            ; "missing_subsequent_filing", `Int !track_missing_subsequent
            ; "conflicting_active_after_termination", `Int !track_conflicting_after_term
            ] )
      ; "crosscheck", `List crosscheck_json
      ; "dropped_unapproved_columns", dropped_json
      ]
  in
  { summary
  ; roster_tsv = roster_header :: List.rev !roster_rows
  ; crosscheck_tsv = crosscheck_header :: List.rev !crosscheck_rows
  }
;;

let write_report ~out (r : report) =
  if Sys.file_exists out then refuse "%s already exists" out;
  Sys.mkdir out 0o755;
  let write_all name lines =
    let w = create (Filename.concat out name) in
    List.iter (write_line w) lines;
    ignore (finish w)
  in
  write_all "roster.tsv" r.roster_tsv;
  write_all "crosscheck.tsv" r.crosscheck_tsv;
  write_all "roster.json" [ Yojson.Safe.pretty_to_string r.summary ];
  r.summary
;;
