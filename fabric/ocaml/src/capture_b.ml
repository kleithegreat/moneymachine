module Posix = Unix
open Core

let ns_per_sec = 1_000_000_000L
let ns_per_day = 86_400_000_000_000L
let unix_epoch = Date.create_exn ~y:1970 ~m:Month.Jan ~d:1

let div_floor a b =
  let q = Int64.(a / b) in
  let r = Int64.(a % b) in
  if Int64.(r <> 0L) && Bool.(Int64.(r < 0L) <> Int64.(b < 0L)) then Int64.(q - 1L) else q
;;

let mod_floor a b = Int64.(a - (div_floor a b * b))

let dow_index = function
  | Day_of_week.Sun -> 0
  | Mon -> 1
  | Tue -> 2
  | Wed -> 3
  | Thu -> 4
  | Fri -> 5
  | Sat -> 6
;;

let nth_weekday ~year ~month ~weekday ~n =
  let first = Date.create_exn ~y:year ~m:month ~d:1 in
  let target = dow_index weekday in
  let first_idx = dow_index (Date.day_of_week first) in
  let offset = (target - first_idx + 7) % 7 in
  Date.add_days first (offset + (7 * (n - 1)))
;;

let last_weekday ~year ~month ~weekday =
  let last_day = Date.days_in_month ~year ~month in
  let last = Date.create_exn ~y:year ~m:month ~d:last_day in
  let target = dow_index weekday in
  let last_idx = dow_index (Date.day_of_week last) in
  let offset_back = (last_idx - target + 7) % 7 in
  Date.add_days last (-offset_back)
;;

let wall_to_utc_ns ~date ~hour ~minute ~second ~nanosecond ~offset_seconds =
  let days = Date.diff date unix_epoch |> Int64.of_int in
  let secs = Int64.of_int ((hour * 3600) + (minute * 60) + second) in
  let wall_ns = Int64.((days * ns_per_day) + (secs * ns_per_sec) + of_int nanosecond) in
  Int64.(wall_ns - (of_int offset_seconds * ns_per_sec))
;;

let utc_ns_to_wall utc_ns =
  let day_index = div_floor utc_ns ns_per_day |> Int64.to_int_exn in
  let ns_of_day = mod_floor utc_ns ns_per_day in
  let date = Date.add_days unix_epoch day_index in
  let sec_of_day = Int64.(ns_of_day / ns_per_sec |> to_int_exn) in
  let nanosecond = Int64.(ns_of_day % ns_per_sec |> to_int_exn) in
  let hour = sec_of_day / 3600 in
  let minute = sec_of_day / 60 % 60 in
  let second = sec_of_day % 60 in
  date, hour, minute, second, nanosecond
;;

let dst_bounds_utc_ns ~year =
  let mar_2nd_sun = nth_weekday ~year ~month:Month.Mar ~weekday:Day_of_week.Sun ~n:2 in
  let nov_1st_sun = nth_weekday ~year ~month:Month.Nov ~weekday:Day_of_week.Sun ~n:1 in
  let dst_start =
    wall_to_utc_ns
      ~date:mar_2nd_sun
      ~hour:2
      ~minute:0
      ~second:0
      ~nanosecond:0
      ~offset_seconds:(-18_000)
  in
  let dst_end =
    wall_to_utc_ns
      ~date:nov_1st_sun
      ~hour:2
      ~minute:0
      ~second:0
      ~nanosecond:0
      ~offset_seconds:(-14_400)
  in
  mar_2nd_sun, nov_1st_sun, dst_start, dst_end
;;

let et_offset_for_utc_ns utc_ns =
  let utc_date, _, _, _, _ = utc_ns_to_wall utc_ns in
  let year = Date.year utc_date in
  let _, _, dst_start, dst_end = dst_bounds_utc_ns ~year in
  if Int64.(utc_ns >= dst_start && utc_ns < dst_end) then -14_400 else -18_000
;;

let utc_ns_to_et utc_ns =
  let offset_seconds = et_offset_for_utc_ns utc_ns in
  let shifted = Int64.(utc_ns + (of_int offset_seconds * ns_per_sec)) in
  let date, hour, minute, second, nanosecond = utc_ns_to_wall shifted in
  date, hour, minute, second, nanosecond, offset_seconds
;;

let et_to_utc_ns ~date ~hour ~minute ?(second = 0) ?(nanosecond = 0) () =
  if
    hour < 0
    || hour > 23
    || minute < 0
    || minute > 59
    || second < 0
    || second > 59
    || nanosecond < 0
    || nanosecond > 999_999_999
  then Error "ET wall-clock component out of range"
  else (
    let year = Date.year date in
    let mar_2nd_sun, nov_1st_sun, _, _ = dst_bounds_utc_ns ~year in
    let offset_res =
      if Date.equal date mar_2nd_sun
      then
        if hour < 2
        then Ok (-18_000)
        else if hour = 2
        then Error "non-existent ET spring-forward wall time (02:00..02:59)"
        else Ok (-14_400)
      else if Date.equal date nov_1st_sun
      then
        if hour < 1
        then Ok (-14_400)
        else if hour = 1
        then
          Error "ambiguous ET fall-back wall time (01:00..01:59); provide explicit offset"
        else Ok (-18_000)
      else if Date.(date > mar_2nd_sun && date < nov_1st_sun)
      then Ok (-14_400)
      else Ok (-18_000)
    in
    Result.map offset_res ~f:(fun offset_seconds ->
      wall_to_utc_ns ~date ~hour ~minute ~second ~nanosecond ~offset_seconds))
;;

let format_subsec nanosecond =
  if nanosecond = 0
  then ""
  else sprintf ".%09d" nanosecond |> String.rstrip ~drop:(Char.equal '0')
;;

let format_utc_ns_iso utc_ns =
  let date, hour, minute, second, nanosecond = utc_ns_to_wall utc_ns in
  sprintf
    "%sT%02d:%02d:%02d%sZ"
    (Date.to_string date)
    hour
    minute
    second
    (format_subsec nanosecond)
;;

let format_et_iso utc_ns =
  let date, hour, minute, second, nanosecond, offset_s = utc_ns_to_et utc_ns in
  let sign = if offset_s < 0 then '-' else '+' in
  let abs_m = Int.abs offset_s / 60 in
  sprintf
    "%sT%02d:%02d:%02d%s%c%02d:%02d"
    (Date.to_string date)
    hour
    minute
    second
    (format_subsec nanosecond)
    sign
    (abs_m / 60)
    (abs_m % 60)
;;

let monday_cutoff_utc_ns date =
  match Date.day_of_week date with
  | Day_of_week.Mon -> et_to_utc_ns ~date ~hour:10 ~minute:0 ()
  | _ ->
    Error (sprintf "expected Monday for 10:00 ET cutoff, got %s" (Date.to_string date))
;;

let observed_fixed_holiday ~year ~month ~day =
  let d = Date.create_exn ~y:year ~m:month ~d:day in
  match Date.day_of_week d with
  | Day_of_week.Sat -> Date.add_days d (-1)
  | Sun -> Date.add_days d 1
  | _ -> d
;;

let is_us_federal_holiday date =
  let year = Date.year date in
  let fixed_holidays =
    [ observed_fixed_holiday ~year ~month:Month.Jan ~day:1
    ; observed_fixed_holiday ~year:(year + 1) ~month:Month.Jan ~day:1
    ; observed_fixed_holiday ~year ~month:Month.Jul ~day:4
    ; observed_fixed_holiday ~year ~month:Month.Nov ~day:11
    ; observed_fixed_holiday ~year ~month:Month.Dec ~day:25
    ]
    @
    if year >= 2021 then [ observed_fixed_holiday ~year ~month:Month.Jun ~day:19 ] else []
  in
  let floating_holidays =
    [ nth_weekday ~year ~month:Month.Jan ~weekday:Day_of_week.Mon ~n:3
    ; nth_weekday ~year ~month:Month.Feb ~weekday:Day_of_week.Mon ~n:3
    ; last_weekday ~year ~month:Month.May ~weekday:Day_of_week.Mon
    ; nth_weekday ~year ~month:Month.Sep ~weekday:Day_of_week.Mon ~n:1
    ; nth_weekday ~year ~month:Month.Oct ~weekday:Day_of_week.Mon ~n:2
    ; nth_weekday ~year ~month:Month.Nov ~weekday:Day_of_week.Thu ~n:4
    ]
  in
  List.exists (fixed_holidays @ floating_holidays) ~f:(Date.equal date)
;;

let is_sec_business_day date =
  match Date.day_of_week date with
  | Day_of_week.Sat | Sun -> false
  | Mon | Tue | Wed | Thu | Fri -> not (is_us_federal_holiday date)
;;

let next_business_day ?(is_business_day = is_sec_business_day) date =
  let rec loop step d =
    if step > 366
    then failwith "no SEC business day found within 366 days"
    else if is_business_day d
    then d
    else loop (step + 1) (Date.add_days d 1)
  in
  loop 1 (Date.add_days date 1)
;;

let reg_st_earliest_dissemination_utc_ns
      ?(is_business_day = is_sec_business_day)
      acceptance_utc_ns
  =
  let date, hour, minute, second, nanosecond, _ = utc_ns_to_et acceptance_utc_ns in
  if not (is_business_day date)
  then (
    let next_bd = next_business_day ~is_business_day date in
    et_to_utc_ns ~date:next_bd ~hour:6 ~minute:0 ())
  else if hour < 6
  then et_to_utc_ns ~date ~hour:6 ~minute:0 ()
  else (
    let after_1730 =
      hour > 17
      || (hour = 17 && (minute > 30 || (minute = 30 && (second > 0 || nanosecond > 0))))
    in
    if not after_1730
    then Ok acceptance_utc_ns
    else (
      let next_bd = next_business_day ~is_business_day date in
      et_to_utc_ns ~date:next_bd ~hour:6 ~minute:0 ()))
;;

let parse_iso_date_strict s =
  try
    let d = Date.of_string s in
    if String.equal s (Date.to_string d)
    then Ok d
    else Error (sprintf "expected YYYY-MM-DD date, got %S" s)
  with
  | _ -> Error (sprintf "invalid ISO date: %S" s)
;;

let is_all_digits s = (not (String.is_empty s)) && String.for_all s ~f:Char.is_digit

let parse_two_digits s pos =
  if pos + 2 > String.length s
  then Error "unexpected end of timestamp"
  else (
    let sub = String.sub s ~pos ~len:2 in
    if is_all_digits sub then Ok (Int.of_string sub) else Error "expected two digits")
;;

