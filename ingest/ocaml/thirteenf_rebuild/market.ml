type size =
  { managers : int
  ; rows : int
  ; cusips : int
  ; decimals : bool
  }

(* The columns mm13fextract writes, so that other readers of the extract accept the files too. *)
let submissions_header =
  [ "ACCESSION_NUMBER"
  ; "FILING_DATE"
  ; "SUBMISSIONTYPE"
  ; "CIK"
  ; "PERIODOFREPORT"
  ; "REPORTCALENDARORQUARTER"
  ; "ISAMENDMENT"
  ; "AMENDMENTNO"
  ; "AMENDMENTTYPE"
  ; "REPORTTYPE"
  ; "FORM13FFILENUMBER"
  ; "CRDNUMBER"
  ; "ACCEPTANCE_DATETIME"
  ; "RECEIVED_AT"
  ]
;;

let holdings_header =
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
  ]
;;

let write ~seed ~dir size =
  let g = Random.State.make [| seed |] in
  let one_in n = Random.State.int g n = 0 in
  let pick a = a.(Random.State.int g (Array.length a)) in
  let cusip i =
    Printf.sprintf "%09d" ((i * 37) + if i mod 5 = 0 then 100_000_000 else 1)
  in
  let cusip i = if i mod 3 = 0 then "A" ^ String.sub (cusip i) 1 8 else cusip i in
  let titles =
    Array.init size.cusips (fun _ ->
      pick [| "COM"; "COM"; "COM CL A"; "Common Stock"; "ORD SHS"; "UNIT"; "ETF" |])
  in
  let quarters =
    [| Day.of_ymd 2024 12 31; Day.of_ymd 2025 3 31; Day.of_ymd 2025 6 30 |]
  in
  let submissions = ref [] in
  Out_channel.with_open_bin (Filename.concat dir "holdings.tsv") (fun oc ->
    let line oc l = output_string oc (String.concat "\t" l ^ "\n") in
    line oc holdings_header;
    let file cik accession ~filed ~period ~form ~cover book =
      submissions
      := [ accession
         ; Day.to_string filed
         ; form
         ; cik
         ; Day.to_string period
         ; Day.to_string period
         ; cover
         ; (if cover = "Y" then "1" else "")
         ; (if cover = "Y" then "RESTATEMENT" else "")
         ; "13F HOLDINGS REPORT"
         ; "028-" ^ cik
         ; ""
         ; ""
         ; ""
         ]
         :: !submissions;
      let sk = ref 0 in
      let shared = one_in 5 in
      Array.iter
        (fun (security, shares) ->
           if shares > 0 || one_in 2
           then (
             let row shares =
               incr sk;
               let code = cusip security in
               let code = if one_in 2000 then String.lowercase_ascii code else code in
               line
                 oc
                 [ accession
                 ; string_of_int !sk
                 ; "ISSUER " ^ string_of_int security
                 ; titles.(security)
                 ; code
                 ; (string_of_int shares
                    ^
                    if size.decimals && one_in 20
                    then pick [| ".34567"; ".5"; ".000"; ".00000000000000000001" |]
                    else "")
                 ; (if one_in 200 then "PRN" else "SH")
                 ; (if one_in 100 then pick [| "Put"; "Call" |] else "")
                 ; (if shared && one_in 2 then "DFND" else "SOLE")
                 ; (if shared && one_in 3 then "1" else if one_in 5000 then "0" else "")
                 ]
             in
             if shares > 1 && one_in 50
             then (
               row (shares / 2);
               row (shares - (shares / 2)))
             else row shares))
        book
    in
    for m = 1 to size.managers do
      let cik = Printf.sprintf "%010d" m in
      let serial = ref 0 in
      let accession () =
        incr serial;
        Printf.sprintf "%s-25-%06d" cik !serial
      in
      (* a few very large books, most of them small *)
      let u = Random.State.float g 1. in
      let n =
        max
          5
          (int_of_float (float_of_int size.rows *. (0.15 +. (4. *. (u ** 6.))) *. 1.4))
      in
      let n = min n (size.cusips / 2) in
      let held = Hashtbl.create n in
      let popular () =
        let v = Random.State.float g 1. in
        int_of_float (v *. v *. float_of_int (size.cusips - 1))
      in
      while Hashtbl.length held < n do
        Hashtbl.replace held (popular ()) (100 * (1 + Random.State.int g 500))
      done;
      let book () =
        let a = Array.of_seq (Hashtbl.to_seq held) in
        Array.sort compare a;
        a
      in
      let scale = if one_in 3 then 80 + Random.State.int g 60 else 100 in
      Array.iteri
        (fun q period ->
           if q > 0
           then (
             Array.iter
               (fun (s, shares) ->
                  let next =
                    match Random.State.int g 20 with
                    | 0 -> 0
                    | 1 | 2 -> shares * (60 + Random.State.int g 80) / 100
                    | 3 -> shares * 11 / 10
                    | 4 -> shares * 9 / 10
                    | _ -> shares * scale / 100
                  in
                  if next = 0 && one_in 2
                  then Hashtbl.remove held s
                  else Hashtbl.replace held s next)
               (book ());
             for _ = 1 to n / 20 do
               let s = popular () in
               if not (Hashtbl.mem held s)
               then Hashtbl.replace held s (100 * (1 + Random.State.int g 500))
             done);
           if not (one_in 40)
           then (
             let filed =
               period
               +
               if one_in 300
               then -Random.State.int g 20
               else if one_in 60
               then 46 + Random.State.int g 15
               else min 45 (5 + Random.State.int g 60)
             in
             (* a wrong quarter on the form now and then *)
             let labelled = if one_in 400 && q < 2 then quarters.(q + 1) else period in
             let form = if one_in 100 then "13F-HR/A" else "13F-HR" in
             let cover = if form = "13F-HR/A" && not (one_in 4) then "Y" else "N" in
             file cik (accession ()) ~filed ~period:labelled ~form ~cover (book ());
             if one_in 30
             then
               file
                 cik
                 (accession ())
                 ~filed:(filed + Random.State.int g 10)
                 ~period
                 ~form:(if one_in 2 then "13F-HR" else "13F-HR/A")
                 ~cover:"Y"
                 (book ())))
        quarters
    done);
  Out_channel.with_open_bin (Filename.concat dir "other_managers.tsv") (fun oc ->
    output_string
      oc
      "SOURCE_TABLE\tACCESSION_NUMBER\tSEQUENCENUMBER\tCIK\tFORM13FFILENUMBER\tCRDNUMBER\tNAME\n");
  Out_channel.with_open_bin (Filename.concat dir "submissions.tsv") (fun oc ->
    List.iter
      (fun l -> output_string oc (String.concat "\t" l ^ "\n"))
      (submissions_header :: List.rev !submissions))
;;
