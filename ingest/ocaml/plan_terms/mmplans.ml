(* mmplans: share sources of dividend reinvestment plans, offline (wiki/systems/dividend-plans.md).

   Exit 0 when written, 1 when a decision rule says stop, 2 when refused. A refusal writes nothing. *)

open Plan_terms
module E = Plan_events

let read p = In_channel.with_open_bin p In_channel.input_all

let write p s =
  if Sys.file_exists p then Plan_tsv.refuse "%s exists; name a new file" p;
  Out_channel.with_open_bin p (fun oc -> output_string oc s)
;;

let usage =
  "mmplans extract  --manifest M --dir D --out FIELDS\n\
   mmplans verify   --manifest M --dir D --fields FIELDS\n\
   mmplans resolve  --manifest M --fields FIELDS --dividends V --out ANSWERS\n\
   mmplans events   --manifest M --fields FIELDS --dividends V --economics E --out EVENTS\n\
  \                 [--participation LOW,HIGH] [--turnover LOW,HIGH] [--real]\n\
   mmplans score    --manifest M --labels LABELS --fields FIELDS\n\
   mmplans grade    --expected X --answers ANSWERS\n\
   mmplans sample   --frame F --seed S --quota STRATUM=N,... --out SAMPLE\n\
   mmplans sheet    --sample SAMPLE --reader NAME --out SHEET\n\
   mmplans agree    --a LABELS --b LABELS --sample SAMPLE\n\
   mmplans verdict  --labels LABELS --sample SAMPLE --purchases P --funds STRATUM,..."
;;

let table = Hashtbl.create 16

let need k =
  match Hashtbl.find_opt table k with
  | Some v -> v
  | None -> Plan_tsv.refuse "missing --%s\n%s" k usage
;;

let opt k d = Option.value (Hashtbl.find_opt table k) ~default:d

let band k d =
  match String.split_on_char ',' (opt k d) |> List.map float_of_string_opt with
  | [ Some low; Some high ] when low > 0. && low <= high && high <= 1. -> { E.low; high }
  | _ -> Plan_tsv.refuse "--%s takes LOW,HIGH as fractions" k
;;

let pct a b =
  if b = 0 then "-" else Printf.sprintf "%.0f%%" (100. *. float_of_int a /. float_of_int b)
;;

let score () =
  let entries = E.manifest (read (need "manifest")) in
  let docs = List.map (fun (e : E.entry) -> e.doc_id) entries in
  let labels = E.labels (read (need "labels"))
  and got = E.values (read (need "fields")) in
  let table, misses = Plan_score.run ~docs ~labels ~got in
  Printf.printf
    "%d documents\n\n%-18s %6s %6s %9s %7s %6s\n"
    (List.length docs)
    "field"
    "right"
    "wrong"
    "invented"
    "missed"
    "quiet";
  List.iter
    (fun (f, (t : Plan_score.tally)) ->
       Printf.printf
         "%-18s %6d %6d %9d %7d %6d\n"
         f
         t.right
         t.wrong
         t.invented
         t.missed
         t.quiet)
    table;
  Printf.printf "\nDifferences (a quiet one is two kinds of abstention)\n";
  List.iter
    (fun (m : Plan_score.miss) ->
       Printf.printf
         "%-8s %-10s %-18s label %-16s got %s\n"
         m.kind
         m.doc_id
         m.field
         m.label
         m.got)
    misses
;;

