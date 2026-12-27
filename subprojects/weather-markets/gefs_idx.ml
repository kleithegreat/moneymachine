(* GEFS .idx parsing, 06Z-06Z TMAX window assembly, and receipt-provenance gates.
   Shared by gefs_probe (synthetic calibration probe) and gefs_capture (receipt
   logging core). Pure: no network, no clock, no file IO.
   See wiki/research/weather-markets/index.md. *)

type idx_record =
  { msg_num : int
  ; byte_offset : int
  ; cycle : string
  ; var : string
  ; level : string
  ; fcst_range : string
  ; ens_tag : string
  }

type tmax_slice =
  { slice_fhour : int
  ; slice_cycle : string
  ; slice_ens_tag : string
  ; slice_fcst_range : string
  ; slice_offset : int
  ; slice_length : int
  ; slice_http_range : string
  }

type idx_file_input =
  { fhour : int
  ; grb2_size : int
  ; s3_last_modified_utc : int
  ; client_receipt_utc : int option
  ; idx_body : string
  }

type cst_window_manifest =
  { member_id : string
  ; decision_lock_utc : int
  ; slices : tmax_slice list
  ; max_s3_last_modified_utc : int
  ; max_client_receipt_utc : int
  }

let required_fhours = [ 24; 30; 36; 42 ]

let expected_fcst_range = function
  | 24 -> Ok "18-24 hour max fcst"
  | 30 -> Ok "24-30 hour max fcst"
  | 36 -> Ok "30-36 hour max fcst"
  | 42 -> Ok "36-42 hour max fcst"
  | h -> Error (Printf.sprintf "unsupported forecast hour f%03d for 06Z-06Z CST window" h)
;;

let parse_idx_line line =
  let trimmed = String.trim line in
  if trimmed = ""
  then Ok None
  else (
    match String.split_on_char ':' trimmed with
    | [ msg_s; off_s; cycle; var; level; fcst_range; ens_tag ] ->
      (match int_of_string_opt msg_s, int_of_string_opt off_s with
       | Some msg_num, Some byte_offset when msg_num > 0 && byte_offset >= 0 ->
         Ok (Some { msg_num; byte_offset; cycle; var; level; fcst_range; ens_tag })
       | _ -> Error ("invalid numeric msg_num or byte_offset in .idx line: " ^ trimmed))
    | _ -> Error ("malformed 7-field .idx line: " ^ trimmed))
;;

let parse_idx body =
  let lines = String.split_on_char '\n' body in
  let rec loop acc = function
    | [] -> Ok (List.rev acc)
    | line :: rest ->
      (match parse_idx_line line with
       | Error e -> Error e
       | Ok None -> loop acc rest
       | Ok (Some r) -> loop (r :: acc) rest)
  in
  loop [] lines
;;

let extract_tmax_slice ~fhour ~grb2_size idx_body =
  match expected_fcst_range fhour, parse_idx idx_body with
  | Error e, _ | _, Error e -> Error e
  | Ok expected_range, Ok records ->
    let rec find = function
      | [] ->
        Error (Printf.sprintf "f%03d: TMAX:2 m above ground not found in .idx" fhour)
      | r :: rest ->
        if r.var = "TMAX" && r.level = "2 m above ground"
        then
          if r.fcst_range <> expected_range
          then
            Error
              (Printf.sprintf
                 "f%03d: TMAX fcst_range %S does not match expected %S"
                 fhour
                 r.fcst_range
                 expected_range)
          else (
            let next_offset =
              match rest with
              | next_r :: _ -> next_r.byte_offset
              | [] -> grb2_size
            in
            let length = next_offset - r.byte_offset in
            if length <= 0 || next_offset > grb2_size
            then
              Error
                (Printf.sprintf
                   "f%03d: invalid TMAX byte span [%d, %d) for grb2_size=%d"
                   fhour
                   r.byte_offset
                   next_offset
                   grb2_size)
            else (
              let range_hdr =
                Printf.sprintf "bytes=%d-%d" r.byte_offset (r.byte_offset + length - 1)
              in
              Ok
                { slice_fhour = fhour
                ; slice_cycle = r.cycle
                ; slice_ens_tag = r.ens_tag
                ; slice_fcst_range = r.fcst_range
                ; slice_offset = r.byte_offset
                ; slice_length = length
                ; slice_http_range = range_hdr
                }))
        else find rest
    in
    find records
;;

(* Enforce strict provenance separation: S3 Last-Modified is server object write time,
   never client receipt. Every file must have an independent client_receipt_utc strictly
   greater than s3_last_modified_utc and strictly before decision_lock_utc. *)
let validate_provenance ~decision_lock_utc (inp : idx_file_input) =
  match inp.client_receipt_utc with
  | None ->
    Error
      (Printf.sprintf
         "f%03d: missing client_receipt_utc (cannot substitute s3_last_modified_utc=%d)"
         inp.fhour
         inp.s3_last_modified_utc)
  | Some rcpt ->
    if rcpt = inp.s3_last_modified_utc
    then
      Error
        (Printf.sprintf
           "f%03d: client_receipt_utc=%d equals s3_last_modified_utc (provenance \
            conflation rejected)"
           inp.fhour
           rcpt)
    else if rcpt < inp.s3_last_modified_utc
    then
      Error
        (Printf.sprintf
           "f%03d: client_receipt_utc=%d precedes s3_last_modified_utc=%d"
           inp.fhour
           rcpt
           inp.s3_last_modified_utc)
    else if rcpt >= decision_lock_utc
    then
      Error
        (Printf.sprintf
           "f%03d: client_receipt_utc=%d violates strict < decision_lock_utc=%d"
           inp.fhour
           rcpt
           decision_lock_utc)
    else Ok rcpt
