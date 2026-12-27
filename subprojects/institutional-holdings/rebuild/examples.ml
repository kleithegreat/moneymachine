type row =
  { title : string
  ; cusip : string
  ; shares : string
  ; share_type : string
  ; option : string
  ; discretion : string
  ; other : string
  }

type report =
  { cik : string
  ; accession : string
  ; filed : string
  ; period : string
  ; form : string
  ; cover : string
  ; cover_report : string
  ; rows : row list
  }

type counts = int * int * int * int * int

type example =
  { change : (string * string) option
  ; convention : string
  ; story : string
  ; world : report list
  ; reference : counts
  ; changed : counts
  ; stage : string
  }

let prior = "2025-03-31"
let period = "2025-06-30"
let x = "X00000001"

let row ?(title = "COM") ?(share_type = "SH") ?(discretion = "SOLE") ?(other = "") cusip n
  =
  { title; cusip; shares = string_of_int n; share_type; option = ""; discretion; other }
;;

(* Each manager's other positions are its own, so only X can reach a breadth of two. *)
let filler ?(title = "COM") ?(shares = 1000) ?(from = 0) cik n =
  List.init n (fun i -> row ~title (Printf.sprintf "F%s%05d" cik (from + i)) shares)
;;

let serial = ref 0

let report
      ?(form = "13F-HR")
      ?(cover = "N")
      ?(cover_report = "13F HOLDINGS REPORT")
      ?accession
      cik
      period
      filed
      rows
  =
  incr serial;
  let accession =
    Printf.sprintf "0000000%s-25-%06d" cik (Option.value accession ~default:!serial)
  in
  { cik = "0000000" ^ cik; accession; filed; period; form; cover; cover_report; rows }
;;

let held cik n = row x n :: filler cik 20

(* Doubles X from the prior quarter and files the prior in time. *)
let buyer ?(filed_prior = "2025-05-12") cik filed =
  [ report cik prior filed_prior (held cik 1000)
  ; report cik period filed (held cik 2000)
  ]
;;

let a = "101"
let b = buyer "102" "2025-07-11"
let c = buyer "103" "2025-07-14"
let before = report a prior "2025-05-12" (held a 1000)
let after rows = report a period "2025-07-10" rows

(* A, B and C buy X on July 10, 11 and 14: X crosses on the 11th and C decides it. *)
let full = 1, 1, 1, 1, 0

(* Without A, X crosses on the 14th and nobody files after. *)
let without_a = 1, 0, 0, 0, 0
let nothing = 0, 0, 0, 0, 0

let example ?(convention = "all") key value story world reference changed stage =
  { change = Some (key, value); convention; story; world; reference; changed; stage }
;;

let on_cut key_value ~prior_shares ~filler_now ~x_now story =
  (* X sits exactly on 0.9 times A's median; rounding puts it below and A sells. B and C sell X. *)
  let seller cik filed =
    [ report cik prior "2025-05-12" (held cik 2000)
    ; report cik period filed (held cik 1000)
    ]
  in
  example
    "arithmetic"
    key_value
    story
    ([ report a prior "2025-05-12" (row x prior_shares :: filler ~shares:prior_shares a 20)
     ; after (row x x_now :: filler ~shares:filler_now a 20)
     ]
     @ seller "102" "2025-07-11"
     @ seller "103" "2025-07-14")
    without_a
    (1, 1, 1, 0, 1)
    "5-votes"
;;

let all =
  [ { change = None
    ; convention = "all"
    ; story = "A, B and C buy the same security in turn"
    ; world = buyer a "2025-07-10" @ b @ c
    ; reference = full
    ; changed = full
    ; stage = ""
    }
  ; example
      "archives"
      "window_pair"
      "A's winter report is labelled with the spring quarter and is its earliest spring \
       original, unless the winter archive is not read"
      (report a prior "2025-02-10" (held a 4000)
       :: before
       :: after (held a 2000)
       :: (b @ c))
      nothing
      full
      "1-managers"
  ; example
      "original_form"
      "and_cover"
      "A's 13F-HR says on its cover page that it is an amendment"
      (before :: report ~cover:"Y" a period "2025-07-10" (held a 2000) :: (b @ c))
      full
      without_a
      "1-managers"
  ; example
      "original_form"
      "and_cover_report"
      "A's 13F-HR has a notice's cover page and holdings all the same"
      (before
       :: report ~cover_report:"13F NOTICE" a period "2025-07-10" (held a 2000)
       :: (b @ c))
      full
      without_a
      "1-managers"
  ; example
      "original_form"
      "cover_flag"
      "A's only summer report is a 13F-HR/A whose cover page does not call it an \
       amendment"
      (before :: report ~form:"13F-HR/A" a period "2025-07-10" (held a 2000) :: (b @ c))
      without_a
      full
      "1-managers"
  ; example
      "early_filing"
      "carried"
      "A's summer report is dated ten days before the quarter ends"
      (before :: report a period "2025-06-20" (held a 2000) :: (b @ c))
      without_a
      full
      "5-votes"
  ; example
      "early_filing"
      "reselected"
      "A's first summer report is dated before the quarter ends and a second one after"
      (before
       :: report a period "2025-06-20" (held a 2000)
       :: after (held a 2000)
       :: (b @ c))
      without_a
      full
      "1-managers"
  ; example
      "original_pick"
      "latest"
      "A files two originals for the quarter and only the first shows the purchase"
      (before
       :: after (held a 2000)
       :: report a period "2025-07-20" (held a 1000)
       :: (b @ c))
      full
      without_a
      "1-managers"
  ; example
      "prior_order"
      "day_then_accession"
      "A files the spring report late, on the day of the summer one and just before it"
      (report ~accession:900 a prior "2025-07-10" (held a 1000)
       :: report ~accession:901 a period "2025-07-10" (held a 2000)
       :: (b @ c))
      without_a
      full
      "1-managers"
  ; example
      "prior_order"
      "any"
      "A files the spring report after the summer one"
      (buyer ~filed_prior:"2025-07-20" a "2025-07-10" @ b @ c)
      without_a
      full
      "1-managers"
  ; example
      "words"
      "fold_case"
      "A's row for X says `sh`, so exactly read it is no holding and X looks sold"
      (before :: after (row ~share_type:"sh" x 2000 :: filler a 20) :: (b @ c))
      nothing
      full
      "1-managers"
  ; example
      "other_manager"
      "zero_is_blank"
      "A writes 0 in the other-manager field of X"
      (before :: after (row ~other:"0" x 2000 :: filler a 20) :: (b @ c))
      nothing
      full
      "1-managers"
  ; example
      "cusip"
      "upper"
      "A writes the CUSIP of X in lower case in one quarter"
      (before :: after (row (String.lowercase_ascii x) 2000 :: filler a 20) :: (b @ c))
      nothing
      full
      "2-holdings"
  ; (let zero = "012345678" in
     let rename r =
       { r with
         rows =
           List.map (fun h -> if h.cusip = x then { h with cusip = zero } else h) r.rows
       }
     in
     example
       "cusip"
       "upper_pad9"
       "A drops the leading zero of a CUSIP in one quarter"
       (List.map rename (before :: after (row "12345678" 2000 :: filler a 20) :: (b @ c)))
       nothing
       full
       "2-holdings")
  ; example
      "cusip"
      "well_formed"
      "A writes a tenth character after the CUSIP of X in both quarters, as B and C do"
      (let long (r : report) =
         { r with
           rows =
             List.map
               (fun h -> if h.cusip = x then { h with cusip = x ^ "0" } else h)
               r.rows
         }
       in
       List.map long (buyer a "2025-07-10" @ b @ c))
      full
      nothing
      "1-managers"
  ; example
      ~convention:"com"
      "title"
      "fold_case"
      "A titles X `Common Stock`"
      (report a prior "2025-05-12" (row ~title:"Common Stock" x 1000 :: filler a 20)
       :: after (row ~title:"Common Stock" x 2000 :: filler a 20)
       :: (b @ c))
      without_a
      full
      "1-managers"
  ; (let rows n = (row x n :: filler a 16) @ filler ~title:"ORD" ~from:100 a 9 in
     example
       ~convention:"com"
       "title_step"
       "votes"
       "A holds 17 COM rows and 9 others, so it has 20 rows only before the title filter"
       (report a prior "2025-05-12" (rows 1000) :: after (rows 2000) :: (b @ c))
       without_a
       full
       "1-managers")
  ; (let rows n = (row x n :: filler a 18) @ filler ~shares:0 ~from:18 a 1 in
     example
       "zero_rows"
       "counted"
       "A holds 19 securities and lists a twentieth with no shares"
       (report a prior "2025-05-12" (rows 1000) :: after (rows 2000) :: (b @ c))
       without_a
       full
       "1-managers")
  ; example
      "count_unit"
      "cusips"
      "A splits holdings over rows: 21 rows, 16 CUSIPs"
      (report
         a
         prior
         "2025-05-12"
         ((row x 1000 :: filler ~shares:2000 a 5) @ filler ~from:5 a 10)
       :: after (row x 2000 :: (filler a 15 @ filler a 5))
       :: (b @ c))
      full
      without_a
      "1-managers"
  ; example
      "repeated_rows"
      "once"
      "A reports X in two identical rows"
      (before :: after (row x 1000 :: row x 1000 :: filler a 20) :: (b @ c))
      full
      without_a
      "1-managers"
  ; example
      "presence"
      "any_row"
      "A held X before, but under shared discretion"
      (report a prior "2025-05-12" (row ~discretion:"DFND" x 1000 :: filler a 20)
       :: after (held a 2000)
       :: (b @ c))
      full
      without_a
      "3-positions"
  ; (let mixed n = (row x n :: filler a 10) @ filler ~shares:1500 ~from:10 a 9 in
     example
       "median"
       "lower"
       "A's two middle ratios are 1.0 and 1.2, and X grows by 1.2"
       (report a prior "2025-05-12" (row x 1000 :: filler a 19)
        :: after (mixed 1200)
        :: (b @ c))
       without_a
       full
       "4-medians")
  ; (let mixed n = (row x n :: filler a 10) @ filler ~shares:1500 ~from:10 a 9 in
     example
       "median"
       "upper"
       "A's two middle ratios are 1.0 and 1.3, and X grows by 1.3"
       (report a prior "2025-05-12" (row x 1000 :: filler a 19)
        :: after (mixed 1300)
        :: (b @ c))
       full
       without_a
       "4-medians")
  ; on_cut
      "float_product"
      ~prior_shares:3
      ~filler_now:50
      ~x_now:45
      "X is exactly 0.9 times A's median; 45/3 falls below 0.9 *. (50/3) in doubles"
  ; on_cut
      "float_quotient"
      ~prior_shares:3
      ~filler_now:10
      ~x_now:9
      "X is exactly 0.9 times A's median; (9/3) /. (10/3) falls below 0.9 in doubles"
  ; on_cut
      "float_shares"
      ~prior_shares:7
      ~filler_now:250
      ~x_now:225
      "X is exactly 0.9 times A's median; 225 falls below 0.9 *. (250/7) *. 7 in doubles"
  ; example
      "cuts"
      "inclusive"
      "A raises X by exactly a tenth"
      (before :: after (held a 1100) :: (b @ c))
      without_a
      full
      "5-votes"
  ; example
      "day_one"
      "second_day_after"
      "X crosses on August 12, the 43rd day after the quarter end"
      (buyer a "2025-07-10" @ buyer "102" "2025-08-12" @ buyer "103" "2025-08-14")
      nothing
      full
      "7-crossings"
  ; example
      "crossing"
      "within_day"
      "On the 11th one manager buys X and then another sells it"
      (buyer a "2025-07-10"
       @ b
       @ [ report "999" prior "2025-05-12" (held "999" 2000)
         ; report "999" period "2025-07-11" (held "999" 1000)
         ]
       @ c)
      without_a
      full
      "7-crossings"
  ; example
      "outcome"
      "with_crossing_day"
      "Nobody files after X crosses"
      (buyer a "2025-07-10" @ b)
      without_a
      full
      "8-outcomes"
  ; example
      "outcome"
      "to_day_42"
      "X crosses on day 42 and C files on day 45"
      (buyer a "2025-07-10" @ buyer "102" "2025-08-11" @ buyer "103" "2025-08-14")
      full
      without_a
      "8-outcomes"
  ]
;;

let name e =
  match e.change with
  | None -> "base"
  | Some (k, v) -> k ^ "-" ^ v
;;

let submissions_header =
  [ "ACCESSION_NUMBER"
  ; "FILING_DATE"
  ; "SUBMISSIONTYPE"
  ; "CIK"
  ; "PERIODOFREPORT"
  ; "ISAMENDMENT"
  ; "REPORTTYPE"
  ]
;;

let holdings_header =
  [ "ACCESSION_NUMBER"
  ; "TITLEOFCLASS"
  ; "CUSIP"
  ; "SSHPRNAMT"
  ; "SSHPRNAMTTYPE"
  ; "PUTCALL"
  ; "INVESTMENTDISCRETION"
  ; "OTHERMANAGER"
  ]
;;

let write dir world =
  let world = List.sort (fun a b -> compare a.accession b.accession) world in
  let table name header rows =
    Out_channel.with_open_bin (Filename.concat dir name) (fun oc ->
      List.iter (fun l -> output_string oc (String.concat "\t" l ^ "\n")) (header :: rows))
  in
  table
    "submissions.tsv"
    submissions_header
    (List.map
       (fun r ->
          [ r.accession; r.filed; r.form; r.cik; r.period; r.cover; r.cover_report ])
       world);
  table
    "holdings.tsv"
    holdings_header
    (List.concat_map
       (fun r ->
          List.map
            (fun h ->
               [ r.accession
               ; h.title
               ; h.cusip
               ; h.shares
               ; h.share_type
               ; h.option
               ; h.discretion
               ; h.other
               ])
            r.rows)
       world)
;;
