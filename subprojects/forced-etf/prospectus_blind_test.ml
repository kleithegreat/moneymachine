(* Synthetic tests for Prospectus_blind: HTML/SGML stripping, methodology retention,
   performance/price/NAV/turnover/dollar leakage rejection, embargo refusal, and CLI. *)

open Support

let ( // ) = Filename.concat

let contains hay needle =
  let hn = String.length hay
  and nn = String.length needle in
  let rec go i =
    if i + nn > hn
    then false
    else if String.sub hay i nn = needle
    then true
    else go (i + 1)
  in
  go 0
;;

let read_file path = In_channel.with_open_bin path In_channel.input_all

let sample_485bpos =
  {|
<SEC-HEADER>0001234567-24-000042.hdr.sgml : 20240515
<ACCEPTANCE-DATETIME>20240515161500
ACCESSION NUMBER:		0001234567-24-000042
CONFORMED SUBMISSION TYPE:	485BPOS
FILED AS OF DATE:		20240515
</SEC-HEADER>
<DOCUMENT>
<TYPE>485BPOS
<FILENAME>primary.htm
<TEXT>
<html>
<head>
<style>.perf { color: red; }</style>
<script>var secret = "Total Return 99.9% $10,000";</script>
</head>
<body>
<!-- Hidden comment about Portfolio Turnover Rate 88% -->
<h1>Alpha Thematic Index ETF</h1>
<p>The Alpha Thematic Index ETF undergoes a quarterly rebalance effective after the close on the third Friday of March, June, September, and December; individual constituents are capped at 5% with a buffer of 20%.</p>
<p>General boilerplate sentence with no special cues here.</p>
<div><b>Performance Summary</b></div>
<table>
<tr><td>Average Annual Total Returns</td><td>15.4%</td></tr>
<tr><td>Best Quarter: 12.1%</td><td>Worst Quarter: -8.3%</td></tr>
<tr><td>Highest Quarterly Return: 18.7% (Q4, 2020)</td><td>Lowest Quarterly Return: -9.4% (Q1, 2020)</td></tr>
<tr><td>Hypothetical growth of &#36;10,000 investment</td><td>NAV</td></tr>
<tr><td>Portfolio Turnover Rate: 42%</td><td>Expense Ratio: 0.35%</td></tr>
<tr><td>Market Price return after-tax on distributions</td><td>14.9%</td></tr>
</table>
<p>Past performance does not guarantee future investment results.</p>
<p>The Beta Index ETF follows a semi-annual reconstitution schedule maintained by the index provider.</p>
</body>
</html>
</TEXT>
</DOCUMENT>
<DOCUMENT>
<TYPE>GRAPHIC
<FILENAME>chart.png
<TEXT>
binary-png-placeholder Average Annual Total Returns $10,000
</TEXT>
</DOCUMENT>
|}
;;

let sample_497 =
  {|
<SEC-HEADER>0001234567-24-000199.hdr.sgml : 20240901
<ACCEPTANCE-DATETIME>20240901120000
CONFORMED SUBMISSION TYPE:	497
FILED AS OF DATE:		20240901
</SEC-HEADER>
<DOCUMENT>
<TYPE>497
<FILENAME>supp.htm
<TEXT>
<html><body>
<p>Supplement dated September 1, 2024: The Board approved the liquidation and closure of Gamma Index ETF effective October 18, 2024.</p>
<p>The Fund will undergo a name change and index change effective date November 1, 2024; ticker will remain GAMM.</p>
<p>Closing price on August 30, 2024 was $25.10 and net asset value was $25.08.</p>
</body></html>
</TEXT>
</DOCUMENT>
|}
;;

let test_485bpos_isolation () =
  let r =
    Prospectus_blind.isolate_string
      ~file:"/tmp/synth_485bpos.txt"
      ~sha256_raw:"deadbeef"
      ~match_target:"Alpha Thematic"
      sample_485bpos
  in
  expect "filed parsed" (r.filed = "2024-05-15");
  expect "accepted parsed" (r.accepted = "2024-05-15T16:15:00");
  expect "form parsed" (r.form = "485BPOS");
  expect "rebalance paragraph kept" (contains r.rendered "quarterly rebalance");
  expect "5% cap retained" (contains r.rendered "capped at 5%");
  expect "20% buffer retained" (contains r.rendered "buffer of 20%");
  expect "target=yes tag emitted" (contains r.rendered "| TARGET=yes]");
  expect "target=no tag emitted for Beta" (contains r.rendered "| TARGET=no]");
  expect "Beta reconstitution retained" (contains r.rendered "semi-annual reconstitution");
  expect "other paragraph dropped" (not (contains r.rendered "General boilerplate"));
  expect "script stripped" (not (contains r.rendered "99.9%"));
  expect "comment stripped" (not (contains r.rendered "88%"));
  expect "binary png skipped" (not (contains r.rendered "binary-png-placeholder"));
  List.iter
    (fun bad ->
       expect
         ("stripped forbidden token: " ^ bad)
         (not (contains (String.lowercase_ascii r.rendered) bad)))
    [ "average annual"
    ; "total return"
    ; "15.4%"
    ; "best quarter"
    ; "12.1%"
    ; "worst quarter"
    ; "-8.3%"
    ; "10,000"
    ; "$"
    ; "portfolio turnover"
    ; "42%"
    ; "expense ratio"
    ; "0.35%"
    ; "nav"
    ; "market price"
    ; "past performance"
    ; "after-tax"
    ];
  expect "rejected_perf_paragraphs > 0" (r.rejected_perf_paragraphs >= 5);
  expect "other_paragraphs > 0" (r.other_paragraphs >= 1);
  expect "leak_check passes" (Prospectus_blind.leak_check r.rendered = Ok ())
;;

let test_497_supplement () =
  let r =
    Prospectus_blind.isolate_string
      ~file:"/tmp/synth_497.txt"
      ~sha256_raw:"cafebabe"
      sample_497
  in
  expect "form is 497" (r.form = "497");
  expect "liquidation kept" (contains r.rendered "liquidation and closure");
  expect "name change kept" (contains r.rendered "name change and index change");
  expect "ticker kept" (contains r.rendered "GAMM");
  expect
    "closing price stripped"
    (not (contains (String.lowercase_ascii r.rendered) "closing price"));
  expect
    "NAV stripped"
    (not (contains (String.lowercase_ascii r.rendered) "net asset value"));
  expect "dollar stripped" (not (contains r.rendered "$"));
  expect "leak_check passes" (Prospectus_blind.leak_check r.rendered = Ok ())
;;

let test_embargo_refusal () =
  let bad_filed =
    "FILED AS OF DATE:\t20261101\n\
     <DOCUMENT><TYPE>497<TEXT><p>Index rebalance rule.</p></TEXT></DOCUMENT>\n"
  in
  let refused_filed =
    try
      ignore
        (Prospectus_blind.isolate_string ~file:"bad_filed.txt" ~sha256_raw:"00" bad_filed);
      false
    with
    | Nport_io.Refused _ -> true
  in
  expect "FILED AS OF DATE 20261101 refused" refused_filed;
  let bad_acc =
    "<ACCEPTANCE-DATETIME>20261102090000\n\
     <DOCUMENT><TYPE>497<TEXT><p>Index rebalance rule.</p></TEXT></DOCUMENT>\n"
  in
  let refused_acc =
    try
      ignore
        (Prospectus_blind.isolate_string ~file:"bad_acc.txt" ~sha256_raw:"00" bad_acc);
      false
    with
    | Nport_io.Refused _ -> true
  in
  expect "ACCEPTANCE-DATETIME 20261102 refused" refused_acc
;;

let test_leak_check_catches_token () =
  match Prospectus_blind.leak_check "Methodology text with Total Return 12% and $5." with
  | Ok () -> expect "leak_check must reject forbidden token" false
  | Error hits ->
    expect "leak_check catches $" (List.mem "$" hits);
    expect "leak_check catches total return" (List.mem "total return" hits)
;;

let test_gzip_and_cli () =
  let root = tmp_dir () in
  let f_txt = root // "filing_485.txt" in
  let f_gz = root // "filing_497.txt.gz" in
  write_file f_txt sample_485bpos;
  let gz = Gzip.open_out f_gz in
  Gzip.output_substring gz sample_497 0 (String.length sample_497);
  Gzip.close_out gz;
  let out = root // "iso_out" in
  let cmd =
    Printf.sprintf
      "./mmforced.exe blind-prospectus --out %s --match \"Alpha Thematic\" --synthetic \
       %s %s > %s 2>&1"
      out
      f_txt
      f_gz
      (root // "cli.log")
  in
  expect "CLI exits 0" (Sys.command cmd = 0);
  expect "485 isolated exists" (Sys.file_exists (out // "filing_485.txt.isolated.txt"));
  expect
    "497.gz isolated exists"
    (Sys.file_exists (out // "filing_497.txt.gz.isolated.txt"));
  let iso485 = read_file (out // "filing_485.txt.isolated.txt") in
  expect "CLI isolated passes leak_check" (Prospectus_blind.leak_check iso485 = Ok ());
  expect "CLI preserves rebalance" (contains iso485 "quarterly rebalance");
  let manifest = read_file (out // "manifest.tsv") in
  let lines =
    String.split_on_char '\n' manifest |> List.filter (fun l -> String.trim l <> "")
  in
  expect "manifest has header + 2 rows" (List.length lines = 3);
  expect
    "manifest header exact"
    (List.hd lines
     = "file\tfiled\taccepted\tform\tkept_paragraphs\trejected_perf_paragraphs\tother_paragraphs\tleak_check\tsha256_raw\tsha256_isolated"
    );
  expect "manifest records pass" (contains manifest "\tpass\t");
  (* Existing non-empty directory must be refused. *)
  expect "CLI refuses non-empty --out" (Sys.command cmd = 2)
;;

let () =
  test_485bpos_isolation ();
  test_497_supplement ();
  test_embargo_refusal ();
  test_leak_check_catches_token ();
  test_gzip_and_cli ();
  finish ()
;;