let parse_tz_offset tz =
  let len = String.length tz in
  if String.equal tz "Z" || String.equal tz "z"
  then Ok 0
  else if len = 0
  then Error "missing timezone offset in timestamp"
  else (
    let sign =
      match tz.[0] with
      | '+' -> Ok 1
      | '-' -> Ok (-1)
      | _ -> Error (sprintf "invalid timezone suffix: %S" tz)
    in
    match sign with
    | Error _ as err -> err
    | Ok sgn ->
      let rest = String.sub tz ~pos:1 ~len:(len - 1) in
      let hh_mm =
        match String.split rest ~on:':' with
        | [ h; m ] when String.length h = 2 && String.length m = 2 -> Ok (h, m)
        | [ hm ] when String.length hm = 4 ->
          Ok (String.sub hm ~pos:0 ~len:2, String.sub hm ~pos:2 ~len:2)
        | _ -> Error (sprintf "invalid timezone offset: %S" tz)
      in
      (match hh_mm with
       | Error _ as err -> err
       | Ok (h, m) ->
         if is_all_digits h && is_all_digits m
         then (
           let hh = Int.of_string h in
           let mm = Int.of_string m in
           if hh <= 23 && mm <= 59
           then Ok (sgn * ((hh * 3600) + (mm * 60)))
           else Error (sprintf "timezone offset out of range: %S" tz))
         else Error (sprintf "non-digit timezone offset: %S" tz)))
;;

let parse_timestamp_utc_ns raw =
  let s = String.strip raw in
  let len = String.length s in
  if len < 20
  then Error (sprintf "timestamp too short: %S" raw)
  else (
    let sep = s.[10] in
    if Char.(sep <> 'T' && sep <> 't')
    then Error (sprintf "expected 'T' separator in timestamp: %S" raw)
    else (
      let date_str = String.sub s ~pos:0 ~len:10 in
      match parse_iso_date_strict date_str with
      | Error _ as err -> err
      | Ok date ->
        if Char.(s.[13] <> ':' || s.[16] <> ':')
        then Error (sprintf "expected HH:MM:SS in timestamp: %S" raw)
        else
          let open Result.Let_syntax in
          let%bind hour = parse_two_digits s 11 in
          let%bind minute = parse_two_digits s 14 in
          let%bind second = parse_two_digits s 17 in
          if hour > 23 || minute > 59 || second > 59
          then Error (sprintf "time component out of range: %S" raw)
          else (
            let rest = String.sub s ~pos:19 ~len:(len - 19) in
            let%bind nanosecond, tz_str =
              if String.is_prefix rest ~prefix:"."
              then (
                let idx =
                  String.lfindi rest ~pos:1 ~f:(fun _ c -> not (Char.is_digit c))
                in
                match idx with
                | None ->
                  Error (sprintf "missing timezone after fractional seconds: %S" raw)
                | Some i ->
                  let frac = String.sub rest ~pos:1 ~len:(i - 1) in
                  let tz = String.sub rest ~pos:i ~len:(String.length rest - i) in
                  if String.is_empty frac || String.length frac > 9
                  then Error (sprintf "invalid fractional seconds: %S" raw)
                  else (
                    let padded = frac ^ String.make (9 - String.length frac) '0' in
                    Ok (Int.of_string padded, tz)))
              else Ok (0, rest)
            in
            let%bind offset_seconds = parse_tz_offset tz_str in
            Ok (wall_to_utc_ns ~date ~hour ~minute ~second ~nanosecond ~offset_seconds))))
;;

let parse_acceptance_datetime_utc_ns raw =
  let s = String.strip raw in
  if String.length s = 14 && is_all_digits s
  then (
    let y = String.sub s ~pos:0 ~len:4 in
    let m = String.sub s ~pos:4 ~len:2 in
    let d = String.sub s ~pos:6 ~len:2 in
    let open Result.Let_syntax in
    let%bind date = parse_iso_date_strict (sprintf "%s-%s-%s" y m d) in
    let%bind hour = parse_two_digits s 8 in
    let%bind minute = parse_two_digits s 10 in
    let%bind second = parse_two_digits s 12 in
    et_to_utc_ns ~date ~hour ~minute ~second ())
  else parse_timestamp_utc_ns s
;;

type ctgov_version =
  { api_version : string
  ; data_timestamp : string
  }
[@@deriving sexp_of, equal, compare]

type ctgov_study =
  { nct_id : string
  ; last_update_post_date : string
  ; primary_completion_date : string option
  ; primary_completion_date_type : string option
  ; overall_status : string
  ; brief_title : string
  }
[@@deriving sexp_of, equal, compare]

type ctgov_studies_page =
  { studies : ctgov_study list
  ; next_page_token : string option
  }
[@@deriving sexp_of, equal, compare]

type edgar_entry =
  { accession : string
  ; cik : string
  ; form : string
  ; updated : string
  ; acceptance_datetime : string option
  }
[@@deriving sexp_of, equal, compare]

type edgar_feed =
  { feed_updated : string option
  ; entries : edgar_entry list
  }
[@@deriving sexp_of, equal, compare]

let json_object_fields = function
  | `Assoc pairs -> Ok pairs
  | _ -> Error "expected JSON object"
;;

let json_find_field pairs key =
  match
    List.filter_map pairs ~f:(fun (k, v) -> Option.some_if (String.equal k key) v)
  with
  | [] -> Ok None
  | [ x ] -> Ok (Some x)
  | _ -> Error (sprintf "duplicate JSON field: %s" key)
;;

let json_require_field pairs key =
  match json_find_field pairs key with
  | Error _ as err -> err
  | Ok (Some v) -> Ok v
  | Ok None -> Error (sprintf "missing JSON field: %s" key)
;;

let json_non_empty_string ~field = function
  | `String s ->
    let trimmed = String.strip s in
    if String.is_empty trimmed
    then Error (sprintf "empty string in JSON field: %s" field)
    else Ok trimmed
  | _ -> Error (sprintf "expected string for JSON field: %s" field)
;;

let json_optional_non_empty_string pairs key =
  let open Result.Let_syntax in
  match%bind json_find_field pairs key with
  | None | Some `Null -> Ok None
  | Some v ->
    let%bind s = json_non_empty_string ~field:key v in
    Ok (Some s)
;;

let validate_ctgov_data_timestamp ts =
  if String.length ts < 10
  then Error (sprintf "invalid CT.gov dataTimestamp: %S" ts)
  else if String.length ts = 10
  then Result.map (parse_iso_date_strict ts) ~f:(fun _ -> ts)
  else if Char.(ts.[10] <> 'T' && ts.[10] <> ' ')
  then Error (sprintf "invalid CT.gov dataTimestamp format: %S" ts)
  else (
    let normalized =
      String.mapi ts ~f:(fun i c -> if i = 10 && Char.(c = ' ') then 'T' else c)
    in
    let has_tz =
      let tail = String.sub normalized ~pos:11 ~len:(String.length normalized - 11) in
      String.contains tail 'Z'
      || String.contains tail 'z'
      || String.contains tail '+'
      || String.contains tail '-'
    in
    let candidate = if has_tz then normalized else normalized ^ "Z" in
    Result.map (parse_timestamp_utc_ns candidate) ~f:(fun _ -> ts))
;;

let parse_ctgov_version raw =
  match Yojson.Safe.from_string raw with
  | exception Yojson.Json_error msg ->
    Error (sprintf "malformed CT.gov version JSON: %s" msg)
  | json ->
    let open Result.Let_syntax in
    let%bind pairs = json_object_fields json in
    let%bind api_v_json = json_require_field pairs "apiVersion" in
    let%bind api_version = json_non_empty_string ~field:"apiVersion" api_v_json in
    let%bind ts_json = json_require_field pairs "dataTimestamp" in
    let%bind data_timestamp = json_non_empty_string ~field:"dataTimestamp" ts_json in
    let%bind data_timestamp = validate_ctgov_data_timestamp data_timestamp in
    Ok { api_version; data_timestamp }
;;

let validate_nct_id s =
  let len = String.length s in
  if
    len >= 4
    && String.is_prefix s ~prefix:"NCT"
    && is_all_digits (String.sub s ~pos:3 ~len:(len - 3))
  then Ok s
  else Error (sprintf "invalid NCT ID: %S" s)
;;

let validate_ctgov_completion_date s =
  let len = String.length s in
  if len = 10
  then Result.map (parse_iso_date_strict s) ~f:(fun _ -> s)
  else if len = 7 && Char.(s.[4] = '-')
  then (
    let y = String.sub s ~pos:0 ~len:4 in
    let m = String.sub s ~pos:5 ~len:2 in
    if is_all_digits y && is_all_digits m
    then (
      let month = Int.of_string m in
      if month >= 1 && month <= 12
      then Ok s
      else Error (sprintf "invalid completion month in %S" s))
    else Error (sprintf "invalid completion date %S" s))
  else Error (sprintf "invalid CT.gov completion date %S" s)
;;

let extract_date_from_struct_or_flat pairs ~struct_key ~flat_key =
  let open Result.Let_syntax in
  match%bind json_find_field pairs struct_key with
  | Some `Null -> Ok (None, None)
  | Some obj ->
    let%bind spairs = json_object_fields obj in
    let%bind date_opt = json_optional_non_empty_string spairs "date" in
    let%bind typ_opt = json_optional_non_empty_string spairs "type" in
    Ok (date_opt, typ_opt)
  | None ->
    let%bind date_opt = json_optional_non_empty_string pairs flat_key in
    let%bind typ_opt = json_optional_non_empty_string pairs (flat_key ^ "Type") in
    Ok (date_opt, typ_opt)
;;

let ctgov_study_of_yojson json =
  let open Result.Let_syntax in
  let%bind root_pairs = json_object_fields json in
  let%bind ident_pairs, status_pairs =
    match%bind json_find_field root_pairs "protocolSection" with
    | Some proto ->
      let%bind proto_pairs = json_object_fields proto in
      let%bind ident_json = json_require_field proto_pairs "identificationModule" in
      let%bind status_json = json_require_field proto_pairs "statusModule" in
      let%bind ident_pairs = json_object_fields ident_json in
      let%bind status_pairs = json_object_fields status_json in
      Ok (ident_pairs, status_pairs)
    | None -> Ok (root_pairs, root_pairs)
  in
  let%bind nct_json = json_require_field ident_pairs "nctId" in
  let%bind nct_raw = json_non_empty_string ~field:"nctId" nct_json in
  let%bind nct_id = validate_nct_id nct_raw in
  let%bind title_json = json_require_field ident_pairs "briefTitle" in
  let%bind brief_title = json_non_empty_string ~field:"briefTitle" title_json in
  let%bind status_json = json_require_field status_pairs "overallStatus" in
  let%bind overall_status = json_non_empty_string ~field:"overallStatus" status_json in
  let%bind last_upd_opt, _ =
    extract_date_from_struct_or_flat
      status_pairs
      ~struct_key:"lastUpdatePostDateStruct"
      ~flat_key:"lastUpdatePostDate"
  in
  let%bind last_update_post_date =
    match last_upd_opt with
    | None -> Error "missing lastUpdatePostDate / lastUpdatePostDateStruct.date"
    | Some d -> Result.map (parse_iso_date_strict d) ~f:(fun _ -> d)
  in
  let%bind primary_opt, primary_completion_date_type =
    extract_date_from_struct_or_flat
      status_pairs
      ~struct_key:"primaryCompletionDateStruct"
      ~flat_key:"primaryCompletionDate"
  in
  let%bind primary_completion_date =
    match primary_opt with
    | None -> Ok None
    | Some d -> Result.map (validate_ctgov_completion_date d) ~f:Option.some
  in
  Ok
    { nct_id
    ; last_update_post_date
    ; primary_completion_date
    ; primary_completion_date_type
    ; overall_status
    ; brief_title
    }
