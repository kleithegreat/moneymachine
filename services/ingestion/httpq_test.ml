(* The request targets httpx 0.28.1 sends, as measured offline with its mock transport (the expected strings
   below are its output). *)

open Support
module H = Ingest.Httpq

let cases =
  [ ( "https://publicreporting.cftc.gov/resource/gpe5-46if.json?$order=report_date_as_yyyy_mm_dd%20DESC,:id&$limit=1000"
    , []
    , "https://publicreporting.cftc.gov/resource/gpe5-46if.json?%24order=report_date_as_yyyy_mm_dd+DESC%2C%3Aid&%24limit=1000"
    )
  ; ( "https://api.fda.gov/drug/enforcement.json?sort=report_date:desc&limit=100"
    , []
    , "https://api.fda.gov/drug/enforcement.json?sort=report_date%3Adesc&limit=100" )
  ; ( "https://api.eia.gov/v2/natural-gas/stor/wkly/data/?frequency=weekly&data[0]=value&sort[0][column]=period&sort[0][direction]=desc&length=100"
    , [ "api_key", "Ab3-x_y.z~9" ]
    , "https://api.eia.gov/v2/natural-gas/stor/wkly/data/?frequency=weekly&data%5B0%5D=value&sort%5B0%5D%5Bcolumn%5D=period&sort%5B0%5D%5Bdirection%5D=desc&length=100&api_key=Ab3-x_y.z~9"
    )
  ; "https://x.org/p?q=1", [ "k", "a b" ], "https://x.org/p?q=1&k=a+b"
  ; "https://x.org/p?q=1", [ "k", "a+b" ], "https://x.org/p?q=1&k=a%2Bb"
  ; "https://x.org/p?q=1", [ "k", "a/b" ], "https://x.org/p?q=1&k=a%2Fb"
  ; "https://x.org/p?q=1", [ "k", "a=b&c" ], "https://x.org/p?q=1&k=a%3Db%26c"
  ; "https://x.org/p?q=1", [ "k", "\xc3\xa9" ], "https://x.org/p?q=1&k=%C3%A9"
  ; "https://x.org/p", [], "https://x.org/p"
  ; "https://x.org/p", [ "k", "v" ], "https://x.org/p?k=v"
  ; "https://x.org/p?a=1&b=2&a=3", [], "https://x.org/p?a=1&a=3&b=2"
  ; "https://x.org/p?a=1&b=2&a=3", [ "a", "9" ], "https://x.org/p?a=9&b=2"
  ; "https://x.org/p?flag&e=", [], "https://x.org/p?flag=&e="
  ; "https://x.org/p?x=%zz&y=%41", [], "https://x.org/p?x=%25zz&y=A"
  ; "https://x.org/p?", [], "https://x.org/p"
  ; "https://x.org/p?a=%C3", [], "https://x.org/p?a=%EF%BF%BD"
  ; "https://x.org/p?a=1;b=2", [], "https://x.org/p?a=1%3Bb%3D2"
  ]
;;

let () =
  List.iter
    (fun (url, params, sent) ->
       let got = H.merge_params url params in
       expect
         (Printf.sprintf "%s %s" url (String.concat "," (List.map fst params)))
         (got = sent);
       if got <> sent then Printf.eprintf "  got  %s\n  want %s\n" got sent)
    cases
;;

let () = finish ()
