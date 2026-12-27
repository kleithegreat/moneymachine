(* The built program, its exit codes and its files. *)

module U = Yojson.Safe.Util

let exe = Sys.argv.(1)
let dir = Filename.temp_dir "mmpreferred" ""
let path f = Filename.concat dir f

let run ?(out = "/dev/null") args =
  let fd = Unix.openfile out [ O_WRONLY; O_CREAT; O_TRUNC ] 0o600 in
  let null = Unix.openfile "/dev/null" [ O_RDWR ] 0 in
  let pid = Unix.create_process exe (Array.of_list (exe :: args)) null fd null in
  Unix.close fd;
  Unix.close null;
  match snd (Unix.waitpid [] pid) with
  | WEXITED n -> n
  | _ -> -1
;;

let expect name ok =
  if not ok then failwith ("FAIL " ^ name);
  print_endline ("  ok " ^ name)
;;

let read f = In_channel.with_open_bin (path f) In_channel.input_all

let write f lines =
  Out_channel.with_open_bin (path f) (fun oc ->
    List.iter (fun l -> output_string oc (l ^ "\n")) lines)
;;

let () =
  expect "cases" (run [ "cases" ] = 0);
  expect "study" (run [ "study" ] = 0);
  expect "arithmetic" (run [ "arithmetic" ] = 0);
  expect "ledger" (run ~out:(path "one.tsv") [ "ledger"; "one-series" ] = 0);
  let count = [ "count"; "--facts"; path "one.tsv"; "--at"; "2026-07-01" ] in
  expect "count" (run (count @ [ "--json"; path "one.json" ]) = 0);
  let j = Yojson.Safe.from_string (read "one.json") in
  let first = U.member "counts" j |> U.index 0 in
  expect
    "the report has the count, the provisional screen and the input's hash"
    (U.member "independent_issuers" first |> U.member "low" |> U.to_int = 120
     && U.member "screen" first |> U.to_string = "AT_OR_ABOVE"
     && String.length (U.member "inputs" j |> U.member "one.tsv" |> U.to_string) = 64);
  let before = read "one.json" in
  expect
    "an existing report is never replaced"
    (run (count @ [ "--json"; path "one.json" ]) = 1 && read "one.json" = before);
  expect
    "two runs agree"
    (run (count @ [ "--json"; path "two.json" ]) = 0 && read "two.json" = before);
  expect
    "a count inside the protected window is refused"
    (run [ "count"; "--facts"; path "one.tsv"; "--at"; "2026-11-01" ] = 1);
  expect
    "October 31 isn't"
    (run [ "count"; "--facts"; path "one.tsv"; "--at"; "2026-10-31" ] = 0);
  expect
    "a missing file"
    (run [ "count"; "--facts"; path "none"; "--at"; "2026-07-01" ] = 1);
  expect "a bad argument" (run [ "count"; "--price"; "1" ] = 2);
  write
    "sub.tsv"
    [ "adsh\tcik\tname\tsic\tform\taccepted"
    ; "a-1\t1\tACME\t6798\t10-Q\t2026-05-08 16:10:00.0"
    ];
  write
    "txt.tsv"
    [ "adsh\ttag\tddate\tdimh\tcoreg\tvalue"
    ; "a-1\tSecurity12bTitle\t20260331\t0x1\t\t6% Series A Preferred Stock"
    ; "a-1\tSecurityExchangeName\t20260331\t0x1\t\tNYSE"
    ];
  let cover =
    [ "cover"; "--sub"; path "sub.tsv"; "--txt"; path "txt.tsv"; "--out"; path "c.tsv" ]
  in
  expect "cover" (run cover = 0);
  expect "cover never replaces a ledger" (run cover = 1);
  expect
    "its ledger can be counted, with a list of what is still unread"
    (run
       [ "count"
       ; "--facts"
       ; path "c.tsv"
       ; "--at"
       ; "2026-05-11"
       ; "--worklist"
       ; path "w.tsv"
       ]
     = 0
     && String.starts_with
          ~prefix:"date\tseries\tissuer\tundecided\n2026-05-11\t1/t-"
          (read "w.tsv"));
  Array.iter (fun f -> Sys.remove (path f)) (Sys.readdir dir);
  Sys.rmdir dir
;;
