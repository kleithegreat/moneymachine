(* Capacity policy, manifest and notification tests on in-memory fixtures only:
   no filesystem, clock or process access. *)

let failures = ref 0

let expect name ok =
  if not ok
  then (
    incr failures;
    Printf.eprintf "FAIL %s\n%!" name)
;;

let contains s sub =
  let n = String.length s
  and m = String.length sub in
  let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
  go 0
;;

let is_error = function
  | Error _ -> true
  | Ok _ -> false
;;

let now = 1_700_000_000.
let now_ms = 1_700_000_000_000
let volumes = "hl,sources,datalayer,thesis,agent"
let names = [ "hl"; "sources"; "datalayer"; "thesis"; "agent" ]
let resources = [ "bytes"; "inodes" ]
let i n : Yojson.Safe.t = `Int n

let res (free : Yojson.Safe.t) (total : Yojson.Safe.t) : Yojson.Safe.t =
  `Assoc [ "free", free; "total", total ]
;;

let healthy_res = res (i 80) (i 100)

let cap ?(bytes = healthy_res) ?(inodes = healthy_res) () : Yojson.Safe.t =
  `Assoc [ "bytes", bytes; "inodes", inodes ]
;;

let on resource r = if resource = "bytes" then cap ~bytes:r () else cap ~inodes:r ()
let low n = cap ~bytes:(res (i n) (i 100)) ~inodes:(res (i n) (i 100)) ()

let manifest ?(taken = i now_ms) ?(capacity = cap ()) () =
  Yojson.Safe.to_string
    (`Assoc [ "taken", taken; "capacity", capacity; "files", `Assoc [] ])
;;

(* Policy on parsed samples *)

let () =
  List.iter
    (fun resource ->
       List.iter
         (fun free ->
            match Capacity.json_problems (on resource (res (i free) (i 100))) with
            | Ok [ a ] ->
              expect
                (Printf.sprintf "%s %d named" resource free)
                (contains a resource && contains a (Printf.sprintf "%d/100" free))
            | _ -> expect (Printf.sprintf "%s %d one alarm" resource free) false)
         [ 0; 10; 19; 20 ])
    resources;
  List.iter
    (fun (f, t) ->
       expect
         ("above reserve " ^ f ^ "/" ^ t)
         (Capacity.json_problems (cap ~bytes:(res (`Intlit f) (`Intlit t)) ()) = Ok []))
    [ "21", "100"; "1", "4"; "100", "100"; "1152921504606846977", "5764607523034234880" ];
  expect
    "exact 20% of 5*2^60 alarms"
    (match
       Capacity.json_problems
         (cap
            ~inodes:(res (`Intlit "1152921504606846976") (`Intlit "5764607523034234880"))
            ())
     with
     | Ok [ _ ] -> true
     | _ -> false);
  expect
    "both exhausted"
    (match Capacity.json_problems (low 0) with
     | Ok [ b; n ] -> contains b "bytes" && contains n "inodes"
     | _ -> false)
;;

let () =
  let invalid_samples : Yojson.Safe.t list =
    [ `Null
    ; `List []
    ; `String "capacity"
    ; `Assoc []
    ; `Assoc [ "bytes", `Assoc [] ]
    ; `Assoc [ "bytes", healthy_res ]
    ; `Assoc [ "bytes", healthy_res; "bytes", healthy_res; "inodes", healthy_res ]
    ]
  in
  List.iteri
    (fun n s ->
       expect (Printf.sprintf "invalid schema %d" n) (is_error (Capacity.json_problems s)))
    invalid_samples;
  let bad_free : Yojson.Safe.t list =
    [ i (-1)
    ; i 101
    ; `Float 1.0
    ; `String "80"
    ; `Null
    ; `Bool true
    ; `Float Float.nan
    ; `Intlit "99999999999999999999"
    ]
  and bad_total : Yojson.Safe.t list =
    [ i 0; i (-1); `Float 100.0; `String "100"; `Null; `Bool true; `Float Float.infinity ]
  in
  List.iter
    (fun resource ->
       List.iteri
         (fun n v ->
            expect
              (Printf.sprintf "%s bad free %d" resource n)
              (is_error (Capacity.json_problems (on resource (res v (i 100))))))
         bad_free;
       List.iteri
         (fun n v ->
            expect
              (Printf.sprintf "%s bad total %d" resource n)
              (is_error (Capacity.json_problems (on resource (res (i 80) v)))))
         bad_total;
       expect
         (resource ^ " missing free")
         (is_error (Capacity.json_problems (on resource (`Assoc [ "total", i 100 ]))));
       expect
         (resource ^ " missing total")
         (is_error (Capacity.json_problems (on resource (`Assoc [ "free", i 80 ])))))
    resources;
  expect "statvfs total 0" (is_error (Capacity.of_statvfs (0L, 0L, 1L, 2L)));
  expect
    "statvfs negative (unsigned overflow)"
    (is_error (Capacity.of_statvfs (1L, -1L, 1L, 2L)));
  expect
    "statvfs ok"
    (Result.map Capacity.problems (Capacity.of_statvfs (21L, 100L, 21L, 100L)) = Ok [])
;;

(* Manifest freshness and metadata *)

let () =
  let problems = Capacity.verification_problems ~now in
  let cutoff = now -. (26. *. 3600.) in
  expect "daily verification with scheduling slack" (problems (Some cutoff) = []);
  List.iter
    (fun stamp -> expect "missing, stale or future verification" (problems stamp <> []))
    [ None; Some (cutoff -. 1.); Some (now +. 1.) ]
;;

let () =
  let taken age = i (int_of_float ((now -. age) *. 1000.)) in
  List.iter
    (fun age ->
       expect
         (Printf.sprintf "fresh at age %g" age)
         (Capacity.report_problems ~now (manifest ~taken:(taken age) ()) = Ok []))
    [ 0.; 1799.999; 1800. ];
  List.iter
    (fun (name, ms) ->
       match Capacity.report_problems ~now (manifest ~taken:(i ms) ()) with
       | Error e -> expect (name ^ " message") (contains e "older" && contains e "future")
       | Ok _ -> expect name false)
    [ "stale", now_ms - 1_800_001; "future", now_ms + 1 ];
  let malformed =
    [ "{not JSON"
    ; ""
    ; "null"
    ; "[]"
    ; "{}"
    ; Yojson.Safe.to_string (`Assoc [ "taken", i now_ms ])
    ; Yojson.Safe.to_string (`Assoc [ "capacity", cap () ])
    ; manifest ~capacity:(`List []) ()
    ; "{\"taken\": NaN, \"capacity\": {}}"
    ; "{\"taken\": Infinity, \"capacity\": {}}"
    ; "{\"taken\": 1700000000000, \"taken\": 1700000000000, \"capacity\": {}}"
    ]
    @ List.map
        (fun t -> manifest ~taken:t ())
        [ `Null; `Bool true; `String "1700000000000"; `Float 1.7e12 ]
  in
  List.iteri
    (fun n text ->
       expect
         (Printf.sprintf "malformed report %d" n)
         (is_error (Capacity.report_problems ~now text)))
    malformed
;;

(* check with injected measurement and reads *)

let data = "/fixture/data"
let mirror = "/fixture/mirror"
let path = Capacity.manifest_path mirror

let counts ((bf, bt), (inf, it)) : Capacity.statvfs =
  Int64.of_int bf, Int64.of_int bt, Int64.of_int inf, Int64.of_int it
;;

let healthy = counts ((80, 100), (80, 100))

type site =
  { measurements : (string, (Capacity.statvfs, string) result) Hashtbl.t
  ; reports : (string, (string, string) result) Hashtbl.t
  ; mutable measured : string list
  ; mutable opened : string list
  }

let site () =
  let s =
    { measurements = Hashtbl.create 2
    ; reports = Hashtbl.create 5
    ; measured = []
    ; opened = []
    }
  in
  Hashtbl.replace s.measurements data (Ok healthy);
  Hashtbl.replace s.measurements mirror (Ok healthy);
  List.iter (fun v -> Hashtbl.replace s.reports (path v) (Ok (manifest ()))) names;
  s
;;

let run ?(volumes = volumes) s =
  let measure p =
    s.measured <- p :: s.measured;
    Option.value (Hashtbl.find_opt s.measurements p) ~default:(Error "unexpected")
  and read p =
    s.opened <- p :: s.opened;
    Option.value (Hashtbl.find_opt s.reports p) ~default:(Error ("No such file: " ^ p))
  in
  Capacity.check ~measure ~read ~volumes ~now ~data ~mirror
;;

let scope = function
  | "data" -> "PC data ("
  | "mirror" -> "PC mirror ("
  | v -> "prodesk7 " ^ v ^ ":"
;;

let named alarms where resource =
  List.exists (fun a -> contains a (scope where) && contains a resource) alarms
;;

let sorted = List.sort compare

let () =
  let s = site () in
  expect "healthy" (run s = []);
  expect "measures both" (sorted s.measured = sorted [ data; mirror ]);
  expect "reads only manifests" (sorted s.opened = sorted (List.map path names));
  List.iter
    (fun where ->
       List.iter
         (fun resource ->
            List.iter
              (fun free ->
                 let s = site () in
                 if where = "data" || where = "mirror"
                 then (
                   let c =
                     if resource = "bytes"
                     then (free, 100), (80, 100)
                     else (80, 100), (free, 100)
                   in
                   Hashtbl.replace
                     s.measurements
                     (if where = "data" then data else mirror)
                     (Ok (counts c)))
                 else
                   Hashtbl.replace
                     s.reports
                     (path where)
                     (Ok (manifest ~capacity:(on resource (res (i free) (i 100))) ()));
                 let alarms = run s in
                 let label = Printf.sprintf "%s %s %d" where resource free in
                 if free > 20
                 then expect label (alarms = [])
                 else expect label (List.length alarms = 1 && named alarms where resource))
              [ 19; 20; 21 ])
         resources)
    ("data" :: "mirror" :: names)
;;

let () =
  List.iter
    (fun v ->
       List.iter
         (fun (failure, report) ->
            let s = site () in
            Hashtbl.replace s.reports (path v) report;
            let alarms = run s in
            expect
              (v ^ " " ^ failure)
              (List.length alarms = 1 && named alarms v "cannot establish"))
         [ "missing", Error "No such file"
         ; "directory", Error "Is a directory"
         ; "corrupt", Ok "{not JSON"
         ; "stale", Ok (manifest ~taken:(i (now_ms - 1_800_001)) ())
         ; "future", Ok (manifest ~taken:(i (now_ms + 1)) ())
         ];
       let other = List.find (fun n -> n <> v) names in
       let s = site () in
       Hashtbl.replace
         s.reports
         (path v)
         (Ok (manifest ~capacity:(on "bytes" (res (i (-1)) (i 100))) ()));
       Hashtbl.replace s.reports (path other) (Ok (manifest ~capacity:(low 0) ()));
       let alarms = run s in
       expect
         (v ^ " invalid does not hide " ^ other)
         (named alarms v "invalid"
          && named alarms other "bytes"
          && named alarms other "inodes"))
    names;
  List.iter
    (fun (where, failure) ->
       let s = site () in
       let p, q = if where = "data" then data, mirror else mirror, data in
       Hashtbl.replace s.measurements p failure;
       Hashtbl.replace s.measurements q (Ok (counts ((0, 100), (0, 100))));
       List.iter
         (fun v ->
            Hashtbl.replace s.reports (path v) (Ok (manifest ~capacity:(low 0) ())))
         names;
       let alarms = run s in
       let other = if where = "data" then "mirror" else "data" in
       expect
         (where ^ " local failure continues")
         (named alarms where "cannot measure"
          && List.for_all
               (fun w -> named alarms w "bytes" && named alarms w "inodes")
               (other :: names)
          && sorted s.measured = sorted [ data; mirror ]))
    [ "data", Error "Permission denied"
    ; "mirror", Error "Permission denied"
    ; "data", Ok (-1L, 100L, 80L, 100L)
    ; "mirror", Ok (80L, 100L, 80L, 0L)
    ];
  let s = site () in
  Hashtbl.replace s.measurements data (Error "offline");
  Hashtbl.replace s.measurements mirror (Error "offline");
  Hashtbl.reset s.reports;
  let alarms = run s in
  expect "seven alarms" (List.length alarms = 7);
  List.iter
    (fun spec ->
       let alarms = run ~volumes:spec (site ()) in
       expect
         ("volume config " ^ spec)
         (List.length alarms = 1 && contains (List.hd alarms) "prodesk7 volumes"))
    [ "@volumes@"; ""; " , "; "hl,hl"; "hl,../x"; "hl,a/b" ];
  expect
    "volume spec trims"
    (Capacity.volumes_of_string " hl , agent " = Ok [ "hl"; "agent" ])
;;

(* Exit policy and notification *)

let () =
  let logs = ref []
  and sent = ref [] in
  let log m = logs := m :: !logs in
  let notify result b =
    sent := b :: !sent;
    result
  in
  expect "healthy exits 0" (Capacity.run ~alarms:[] ~log ~notify:(notify (Ok ())) = 0);
  expect "healthy silent" (!logs = [] && !sent = []);
  let s = site () in
  Hashtbl.replace s.measurements data (Ok (counts ((0, 100), (0, 100))));
  List.iter
    (fun v -> Hashtbl.replace s.reports (path v) (Ok (manifest ~capacity:(low 0) ())))
    names;
  let alarms = run s in
  expect "twelve alarms" (List.length alarms = 12);
  for _ = 1 to 2 do
    expect "alarm exits 1" (Capacity.run ~alarms ~log ~notify:(notify (Ok ())) = 1)
  done;
  expect "repeats every run" (List.length !sent = 2 && List.length !logs = 2);
  expect
    "notification and log carry every alarm"
    (List.for_all
       (fun b -> List.for_all (contains b) alarms && contains b Capacity.advice)
       (!sent @ !logs));
  sent := [];
  logs := [];
  List.iter
    (fun e ->
       expect
         ("notification failure " ^ e)
         (Capacity.run ~alarms:[ "prodesk7 agent: bytes" ] ~log ~notify:(notify (Error e))
          = 2))
    [ "/nix/notify-send: No such file or directory"; "exit status 1"; "exit status 137" ];
  expect "one attempt per run" (List.length !sent = 3);
  expect "failure logged" (List.exists (fun l -> contains l "notification failed") !logs);
  List.iter
    (fun (t, n) ->
       expect
         ("relative tools refused " ^ t)
         (is_error (Capacity.command ~timeout:t ~notify:n "b")))
    [ "@timeout@", "/bin/notify-send"
    ; "/bin/timeout", "@notify@"
    ; "timeout", "notify-send"
    ];
  expect
    "argv"
    (Capacity.command ~timeout:"/t/timeout" ~notify:"/n/notify-send" "body"
     = Ok
         [| "/t/timeout"
          ; "--signal=KILL"
          ; "10"
          ; "/n/notify-send"
          ; "--urgency=critical"
          ; "--expire-time=0"
          ; "moneymachine: recording health alarm"
          ; "body"
         |])
;;

let () =
  if !failures > 0
  then (
    Printf.eprintf "%d failure(s)\n" !failures;
    exit 1)
  else print_endline "capacity_test: ok"
;;
