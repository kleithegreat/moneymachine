(* The December 26 desktop review of the ownership bound (audit/context/2026-12-26-wave27-desktop.md, "#56"). *)

open Support
module S = Shared_ownership
module V = Ownership_view
module W = Nport_world

let ( // ) = Filename.concat
let clock s = Nport_io.known_at ~name:"test" ~line:0 s
let name i = Printf.sprintf "%08dX" (i + 1)

let table path header rows =
  write_file
    path
    (String.concat "" (List.map (fun r -> String.concat "\t" r ^ "\n") (header :: rows)))
;;

(* One thematic fund, 100 issuers of a million shares, and its March 31 report filed once or twice. *)
let view ?(damage = fun (_ : string) -> ()) ?(finals = []) ?receipts versions =
  let root = tmp_dir () in
  W.write
    ~dir:(root // "a")
    (List.to_seq
       (List.mapi
          (fun i (filed, shares) ->
             { W.accession = Printf.sprintf "0000000009-24-%06d" (i + 1)
             ; form = "NPORT-P"
             ; filed
             ; report_date = "2024-03-31"
             ; series = "S000000001"
             ; cik = "9"
             ; final = List.mem i finals
             ; holdings = List.init 100 (fun n -> W.stock (name n) shares)
             })
          versions));
  damage (root // "a");
  let receipts =
    Option.map
      (fun rows ->
         let p = root // "receipts.tsv" in
         table p [ "ACCESSION_NUMBER"; "ACCEPTED_AT"; "PUBLIC_AT" ] rows;
         p)
      receipts
  in
  ignore (Nport_ingest.run ?receipts ~ledger:(root // "l") (root // "a"));
  let refs = root // "refs" in
  Sys.mkdir refs 0o755;
  table
    (refs // "funds.tsv")
    [ "series"; "family"; "kind"; "known_at"; "source" ]
    [ [ "S000000001"; "A"; "thematic"; "2024-01-02"; "t" ] ];
  table
    (refs // "securities.tsv")
    [ "security"; "issuer"; "sector"; "known_at"; "source" ]
    (List.init 100 (fun n -> [ name n; "i" ^ string_of_int n; "tech"; "2024-01-02"; "t" ]));
  table
    (refs // "shares_out.tsv")
    [ "security"; "as_of"; "shares"; "known_at"; "source" ]
    (List.init 100 (fun n -> [ name n; "2024-02-01"; "1000000"; "2024-02-10"; "t" ]));
  V.build
    (Nport_ledger.open_dir (root // "l"))
    (V.load_refs refs)
    ~at:(clock "2024-06-14")
;;

let check label versions gate least most =
  let v = view versions in
  let n = S.issuers_above v.section 0.08 in
  expect
    (Printf.sprintf "%s: %d to %d issuers" label n.least n.most)
    (V.gate v = gate && n.least = least && n.most = most)
;;

let () =
  let a = "2024-05-20"
  and b = "2024-05-29" in
  check "small then large original" [ a, "50000"; b, "100000" ] Open 0 100;
  check "large then small original" [ a, "100000"; b, "50000" ] Open 0 100;
  check "the large one alone" [ b, "100000" ] Clears 100 100;
  check "the small one alone" [ a, "50000" ] Fails 0 0;
  (* The last report in one reading only: the other still holds everything. *)
  let v = view ~finals:[ 0 ] [ a, "100000"; b, "100000" ] in
  expect
    "a fund closed in one of two readings is not closed"
    (V.gate v = Open && v.tally.closed = 0);
  let v = view ~finals:[ 0; 1 ] [ a, "100000"; b, "50000" ] in
  expect "one closed in both is" (V.gate v = Fails && v.tally.closed = 1);
  let v =
    view
      ~receipts:[ [ "0000000009-24-000001"; "2024-06-03T15:00:00Z"; "" ] ]
      [ a, "100000" ]
  in
  expect
    "a report with contradictory clocks only raises the upper end"
    (V.gate v = Open && v.tally.doubtful = 1);
  (* A filing that ingest could not place at all may hold the missing shares. *)
  let v =
    view
      [ a, "50000" ]
      ~damage:(fun d ->
        let p = d // "SUBMISSION.tsv" in
        let body = In_channel.with_open_bin p In_channel.input_all in
        write_file
          p
          (body
           ^ "0000000009-24-000002\t2024-05-29\t811-0\tNPORT-P\t2099-12-31\tjunk\tN\n"))
  in
  expect "a public filing with an unreadable date keeps the gate open" (V.gate v = Open);
  finish ()
;;
