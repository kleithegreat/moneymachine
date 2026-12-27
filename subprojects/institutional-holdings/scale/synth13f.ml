(* Synthetic 13F extracts: synth13f.mli. Rates below are per filing or per row and were chosen only so that every
   flag and exclusion path is exercised at modest sizes; they say nothing about real filings. *)

type config =
  { seed : int
  ; managers : int
  ; quarters : int
  ; mean_rows : int
  ; max_rows : int
  ; cusips : int
  ; anomalies : bool
  ; amendment_overflow : bool
  }

let default =
  { seed = 1
  ; managers = 200
  ; quarters = 8
  ; mean_rows = 60
  ; max_rows = 5_000
  ; cusips = 20_011
  ; anomalies = true
  ; amendment_overflow = false
  }
;;

(* --- SplitMix64, so the bytes do not depend on the compiler's [Random] ------------------------------- *)

type rng = { mutable s : int64 }

let next r =
  r.s <- Int64.add r.s 0x9E3779B97F4A7C15L;
  let z = r.s in
  let z = Int64.(mul (logxor z (shift_right_logical z 30)) 0xBF58476D1CE4E5B9L) in
  let z = Int64.(mul (logxor z (shift_right_logical z 27)) 0x94D049BB133111EBL) in
  Int64.(logxor z (shift_right_logical z 31))
;;

(* Each part is folded in through the output function, not the state: seeding by XOR alone left groups whose
   states differed only in low bits with visibly correlated draws. *)
let rng_of parts =
  let r = { s = 0x5DEECE66DL } in
  List.iter
    (fun p ->
       r.s <- Int64.logxor r.s (Int64.of_int p);
       r.s <- next r)
    parts;
  r
;;

(* Uniform in [0, n). *)
let below r n = Int64.to_int (Int64.unsigned_rem (next r) (Int64.of_int (max 1 n)))
let range r lo hi = lo + below r (hi - lo + 1)

let unit_float r =
  Int64.to_float (Int64.shift_right_logical (next r) 11) /. 9007199254740992.
;;

let chance r p = unit_float r < p
let pick r a = a.(below r (Array.length a))

(* --- Calendar (independent of Thirteenf's) ----------------------------------------------------------- *)

let days_from_civil y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = y / 400 in
  let yoe = y - (era * 400) in
  let doy = (((153 * ((m + 9) mod 12)) + 2) / 5) + d - 1 in
  (era * 146097) + (yoe * 365) + (yoe / 4) - (yoe / 100) + doy - 719468
;;

let civil_from_days z =
  let z = z + 719468 in
  let era = z / 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  (yoe + (era * 400) + if m <= 2 then 1 else 0), m, d
;;

let month_end y m =
  days_from_civil (if m = 12 then y + 1 else y) (if m = 12 then 1 else m + 1) 1 - 1
;;

let mons =
  [| "JAN"; "FEB"; "MAR"; "APR"; "MAY"; "JUN"; "JUL"; "AUG"; "SEP"; "OCT"; "NOV"; "DEC" |]
;;

let iso d =
  let y, m, dd = civil_from_days d in
  Printf.sprintf "%04d-%02d-%02d" y m dd
;;

(* The data sets' own format mostly, ISO sometimes: both are accepted. *)
let date_text r d =
  let y, m, dd = civil_from_days d in
  if chance r 0.9 then Printf.sprintf "%02d-%s-%04d" dd mons.(m - 1) y else iso d
;;

(* The last filing date generated. Acceptance is before 22:00 ET, so even a receipt (wall clock + 5 h + up to
   15 min) stays before the protected window opens on 2026-11-01. *)
let last_day = days_from_civil 2026 10 30

(* Report period [k] quarters before the one ending 2026-06-30. *)
let period_end k =
  let months = (2026 * 12) + 5 - (3 * k) in
  month_end (months / 12) ((months mod 12) + 1)
;;

(* --- CUSIPs ------------------------------------------------------------------------------------------ *)

let b36 = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"

let check_digit base =
  let v c =
    match c with
    | '0' .. '9' -> Char.code c - 48
    | c -> Char.code c - 55
  in
  let sum = ref 0 in
  String.iteri
    (fun i c ->
       let x = if i mod 2 = 1 then 2 * v c else v c in
       sum := !sum + (x / 10) + (x mod 10))
    base;
  Char.chr (48 + ((10 - (!sum mod 10)) mod 10))
;;

let cusip_of i =
  let issuer = Bytes.make 6 '0' in
  let n = ref i in
  for p = 5 downto 0 do
    Bytes.set issuer p b36.[!n mod 36];
    n := !n / 36
  done;
  let base = Bytes.to_string issuer ^ if i mod 3 = 0 then "20" else "10" in
  base ^ String.make 1 (check_digit base)
;;

let classes = [| "COM"; "COM"; "COM"; "CL A"; "SHS"; "ETF"; "NOTE 2.000% 6/30" |]
let suffixes = [| "INC"; "CORP"; "LTD"; "TR"; "PLC" |]
let class_of i = classes.(i * 7 mod Array.length classes)
let issuer_of i = Printf.sprintf "SYNTHETIC ISSUER %d %s" i suffixes.(i mod 5)

(* --- Lines ------------------------------------------------------------------------------------------- *)

let submission_header =
  String.concat
    "\t"
    [ "ACCESSION_NUMBER"
    ; "FILING_DATE"
    ; "SUBMISSIONTYPE"
    ; "CIK"
    ; "PERIODOFREPORT"
    ; "ISAMENDMENT"
    ; "AMENDMENTNO"
    ; "AMENDMENTTYPE"
    ; "REPORTTYPE"
    ; "REPORTCALENDARORQUARTER"
    ; "FORM13FFILENUMBER"
    ; "CRDNUMBER"
    ; "ACCEPTANCE_DATETIME"
    ; "RECEIVED_AT"
    ]
;;

let holding_header =
  String.concat
    "\t"
    [ "ACCESSION_NUMBER"
    ; "INFOTABLE_SK"
    ; "NAMEOFISSUER"
    ; "TITLEOFCLASS"
    ; "CUSIP"
    ; "SSHPRNAMT"
    ; "SSHPRNAMTTYPE"
    ; "PUTCALL"
    ; "INVESTMENTDISCRETION"
    ; "OTHERMANAGER"
    ; "FIGI"
    ]
;;

let split_header = "CUSIP\tEX_DATE\tRATIO_NUM\tRATIO_DEN"

type t =
  { cfg : config
  ; mutable q : int (* report period index, oldest first *)
  ; mutable m : int
  ; mutable sk : int (* INFOTABLE_SK counter: unique unless a duplicate id is planted *)
  }

let create cfg =
  if cfg.managers < 1 || cfg.managers >= 1_000_000_000
  then invalid_arg "Synth13f: managers out of range";
  (* Older periods would need Eastern rules before 2007, which Thirteenf refuses to model. *)
  if cfg.quarters < 1 || cfg.quarters > 70
  then invalid_arg "Synth13f: quarters out of [1, 70]";
  if cfg.mean_rows < 1 || cfg.max_rows < 1 || cfg.cusips < 2
  then invalid_arg "Synth13f: sizes must be positive";
  { cfg; q = 0; m = 0; sk = 0 }
;;

type avail =
  | Proxy
  | Accepted of int * int (* Eastern wall clock: day, second of day *)
  | Received of int * int * int (* and seconds from acceptance to local receipt *)

(* One filing's submission fields before anomalies. *)
type filing =
  { acc : string
  ; fd : int
  ; ty : string
  ; rt : string
  ; isa : string
  ; ano : string
  ; aty : string
  ; av : avail
  }

let accept_text r day sec =
  let y, m, d = civil_from_days day in
  let h = sec / 3600
  and mi = sec / 60 mod 60
  and se = sec mod 60 in
  if chance r 0.85
  then Printf.sprintf "%04d%02d%02d%02d%02d%02d" y m d h mi se
  else Printf.sprintf "%04d-%02d-%02d %02d:%02d:%02d" y m d h mi se
;;

(* Local receipt in UTC. Eastern is UTC-5 or UTC-4, so wall clock + 5 h + delay is never before acceptance. *)
let receipt_text day sec delay =
  let t = (day * 86400) + sec + (5 * 3600) + delay in
  let d = t / 86400
  and s = t mod 86400 in
  Printf.sprintf "%sT%02d:%02d:%02dZ" (iso d) (s / 3600) (s / 60 mod 60) (s mod 60)
;;

(* Acceptance on the filing date between 06:00 and 21:59 ET (never in a DST change hour), or after 17:30 on the
   previous day; 1 in 50 at 16:00:00 sharp, so filings on one day can share a second. *)
let draw_avail r fd =
  if chance r 0.15
  then Proxy
  else (
    let day, sec =
      if chance r 0.05
      then fd - 1, range r ((17 * 3600) + 1800) ((22 * 3600) - 1)
      else if chance r 0.02
      then fd, 16 * 3600
      else fd, range r (6 * 3600) ((22 * 3600) - 1)
    in
    if chance r 0.3 then Received (day, sec, range r 0 900) else Accepted (day, sec))
;;

let submission_line r cfg ~cik ~period ~anomaly f =
  let per_cal =
    if chance r 0.01
    then date_text r (period - 31)
    else if chance r 0.5
    then date_text r period
    else ""
  in
  let fdn = f.fd in
  let fields =
    ref
      [| f.acc
       ; date_text r fdn
       ; f.ty
       ; (if chance r 0.5 then string_of_int cik else Printf.sprintf "%010d" cik)
       ; date_text r period
       ; f.isa
       ; f.ano
       ; f.aty
       ; f.rt
       ; per_cal
       ; Printf.sprintf "028-%05d" (cik mod 100_000)
       ; (if chance r 0.4 then string_of_int (100_000 + (cik mod 900_000)) else "")
       ; (match f.av with
          | Proxy -> ""
          | Accepted (d, s) | Received (d, s, _) -> accept_text r d s)
       ; (match f.av with
          | Received (d, s, delay) -> receipt_text d s delay
          | _ -> "")
      |]
  in
  let a = !fields in
  if cfg.anomalies
  then (
    match anomaly with
    | 0 -> a.(3) <- "12AB"
    | 1 -> a.(2) <- "13F-X"
    | 2 -> a.(1) <- date_text r (period - 1)
    | 3 ->
      (match f.av with
       | Proxy -> ()
       | Accepted (d, s) | Received (d, s, _) -> a.(12) <- accept_text r (d - 9) s)
    | 4 ->
      (match f.av with
       | Accepted (d, s) | Received (d, s, _) -> a.(13) <- receipt_text d s (-7200 - 3600)
       | Proxy -> ())
    | 5 -> a.(8) <- "13F BOGUS REPORT"
    | 6 -> a.(0) <- "XYZ-" ^ a.(0)
    | 7 -> a.(1) <- "31-FOO-2024"
    | _ -> ());
  (* A surrounding space now and then: the reader trims fields. *)
  if chance r 0.001 then a.(3) <- " " ^ a.(3) ^ " ";
  String.concat "\t" (Array.to_list a)
;;

(* Holding rows of one filing: [n] positions walking the CUSIP universe from [start] by a stride coprime to it, so
   positions are distinct; past the universe a position moves to another manager sequence number. *)
let rec gcd a b = if b = 0 then a else gcd b (a mod b)

let holding_lines t r ~acc ~start ~stride ~n ~shares_seed ~anomalies =
  let cfg = t.cfg in
  let rows = ref [] in
  let add l = rows := l :: !rows in
  let prev = ref None in
  for k = 0 to n - 1 do
    let idx = (start + (k * stride)) mod cfg.cusips in
    let lot = k / cfg.cusips in
    let cusip =
      if anomalies && chance r 0.003
      then (
        let c = cusip_of idx in
        let last = Char.code c.[8] - 48 in
        String.sub c 0 8 ^ string_of_int ((last + 1) mod 10))
      else if anomalies && chance r 0.0003
      then "12345"
      else if chance r 0.0005
      then "000000000"
      else cusip_of idx
    in
    let hr = rng_of [ shares_seed; idx; lot ] in
    let shares =
      let base = range hr 1 10_000_000 in
      let base = if chance r 0.2 then base + range r 0 1000 else base in
      if anomalies && chance r 0.0002
      then "1,000"
      else if chance r 0.01
      then string_of_int base ^ ".5"
      else string_of_int base
    in
    let st =
      if anomalies && chance r 0.0005 then "XX" else if chance r 0.02 then "PRN" else "SH"
    in
    let pc =
      if anomalies && chance r 0.0005
      then "OPT"
      else if chance r 0.02
      then "PUT"
      else if chance r 0.02
      then "CALL"
      else ""
    in
    let disc =
      if anomalies && chance r 0.0005
      then "SHARED"
      else (
        let u = unit_float r in
        if u < 0.8 then "SOLE" else if u < 0.95 then "DFND" else "OTR")
    in
    let om =
      if lot > 0
      then string_of_int (lot + 10)
      else if anomalies && chance r 0.002
      then "N/A"
      else (
        let u = unit_float r in
        if u < 0.7
        then ""
        else if u < 0.85
        then "1"
        else if u < 0.95
        then "1,2"
        else "2 3")
    in
    let name =
      if chance r 0.0005
      then Printf.sprintf "SYNTHETIC ISSUER %d HOLDINGS" idx
      else issuer_of idx
    in
    let cls = if chance r 0.002 then "COM NEW" else class_of idx in
    let figi =
      if chance r 0.3 then Printf.sprintf "BBG%09d" (idx * 7919 mod 1_000_000_000) else ""
    in
    t.sk <- t.sk + 1;
    let line sk sh =
      String.concat
        "\t"
        [ acc; string_of_int sk; name; cls; cusip; sh; st; pc; disc; om; figi ]
    in
    let row_anomaly = anomalies && chance r 0.0002 in
    if row_anomaly
    then add (String.concat "\t" [ acc; string_of_int t.sk; name; cls; cusip; shares ])
    else add (line t.sk shares);
    (* Planted within-filing duplicates: the same row again, the same position with other shares, a repeated id. *)
    if chance r 0.003
    then (
      t.sk <- t.sk + 1;
      add (line t.sk shares));
    if chance r 0.002
    then (
      t.sk <- t.sk + 1;
      add (line t.sk (string_of_int (range r 1 999))));
    (match !prev with
     | Some p when chance r 0.001 -> add (line p shares)
     | _ -> ());
    (* The same CUSIP under another issuer name, at another manager sequence number: an identity conflict. *)
    if chance r 0.002
    then (
      t.sk <- t.sk + 1;
      add
        (String.concat
           "\t"
           [ acc
           ; string_of_int t.sk
           ; Printf.sprintf "SYNTHETIC ISSUER %d HOLDINGS" idx
           ; cls
           ; cusip
           ; shares
           ; st
           ; pc
           ; disc
           ; "7"
           ; figi
           ]));
    prev := Some t.sk
  done;
  List.rev !rows
;;

(* A heavy-tailed manager size in rows, from integer weights only (no libm, so the bytes do not depend on the C
   library): multipliers of the mean from 0.03x to 89x, weighted so that they average 1x. *)
let size_mults =
  [| 20, 300
   ; 100, 250
   ; 300, 170
   ; 600, 120
   ; 1000, 80
   ; 2000, 50
   ; 5000, 20
   ; 15000, 8
   ; 60000, 2
  |]
;;

let size_mean = Array.fold_left (fun s (m, w) -> s + (m * w)) 0 size_mults / 1000

let manager_size cfg m =
  let r = rng_of [ cfg.seed; m; -1 ] in
  let u = below r 1000 in
  let rec go i acc =
    let mult, w = size_mults.(i) in
    if u < acc + w || i = Array.length size_mults - 1 then mult else go (i + 1) (acc + w)
  in
  cfg.mean_rows * go 0 0 / size_mean
;;

(* One manager's quarter. *)
let group t =
  let cfg = t.cfg in
  let q = t.q
  and m = t.m in
  let r = rng_of [ cfg.seed; q; m ] in
  let k_back = cfg.quarters - 1 - q in
  let period = period_end k_back in
  (* A third of managers enter partway; everyone skips the odd quarter. *)
  let entry = if below (rng_of [ cfg.seed; m; -2 ]) 3 = 0 then cfg.quarters / 2 else 0 in
  if q < entry || chance r 0.06
  then [], []
  else (
    let cik = 8_000_000 + m in
    let agent = Printf.sprintf "%010d" (9_000_000_000 + m) in
    let acc j fd =
      let y, _, _ = civil_from_days fd in
      Printf.sprintf "%s-%02d-%06d" agent (y mod 100) ((q * 100) + j)
    in
    let anomaly () = if cfg.anomalies && chance r 0.03 then below r 8 else -1 in
    let fd0 =
      let delay =
        let u = unit_float r in
        if u < 0.85
        then range r 30 45
        else if u < 0.95
        then range r 1 29
        else range r 46 120
      in
      min last_day (period + delay)
    in
    let period =
      (* Rarely a period that is not a quarter end: the last day of the quarter's middle month. *)
      if chance r 0.01 then period - 31 else period
    in
    let subs = ref []
    and holds = ref [] in
    let emit_sub f =
      let a = anomaly () in
      let line = submission_line r cfg ~cik ~period ~anomaly:a f in
      subs := line :: !subs;
      if chance r 0.005 then subs := line :: !subs;
      if cfg.anomalies && chance r 0.004
      then (
        let fields = String.split_on_char '\t' line in
        subs
        := (if chance r 0.5
            then String.concat "\t" (List.filteri (fun i _ -> i < 13) fields)
            else
              String.concat
                "\t"
                (List.mapi (fun i x -> if i = 11 then "999999" else x) fields))
           :: !subs)
    in
    let emit_holds rows = holds := List.rev_append rows !holds in
    if chance r 0.04
    then (
      (* A notice; now and then a mismatched report type or a stray holdings row. *)
      let rt = if chance r 0.02 then "13F COMBINATION REPORT" else "13F NOTICE" in
      let f =
        { acc = acc 0 fd0
        ; fd = fd0
        ; ty = "13F-NT"
        ; rt
        ; isa = "N"
        ; ano = ""
        ; aty = ""
        ; av = draw_avail r fd0
        }
      in
      emit_sub f;
      if cfg.anomalies && chance r 0.05
      then
        emit_holds
          (holding_lines
             t
             r
             ~acc:f.acc
             ~start:(below r cfg.cusips)
             ~stride:1
             ~n:1
             ~shares_seed:m
             ~anomalies:false))
    else (
      let size = manager_size cfg m * range r 800 1200 / 1000 in
      let n = max 1 (min cfg.max_rows size) in
      let start = below r cfg.cusips in
      let stride =
        let rec go s = if gcd s cfg.cusips = 1 then s else go (s + 1) in
        go (1 + below r (cfg.cusips - 1))
      in
      let shares_seed = (cfg.seed * 1_000_003) + (q * 7919) + m in
      let combo = chance r 0.03 in
      let skip_original = cfg.anomalies && chance r 0.003 in
      let orig =
        { acc = acc 0 fd0
        ; fd = fd0
        ; ty = (if chance r 0.003 then "13F-NT" else "13F-HR")
        ; rt = (if combo then "13F COMBINATION REPORT" else "13F HOLDINGS REPORT")
        ; isa = (if chance r 0.1 then "" else "N")
        ; ano = ""
        ; aty = (if chance r 0.001 then "RESTATEMENT" else "")
        ; av = draw_avail r fd0
        }
      in
      if not skip_original then emit_sub orig;
      emit_holds
        (holding_lines
           t
           r
           ~acc:orig.acc
           ~start
           ~stride
           ~n
           ~shares_seed
           ~anomalies:cfg.anomalies);
      (* A second original for the same quarter, refiled within days. *)
      if chance r 0.005
      then (
        let fd = min last_day (fd0 + range r 0 5) in
        let f = { orig with acc = acc 4 fd; fd; ty = "13F-HR"; av = draw_avail r fd } in
        emit_sub f;
        emit_holds
          (holding_lines
             t
             r
             ~acc:f.acc
             ~start
             ~stride
             ~n:(max 1 (n / 2))
             ~shares_seed:(shares_seed + 4)
             ~anomalies:false));
      if chance r 0.08
      then (
        let k = range r 1 3 in
        for j = 1 to k do
          let same_second = chance r 0.1 in
          let fd = if same_second then fd0 else min last_day (fd0 + range r 1 150) in
          let kind =
            let u = unit_float r in
            if u < 0.6 then "RESTATEMENT" else if u < 0.95 then "NEW HOLDINGS" else ""
          in
          let number = if chance r 0.05 then 1 else j in
          let f =
            { acc = acc j fd
            ; fd
            ; ty = "13F-HR/A"
            ; rt = orig.rt
            ; isa = (if chance r 0.01 then "N" else "Y")
            ; ano =
                (if cfg.amendment_overflow
                 then (
                   (* Own stream: the main one is not advanced, so other bytes stay as without the option. *)
                   let o = rng_of [ cfg.seed; q; m; j; -4 ] in
                   if chance o 0.2
                   then Printf.sprintf "%d%09d" (range o 1 9) (below o 1_000_000_000)
                   else if chance o 0.1
                   then Printf.sprintf "%012d" number
                   else string_of_int number)
                 else string_of_int number)
            ; aty = kind
            ; av = (if same_second then orig.av else draw_avail r fd)
            }
          in
          emit_sub f;
          let rows =
            if kind = "NEW HOLDINGS"
            then
              holding_lines
                t
                r
                ~acc:f.acc
                ~start:(below r cfg.cusips)
                ~stride
                ~n:(range r 1 20)
                ~shares_seed:(shares_seed + j)
                ~anomalies:false
            else
              holding_lines
                t
                r
                ~acc:f.acc
                ~start
                ~stride
                ~n:(max 1 (min cfg.max_rows (n + range r (-5) 5)))
                ~shares_seed:(shares_seed + j)
                ~anomalies:false
          in
          emit_holds rows
        done);
      (* Holdings whose accession has no submission row. *)
      if cfg.anomalies && chance r 0.002
      then
        emit_holds
          (holding_lines
             t
             r
             ~acc:(acc 99 fd0)
             ~start
             ~stride:1
             ~n:(range r 1 3)
             ~shares_seed
             ~anomalies:false));
    List.rev !subs, List.rev !holds)
;;

let rec next_group t =
  if t.q >= t.cfg.quarters
  then None
  else (
    let g = group t in
    t.m <- t.m + 1;
    if t.m >= t.cfg.managers
    then (
      t.m <- 0;
      t.q <- t.q + 1);
    match g with
    | [], [] -> next_group t
    | g -> Some g)
;;

let split_lines cfg =
  let out = ref [] in
  for i = cfg.cusips - 1 downto 0 do
    let r = rng_of [ cfg.seed; i; -3 ] in
    if below r 50 = 0
    then (
      let num, den = pick r [| 2, 1; 3, 2; 1, 10; 4, 1 |] in
      let day = range r (period_end (cfg.quarters - 1)) last_day in
      out := Printf.sprintf "%s\t%s\t%d\t%d" (cusip_of i) (iso day) num den :: !out)
  done;
  if cfg.anomalies then (cusip_of 0 ^ "\t2020-01-01\tx\t1") :: !out else !out
;;

(* A pull source over the generator, keeping one side of each group. *)
let source header side cfg =
  let t = create cfg in
  let pending = ref [ header ] in
  let rec pull () =
    match !pending with
    | l :: tl ->
      pending := tl;
      Some l
    | [] ->
      (match next_group t with
       | None -> None
       | Some g ->
         pending := side g;
         pull ())
  in
  pull
;;

let submission_source cfg = source submission_header fst cfg
let holding_source cfg = source holding_header snd cfg

(* Creates submissions.tsv, holdings.tsv and splits.tsv under [dir] exclusively and runs [f] on their channels,
   closing them whatever happens. Raises [Sys_error] before writing anything if any of the names exists; files
   this call created before a failed open are removed. *)
let with_new_files dir f =
  let paths =
    List.map (Filename.concat dir) [ "submissions.tsv"; "holdings.tsv"; "splits.tsv" ]
  in
  List.iter
    (fun p ->
       if Sys.file_exists p then raise (Sys_error (p ^ ": exists; refusing to overwrite")))
    paths;
  let rec open_all acc = function
    | [] -> List.rev acc
    | p :: tl ->
      (match
         Out_channel.open_gen [ Open_wronly; Open_creat; Open_excl; Open_binary ] 0o666 p
       with
       | oc -> open_all ((p, oc) :: acc) tl
       | exception e ->
         List.iter
           (fun (p, oc) ->
              Out_channel.close_noerr oc;
              try Sys.remove p with
              | Sys_error _ -> ())
           acc;
         raise e)
  in
  match List.map snd (open_all [] paths) with
  | [ os; oh; ox ] as ocs ->
    Fun.protect
      ~finally:(fun () -> List.iter Out_channel.close_noerr ocs)
      (fun () ->
         let r = f os oh ox in
         List.iter Out_channel.close ocs;
         r)
  | _ -> assert false
;;

let write_files ?(crlf = false) ?(bom = false) cfg dir =
  let eol = if crlf then "\r\n" else "\n" in
  let line oc l =
    Out_channel.output_string oc l;
    Out_channel.output_string oc eol
  in
  with_new_files dir (fun os oh ox ->
    List.iter
      (fun (oc, header) ->
         if bom then Out_channel.output_string oc "\xEF\xBB\xBF";
         line oc header)
      [ os, submission_header; oh, holding_header; ox, split_header ];
    let t = create cfg in
    let ns = ref 0
    and nh = ref 0 in
    let rec loop () =
      match next_group t with
      | None -> ()
      | Some (s, h) ->
        List.iter (line os) s;
        List.iter (line oh) h;
        ns := !ns + List.length s;
        nh := !nh + List.length h;
        loop ()
    in
    loop ();
    List.iter (line ox) (split_lines cfg);
    !ns, !nh)
;;

(* --- One long amendment chain ------------------------------------------------------------------------- *)

let chain_day0 = days_from_civil 2021 1 5
let chain_day i = chain_day0 + (i / 25)

let amendment_chain_line i =
  let r = rng_of [ -5; i ] in
  let fd = chain_day i in
  let original = i mod 400 = 0 in
  let accepted =
    if i mod 1000 = 999
    then ""
    else if i mod 10 < 2
    then accept_text r fd (16 * 3600)
    else accept_text r fd ((6 * 3600) + (i mod 25 * 1800) + (i * 37 mod 600))
  in
  String.concat
    "\t"
    [ Printf.sprintf "9100000000-21-%06d" i
    ; date_text r fd
    ; (if original then "13F-HR" else "13F-HR/A")
    ; "7000001"
    ; date_text r (days_from_civil 2020 12 31)
    ; (if original then "N" else "Y")
    ; (if original then "" else string_of_int ((i mod 997) + 1))
    ; (if original then "" else "RESTATEMENT")
    ; "13F HOLDINGS REPORT"
    ; ""
    ; "028-00001"
    ; ""
    ; accepted
    ; ""
    ]
;;

let write_amendment_chain n dir =
  if n < 1 || chain_day (n - 1) > last_day
  then invalid_arg "Synth13f.write_amendment_chain: n out of range";
  let write oc header lines =
    List.iter (fun l -> Out_channel.output_string oc (l ^ "\n")) (header :: lines)
  in
  let holding i =
    Printf.sprintf
      "9100000000-21-%06d\t%d\t%s\t%s\t%s\t100\tSH\t\tSOLE\t\t"
      i
      (i + 1)
      (issuer_of 0)
      (class_of 0)
      (cusip_of 0)
  in
  with_new_files dir (fun os oh ox ->
    write os submission_header (List.init n amendment_chain_line);
    write oh holding_header (List.init n holding);
    write ox split_header [])
;;
