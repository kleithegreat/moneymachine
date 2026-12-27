(* See nport_world.mli. *)

let poison = "987654321.123"

type report =
  { accession : string
  ; form : string
  ; filed : string
  ; report_date : string
  ; series : string
  ; cik : string
  ; final : bool
  ; holdings : row list
  }

and row =
  { cusip : string
  ; isin : string
  ; balance : string
  ; unit_ : string
  ; category : string
  ; payoff : string
  }

let stock cusip balance =
  { cusip; isin = ""; balance; unit_ = "NS"; category = "EC"; payoff = "Long" }
;;

let write ?(first_id = 1) ~dir reports =
  Sys.mkdir dir 0o755;
  let member name header =
    let oc = open_out_bin (Filename.concat dir name) in
    output_string oc (String.concat "\t" header ^ "\n");
    oc
  in
  let sub =
    member
      "SUBMISSION.tsv"
      [ "ACCESSION_NUMBER"
      ; "FILING_DATE"
      ; "FILE_NUM"
      ; "SUB_TYPE"
      ; "REPORT_ENDING_PERIOD"
      ; "REPORT_DATE"
      ; "IS_LAST_FILING"
      ]
  and reg = member "REGISTRANT.tsv" [ "ACCESSION_NUMBER"; "CIK"; "REGISTRANT_NAME" ]
  and fund =
    member
      "FUND_REPORTED_INFO.tsv"
      [ "ACCESSION_NUMBER"
      ; "SERIES_NAME"
      ; "SERIES_ID"
      ; "TOTAL_ASSETS"
      ; "NET_ASSETS"
      ; "SALES_FLOW_MON1"
      ]
  and hold =
    member
      "FUND_REPORTED_HOLDING.tsv"
      [ "ACCESSION_NUMBER"
      ; "HOLDING_ID"
      ; "ISSUER_NAME"
      ; "ISSUER_CUSIP"
      ; "BALANCE"
      ; "UNIT"
      ; "CURRENCY_VALUE"
      ; "PERCENTAGE"
      ; "PAYOFF_PROFILE"
      ; "ASSET_CAT"
      ; "DERIVATIVE_CAT"
      ]
  and ids =
    member
      "IDENTIFIERS.tsv"
      [ "HOLDING_ID"; "IDENTIFIERS_ID"; "IDENTIFIER_ISIN"; "IDENTIFIER_TICKER" ]
  and returns =
    member "MONTHLY_TOTAL_RETURN.tsv" [ "ACCESSION_NUMBER"; "MONTHLY_TOTAL_RETURN1" ]
  in
  let line oc l = output_string oc (String.concat "\t" l ^ "\n") in
  let id = ref (first_id - 1) in
  Seq.iter
    (fun r ->
       (* The fiscal year end differs from the report date on purpose: reading it as the report date is an error. *)
       line
         sub
         [ r.accession
         ; r.filed
         ; "811-0"
         ; r.form
         ; "2099-12-31"
         ; r.report_date
         ; (if r.final then "Y" else "N")
         ];
       line reg [ r.accession; r.cik; "Synthetic Trust " ^ r.cik ];
       line fund [ r.accession; "Fund " ^ r.series; r.series; poison; poison; poison ];
       line returns [ r.accession; poison ];
       List.iter
         (fun h ->
            incr id;
            let i = string_of_int !id in
            line
              hold
              [ r.accession
              ; i
              ; "Synthetic Co"
              ; h.cusip
              ; h.balance
              ; h.unit_
              ; poison
              ; poison
              ; h.payoff
              ; h.category
              ; ""
              ];
            if h.isin <> "" then line ids [ i; "1"; h.isin; "" ])
         r.holdings)
    reports;
  List.iter close_out [ sub; reg; fund; hold; ids; returns ]
;;

let pack ~dir ~zip =
  let z = Zip.open_out zip in
  Array.iter
    (fun f -> Zip.copy_file_to_entry (Filename.concat dir f) z ~level:1 f)
    (let a = Sys.readdir dir in
     Array.sort compare a;
     a);
  Zip.close_out z
;;

let quarter_end n =
  let y = 2019 + ((n + 3) / 4) in
  match n mod 4 with
  | 0 -> Printf.sprintf "%d-12-31" y
  | 1 -> Printf.sprintf "%d-03-31" y
  | 2 -> Printf.sprintf "%d-06-30" y
  | _ -> Printf.sprintf "%d-09-30" y
;;

(* A small mixing function: the archive for quarter n is the same whatever else was generated. *)
let mix a b c =
  let h = a * 0x9E3779B1 lxor (b * 0x85EBCA77) lxor (c * 0xC2B2AE3D) in
  let h = h lxor (h lsr 15) * 0x2545F491 land max_int in
  h lxor (h lsr 13) land max_int
;;

let random_quarter ~n ~funds ~holdings =
  let report_date = quarter_end n in
  let accession k = Printf.sprintf "%010d-%02d-%06d" 1 n k in
  let rows amended f =
    List.init holdings (fun h ->
      let security = mix f h 1 mod 40_000 in
      let row =
        stock
          (Printf.sprintf "%08dX" security)
          (string_of_int (1000 + (mix f h (n + 2 + amended) mod 100_000)))
      in
      if h mod 10 = 9
      then { row with cusip = "N/A"; isin = Printf.sprintf "US%08dX0" security }
      else if h mod 10 = 8
      then { row with category = "DBT"; unit_ = "PA" }
      else row)
  in
  let closes f n = mix f n 7 mod 200 = 0 in
  let rec closed_before f k = k < n && (closes f k || closed_before f (k + 1)) in
  Seq.concat_map
    (fun f ->
       if closed_before f 0
       then Seq.empty
       else (
         let r =
           { accession = accession f
           ; form = "NPORT-P"
           ; filed = Nport_io.add_days report_date 60
           ; report_date
           ; series = Printf.sprintf "S%09d" f
           ; cik = string_of_int (1000 + (f / 20))
           ; final = closes f n
           ; holdings = []
           }
         in
         fun () ->
           Seq.append
             (Seq.return { r with holdings = rows 0 f })
             (if f mod 50 = 0
              then
                Seq.return
                  { r with
                    accession = accession (funds + f)
                  ; form = "NPORT-P/A"
                  ; filed = Nport_io.add_days report_date 70
                  ; holdings = rows 100 f
                  }
              else Seq.empty)
             ()))
    (Seq.init funds Fun.id)
;;