;;

let parse_ctgov_study raw =
  match Yojson.Safe.from_string raw with
  | exception Yojson.Json_error msg ->
    Error (sprintf "malformed CT.gov study JSON: %s" msg)
  | json -> ctgov_study_of_yojson json
;;

let parse_ctgov_studies_page raw =
  match Yojson.Safe.from_string raw with
  | exception Yojson.Json_error msg ->
    Error (sprintf "malformed CT.gov studies page JSON: %s" msg)
  | json ->
    let open Result.Let_syntax in
    let%bind pairs = json_object_fields json in
    let%bind studies_json = json_require_field pairs "studies" in
    let%bind study_list =
      match studies_json with
      | `List xs -> Result.all (List.map xs ~f:ctgov_study_of_yojson)
      | _ -> Error "expected JSON array for studies"
    in
    let%bind next_page_token = json_optional_non_empty_string pairs "nextPageToken" in
    Ok { studies = study_list; next_page_token }
;;

(* Pure OCaml XML parser for SEC EDGAR Atom feeds. *)
module Xml = struct
  type node =
    | Element of
        { name : string
        ; attrs : (string * string) list
        ; children : node list
        }
    | Text of string

  type state =
    { src : string
    ; len : int
    ; mutable pos : int
    }

  let fail_at st msg = failwith (sprintf "XML error at offset %d: %s" st.pos msg)
  let eof st = st.pos >= st.len
  let peek st = st.src.[st.pos]

  let is_ws = function
    | ' ' | '\t' | '\r' | '\n' -> true
    | _ -> false
  ;;

  let is_name_char = function
    | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' | ':' | '.' -> true
    | _ -> false
  ;;

  let skip_ws st =
    while (not (eof st)) && is_ws (peek st) do
      st.pos <- st.pos + 1
    done
  ;;

  let starts_with st prefix =
    let plen = String.length prefix in
    st.pos + plen <= st.len && String.is_substring_at st.src ~pos:st.pos ~substring:prefix
  ;;

  let advance_until st marker =
    match String.substr_index st.src ~pos:st.pos ~pattern:marker with
    | None -> fail_at st ("unterminated " ^ marker)
    | Some idx -> st.pos <- idx + String.length marker
  ;;

  let expect_char st ch =
    if eof st || Char.(peek st <> ch)
    then fail_at st (sprintf "expected %C" ch)
    else st.pos <- st.pos + 1
  ;;

  let parse_name st =
    let start = st.pos in
    while (not (eof st)) && is_name_char (peek st) do
      st.pos <- st.pos + 1
    done;
    if st.pos = start
    then fail_at st "expected XML identifier"
    else String.sub st.src ~pos:start ~len:(st.pos - start)
  ;;

  let decode_char_ref ref_body =
    let code_opt =
      if String.is_prefix ref_body ~prefix:"#x" || String.is_prefix ref_body ~prefix:"#X"
      then (
        let hex = String.sub ref_body ~pos:2 ~len:(String.length ref_body - 2) in
        if String.is_empty hex
        then None
        else (
          try Some (Int.of_string ("0x" ^ hex)) with
          | _ -> None))
      else if String.is_prefix ref_body ~prefix:"#"
      then (
        let dec = String.sub ref_body ~pos:1 ~len:(String.length ref_body - 1) in
        if is_all_digits dec
        then (
          try Some (Int.of_string dec) with
          | _ -> None)
        else None)
      else None
    in
    match code_opt with
    | Some cp when Stdlib.Uchar.is_valid cp -> Some (Stdlib.Uchar.of_int cp)
    | _ -> None
  ;;

  let decode_entities raw =
    if not (String.contains raw '&')
    then raw
    else
      let module B = Stdlib.Buffer in
      let buf = B.create (String.length raw) in
      let len = String.length raw in
      let rec loop i =
        if i >= len
        then ()
        else if Char.(raw.[i] <> '&')
        then (
          B.add_char buf raw.[i];
          loop (i + 1))
        else (
          match String.index_from raw (i + 1) ';' with
          | None -> failwith "unterminated XML entity reference"
          | Some semi ->
            let entity = String.sub raw ~pos:(i + 1) ~len:(semi - i - 1) in
            (match entity with
             | "amp" -> B.add_char buf '&'
             | "lt" -> B.add_char buf '<'
             | "gt" -> B.add_char buf '>'
             | "quot" -> B.add_char buf '"'
             | "apos" -> B.add_char buf '\''
             | "nbsp" -> B.add_char buf ' '
             | _ ->
               (match decode_char_ref entity with
                | Some uc -> B.add_utf_8_uchar buf uc
                | None -> failwith ("unknown XML entity &" ^ entity ^ ";")));
            loop (semi + 1))
      in
      loop 0;
      B.contents buf
  ;;

  let parse_attr_value st =
    if eof st
    then fail_at st "expected attribute quote"
    else (
      let quote = peek st in
      if Char.(quote <> '"' && quote <> '\'')
      then fail_at st "expected quoted attribute value"
      else (
        st.pos <- st.pos + 1;
        let start = st.pos in
        while (not (eof st)) && Char.(peek st <> quote) do
          st.pos <- st.pos + 1
        done;
        if eof st then fail_at st "unterminated attribute value";
        let raw = String.sub st.src ~pos:start ~len:(st.pos - start) in
        st.pos <- st.pos + 1;
        decode_entities raw))
  ;;

  let parse_attrs st =
    let rec loop acc =
      skip_ws st;
      if starts_with st "/>" || starts_with st ">"
      then List.rev acc
      else (
        let k = parse_name st in
        skip_ws st;
        expect_char st '=';
        skip_ws st;
        let v = parse_attr_value st in
        if List.Assoc.mem acc k ~equal:String.equal
        then fail_at st ("duplicate XML attribute: " ^ k);
        loop ((k, v) :: acc))
    in
    loop []
  ;;

  let skip_doctype st =
    st.pos <- st.pos + 9;
    let rec loop depth_brackets =
      if eof st
      then fail_at st "unterminated DOCTYPE"
      else (
        match peek st with
        | '[' ->
          st.pos <- st.pos + 1;
          loop (depth_brackets + 1)
        | ']' ->
          st.pos <- st.pos + 1;
          loop (max 0 (depth_brackets - 1))
        | '>' when depth_brackets = 0 -> st.pos <- st.pos + 1
        | _ ->
          st.pos <- st.pos + 1;
          loop depth_brackets)
    in
    loop 0
  ;;

  let skip_misc st =
    let rec loop () =
      skip_ws st;
      if starts_with st "<?"
      then (
        st.pos <- st.pos + 2;
        advance_until st "?>";
        loop ())
      else if starts_with st "<!--"
      then (
        st.pos <- st.pos + 4;
        advance_until st "-->";
        loop ())
      else if starts_with st "<!DOCTYPE"
      then (
        skip_doctype st;
        loop ())
    in
    loop ()
  ;;

  let rec parse_element st =
    expect_char st '<';
    let name = parse_name st in
    let attrs = parse_attrs st in
    if starts_with st "/>"
    then (
      st.pos <- st.pos + 2;
      Element { name; attrs; children = [] })
    else (
      expect_char st '>';
      let rec parse_children acc =
        if eof st
        then fail_at st ("unclosed XML element: " ^ name)
        else if starts_with st "</"
        then (
          st.pos <- st.pos + 2;
          let close_name = parse_name st in
          skip_ws st;
          expect_char st '>';
          if not (String.equal close_name name)
          then fail_at st (sprintf "mismatched XML tag </%s> for <%s>" close_name name);
          Element { name; attrs; children = List.rev acc })
        else if starts_with st "<!--"
        then (
          st.pos <- st.pos + 4;
          advance_until st "-->";
          parse_children acc)
        else if starts_with st "<?"
        then (
          st.pos <- st.pos + 2;
          advance_until st "?>";
          parse_children acc)
        else if starts_with st "<![CDATA["
        then (
          st.pos <- st.pos + 9;
          let start = st.pos in
          advance_until st "]]>";
          let cdata = String.sub st.src ~pos:start ~len:(st.pos - 3 - start) in
          parse_children (Text cdata :: acc))
        else if Char.(peek st = '<')
        then (
          let child = parse_element st in
          parse_children (child :: acc))
        else (
          let start = st.pos in
          while (not (eof st)) && Char.(peek st <> '<') do
            st.pos <- st.pos + 1
          done;
          let raw_text = String.sub st.src ~pos:start ~len:(st.pos - start) in
          let text = decode_entities raw_text in
          parse_children (Text text :: acc))
      in
      parse_children [])
  ;;

  let parse_document raw =
    try
      let src =
        Option.value (String.chop_prefix raw ~prefix:"\xef\xbb\xbf") ~default:raw
      in
      let st = { src; len = String.length src; pos = 0 } in
      skip_misc st;
      if eof st then fail_at st "empty XML document";
      let root = parse_element st in
      skip_misc st;
      if not (eof st) then fail_at st "unexpected trailing content after root XML element";
      Ok root
    with
    | Failure msg -> Error msg
  ;;

  let local_name name =
    match String.rsplit2 name ~on:':' with
    | None -> name
    | Some (_, local) -> local
  ;;

  let rec text_of_node = function
    | Text s -> s
    | Element { children; _ } -> String.concat (List.map children ~f:text_of_node)
  ;;

  let child_elements children =
    List.filter_map children ~f:(function
      | Element e -> Some (e.name, e.attrs, e.children)
      | Text _ -> None)
  ;;
end

let find_accession_in_text s =
  let len = String.length s in
  let is_acc_at pos =
    pos + 20 <= len
    && Char.(s.[pos + 10] = '-' && s.[pos + 13] = '-')
    && is_all_digits (String.sub s ~pos ~len:10)
    && is_all_digits (String.sub s ~pos:(pos + 11) ~len:2)
    && is_all_digits (String.sub s ~pos:(pos + 14) ~len:6)
    && (pos = 0 || not (Char.is_digit s.[pos - 1]))
    && (pos + 20 = len || not (Char.is_digit s.[pos + 20]))
  in
  let rec loop pos =
    if pos + 20 > len
    then None
    else if is_acc_at pos
    then Some (String.sub s ~pos ~len:20)
    else loop (pos + 1)
  in
  loop 0
;;

let pad_cik digits =
  let len = String.length digits in
  if len >= 1 && len <= 10 && is_all_digits digits
  then Some (String.make (10 - len) '0' ^ digits)
  else None
;;

let extract_cik_from_title title =
  let len = String.length title in
  let rec collect pos acc =
    if pos >= len
    then List.rev acc
    else (
      match String.index_from title pos '(' with
      | None -> List.rev acc
      | Some open_i ->
        (match String.index_from title (open_i + 1) ')' with
         | None -> List.rev acc
         | Some close_i ->
           let inner =
             String.sub title ~pos:(open_i + 1) ~len:(close_i - open_i - 1)
             |> String.strip
           in
           let acc =
             if
               String.length inner >= 1
               && String.length inner <= 10
               && is_all_digits inner
             then inner :: acc
             else acc
           in
           collect (close_i + 1) acc))
  in
  let candidates = collect 0 [] in
  let ten_digit = List.find candidates ~f:(fun c -> String.length c = 10) in
  match ten_digit with
  | Some c -> Some c
  | None -> Option.bind (List.last candidates) ~f:pad_cik
;;

let extract_cik_from_href href =
  let marker = "/edgar/data/" in
  match String.substr_index href ~pattern:marker with
  | None -> None
  | Some idx ->
    let start = idx + String.length marker in
    let len = String.length href in
    let rec take pos =
      if pos < len && Char.is_digit href.[pos] then take (pos + 1) else pos
    in
    let stop = take start in
    pad_cik (String.sub href ~pos:start ~len:(stop - start))
;;

let find_child_text children names =
  List.find_map (Xml.child_elements children) ~f:(fun (name, _, sub) ->
    let lname = String.lowercase (Xml.local_name name) in
    if List.mem names lname ~equal:String.equal
    then (
      let txt =
        Xml.text_of_node (Xml.Element { name; attrs = []; children = sub })
        |> String.strip
      in
      Option.some_if (not (String.is_empty txt)) txt)
    else None)
;;

let find_acceptance_datetime children =
  match
    find_child_text
      children
      [ "acceptance-datetime"; "acceptance_datetime"; "acceptancedatetime" ]
  with
  | Some _ as hit -> hit
  | None ->
    List.find_map (Xml.child_elements children) ~f:(fun (name, _, sub) ->
      if String.equal (String.lowercase (Xml.local_name name)) "content"
      then
        find_child_text
          sub
          [ "acceptance-datetime"; "acceptance_datetime"; "acceptancedatetime" ]
      else None)
;;

let extract_edgar_entry children =
  let open Result.Let_syntax in
  let elem_children = Xml.child_elements children in
  let links =
    List.filter_map elem_children ~f:(fun (name, attrs, _) ->
      if String.equal (String.lowercase (Xml.local_name name)) "link"
      then List.Assoc.find attrs "href" ~equal:String.equal
      else None)
  in
  let title_opt = find_child_text children [ "title" ] in
  let id_opt = find_child_text children [ "id" ] in
  let summary_opt = find_child_text children [ "summary" ] in
  let accession_opt =
    match
      find_child_text
        children
        [ "accession"; "accession-number"; "accession_number"; "accessionnumber" ]
    with
    | Some s -> find_accession_in_text s
    | None ->
      let candidates = List.filter_opt [ id_opt; summary_opt ] @ links in
      List.find_map candidates ~f:find_accession_in_text
  in
  let%bind accession =
    match accession_opt with
    | Some a -> Ok a
    | None -> Error "missing or invalid SEC accession number in Atom entry"
  in
  let cik_opt =
    match find_child_text children [ "cik" ] with
    | Some c -> pad_cik c
    | None ->
      (match Option.bind title_opt ~f:extract_cik_from_title with
       | Some c -> Some c
       | None -> List.find_map links ~f:extract_cik_from_href)
  in
  let%bind cik =
    match cik_opt with
    | Some c -> Ok c
    | None -> Error (sprintf "missing CIK in Atom entry %s" accession)
  in
  let category_term =
    let categories =
      List.filter_map elem_children ~f:(fun (name, attrs, _) ->
        if String.equal (String.lowercase (Xml.local_name name)) "category"
        then (
          let term = List.Assoc.find attrs "term" ~equal:String.equal in
          let label = List.Assoc.find attrs "label" ~equal:String.equal in
          Option.map term ~f:(fun t -> String.strip t, label))
        else None)
      |> List.filter ~f:(fun (t, _) -> not (String.is_empty t))
    in
    match
      List.find_map categories ~f:(fun (t, label) ->
        match label with
        | Some l when String.equal (String.lowercase l) "form type" -> Some t
        | _ -> None)
    with
    | Some t -> Some t
    | None -> Option.map (List.hd categories) ~f:fst
  in
  let form_opt =
    match category_term with
    | Some _ as f -> f
    | None ->
      (match find_child_text children [ "form"; "form-type"; "filing-type" ] with
       | Some _ as f -> f
       | None ->
         Option.bind title_opt ~f:(fun title ->
           match String.substr_index title ~pattern:" - " with
           | Some idx when idx > 0 ->
             Some (String.sub title ~pos:0 ~len:idx |> String.strip)
           | _ -> None))
  in
  let%bind form =
    match form_opt with
    | Some f -> Ok f
    | None -> Error (sprintf "missing form type in Atom entry %s" accession)
  in
  let%bind updated =
    match find_child_text children [ "updated" ] with
    | None -> Error (sprintf "missing <updated> in Atom entry %s" accession)
    | Some u ->
      let%bind (_ : int64) = parse_timestamp_utc_ns u in
      Ok u
  in
  let acceptance_raw = find_acceptance_datetime children in
  let%bind acceptance_datetime =
    match acceptance_raw with
    | None -> Ok None
    | Some raw ->
      let%bind (_ : int64) = parse_acceptance_datetime_utc_ns raw in
      Ok (Some raw)
  in
  Ok { accession; cik; form; updated; acceptance_datetime }
;;

let parse_edgar_atom raw =
  let open Result.Let_syntax in
  let%bind root = Xml.parse_document raw in
  match root with
  | Xml.Text _ -> Error "expected <feed> root element"
  | Xml.Element { name; children; _ } ->
    if not (String.equal (String.lowercase (Xml.local_name name)) "feed")
    then Error (sprintf "expected <feed> root element, got <%s>" name)
    else (
      let feed_updated = find_child_text children [ "updated" ] in
      let%bind () =
        match feed_updated with
        | None -> Ok ()
        | Some u -> Result.map (parse_timestamp_utc_ns u) ~f:(fun _ -> ())
      in
      let entry_nodes =
        List.filter_map (Xml.child_elements children) ~f:(fun (cname, _, csub) ->
          if String.equal (String.lowercase (Xml.local_name cname)) "entry"
          then Some csub
          else None)
      in
      let%bind entries = Result.all (List.map entry_nodes ~f:extract_edgar_entry) in
      Ok { feed_updated; entries })
;;

type eligibility =
  | Eligible of { effective_public_utc_ns : int64 }
  | Ineligible of
      { reason : string
      ; effective_public_utc_ns : int64 option
      }
[@@deriving sexp_of, equal, compare]

let is_eligible = function
  | Eligible _ -> true
  | Ineligible _ -> false
;;

let int64_to_yojson n =
  match Int64.to_int n with
  | Some i -> `Int i
  | None -> `Intlit (Int64.to_string n)
;;

let int64_of_yojson ~field = function
  | `Int i -> Ok (Int64.of_int i)
  | `Intlit s ->
    (try Ok (Int64.of_string s) with
     | _ -> Error (sprintf "invalid int64 in field %s: %S" field s))
  | _ -> Error (sprintf "expected integer in field %s" field)
;;

let eligibility_to_yojson = function
  | Eligible { effective_public_utc_ns } ->
    `Assoc
      [ "eligible", `Bool true
      ; "reason", `String "eligible"
      ; "effective_public_utc_ns", int64_to_yojson effective_public_utc_ns
      ]
  | Ineligible { reason; effective_public_utc_ns } ->
    `Assoc
      [ "eligible", `Bool false
      ; "reason", `String reason
      ; ( "effective_public_utc_ns"
        , Option.value_map effective_public_utc_ns ~default:`Null ~f:int64_to_yojson )
      ]
