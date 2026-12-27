(* mm13fclock: acceptance, dissemination and receipt clocks for 13F filings, from files (wiki/systems/thirteenf-clocks.md).
   No network.

   mm13fclock build --submissions S.tsv --out DIR [--headers PATH]... [--api FILE|CIK=FILE]... [--index FILE]...
                    [--log FILE] [--api-zone utc|eastern-marked-z] [--assume POLICY]
                    [--export live-receipts|acceptance-as-if-public]
   mm13fclock questions

   Exit 0 when written, 2 when refused. *)

module R = Thirteenf_clock_run
module S = Thirteenf_clock_sources

let usage =
  "mm13fclock build --submissions S.tsv --out DIR [options] | mm13fclock questions"
;;

let fail m =
  prerr_endline ("mm13fclock: " ^ m);
  exit 2
;;

let () =
  let command = ref ""
  and submissions = ref ""
  and out = ref ""
  and headers = ref []
  and api = ref []
  and index = ref []
  and log = ref None
  and zone = ref S.Undecided
  and policy = ref None
  and export = ref None in
  let many r = Arg.String (fun s -> r := s :: !r) in
  Arg.parse
    [ "--submissions", Arg.Set_string submissions, "submissions.tsv of mm13fextract"
    ; "--out", Arg.Set_string out, "existing directory for the outputs"
    ; "--headers", many headers, "EDGAR header file, or a directory of them"
    ; "--api", many api, "submissions JSON; CIK=FILE for an older page"
    ; "--index", many index, "master.idx"
    ; "--log", Arg.String (fun s -> log := Some s), "our own listing and receipt log"
    ; ( "--api-zone"
      , Arg.Symbol
          ( [ "utc"; "eastern-marked-z" ]
          , fun s -> zone := if s = "utc" then S.Utc else S.Eastern_marked_z )
      , " how to read API times; without it they support no acceptance" )
    ; ( "--assume"
      , Arg.String
          (fun s ->
            match R.policy_of_string s with
            | Ok p -> policy := Some p
            | Error e -> fail e)
      , "release rule: name=NAME,cutoff=HH:MM,release=HH:MM,delay=SECONDS" )
    ; ( "--export"
      , Arg.Symbol
          ( [ "live-receipts"; "acceptance-as-if-public" ]
          , fun s ->
              export
              := Some
                   (if s = "live-receipts"
                    then R.Live_receipts
                    else R.Acceptance_as_if_public) )
      , " also write receipts.tsv for mm13fextract, standing for this clock" )
    ]
    (fun a -> if !command = "" then command := a else raise (Arg.Bad ("unexpected " ^ a)))
    usage;
  match !command with
  | "questions" -> print_string (R.questions ())
  | "build" ->
    if !submissions = "" || !out = "" then fail usage;
    (match
       R.run
         { R.submissions = !submissions
         ; headers = List.rev !headers
         ; api = List.rev !api
         ; index = List.rev !index
         ; log = !log
         ; zone = !zone
         ; policy = !policy
         ; export = !export
         }
         ~out:!out
     with
     | r -> print_endline (Yojson.Safe.pretty_to_string r)
     | exception (R.Refused m | Sys_error m) -> fail m)
  | _ -> fail usage
;;