let grade () =
  let rows what header p = Plan_tsv.parse ~what ~header ~key:[ 0 ] (read p) in
  let x =
    rows
      "expected"
      [ "event_id"; "answer"; "governing_doc"; "hindsight_answer"; "why" ]
      (need "expected")
  and a = rows "answers" E.answers_header (need "answers") in
  let find id =
    match List.find_opt (fun c -> c.(0) = id) a with
    | Some c -> c
    | None -> Plan_tsv.refuse "answers: an expected event is missing"
  in
  let grade name pick pick' =
    let t =
      List.fold_left
        (fun (r, w, i, m, q) c ->
           match pick c, pick' (find c.(0)) with
           | "abstain", "abstain" -> r, w, i, m, q + 1
           | "abstain", _ -> r, w, i + 1, m, q
           | _, "abstain" -> r, w, i, m + 1, q
           | l, g when l = g -> r + 1, w, i, m, q
           | _ -> r, w + 1, i, m, q)
        (0, 0, 0, 0, 0)
        x
    in
    let r, w, i, m, q = t in
    Printf.printf
      "%-12s right %d  wrong %d  invented %d  missed %d  both abstain %d  of %d\n"
      name
      r
      w
      i
      m
      q
      (List.length x)
  in
  grade "at decision" (fun c -> c.(1)) (fun c -> c.(1));
  grade "hindsight" (fun c -> c.(3)) (fun c -> c.(5));
  List.iter
    (fun c ->
       let g = find c.(0) in
       if c.(1) <> g.(1) || c.(3) <> g.(5)
       then
         Printf.printf
           "%-10s expected %s/%s (%s), got %s/%s %s from %s: %s\n"
           c.(0)
           c.(1)
           c.(3)
           c.(2)
           g.(1)
           g.(5)
           g.(2)
           g.(3)
           c.(4))
    x
;;

let sample_header = [ "stratum"; "rank"; "use"; "issuer_key"; "doc_id" ]

let sample () =
  let frame =
    Plan_tsv.parse
      ~what:"frame"
      ~header:[ "issuer_key"; "stratum"; "doc_id"; "form"; "accepted_at" ]
      ~key:[ 2 ]
      (read (need "frame"))
  in
  let quota =
    List.map
      (fun s ->
         match String.split_on_char '=' s with
         | [ k; n ] when int_of_string_opt n <> None -> k, int_of_string n
         | _ -> Plan_tsv.refuse "--quota takes STRATUM=N,...")
      (String.split_on_char ',' (need "quota"))
  in
  let candidates =
    List.mapi
      (fun i c ->
         ignore (Plan_tsv.instant ~what:(Printf.sprintf "frame line %d" (i + 2)) c.(4));
         if not (List.mem_assoc c.(1) quota)
         then Plan_tsv.refuse "frame line %d: stratum without a quota" (i + 2);
         { Plan_audit.issuer = c.(0); stratum = c.(1); doc_id = c.(2) })
      frame
  in
  let l = Plan_audit.sample ~seed:(need "seed") ~quota candidates in
  write
    (need "out")
    (String.concat
       ""
       (Plan_tsv.row sample_header
        :: List.map
             (fun (p : Plan_audit.pick) ->
                Plan_tsv.row
                  [ p.doc.stratum
                  ; string_of_int p.rank
                  ; (if p.reserve then "reserve" else "read")
                  ; p.doc.issuer
                  ; p.doc.doc_id
                  ])
             l));
  List.iter
    (fun (s, n) ->
       let have =
         List.length
           (List.filter
              (fun (p : Plan_audit.pick) -> p.doc.stratum = s && not p.reserve)
              l)
       in
       Printf.printf "%s: %d of %d\n" s have n)
    quota
;;

let drawn () =
  Plan_tsv.parse ~what:"sample" ~header:sample_header ~key:[ 4 ] (read (need "sample"))
;;