;;

let check_edgar_eligibility
      ?(is_business_day = is_sec_business_day)
      ~cutoff_utc_ns
      ~lab_fetch_start_utc_ns
      ~lab_receipt_complete_utc_ns
      ~updated_utc_ns
      ~acceptance_datetime_utc_ns
      ()
  =
  if
    Int64.(
      lab_fetch_start_utc_ns < 0L || lab_receipt_complete_utc_ns < lab_fetch_start_utc_ns)
  then Ineligible { reason = "invalid_capture_interval"; effective_public_utc_ns = None }
  else (
    let reg_st_res =
      match acceptance_datetime_utc_ns with
      | None -> Ok updated_utc_ns
      | Some acc_ns -> reg_st_earliest_dissemination_utc_ns ~is_business_day acc_ns
    in
    match reg_st_res with
    | Error msg -> Ineligible { reason = msg; effective_public_utc_ns = None }
    | Ok reg_st_earliest_ns ->
      let effective_public_utc_ns =
        Int64.max
          lab_receipt_complete_utc_ns
          (Int64.max updated_utc_ns reg_st_earliest_ns)
      in
      if Int64.(reg_st_earliest_ns >= cutoff_utc_ns)
      then
        Ineligible
          { reason = "reg_st_rule_13_deferred"
          ; effective_public_utc_ns = Some effective_public_utc_ns
          }
      else if Int64.(lab_receipt_complete_utc_ns >= cutoff_utc_ns)
      then
        Ineligible
          { reason = "receipt_not_before_cutoff"
          ; effective_public_utc_ns = Some effective_public_utc_ns
          }
      else if Int64.(updated_utc_ns >= cutoff_utc_ns)
      then
        Ineligible
          { reason = "updated_not_before_cutoff"
          ; effective_public_utc_ns = Some effective_public_utc_ns
          }
      else Eligible { effective_public_utc_ns })
;;

type source =
  | Ctgov_version
  | Ctgov_study
  | Edgar_getcurrent
[@@deriving sexp_of, equal, compare]

let source_to_string = function
  | Ctgov_version -> "ctgov_version"
  | Ctgov_study -> "ctgov_study"
  | Edgar_getcurrent -> "edgar_getcurrent"
;;

let source_of_string = function
  | "ctgov_version" -> Ok Ctgov_version
  | "ctgov_study" -> Ok Ctgov_study
  | "edgar_getcurrent" -> Ok Edgar_getcurrent
  | s -> Error (sprintf "unknown Study B capture source: %S" s)
;;

type state =
  | Unchanged
  | Modified
  | Missing_or_withdrawn
[@@deriving sexp_of, equal, compare]

let state_to_string = function
  | Unchanged -> "UNCHANGED"
  | Modified -> "MODIFIED"
  | Missing_or_withdrawn -> "MISSING_OR_WITHDRAWN"
;;

let state_of_string = function
  | "UNCHANGED" -> Ok Unchanged
  | "MODIFIED" -> Ok Modified
  | "MISSING_OR_WITHDRAWN" -> Ok Missing_or_withdrawn
  | s -> Error (sprintf "unknown capture state: %S" s)
;;

