(* Test support: run a command, read its files, build synthetic hour files. *)

module H = Hl_flow_shock
module R = Ibit_replay
module S = Ibit_source

let failures = ref 0

let check name ok =
  if not ok then incr failures;
  Printf.printf "%s %s\n%!" (if ok then "ok  " else "FAIL") name
;;

let finish () = if !failures > 0 then exit 1
let ( // ) = Filename.concat
let read p = In_channel.with_open_bin p In_channel.input_all
let write p s = Out_channel.with_open_bin p (fun oc -> output_string oc s)

let read_opt p =
  match read p with
  | s -> Some s
  | exception Sys_error _ -> None
;;

let temp () = Filename.temp_dir "repair" ""

let rec mkdirs p =
  if not (Sys.file_exists p)
  then (
    mkdirs (Filename.dirname p);
    Sys.mkdir p 0o755)
;;

type ended =
  { code : int (** 128 + signal when killed *)
  ; out : string
  ; err : string
  }

let start exe args ~out ~err =
  flush_all ();
  let file p = Unix.openfile p [ O_WRONLY; O_CREAT; O_TRUNC; O_CLOEXEC ] 0o600 in
  let null = Unix.openfile "/dev/null" [ O_RDONLY; O_CLOEXEC ] 0 in
  let o = file out
  and e = file err in
  let pid = Unix.create_process exe (Array.of_list (exe :: args)) null o e in
  List.iter Unix.close [ null; o; e ];
  pid
;;

let code_of = function
  | Unix.WEXITED c -> c
  | WSIGNALED _ | WSTOPPED _ -> 200
;;

let run exe args =
  let d = temp () in
  let out = d // "out"
  and err = d // "err" in
  let pid = start exe args ~out ~err in
  let code = code_of (snd (Unix.waitpid [] pid)) in
  { code; out = read out; err = read err }
;;

let contains s sub =
  let n = String.length sub in
  let rec go i = i + n <= String.length s && (String.sub s i n = sub || go (i + 1)) in
  go 0
;;

(* ---- JSON ---- *)

let at j keys = List.fold_left (fun j k -> Yojson.Safe.Util.member k j) j keys
let int_at j keys = Yojson.Safe.Util.to_int_option (at j keys)

(* ---- Hour files ---- *)

let day_ms = 86_400_000
let date y m d = H.days_of_civil y m d

let iso t =
  let z = t / day_ms in
  let y, m, d = H.civil_of_days z in
  let r = t - (z * day_ms) in
  Printf.sprintf
    "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ"
    y
    m
    d
    (r / 3_600_000)
    (r / 60_000 mod 60)
    (r / 1000 mod 60)
    (r mod 1000)
;;

(* One fill of a block: a crossed leg and its resting leg. *)
type trade =
  { time : int
  ; tid : int
  ; buy : bool
  ; sz : string
  ; coin : string
  }

let trade ?(buy = true) ?(sz = "32.0") ?(coin = "BTC") time tid =
  { time; tid; buy; sz; coin }
;;

let legs t =
  let leg side dir crossed oid =
    Printf.sprintf
      {|["0xu%d",{"coin":"%s","px":"100000.0","sz":"%s","side":"%s","time":%d,"dir":"%s","hash":"0xh%d","oid":%d,"crossed":%b,"tid":%d}]|}
      oid
      t.coin
      t.sz
      side
      t.time
      dir
      t.tid
      oid
      crossed
      t.tid
  in
  let o = 10 * t.tid in
  if t.buy
  then [ leg "B" "Open Long" true o; leg "A" "Close Long" false (o + 1) ]
  else [ leg "A" "Open Short" true o; leg "B" "Close Short" false (o + 1) ]
;;

(* [k] receipt, [e] block time. *)
let block ?(number = 7) ~k ~e trades =
  Printf.sprintf
    {|{"local_time":"%s","block_time":"%s","block_number":%d,"events":[%s]}|}
    (iso k)
    (iso e)
    number
    (String.concat "," (List.concat_map legs trades))
;;

let book ~k ~e ~bid ~ask =
  let side px step sz =
    List.init 5 (fun i ->
      Printf.sprintf {|{"px":"%.1f","sz":"%.4f","n":1}|} (px +. (float i *. step)) sz)
    |> String.concat ","
  in
  Printf.sprintf
    {|{"time":"%s","ver_num":1,"raw":{"channel":"l2Book","data":{"coin":"BTC","time":%d,"levels":[[%s],[%s]]}}}|}
    (iso k)
    e
    (side 99_999. (-1.) bid)
    (side 100_001. 1. ask)
;;

(* All 48 hour files of each day; [lines] gives an hour's lines. *)
let hours days =
  List.concat_map
    (fun date ->
       List.concat
         (List.init 24 (fun hour ->
            [ { R.kind = R.Fills; date; hour }; { R.kind = R.Books; date; hour } ])))
    days
;;

type input =
  | Plain
  | Compressed

let input_name = function
  | Plain -> "plain"
  | Compressed -> "compressed"
;;

(* The input arguments of ibit_handoff for these hours. *)
let store form days lines =
  let text h = String.concat "" (List.map (fun l -> l ^ "\n") (lines h)) in
  let root = temp () in
  match form with
  | Plain ->
    List.iter
      (fun h ->
         let p = root // S.canonical_path h in
         mkdirs (Filename.dirname p);
         write p (text h))
      (hours days);
    [ "--root"; root ]
  | Compressed ->
    Ibit_archive_synth.write
      ~part_bytes:40_000
      ~dir:root
      ~coin:"BTC"
      ~hours:(hours days)
      text
    |> List.concat_map (fun parts -> [ "--tar"; String.concat "," parts ])
;;

let sessions days =
  let p = temp () // "sessions.txt" in
  let line d =
    let y, m, dd = H.civil_of_days d in
    Printf.sprintf "%04d-%02d-%02d\n" y m dd
  in
  write p (String.concat "" (List.map line days));
  p
;;

(* Everything ibit_handoff needs besides its input and flags. *)
let identity ~sessions ~out =
  [ "--sessions"
  ; sessions
  ; "--out"
  ; out
  ; "--rev"
  ; "0123456789abcdef0123456789abcdef01234567"
  ; "--target"
  ; ".#mmpods"
  ; "--license"
  ; "synthetic"
  ]
;;

let outputs out =
  List.map
    (fun n -> n, read_opt (out // n))
    [ "manifest.txt"; "report.json"; "source.json" ]
;;

(* Every path under a directory with its bytes, or its link target. *)
let snapshot dir =
  let rec go rel =
    let p = if rel = "" then dir else dir // rel in
    match (Unix.lstat p).st_kind with
    | S_DIR ->
      (rel, "dir")
      :: (Sys.readdir p
          |> Array.to_list
          |> List.sort compare
          |> List.concat_map (fun n -> go (if rel = "" then n else rel // n)))
    | S_LNK -> [ rel, "link " ^ Unix.readlink p ]
    | S_REG -> [ rel, "file " ^ read p ]
    | _ -> [ rel, "other" ]
  in
  go ""
;;