;;

let build_cst_window_manifest ~member_id ~decision_lock_utc (files : idx_file_input list) =
  let sorted = List.sort (fun a b -> Int.compare a.fhour b.fhour) files in
  let present_fhours = List.map (fun f -> f.fhour) sorted in
  if present_fhours <> required_fhours
  then
    Error
      (Printf.sprintf
         "%s: incomplete or non-06Z-06Z window (got fhours=[%s], required=[24;30;36;42])"
         member_id
         (String.concat ";" (List.map string_of_int present_fhours)))
  else (
    let rec collect acc max_lm max_rcpt cycle_opt = function
      | [] ->
        Ok
          { member_id
          ; decision_lock_utc
          ; slices = List.rev acc
          ; max_s3_last_modified_utc = max_lm
          ; max_client_receipt_utc = max_rcpt
          }
      | f :: rest ->
        (match validate_provenance ~decision_lock_utc f with
         | Error e -> Error (member_id ^ ": " ^ e)
         | Ok rcpt ->
           (match extract_tmax_slice ~fhour:f.fhour ~grb2_size:f.grb2_size f.idx_body with
            | Error e -> Error (member_id ^ ": " ^ e)
            | Ok sl ->
              (match cycle_opt with
               | Some c when c <> sl.slice_cycle ->
                 Error
                   (Printf.sprintf
                      "%s: mixed GEFS cycles %s vs %s"
                      member_id
                      c
                      sl.slice_cycle)
               | _ ->
                 collect
                   (sl :: acc)
                   (max max_lm f.s3_last_modified_utc)
                   (max max_rcpt rcpt)
                   (Some sl.slice_cycle)
                   rest)))
    in
    collect [] min_int min_int None sorted)
;;

(* Synthetic .idx fixtures matching exact noaa-gefs-pds format from
   audit/context/2026-12-13-wave10-probes.md (20261015 12Z gec00). *)
let make_synthetic_idx ~cycle ~ens_tag ~fhour ~tmax_off ~tmax_len =
  let range_s =
    match expected_fcst_range fhour with
    | Ok s -> s
    | Error _ -> Printf.sprintf "%d-%d hour max fcst" (fhour - 6) fhour
  in
  let tmin_off = tmax_off + tmax_len in
  let next_off = tmin_off + 720_000 in
  String.concat
    "\n"
    [ Printf.sprintf
        "12:%d:%s:TMP:2 m above ground:%d hour fcst:%s"
        (tmax_off - 650_000)
        cycle
        fhour
        ens_tag
    ; Printf.sprintf "13:%d:%s:TMAX:2 m above ground:%s:%s" tmax_off cycle range_s ens_tag
    ; Printf.sprintf "14:%d:%s:TMIN:2 m above ground:%s:%s" tmin_off cycle range_s ens_tag
    ; Printf.sprintf
        "15:%d:%s:DPT:2 m above ground:%d hour fcst:%s"
        next_off
        cycle
        fhour
        ens_tag
    ]
;;

(* Canonical pre-2026-11-01 synthetic timestamps (2026-10-15 UTC epoch seconds).
   12Z cycle S3 Last-Modified ~ 15:56-16:05 UTC; independent client receipt ~ 16:12-16:15 UTC;
   17:00 CST decision lock = 23:00:00 UTC. *)
let syn_lock_utc = 1792105200 (* 2026-10-15 23:00:00 UTC *)

let canonical_gec00_files =
  let cycle = "d=2026101512" in
  let ens_tag = "ENS=low-res ctl" in
  [ { fhour = 24
    ; grb2_size = 19_424_266
    ; s3_last_modified_utc = syn_lock_utc - 25_436 (* 15:56:04 UTC *)
    ; client_receipt_utc = Some (syn_lock_utc - 24_480) (* 16:12:00 UTC *)
    ; idx_body =
        make_synthetic_idx ~cycle ~ens_tag ~fhour:24 ~tmax_off:6_067_456 ~tmax_len:736_118
    }
  ; { fhour = 30
    ; grb2_size = 19_119_685
    ; s3_last_modified_utc = syn_lock_utc - 25_333 (* 15:57:47 UTC *)
    ; client_receipt_utc = Some (syn_lock_utc - 24_420) (* 16:13:00 UTC *)
    ; idx_body =
        make_synthetic_idx ~cycle ~ens_tag ~fhour:30 ~tmax_off:6_057_071 ~tmax_len:739_929
    }
  ; { fhour = 36
    ; grb2_size = 19_422_347
    ; s3_last_modified_utc = syn_lock_utc - 25_238 (* 15:59:22 UTC *)
    ; client_receipt_utc = Some (syn_lock_utc - 24_360) (* 16:14:00 UTC *)
    ; idx_body =
        make_synthetic_idx ~cycle ~ens_tag ~fhour:36 ~tmax_off:6_152_882 ~tmax_len:736_822
    }
  ; { fhour = 42
    ; grb2_size = 19_089_343
    ; s3_last_modified_utc = syn_lock_utc - 25_116 (* 16:01:24 UTC *)
    ; client_receipt_utc = Some (syn_lock_utc - 24_300) (* 16:15:00 UTC *)
    ; idx_body =
        make_synthetic_idx ~cycle ~ens_tag ~fhour:42 ~tmax_off:6_022_814 ~tmax_len:735_465
    }
  ]
;;