type summary =
  | Summary_ctgov_version of ctgov_version
  | Summary_ctgov_study of ctgov_study
  | Summary_edgar_entry of edgar_entry
  | Summary_absent of
      { reason : string
      ; http_status : int option
      }
[@@deriving sexp_of, equal, compare]

type ledger_row =
  { lab_fetch_start_utc_ns : int64
  ; lab_receipt_complete_utc_ns : int64
  ; source : source
  ; entity_key : string
  ; sha256_raw : string option
  ; state : state
  ; summary : summary
  }
[@@deriving sexp_of, equal, compare]

type observation =
  | Present of { sha256_raw : string }
  | Absent_or_404
[@@deriving sexp_of, equal]

let next_state ~prev obs =
  match obs with
  | Absent_or_404 -> Missing_or_withdrawn
  | Present { sha256_raw } ->
    (match prev with
     | None -> Modified
     | Some prev_row ->
       (match prev_row.state, prev_row.sha256_raw with
        | (Unchanged | Modified), Some prev_sha when String.equal prev_sha sha256_raw ->
          Unchanged
        | _ -> Modified))
;;

let opt_string_to_yojson = function
  | None -> `Null
  | Some s -> `String s
;;

let summary_to_yojson = function
  | Summary_ctgov_version v ->
    `Assoc
      [ "api_version", `String v.api_version; "data_timestamp", `String v.data_timestamp ]
  | Summary_ctgov_study s ->
    `Assoc
      [ "nct_id", `String s.nct_id
      ; "last_update_post_date", `String s.last_update_post_date
      ; "primary_completion_date", opt_string_to_yojson s.primary_completion_date
      ; ( "primary_completion_date_type"
        , opt_string_to_yojson s.primary_completion_date_type )
      ; "overall_status", `String s.overall_status
      ; "brief_title", `String s.brief_title
      ]
  | Summary_edgar_entry e ->
    `Assoc
      [ "accession", `String e.accession
      ; "cik", `String e.cik
      ; "form", `String e.form
      ; "updated", `String e.updated
      ; "acceptance_datetime", opt_string_to_yojson e.acceptance_datetime
      ]
  | Summary_absent { reason; http_status } ->
    `Assoc
      [ "reason", `String reason
      ; "http_status", Option.value_map http_status ~default:`Null ~f:(fun n -> `Int n)
      ]
;;

let ledger_row_to_yojson row =
  `Assoc
    [ "lab_fetch_start_utc_ns", int64_to_yojson row.lab_fetch_start_utc_ns
    ; "lab_receipt_complete_utc_ns", int64_to_yojson row.lab_receipt_complete_utc_ns
    ; "source", `String (source_to_string row.source)
    ; "entity_key", `String row.entity_key
    ; "sha256_raw", opt_string_to_yojson row.sha256_raw
    ; "state", `String (state_to_string row.state)
    ; "summary", summary_to_yojson row.summary
    ]
;;

let summary_of_yojson ~source ~state json =
  let open Result.Let_syntax in
  let%bind pairs = json_object_fields json in
  match state with
  | Missing_or_withdrawn ->
    let%bind reason_json = json_require_field pairs "reason" in
    let%bind reason = json_non_empty_string ~field:"reason" reason_json in
    let%bind http_status =
      match%bind json_find_field pairs "http_status" with
      | None | Some `Null -> Ok None
      | Some (`Int n) -> Ok (Some n)
      | Some _ -> Error "expected int or null for http_status"
    in
    Ok (Summary_absent { reason; http_status })
  | Unchanged | Modified ->
    (match source with
     | Ctgov_version ->
       let%bind api_v_json = json_require_field pairs "api_version" in
       let%bind api_version = json_non_empty_string ~field:"api_version" api_v_json in
       let%bind ts_json = json_require_field pairs "data_timestamp" in
       let%bind data_timestamp = json_non_empty_string ~field:"data_timestamp" ts_json in
       let%bind data_timestamp = validate_ctgov_data_timestamp data_timestamp in
       Ok (Summary_ctgov_version { api_version; data_timestamp })
     | Ctgov_study ->
       let%bind nct_json = json_require_field pairs "nct_id" in
       let%bind nct_raw = json_non_empty_string ~field:"nct_id" nct_json in
       let%bind nct_id = validate_nct_id nct_raw in
       let%bind upd_json = json_require_field pairs "last_update_post_date" in
       let%bind last_update_post_date =
         json_non_empty_string ~field:"last_update_post_date" upd_json
       in
       let%bind (_ : Date.t) = parse_iso_date_strict last_update_post_date in
       let%bind primary_opt =
         json_optional_non_empty_string pairs "primary_completion_date"
       in
       let%bind primary_completion_date =
         match primary_opt with
         | None -> Ok None
         | Some d -> Result.map (validate_ctgov_completion_date d) ~f:Option.some
       in
       let%bind primary_completion_date_type =
         json_optional_non_empty_string pairs "primary_completion_date_type"
       in
       let%bind st_json = json_require_field pairs "overall_status" in
       let%bind overall_status = json_non_empty_string ~field:"overall_status" st_json in
       let%bind title_json = json_require_field pairs "brief_title" in
       let%bind brief_title = json_non_empty_string ~field:"brief_title" title_json in
       Ok
         (Summary_ctgov_study
            { nct_id
            ; last_update_post_date
            ; primary_completion_date
            ; primary_completion_date_type
            ; overall_status
            ; brief_title
            })
     | Edgar_getcurrent ->
       let%bind acc_json = json_require_field pairs "accession" in
       let%bind acc_raw = json_non_empty_string ~field:"accession" acc_json in
       let%bind accession =
         match find_accession_in_text acc_raw with
         | Some a when String.equal a acc_raw -> Ok a
         | _ -> Error (sprintf "invalid accession in ledger summary: %S" acc_raw)
       in
       let%bind cik_json = json_require_field pairs "cik" in
       let%bind cik_raw = json_non_empty_string ~field:"cik" cik_json in
       let%bind cik =
         match pad_cik cik_raw with
         | Some c -> Ok c
         | None -> Error (sprintf "invalid CIK in ledger summary: %S" cik_raw)
       in
       let%bind form_json = json_require_field pairs "form" in
       let%bind form = json_non_empty_string ~field:"form" form_json in
       let%bind upd_json = json_require_field pairs "updated" in
       let%bind updated = json_non_empty_string ~field:"updated" upd_json in
       let%bind (_ : int64) = parse_timestamp_utc_ns updated in
       let%bind acceptance_datetime =
         json_optional_non_empty_string pairs "acceptance_datetime"
       in
       let%bind () =
         match acceptance_datetime with
         | None -> Ok ()
         | Some a -> Result.map (parse_acceptance_datetime_utc_ns a) ~f:(fun _ -> ())
       in
       Ok (Summary_edgar_entry { accession; cik; form; updated; acceptance_datetime }))
;;

let validate_sha256_opt sha_opt =
  match sha_opt with
  | None -> Ok None
  | Some s ->
    (match Cas.path_for ~root:"." ~digest:s with
     | Ok _ -> Ok (Some (String.lowercase s))
     | Error _ as err -> err)
;;

let ledger_row_of_yojson json =
  let open Result.Let_syntax in
  let%bind pairs = json_object_fields json in
  let%bind start_json = json_require_field pairs "lab_fetch_start_utc_ns" in
  let%bind lab_fetch_start_utc_ns =
    int64_of_yojson ~field:"lab_fetch_start_utc_ns" start_json
  in
  let%bind complete_json = json_require_field pairs "lab_receipt_complete_utc_ns" in
  let%bind lab_receipt_complete_utc_ns =
    int64_of_yojson ~field:"lab_receipt_complete_utc_ns" complete_json
  in
  let%bind () =
    if
      Int64.(
        lab_fetch_start_utc_ns < 0L
        || lab_receipt_complete_utc_ns < lab_fetch_start_utc_ns)
    then Error "invalid capture timestamp interval in ledger row"
    else Ok ()
  in
  let%bind source_json = json_require_field pairs "source" in
  let%bind source_str = json_non_empty_string ~field:"source" source_json in
  let%bind source = source_of_string source_str in
  let%bind key_json = json_require_field pairs "entity_key" in
  let%bind entity_key = json_non_empty_string ~field:"entity_key" key_json in
  let%bind sha_raw_opt = json_optional_non_empty_string pairs "sha256_raw" in
  let%bind sha256_raw = validate_sha256_opt sha_raw_opt in
  let%bind state_json = json_require_field pairs "state" in
  let%bind state_str = json_non_empty_string ~field:"state" state_json in
  let%bind state = state_of_string state_str in
  let%bind () =
    match state, sha256_raw with
    | (Unchanged | Modified), None ->
      Error "present ledger row requires non-null sha256_raw"
    | _ -> Ok ()
  in
  let%bind summary_json = json_require_field pairs "summary" in
  let%bind summary = summary_of_yojson ~source ~state summary_json in
  Ok
    { lab_fetch_start_utc_ns
    ; lab_receipt_complete_utc_ns
    ; source
    ; entity_key
    ; sha256_raw
    ; state
    ; summary
    }
;;

let parse_ledger_line ~path ~line_no line =
  let trimmed = String.strip line in
  if String.is_empty trimmed
  then Ok None
  else (
    match Yojson.Safe.from_string trimmed with
    | exception Yojson.Json_error msg ->
      Error (sprintf "malformed JSON at %s:%d: %s" path line_no msg)
    | json ->
      (match ledger_row_of_yojson json with
       | Ok row -> Ok (Some row)
       | Error msg -> Error (sprintf "invalid ledger row at %s:%d: %s" path line_no msg)))
;;

let read_ledger ~path =
  match Sys_unix.file_exists ~follow_symlinks:true path with
  | `No -> Ok []
  | `Unknown -> Error (sprintf "cannot stat ledger file: %s" path)
  | `Yes ->
    (try
       let lines = In_channel.read_lines path in
       let rec loop idx acc = function
         | [] -> Ok (List.rev acc)
         | line :: rest ->
           (match parse_ledger_line ~path ~line_no:idx line with
            | Ok None -> loop (idx + 1) acc rest
            | Ok (Some row) -> loop (idx + 1) (row :: acc) rest
            | Error _ as err -> err)
       in
       loop 1 [] lines
     with
     | Sys_error msg -> Error msg
     | Core_unix.Unix_error (err, fn, arg) ->
       Error (sprintf "%s(%s): %s" fn arg (Core_unix.Error.message err)))
;;

let rows_payload rows =
  rows
  |> List.map ~f:(fun row -> Yojson.Safe.to_string (ledger_row_to_yojson row) ^ "\n")
  |> String.concat
;;

(* Caller holds the exclusive flock on [fd], which was opened with O_APPEND. *)
let write_payload_fd fd payload =
  let rec write_all off remaining =
    if remaining > 0
    then (
      let written = Posix.write_substring fd payload off remaining in
      write_all (off + written) (remaining - written))
  in
  write_all 0 (String.length payload);
  Posix.fsync fd
;;

(* Every ledger writer opens with O_APPEND and holds an exclusive flock for the
   whole write, so a reader holding any flock never sees a partial row. *)
let with_ledger_fd ~path ~lock f =
  try
    Core_unix.mkdir_p (Filename.dirname path);
    let fd =
      Posix.openfile
        path
        [ Posix.O_RDWR; Posix.O_CREAT; Posix.O_APPEND; Posix.O_CLOEXEC ]
        0o644
    in
    Exn.protect
      ~finally:(fun () -> Posix.close fd)
      ~f:(fun () ->
        Core_unix.flock_blocking fd lock;
        f fd)
  with
  | Sys_error msg -> Error msg
  | Core_unix.Unix_error (err, fn, arg) ->
    Error (sprintf "%s(%s): %s" fn arg (Core_unix.Error.message err))
;;

let append_ledger_rows ~path rows =
  if List.is_empty rows
  then Ok ()
  else
    with_ledger_fd ~path ~lock:Core_unix.Flock_command.lock_exclusive (fun fd ->
      write_payload_fd fd (rows_payload rows);
      Ok ())
;;

let append_ledger_row ~path row = append_ledger_rows ~path [ row ]

(* The row with the latest receipt wins; ties go to the later row in file order. *)
let update_latest latest row =
  Map.update latest row.entity_key ~f:(function
    | None -> row
    | Some cur ->
      if Int64.(row.lab_receipt_complete_utc_ns >= cur.lab_receipt_complete_utc_ns)
      then row
      else cur)
;;

let latest_map_for_source rows ~source =
  List.fold
    rows
    ~init:(Map.empty (module String))
    ~f:(fun acc row ->
      if equal_source row.source source then update_latest acc row else acc)
;;

module Ledger_index = struct
  (* Invariant: each map is [latest_map_for_source] of the rows in the first
     [offset] bytes of the file with inode [identity], and those bytes end with
     [anchor]. A refresh parses only the bytes past [offset]. *)
  type t =
    { path : string
    ; mutable identity : (int * int) option
    ; mutable offset : int
    ; mutable line_no : int
    ; mutable anchor : string
    ; mutable ctgov_version : ledger_row String.Map.t
    ; mutable ctgov_study : ledger_row String.Map.t
    ; mutable edgar_getcurrent : ledger_row String.Map.t
    ; mutable rows : int
    ; mutable bytes_read : int
    }

  let create ~path =
    { path
    ; identity = None
    ; offset = 0
    ; line_no = 0
    ; anchor = ""
    ; ctgov_version = String.Map.empty
    ; ctgov_study = String.Map.empty
    ; edgar_getcurrent = String.Map.empty
    ; rows = 0
    ; bytes_read = 0
    }
  ;;

  let shared_tbl : (string, t) Hashtbl.t = Hashtbl.create (module String)
  let shared ~path = Hashtbl.find_or_add shared_tbl path ~default:(fun () -> create ~path)
  let path t = t.path
  let offset t = t.offset
  let rows t = t.rows
  let bytes_read t = t.bytes_read

  let map_for t = function
    | Ctgov_version -> t.ctgov_version
    | Ctgov_study -> t.ctgov_study
    | Edgar_getcurrent -> t.edgar_getcurrent
  ;;

  let observe t row =
    match row.source with
    | Ctgov_version -> t.ctgov_version <- update_latest t.ctgov_version row
    | Ctgov_study -> t.ctgov_study <- update_latest t.ctgov_study row
    | Edgar_getcurrent -> t.edgar_getcurrent <- update_latest t.edgar_getcurrent row
  ;;

  let latest t ~source ~entity_key = Map.find (map_for t source) entity_key

  let active_entities t ~source =
    Map.fold_right (map_for t source) ~init:[] ~f:(fun ~key ~data acc ->
      match data.state with
      | Unchanged | Modified -> key :: acc
      | Missing_or_withdrawn -> acc)
  ;;

  let read_at t fd ~pos ~len =
    let buf = Bytes.create len in
    let rec go off =
      if off >= len
      then Ok (Bytes.to_string buf)
      else (
        let n = Posix.read fd buf off (len - off) in
        if n = 0
        then Error (sprintf "short read of ledger %s at byte %d" t.path (pos + off))
        else go (off + n))
    in
    ignore (Posix.lseek fd pos Posix.SEEK_SET : int);
    t.bytes_read <- t.bytes_read + len;
    go 0
  ;;

  (* The final line of [chunk], which ends with a newline, newline included. *)
  let last_line chunk =
    let len = String.length chunk in
    if len < 2
    then chunk
    else (
      match String.rindex_from chunk (len - 2) '\n' with
      | Some i -> String.drop_prefix chunk (i + 1)
      | None -> chunk)
  ;;

  (* Fails closed, leaving [t] unchanged, unless the file is still the one [t]
     indexed and still begins with the bytes [t] indexed (checked at the tail). *)
  let check_extension t fd =
    let open Result.Let_syntax in
    let st = Posix.fstat fd in
    let identity = st.st_dev, st.st_ino in
    let size = st.st_size in
    let%bind () =
      match t.identity with
      | Some known when not ([%equal: int * int] known identity) ->
        Error (sprintf "ledger %s was replaced since it was indexed" t.path)
      | _ -> Ok ()
    in
    let%bind () =
      if size < t.offset
      then
        Error
          (sprintf
             "ledger %s shrank from %d to %d bytes since it was indexed"
             t.path
             t.offset
             size)
      else Ok ()
    in
    let alen = String.length t.anchor in
    let%bind () =
      if alen = 0
      then Ok ()
      else (
        let%bind seen = read_at t fd ~pos:(t.offset - alen) ~len:alen in
        if String.equal seen t.anchor
        then Ok ()
        else
          Error
            (sprintf "ledger %s: line %d changed since it was indexed" t.path t.line_no))
    in
    Ok (identity, size)
  ;;

  let refresh_fd t fd =
    let open Result.Let_syntax in
    let%bind identity, size = check_extension t fd in
    if size = t.offset
    then (
      t.identity <- Some identity;
      Ok ())
    else (
      let%bind chunk = read_at t fd ~pos:t.offset ~len:(size - t.offset) in
      (* Writers hold the exclusive lock for a whole append, so under our lock
         an unterminated tail is a torn write, not one still in progress. *)
      let%bind () =
        if Char.equal chunk.[String.length chunk - 1] '\n'
        then Ok ()
        else Error (sprintf "ledger %s ends with an incomplete row" t.path)
      in
      let lines = String.split (String.drop_suffix chunk 1) ~on:'\n' in
      let rec parse line_no acc = function
        | [] -> Ok (line_no, List.rev acc)
        | line :: rest ->
          let line_no = line_no + 1 in
          (match parse_ledger_line ~path:t.path ~line_no line with
           | Ok None -> parse line_no acc rest
           | Ok (Some row) -> parse line_no (row :: acc) rest
           | Error _ as err -> err)
      in
      let%bind line_no, new_rows = parse t.line_no [] lines in
      List.iter new_rows ~f:(observe t);
      t.identity <- Some identity;
      t.offset <- size;
      t.line_no <- line_no;
      t.anchor <- last_line chunk;
      t.rows <- t.rows + List.length new_rows;
      Ok ())
  ;;

  let refresh t =
    match Sys_unix.file_exists ~follow_symlinks:true t.path with
    | `No when Option.is_none t.identity -> Ok ()
    | `No -> Error (sprintf "ledger %s disappeared since it was indexed" t.path)
    | `Unknown -> Error (sprintf "cannot stat ledger file: %s" t.path)
    | `Yes ->
      with_ledger_fd ~path:t.path ~lock:Core_unix.Flock_command.lock_shared (fun fd ->
        refresh_fd t fd)
  ;;

  (* Caller holds the exclusive flock and has just refreshed [t] from [fd]. *)
  let append_fd t fd rows =
    if List.is_empty rows
    then Ok ()
    else (
      let payload = rows_payload rows in
      write_payload_fd fd payload;
      let size = (Posix.fstat fd).st_size in
      let expected = t.offset + String.length payload in
      if size <> expected
      then
        Error
          (sprintf
             "ledger %s is %d bytes after append, expected %d: a writer bypassed the lock"
             t.path
             size
             expected)
      else (
        List.iter rows ~f:(observe t);
        t.offset <- size;
        t.line_no <- t.line_no + List.length rows;
        t.anchor <- last_line payload;
        t.rows <- t.rows + List.length rows;
        Ok ()))
  ;;

  (* Refresh, decide and append under one exclusive lock, so concurrent
     capturers never derive a state from a stale latest row. *)
  let transact t f =
    with_ledger_fd ~path:t.path ~lock:Core_unix.Flock_command.lock_exclusive (fun fd ->
      let open Result.Let_syntax in
      let%bind () = refresh_fd t fd in
      let%bind rows, result = f t in
      let%bind () = append_fd t fd rows in
      Ok result)
  ;;
end

let latest_for_entity rows ~source ~entity_key =
  Map.find (latest_map_for_source rows ~source) entity_key
;;

let active_entities rows ~source =
  latest_map_for_source rows ~source
  |> Map.to_alist
  |> List.filter_map ~f:(fun (k, row) ->
    match row.state with
    | Unchanged | Modified -> Some k
    | Missing_or_withdrawn -> None)
;;

let check_row_eligibility ?(is_business_day = is_sec_business_day) ~cutoff_utc_ns row =
  let lab_fetch_start_utc_ns = row.lab_fetch_start_utc_ns in
  let lab_receipt_complete_utc_ns = row.lab_receipt_complete_utc_ns in
  if
    Int64.(
      lab_fetch_start_utc_ns < 0L || lab_receipt_complete_utc_ns < lab_fetch_start_utc_ns)
  then Ineligible { reason = "invalid_capture_interval"; effective_public_utc_ns = None }
  else (
    match row.summary with
    | Summary_edgar_entry e ->
      (match
         ( parse_timestamp_utc_ns e.updated
         , Option.map e.acceptance_datetime ~f:parse_acceptance_datetime_utc_ns )
       with
       | Error msg, _ -> Ineligible { reason = msg; effective_public_utc_ns = None }
       | _, Some (Error msg) ->
         Ineligible { reason = msg; effective_public_utc_ns = None }
       | Ok updated_utc_ns, None ->
         check_edgar_eligibility
           ~is_business_day
           ~cutoff_utc_ns
           ~lab_fetch_start_utc_ns
           ~lab_receipt_complete_utc_ns
           ~updated_utc_ns
           ~acceptance_datetime_utc_ns:None
           ()
       | Ok updated_utc_ns, Some (Ok acc_ns) ->
         check_edgar_eligibility
           ~is_business_day
           ~cutoff_utc_ns
           ~lab_fetch_start_utc_ns
           ~lab_receipt_complete_utc_ns
           ~updated_utc_ns
           ~acceptance_datetime_utc_ns:(Some acc_ns)
           ())
    | Summary_ctgov_version _ | Summary_ctgov_study _ | Summary_absent _ ->
      if Int64.(lab_receipt_complete_utc_ns < cutoff_utc_ns)
      then Eligible { effective_public_utc_ns = lab_receipt_complete_utc_ns }
      else
        Ineligible
          { reason = "receipt_not_before_cutoff"
          ; effective_public_utc_ns = Some lab_receipt_complete_utc_ns
          })
;;

let validate_fetch_window ~lab_fetch_start_utc_ns ~lab_receipt_complete_utc_ns =
  if
    Int64.(
      lab_fetch_start_utc_ns < 0L || lab_receipt_complete_utc_ns < lab_fetch_start_utc_ns)
  then
    Error "invalid capture timestamp window: require 0 <= fetch_start <= receipt_complete"
  else Ok ()
;;

let capture_present_batch
      ?uri_prefix
      ?level
      ~root
      ~ledger_path
      ~source
      ~lab_fetch_start_utc_ns
      ~lab_receipt_complete_utc_ns
      ~items
      raw
  =
  let open Result.Let_syntax in
  let%bind () =
    validate_fetch_window ~lab_fetch_start_utc_ns ~lab_receipt_complete_utc_ns
  in
  Ledger_index.transact (Ledger_index.shared ~path:ledger_path) (fun index ->
    let%bind cas_rec = Cas.put ?uri_prefix ?level ~root raw in
    let latest = ref (Ledger_index.map_for index source) in
    let rows =
      List.map items ~f:(fun (entity_key, summary) ->
        let prev = Map.find !latest entity_key in
        let state = next_state ~prev (Present { sha256_raw = cas_rec.sha256 }) in
        let row =
          { lab_fetch_start_utc_ns
          ; lab_receipt_complete_utc_ns
          ; source
          ; entity_key
          ; sha256_raw = Some cas_rec.sha256
          ; state
          ; summary
          }
        in
        latest := Map.set !latest ~key:entity_key ~data:row;
        row)
    in
    Ok (rows, (rows, cas_rec)))
;;

let capture_single_present
      ?uri_prefix
      ?level
      ~root
      ~ledger_path
      ~source
      ~entity_key
      ~summary
      ~lab_fetch_start_utc_ns
      ~lab_receipt_complete_utc_ns
      raw
  =
  match
    capture_present_batch
      ?uri_prefix
      ?level
      ~root
      ~ledger_path
      ~source
      ~lab_fetch_start_utc_ns
      ~lab_receipt_complete_utc_ns
      ~items:[ entity_key, summary ]
      raw
  with
  | Ok ([ row ], cas_rec) -> Ok (row, cas_rec)
  | Ok _ -> Error "internal error: expected single ledger row"
  | Error _ as err -> err
;;

let capture_ctgov_version
      ?uri_prefix
      ?level
      ~root
      ~ledger_path
      ~lab_fetch_start_utc_ns
      ~lab_receipt_complete_utc_ns
      raw
  =
  let open Result.Let_syntax in
  let%bind ver = parse_ctgov_version raw in
  capture_single_present
    ?uri_prefix
    ?level
    ~root
    ~ledger_path
    ~source:Ctgov_version
    ~entity_key:"version"
    ~summary:(Summary_ctgov_version ver)
    ~lab_fetch_start_utc_ns
    ~lab_receipt_complete_utc_ns
    raw
;;

let capture_ctgov_study
      ?uri_prefix
      ?level
      ~root
      ~ledger_path
      ~lab_fetch_start_utc_ns
      ~lab_receipt_complete_utc_ns
      raw
  =
  let open Result.Let_syntax in
  let%bind study = parse_ctgov_study raw in
  capture_single_present
    ?uri_prefix
    ?level
    ~root
    ~ledger_path
    ~source:Ctgov_study
    ~entity_key:study.nct_id
    ~summary:(Summary_ctgov_study study)
    ~lab_fetch_start_utc_ns
    ~lab_receipt_complete_utc_ns
    raw
;;

let capture_ctgov_studies_page
      ?uri_prefix
      ?level
      ~root
      ~ledger_path
      ~lab_fetch_start_utc_ns
      ~lab_receipt_complete_utc_ns
      raw
  =
  let open Result.Let_syntax in
  let%bind page = parse_ctgov_studies_page raw in
  let items =
    List.map page.studies ~f:(fun study -> study.nct_id, Summary_ctgov_study study)
  in
  capture_present_batch
    ?uri_prefix
    ?level
    ~root
    ~ledger_path
    ~source:Ctgov_study
    ~lab_fetch_start_utc_ns
    ~lab_receipt_complete_utc_ns
    ~items
    raw
;;

let capture_edgar_feed
      ?uri_prefix
      ?level
      ~root
      ~ledger_path
      ~lab_fetch_start_utc_ns
      ~lab_receipt_complete_utc_ns
      raw
  =
  let open Result.Let_syntax in
  let%bind feed = parse_edgar_atom raw in
  let items =
    List.map feed.entries ~f:(fun entry -> entry.accession, Summary_edgar_entry entry)
  in
  capture_present_batch
    ?uri_prefix
    ?level
    ~root
    ~ledger_path
    ~source:Edgar_getcurrent
    ~lab_fetch_start_utc_ns
    ~lab_receipt_complete_utc_ns
    ~items
    raw
;;

let capture_http_404
      ?uri_prefix
      ?level
      ?raw_body
      ~root
      ~ledger_path
      ~source
      ~entity_key
      ~lab_fetch_start_utc_ns
      ~lab_receipt_complete_utc_ns
      ()
  =
  let open Result.Let_syntax in
  let%bind () =
    validate_fetch_window ~lab_fetch_start_utc_ns ~lab_receipt_complete_utc_ns
  in
  Ledger_index.transact (Ledger_index.shared ~path:ledger_path) (fun index ->
    let%bind cas_opt =
      match raw_body with
      | None -> Ok None
      | Some body -> Result.map (Cas.put ?uri_prefix ?level ~root body) ~f:Option.some
    in
    let prev = Ledger_index.latest index ~source ~entity_key in
    let state = next_state ~prev Absent_or_404 in
    let row =
      { lab_fetch_start_utc_ns
      ; lab_receipt_complete_utc_ns
      ; source
      ; entity_key
      ; sha256_raw = Option.map cas_opt ~f:(fun r -> r.sha256)
      ; state
      ; summary = Summary_absent { reason = "http_404"; http_status = Some 404 }
      }
    in
    Ok ([ row ], (row, cas_opt)))
;;

let capture_sweep_missing
      ~ledger_path
      ~source
      ~observed_entity_keys
      ~lab_fetch_start_utc_ns
      ~lab_receipt_complete_utc_ns
  =
  let open Result.Let_syntax in
  let%bind () =
    validate_fetch_window ~lab_fetch_start_utc_ns ~lab_receipt_complete_utc_ns
  in
  Ledger_index.transact (Ledger_index.shared ~path:ledger_path) (fun index ->
    let observed = Set.of_list (module String) observed_entity_keys in
    let missing_keys =
      Ledger_index.active_entities index ~source
      |> List.filter ~f:(fun key -> not (Set.mem observed key))
    in
    let rows =
      List.map missing_keys ~f:(fun entity_key ->
        let prev = Ledger_index.latest index ~source ~entity_key in
        let state = next_state ~prev Absent_or_404 in
        { lab_fetch_start_utc_ns
        ; lab_receipt_complete_utc_ns
        ; source
        ; entity_key
        ; sha256_raw = None
        ; state
        ; summary = Summary_absent { reason = "absent_from_sweep"; http_status = None }
        })
    in
    Ok (rows, rows))
;;

(* EDGAR nightly master index ([daily-index/.../master.YYYYMMDD.idx] or [full-index/.../master.idx]):
   every filing disseminated for a date, used to find filings the 100-item getcurrent feed never
   showed (audit/context/2026-12-15-study-b-terms.md). *)

type master_index_row =
  { cik : string
  ; company : string
  ; form : string
  ; date_filed : Date.t
  ; accession : string
  ; file_name : string
  }
[@@deriving sexp_of, equal, compare]

type master_index =
  { last_data_received : Date.t option
  ; rows : master_index_row list
  }
[@@deriving sexp_of, equal, compare]

let master_index_header = "CIK|Company Name|Form Type|Date Filed|File Name"

let month_names =
  [ "january"
  ; "february"
  ; "march"
  ; "april"
  ; "may"
  ; "june"
  ; "july"
  ; "august"
  ; "september"
  ; "october"
  ; "november"
  ; "december"
  ]
;;

(* "December 14, 2026", as the index preamble prints its "Last Data Received". *)
let parse_long_date raw =
  let invalid () = Error (sprintf "invalid date: %S" raw) in
  match
    String.split (String.strip raw) ~on:' ' |> List.filter ~f:(Fn.non String.is_empty)
  with
  | [ month; day; year ] ->
    let day = String.chop_suffix_if_exists day ~suffix:"," in
    (match
       List.findi month_names ~f:(fun _ m -> String.equal m (String.lowercase month))
     with
     | Some (i, _) when is_all_digits day && is_all_digits year && String.length year = 4
       ->
       (try
          Ok
            (Date.create_exn
               ~y:(Int.of_string year)
               ~m:(Month.of_int_exn (i + 1))
               ~d:(Int.of_string day))
        with
        | _ -> invalid ())
     | _ -> invalid ())
  | _ -> invalid ()
;;

(* Daily indexes print YYYYMMDD, full and quarterly indexes YYYY-MM-DD. *)
let parse_index_date raw =
  if String.length raw = 8 && is_all_digits raw
  then
    parse_iso_date_strict
      (sprintf
         "%s-%s-%s"
         (String.sub raw ~pos:0 ~len:4)
         (String.sub raw ~pos:4 ~len:2)
         (String.sub raw ~pos:6 ~len:2))
  else parse_iso_date_strict raw
;;

(* The path names the row's own filer: edgar/data/<CIK>/<accession>.txt. *)
let parse_index_file_name file_name =
  match String.chop_prefix file_name ~prefix:"edgar/data/" with
  | None -> None
  | Some rest ->
    (match String.split rest ~on:'/' with
     | [ dir; base ] ->
       (match String.chop_suffix base ~suffix:".txt" with
        | Some acc
          when String.length acc = 20
               && Option.equal String.equal (find_accession_in_text acc) (Some acc) ->
          Option.map (pad_cik dir) ~f:(fun cik -> cik, acc)
        | _ -> None)
     | _ -> None)
;;

let parse_master_index_row ~line_no line =
  let fail msg = Error (sprintf "line %d: %s" line_no msg) in
  let fields = String.split line ~on:'|' |> List.map ~f:(fun f -> String.strip f) in
  let n = List.length fields in
  if n < 5
  then fail (sprintf "expected 5 '|'-separated fields, got %d" n)
  else (
    (* A company name may itself hold '|': the fixed fields are the first and the last three. *)
    let cik_raw = List.hd_exn fields in
    let form = List.nth_exn fields (n - 3) in
    let date_raw = List.nth_exn fields (n - 2) in
    let file_name = List.nth_exn fields (n - 1) in
    let company = List.sub fields ~pos:1 ~len:(n - 4) |> String.concat ~sep:"|" in
    match pad_cik cik_raw, parse_index_date date_raw, parse_index_file_name file_name with
    | None, _, _ -> fail (sprintf "invalid CIK %S" cik_raw)
    | _, Error msg, _ -> fail msg
    | _, _, None ->
      fail (sprintf "file name is not edgar/data/<CIK>/<accession>.txt: %S" file_name)
    | Some cik, Ok date_filed, Some (dir_cik, accession) ->
      if String.is_empty form
      then fail "empty form type"
      else if not (String.equal dir_cik cik)
      then fail (sprintf "file name CIK differs from row CIK %s: %S" cik file_name)
      else Ok { cik; company; form; date_filed; accession; file_name })
;;

let is_dashed_rule line =
  let r = String.strip line in
  String.length r >= 3 && String.for_all r ~f:(Char.equal '-')
;;

let parse_master_index raw =
  let open Result.Let_syntax in
  let rec preamble line_no last_data_received = function
    | [] -> Error (sprintf "missing master index header %S" master_index_header)
    | line :: rest ->
      let line = String.rstrip line in
      if String.equal line master_index_header
      then (
        match rest with
        | rule :: body when is_dashed_rule rule ->
          Ok (last_data_received, line_no + 2, body)
        | _ ->
          Error (sprintf "line %d: expected a dashed rule after the header" (line_no + 1)))
      else (
        match String.chop_prefix line ~prefix:"Last Data Received:" with
        | None -> preamble (line_no + 1) last_data_received rest
        | Some v ->
          (match parse_long_date v with
           | Ok d -> preamble (line_no + 1) (Some d) rest
           | Error msg -> Error (sprintf "line %d: %s" line_no msg)))
  in
  let%bind last_data_received, first_line_no, body =
    preamble 1 None (String.split_lines raw)
  in
  let%bind rows =
    List.filter_mapi body ~f:(fun i line ->
      if String.is_empty (String.strip line)
      then None
      else Some (parse_master_index_row ~line_no:(first_line_no + i) line))
    |> Result.all
  in
  let%bind (_ : String.Set.t) =
    List.fold_result rows ~init:String.Set.empty ~f:(fun seen (r : master_index_row) ->
      let key = r.accession ^ "|" ^ r.cik in
      if Set.mem seen key
      then Error (sprintf "duplicate master index row for %s, CIK %s" r.accession r.cik)
      else Ok (Set.add seen key))
  in
  Ok { last_data_received; rows }
;;

let is_ownership_form form =
  match String.uppercase (String.strip form) with
  | "3" | "4" | "5" | "3/A" | "4/A" | "5/A" -> true
  | _ -> false
;;

let reg_st_deemed_filing_date
      ?(is_business_day = is_sec_business_day)
      ~form
      acceptance_utc_ns
  =
  let date, hour, minute, second, nanosecond, _ = utc_ns_to_et acceptance_utc_ns in
  let deadline_hour, deadline_minute = if is_ownership_form form then 22, 0 else 17, 30 in
  let after_deadline =
    hour > deadline_hour
    || (hour = deadline_hour
        && (minute > deadline_minute
            || (minute = deadline_minute && (second > 0 || nanosecond > 0))))
  in
  if is_business_day date && not after_deadline
  then date
  else next_business_day ~is_business_day date
;;

let getcurrent_type_matches ~type_ form =
  String.is_prefix
    (String.uppercase (String.strip form))
    ~prefix:(String.uppercase (String.strip type_))
;;

type feed_sighting =
  { entry : edgar_entry
  ; updated_utc_ns : int64
  ; acceptance_utc_ns : int64 option
  ; first_receipt_utc_ns : int64
  }
[@@deriving sexp_of, equal, compare]

let feed_sighting_of_row (row : ledger_row) entry =
  let open Result.Let_syntax in
  let%bind updated_utc_ns = parse_timestamp_utc_ns entry.updated in
  let%map acceptance_utc_ns =
    match entry.acceptance_datetime with
    | None -> Ok None
    | Some raw -> parse_acceptance_datetime_utc_ns raw >>| Option.some
  in
  { entry
  ; updated_utc_ns
  ; acceptance_utc_ns
  ; first_receipt_utc_ns = row.lab_receipt_complete_utc_ns
  }
;;

let feed_sightings_of_ledger rows =
  let open Result.Let_syntax in
  let%map sightings =
    List.filter_map rows ~f:(fun (row : ledger_row) ->
      match row.source, row.state, row.summary with
      | Edgar_getcurrent, (Unchanged | Modified), Summary_edgar_entry entry ->
        Some (feed_sighting_of_row row entry)
      | _ -> None)
    |> Result.all
  in
  (* The earliest sighting of each accession; ties keep the first in ledger order. *)
  List.fold sightings ~init:String.Map.empty ~f:(fun acc s ->
    Map.update acc s.entry.accession ~f:(function
      | Some prev when Int64.(prev.first_receipt_utc_ns <= s.first_receipt_utc_ns) -> prev
      | _ -> s))
  |> Map.data
;;

type index_filing =
  { accession : string
  ; form : string
  ; date_filed : Date.t
  ; ciks : string list
  }
[@@deriving sexp_of, equal, compare]

type reconciliation_finding =
  | Seen of
      { filing : index_filing
      ; first_receipt_utc_ns : int64
      ; effective_public_utc_ns : int64
      }
  | Missed_by_feed of
      { filing : index_filing
      ; recovered_public_utc_ns : int64
      }
  | Filing_date_mismatch of
      { filing : index_filing
      ; expected_date_filed : Date.t
      ; first_receipt_utc_ns : int64
      }
  | Absent_from_index of
      { sighting : feed_sighting
      ; deemed_filing_date : Date.t
      }
[@@deriving sexp_of, equal, compare]

type reconciliation =
  { covered_dates : Date.t list
  ; off_calendar_dates : Date.t list
  ; tracked_filings : int
  ; seen : int
  ; missed : int
  ; date_mismatches : int
  ; absent_from_index : int
  ; findings : reconciliation_finding list
  }
[@@deriving sexp_of, equal, compare]

(* One filing per accession: co-registrants repeat it under each CIK, in index order. *)
let index_filings (rows : master_index_row list) =
  let open Result.Let_syntax in
  let%map groups =
    List.fold_result rows ~init:String.Map.empty ~f:(fun acc (r : master_index_row) ->
      match Map.find acc r.accession with
      | None ->
        Ok
          (Map.set
             acc
             ~key:r.accession
             ~data:
               { accession = r.accession
               ; form = r.form
               ; date_filed = r.date_filed
               ; ciks = [ r.cik ]
               })
      | Some (f : index_filing) ->
        if String.equal f.form r.form && Date.equal f.date_filed r.date_filed
        then Ok (Map.set acc ~key:r.accession ~data:{ f with ciks = f.ciks @ [ r.cik ] })
        else
          Error
            (sprintf
               "master index rows for %s disagree on form or date filed (%s %s, %s %s)"
               r.accession
               f.form
               (Date.to_string f.date_filed)
               r.form
               (Date.to_string r.date_filed)))
  in
  Map.data groups
;;

let reconcile_master_index
      ?(is_business_day = is_sec_business_day)
      ~tracked_types
      ~index_receipt_utc_ns
      (index : master_index)
      sightings
  =
  let open Result.Let_syntax in
  let tracked form =
    List.exists tracked_types ~f:(fun type_ -> getcurrent_type_matches ~type_ form)
  in
  let covered =
    List.map index.rows ~f:(fun (r : master_index_row) -> r.date_filed)
    @ Option.to_list index.last_data_received
    |> Date.Set.of_list
  in
  let opening date = et_to_utc_ns ~date ~hour:6 ~minute:0 () in
  (* Nothing deemed filed on a date is disseminated before 06:00 ET that date, so an index
     received earlier means a clock fault or a misdated file. *)
  let%bind () =
    match Set.max_elt covered with
    | None -> Ok ()
    | Some latest ->
      let%bind open_ns = opening latest in
      if Int64.(index_receipt_utc_ns < open_ns)
      then
        Error
          (sprintf
             "index received at %s, before 06:00 ET on %s, its latest filing date"
             (format_utc_ns_iso index_receipt_utc_ns)
             (Date.to_string latest))
      else Ok ()
  in
  let%bind filings = index_filings index.rows in
  let filings = List.filter filings ~f:(fun (f : index_filing) -> tracked f.form) in
  let sightings = List.filter sightings ~f:(fun s -> tracked s.entry.form) in
  let by_accession =
    List.map sightings ~f:(fun s -> s.entry.accession, s)
    |> String.Map.of_alist_reduce ~f:(fun a b ->
      if Int64.(b.first_receipt_utc_ns < a.first_receipt_utc_ns) then b else a)
  in
  let in_index =
    List.map filings ~f:(fun (f : index_filing) -> f.accession) |> String.Set.of_list
  in
  let deemed s =
    reg_st_deemed_filing_date
      ~is_business_day
      ~form:s.entry.form
      (Option.value s.acceptance_utc_ns ~default:s.updated_utc_ns)
  in
  let%bind index_findings =
    List.map filings ~f:(fun (filing : index_filing) ->
      match Map.find by_accession filing.accession with
      | None ->
        let%map open_ns = opening filing.date_filed in
        Missed_by_feed
          { filing; recovered_public_utc_ns = Int64.max index_receipt_utc_ns open_ns }
      | Some s ->
        let expected = deemed s in
        if not (Date.equal expected filing.date_filed)
        then
          Ok
            (Filing_date_mismatch
               { filing
               ; expected_date_filed = expected
               ; first_receipt_utc_ns = s.first_receipt_utc_ns
               })
        else (
          let%map earliest =
            match s.acceptance_utc_ns with
            | None -> Ok s.updated_utc_ns
            | Some acc -> reg_st_earliest_dissemination_utc_ns ~is_business_day acc
          in
          Seen
            { filing
            ; first_receipt_utc_ns = s.first_receipt_utc_ns
            ; effective_public_utc_ns =
                Int64.max s.first_receipt_utc_ns (Int64.max s.updated_utc_ns earliest)
            }))
    |> Result.all
  in
  let absent =
    List.filter_map (Map.data by_accession) ~f:(fun s ->
      let d = deemed s in
      if Set.mem covered d && not (Set.mem in_index s.entry.accession)
      then Some (Absent_from_index { sighting = s; deemed_filing_date = d })
      else None)
  in
  let count f = List.count index_findings ~f in
  Ok
    { covered_dates = Set.to_list covered
    ; off_calendar_dates = Set.to_list covered |> List.filter ~f:(Fn.non is_business_day)
    ; tracked_filings = List.length filings
    ; seen =
        count (function
          | Seen _ -> true
          | _ -> false)
    ; missed =
        count (function
          | Missed_by_feed _ -> true
          | _ -> false)
    ; date_mismatches =
        count (function
          | Filing_date_mismatch _ -> true
          | _ -> false)
    ; absent_from_index = List.length absent
    ; findings = index_findings @ absent
    }
;;