let sheet () =
  let reader = need "reader" in
  let docs = List.filter (fun c -> c.(2) = "read") (drawn ()) in
  (* Each reader gets an order of their own, so tiredness doesn't fall on the same documents. *)
  let key c = Digestif.SHA256.(to_hex (digest_string (reader ^ "\x00" ^ c.(4)))) in
  let docs = List.sort (fun a b -> compare (key a) (key b)) docs in
  write
    (need "out")
    (String.concat
       ""
       (Plan_tsv.row E.label_header
        :: List.concat_map
             (fun c ->
                List.map
                  (fun f -> Plan_tsv.row [ c.(4); f; "TODO"; "?" ])
                  [ "doc_class"; "source" ])
             docs))
;;

let value h doc f =
  match Hashtbl.find_opt h (doc, f) with
  | Some v -> v
  | None ->
    (match Plan_extract.default f with
     | Some v -> v
     | None -> "?")
;;

let refuse_unread h docs =
  List.iter
    (fun d ->
       let v = value h d "doc_class" in
       if
         v = "?"
         || v = "TODO"
         || (v <> "other" && List.mem (value h d "source") [ "?"; "TODO" ])
       then Plan_tsv.refuse "%s has no doc_class or source label" d)
    docs
;;

(* Provisional: see the protocol. *)
let min_kappa = 0.70
let min_agreement = 0.85

let agree () =
  let docs =
    List.filter (fun c -> c.(2) = "read") (drawn ()) |> List.map (fun c -> c.(4))
  in
  let a = E.labels (read (need "a"))
  and b = E.labels (read (need "b")) in
  refuse_unread a docs;
  refuse_unread b docs;
  let ok = ref true in
  Printf.printf
    "%d documents read twice\n%-18s %6s %6s\n"
    (List.length docs)
    "field"
    "same"
    "kappa";
  List.iter
    (fun f ->
       let pairs = List.map (fun d -> value a d f, value b d f) docs in
       if pairs <> []
       then (
         let po, k = Plan_audit.agreement pairs in
         Printf.printf
           "%-18s %5.0f%% %6s\n"
           f
           (100. *. po)
           (match k with
            | None -> "-"
            | Some k -> Printf.sprintf "%.2f" k);
         if f = "source"
         then
           ok
           := po >= min_agreement
              &&
              match k with
              | None -> true
              | Some k -> k >= min_kappa))
    Plan_extract.names;
  Printf.printf "\nFor a third reading\n";
  List.iter
    (fun d ->
       List.iter
         (fun f ->
            let x = value a d f
            and y = value b d f in
            if x <> y then Printf.printf "%s\t%s\t%s\t%s\n" d f x y)
         Plan_extract.names)
    docs;
  if not !ok
  then (
    Printf.printf
      "\n\
       READING FAILED: under %.0f%% or kappa %.2f on source (provisional). No verdict on \
       the idea.\n"
      (100. *. min_agreement)
      min_kappa;
    exit 1)
;;

(* Provisional cut-offs of the Wave 24 memo. *)
let general_cut = 0.5
let switching_cut = 1. /. 3.
let size_cut = 0.32

let verdict () =
  let rows = List.filter (fun c -> c.(2) = "read") (drawn ()) in
  let h = E.labels (read (need "labels")) in
  refuse_unread h (List.map (fun c -> c.(4)) rows);
  let turnover = band "turnover" "0.003,0.01" in
  let plans =
    List.filter
      (fun c -> List.mem (value h c.(4) "doc_class") [ "plan"; "amendment" ])
      rows
  in
  let n = List.length plans in
  let count p l = List.length (List.filter p l) in
  let src c = value h c.(4) "source" in
  let settled = count (fun c -> List.mem (src c) [ "market"; "issue"; "switch" ]) plans in
  let now =
    count (fun c -> List.mem (src c) [ "market_for_now"; "issue_for_now" ]) plans
  in
  let show k n =
    let lo, hi = Plan_audit.interval ~k ~n ~alpha:0.1 in
    Printf.sprintf
      "%d of %d (%s, 90%% interval %.0f%% to %.0f%%)"
      k
      n
      (pct k n)
      (100. *. lo)
      (100. *. hi)
  in
  Printf.printf "%d documents, %d state plan terms\n" (List.length rows) n;
  if n = 0 then Plan_tsv.refuse "no plan documents, so no verdict";
  Printf.printf "Source settled for later dividends: %s\n" (show settled n);
  Printf.printf "Source settled only when written:   %s\n" (show now n);
  Printf.printf
    "Dated:                              %s\n"
    (show
       (count
          (fun c -> Plan_date.of_string (value h c.(4) "effective_date") <> None)
          plans)
       n);
  let word = function
    | Plan_audit.Kill -> "KILL"
    | Pass -> "PASS"
    | Unsettled -> "NOT SETTLED"
  in
  let general =
    Plan_audit.call ~favourable:(settled + now) ~unfavourable:settled ~n ~cut:general_cut
  in
  Printf.printf
    "General version (cut %.0f%%, provisional): %s\n\n"
    (100. *. general_cut)
    (word general);
  let funds = String.split_on_char ',' (need "funds") in
  let mine = List.filter (fun c -> List.mem c.(0) funds) plans in
  let purchases = Hashtbl.create 64 in
  List.iteri
    (fun i c ->
       let what = Printf.sprintf "purchases line %d" (i + 2) in
       let f j =
         match float_of_string_opt c.(j) with
         | Some x when Float.is_finite x && x > 0. -> x
         | _ -> Plan_tsv.refuse "%s: not a positive number" what
       in
       ignore (Plan_tsv.date ~what c.(1));
       if c.(2) <> "0" then Hashtbl.replace purchases c.(0) (f 2 /. f 3 /. f 4))
    (Plan_tsv.parse
       ~what:"purchases"
       ~header:
         [ "doc_id"
         ; "period_end"
         ; "shares_bought"
         ; "dividends"
         ; "shares_outstanding"
         ; "quote"
         ]
       ~key:[ 0 ]
       (read (need "purchases")));
  let reaches t c =
    match Hashtbl.find_opt purchases c.(4) with
    | None -> false
    | Some fraction -> fraction /. t >= size_cut
  in
  let m = List.length mine in
  let easy = count (reaches turnover.low) mine
  and hard = count (reaches turnover.high) mine in
  let switching =
    Plan_audit.call ~favourable:easy ~unfavourable:hard ~n:m ~cut:switching_cut
  in
  if m > 0
  then (
    Printf.printf
      "Funds and BDCs with terms: %d, purchases disclosed for %d\n"
      m
      (count (fun c -> Hashtbl.mem purchases c.(4)) mine);
    Printf.printf
      "Worth %.0f%% of a day at %.1f%% turnover: %s\n"
      (100. *. size_cut)
      (100. *. turnover.low)
      (show easy m);
    Printf.printf
      "Worth %.0f%% of a day at %.1f%% turnover: %s\n"
      (100. *. size_cut)
      (100. *. turnover.high)
      (show hard m));
  Printf.printf "Switching version (cut 1 in 3, provisional): %s\n" (word switching);
  if general = Kill || switching = Kill then exit 1
;;

let () =
  let args = Array.to_list Sys.argv |> List.tl in
  let command, rest =
    match args with
    | c :: r -> c, r
    | [] ->
      print_endline usage;
      exit 2
  in
  try
    let rec parse = function
      | [] -> ()
      | "--real" :: r ->
        Hashtbl.replace table "real" "";
        parse r
      | k :: v :: r when String.length k > 2 && String.sub k 0 2 = "--" ->
        Hashtbl.replace table (String.sub k 2 (String.length k - 2)) v;
        parse r
      | _ -> Plan_tsv.refuse "%s" usage
    in
    parse rest;
    let entries () = E.manifest (read (need "manifest")) in
    match command with
    | "extract" ->
      let entries = entries () in
      write (need "out") (E.extract ~dir:(need "dir") entries);
      Printf.printf "%d documents\n" (List.length entries)
    | "verify" ->
      let n = E.verify ~dir:(need "dir") (entries ()) (read (need "fields")) in
      Printf.printf "%d clauses found in their files\n" n
    | "resolve" ->
      let docs = E.docs (entries ()) (read (need "fields")) in
      let v = E.dividends (read (need "dividends")) in
      write (need "out") (E.answers docs v);
      let results = List.map (Plan_ledger.at_decision docs) v in
      let count f = List.length (List.filter f results) in
      List.iter
        (fun (name, a) ->
           Printf.printf "%-8s %d\n" name (count (fun r -> r.Plan_ledger.answer = a)))
        [ "market", Plan_ledger.Market; "issue", Issue; "cash", Cash ];
      List.iter
        (fun (r, text) ->
           let n = count (fun x -> x.Plan_ledger.answer = Abstain r) in
           if n > 0 then Printf.printf "abstain  %d  %s\n" n text)
        Plan_ledger.reasons
    | "events" ->
      let docs = E.docs (entries ()) (read (need "fields")) in
      let s =
        E.events
          ~docs
          ~economics:(read (need "economics"))
          ~participation:(band "participation" "0.03,0.12")
          ~turnover:(band "turnover" "0.003,0.01")
          ~synthetic:(not (Hashtbl.mem table "real"))
          (E.dividends (read (need "dividends")))
      in
      write (need "out") s;
      Printf.printf "%d events\n" (List.length (String.split_on_char '\n' s) - 2)
    | "score" -> score ()
    | "grade" -> grade ()
    | "sample" -> sample ()
    | "sheet" -> sheet ()
    | "agree" -> agree ()
    | "verdict" -> verdict ()
    | _ -> Plan_tsv.refuse "%s" usage
  with
  | Plan_tsv.Refused m | Plan_text.Refused m | Sys_error m ->
    prerr_endline ("mmplans: " ^ m);
    exit 2
;;
