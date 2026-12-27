(* genplans: an invented world of closed-end fund plans for mmplans, at any size. Test data only.

   genplans --out DIR [--funds N] [--quarters N] [--pad KB]

   Every fund has a dated plan. A third amend theirs midway, a tenth never date theirs, and some
   leave the source to the board. Dividends are quarterly. Padding stands for the rest of a report. *)

let out = ref ""
let funds = ref 120
let quarters = ref 12
let pad = ref 0

(* A fixed linear congruential generator: the same world on every machine. *)
let state = ref 20261226

let draw n =
  state := ((!state * 1103515245) + 12345) land 0x3fffffff;
  !state / 1024 mod n
;;

let switch =
  "If, on the payment date, the market price per share is equal to or greater than net \
   asset value per share, the Plan Agent will invest the dividend in newly issued \
   shares. If the market price per share is less than net asset value per share, the \
   Plan Agent will invest the dividend in shares purchased in the open market. The Plan \
   Agent will complete its purchases within 30 days after the payment date."
;;

let market =
  "All dividends will be reinvested in shares purchased by the Plan Agent in the open \
   market within 10 business days after the payment date."
;;

let issue = "All dividends will be reinvested in newly issued shares of the Fund."

let choice =
  "Shares for the Plan will be newly issued or purchased in the open market, at the \
   election of the Fund."
;;

let filler =
  "The portfolio is valued each business day at prices supplied by an independent \
   service. Interest is accrued daily and expenses are allocated in proportion to net \
   assets.\n\n"
;;

let () =
  Arg.parse
    [ "--out", Arg.Set_string out, "new directory"
    ; "--funds", Arg.Set_int funds, "number of funds"
    ; "--quarters", Arg.Set_int quarters, "dividends for each fund"
    ; "--pad", Arg.Set_int pad, "kilobytes of unrelated text in each document"
    ]
    (fun _ -> raise (Arg.Bad "no arguments"))
    "genplans --out DIR [--funds N] [--quarters N] [--pad KB]";
  Unix.mkdir !out 0o755;
  Unix.mkdir (Filename.concat !out "docs") 0o755;
  let file name = Out_channel.open_bin (Filename.concat !out name) in
  let manifest = file "manifest.tsv"
  and dividends = file "dividends.tsv"
  and economics = file "economics.tsv" in
  let row oc cells = output_string oc (String.concat "\t" cells ^ "\n") in
  row manifest Plan_terms.Plan_events.manifest_header;
  row dividends Plan_terms.Plan_events.dividends_header;
  row economics Plan_terms.Plan_events.economics_header;
  let padding =
    let n = !pad * 1024 / String.length filler in
    String.concat "" (List.init n (fun _ -> filler))
  in
  let doc id issuer accepted body =
    let name = "docs/" ^ id ^ ".txt" in
    Out_channel.with_open_bin (Filename.concat !out name) (fun oc ->
      output_string oc padding;
      output_string oc body);
    row manifest [ id; issuer; "N-CSR"; accepted; "?"; name ]
  in
  let sectors = [| "muni"; "credit"; "equity"; "real-assets" |] in
  for f = 1 to !funds do
    let issuer = Printf.sprintf "fund%03d" f in
    let sponsor = Printf.sprintf "sponsor%02d" (1 + draw 14) in
    let pick () =
      match draw 10 with
      | 0 -> choice
      | 1 -> issue
      | 2 | 3 -> market
      | _ -> switch
    in
    let head =
      "Dividend Reinvestment Plan\n\nHolders take part unless they elect cash. "
    in
    let undated = draw 10 = 0 in
    let first = pick () in
    let when_ =
      if undated then "" else " These terms are effective as of January 2, 2017."
    in
    doc (issuer ^ "a") issuer "2017-01-20T21:00:00Z" (head ^ first ^ when_ ^ "\n");
    if draw 3 = 0
    then
      doc
        (issuer ^ "b")
        issuer
        "2019-06-03T21:00:00Z"
        ("Amendment No. 1 to the Dividend Reinvestment Plan\n\n\
          The Plan is hereby amended to read as follows. "
         ^ pick ()
         ^ " This amendment is effective for dividends with a payment date on or after \
            July 1, 2019. All other terms of the Plan remain unchanged.\n");
    let rate = 0.012 +. (float_of_int (draw 12) /. 1000.) in
    for q = 0 to !quarters - 1 do
      let y = 2018 + (q / 4)
      and m = (3 * (q mod 4)) + 3 in
      let id = Printf.sprintf "%s-%d-%02d" issuer y m in
      let day d = Printf.sprintf "%04d-%02d-%02d" y m d in
      let pay = 26 + draw 3 in
      let side = [| "below"; "below"; "below"; "above"; "at"; "?" |].(draw 6) in
      row
        dividends
        [ id
        ; issuer
        ; day 1
        ; day 12
        ; day pay
        ; day 1 ^ "T21:15:00Z"
        ; day pay ^ "T19:40:00Z"
        ; side
        ; (if side = "?" then "?" else day (pay - 1) ^ "T23:00:00Z")
        ];
      row
        economics
        [ id
        ; sponsor
        ; sectors.(f mod 4)
        ; Printf.sprintf "%.4f" (rate *. 0.9)
        ; Printf.sprintf "%.4f" (rate *. 1.1)
        ; "36"
        ; "76"
        ; "yes"
        ]
    done
  done;
  List.iter close_out [ manifest; dividends; economics ]
;;
