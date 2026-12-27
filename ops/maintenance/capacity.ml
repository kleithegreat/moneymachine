(* Recording capacity alarm policy; deployment and limitations: wiki/cluster.md §5.
   Pure: measurement, manifest reading and notification are injected. *)

let ( let* ) = Result.bind

type counter =
  { free : int64
  ; total : int64
  }

type sample =
  { bytes : counter
  ; inodes : counter
  }

(* (bytes available, bytes total, inodes available, inodes total), as returned
   by the statvfs primitive: f_bavail * f_frsize, f_blocks * f_frsize, f_favail,
   f_files. *)
type statvfs = int64 * int64 * int64 * int64

let max_age_s = 30. *. 60.
let title = "moneymachine: recording health alarm"
let timeout_s = 10
let advice = "Check the affected service or filesystem; never delete recordings."

let verification_problems ~now = function
  | Some t when t <= now && now -. t <= 26. *. 3600. -> []
  | _ ->
    [ "No recent successful desktop mirror verification (missing, future or older than \
       26 hours). Check mm-mirror-verify.service."
    ]
;;

let counter name ~free ~total =
  if
    Int64.compare total 0L <= 0
    || Int64.compare free 0L < 0
    || Int64.compare free total > 0
  then Error (Printf.sprintf "invalid %s capacity: %Ld/%Ld" name free total)
  else Ok { free; total }
;;

(* For integers free, total >= 0: 5 * free <= total <=> free <= total / 5
   (floor), so the 20% reserve is exact and cannot overflow. *)
let at_or_below_reserve { free; total } = Int64.compare free (Int64.div total 5L) <= 0

let alarm name ({ free; total } as c) =
  if at_or_below_reserve c
  then
    Some
      (Printf.sprintf
         "%s: %Ld/%Ld available (%.1f%%), at/below 20%% reserve"
         name
         free
         total
         (100. *. Int64.to_float free /. Int64.to_float total))
  else None
;;

let problems s = List.filter_map Fun.id [ alarm "bytes" s.bytes; alarm "inodes" s.inodes ]

let of_statvfs ((bf, bt, inf, it) : statvfs) =
  let* bytes = counter "bytes" ~free:bf ~total:bt in
  let* inodes = counter "inodes" ~free:inf ~total:it in
  Ok { bytes; inodes }
;;

(* Exactly one occurrence of [key] in an object; duplicates are malformed. *)
let field key (json : Yojson.Safe.t) =
  match json with
  | `Assoc kv ->
    (match List.filter (fun (k, _) -> String.equal k key) kv with
     | [ (_, v) ] -> Ok v
     | [] -> Error (Printf.sprintf "missing %S" key)
     | _ -> Error (Printf.sprintf "duplicate %S" key))
  | _ -> Error (Printf.sprintf "expected an object with %S" key)
;;

(* JSON integers only: no floats, booleans, strings or null. *)
let integer : Yojson.Safe.t -> int64 option = function
  | `Int i -> Some (Int64.of_int i)
  | `Intlit s -> Int64.of_string_opt s
  | _ -> None
;;

let resource json name =
  let fail detail = Error (Printf.sprintf "invalid %s capacity: %s" name detail) in
  match field name json with
  | Error e -> fail e
  | Ok r ->
    (match field "free" r, field "total" r with
     | Error e, _ | _, Error e -> fail e
     | Ok f, Ok t ->
       (match integer f, integer t with
        | Some free, Some total -> counter name ~free ~total
        | _ -> fail "counters must be integers"))
;;

let sample_of_json json =
  let* bytes = resource json "bytes" in
  let* inodes = resource json "inodes" in
  Ok { bytes; inodes }
;;

let json_problems json = Result.map problems (sample_of_json json)

(* Error text never echoes file content. *)
let parse text =
  match Yojson.Safe.from_string text with
  | json -> Ok json
  | exception (Yojson.Json_error _ | End_of_file | Stack_overflow) ->
    Error "malformed JSON"
;;

(* [taken] is integer milliseconds within [now - 30 min, now], inclusive. *)
let fresh ~now taken =
  let t = Int64.to_float taken in
  (now -. max_age_s) *. 1000. <= t && t <= now *. 1000.
;;

let report_problems ~now text =
  let* json = parse text in
  let* taken = field "taken" json in
  let* () =
    match integer taken with
    | Some t when fresh ~now t -> Ok ()
    | Some _ -> Error "missing fresh capacity report (future or older than 30 minutes)"
    | None -> Error "taken must be integer milliseconds"
  in
  let* capacity = field "capacity" json in
  json_problems capacity
;;

let volumes_of_string spec =
  let names =
    String.split_on_char ',' spec
    |> List.map String.trim
    |> List.filter (fun n -> n <> "")
  in
  let valid n =
    n <> "."
    && n <> ".."
    && String.for_all
         (function
           | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' | '.' -> true
           | _ -> false)
         n
  in
  if names = []
  then Error "no volumes configured"
  else if not (List.for_all valid names)
  then Error "invalid volume name"
  else if List.length (List.sort_uniq String.compare names) <> List.length names
  then Error "duplicate volume name"
  else Ok names
;;

let manifest_path mirror volume =
  Filename.concat (Filename.concat mirror volume) "MANIFEST.json"
;;

let check
      ~(measure : string -> (statvfs, string) result)
      ~(read : string -> (string, string) result)
      ~volumes
      ~now
      ~data
      ~mirror
  =
  let local (name, path) =
    let prefix = Printf.sprintf "%s (%s): " name path in
    match Result.bind (measure path) of_statvfs with
    | Ok s -> List.map (( ^ ) prefix) (problems s)
    | Error e -> [ prefix ^ "cannot measure capacity: " ^ e ]
  in
  let remote volume =
    let prefix = Printf.sprintf "prodesk7 %s: " volume in
    match Result.bind (read (manifest_path mirror volume)) (report_problems ~now) with
    | Ok ps -> List.map (( ^ ) prefix) ps
    | Error e -> [ prefix ^ "cannot establish capacity: " ^ e ]
  in
  let remotes =
    match volumes_of_string volumes with
    | Ok vs -> List.concat_map remote vs
    | Error e -> [ "prodesk7 volumes: cannot establish capacity: " ^ e ]
  in
  List.concat_map local [ "PC data", data; "PC mirror", mirror ] @ remotes
;;

let body alarms = String.concat "\n" alarms ^ "\n" ^ advice

(* Absolute tools only: no PATH lookup, no shell. *)
let command ~timeout ~notify body =
  if Filename.is_relative timeout || Filename.is_relative notify
  then Error "notification tools must be absolute paths"
  else
    Ok
      [| timeout
       ; "--signal=KILL"
       ; string_of_int timeout_s
       ; notify
       ; "--urgency=critical"
       ; "--expire-time=0"
       ; title
       ; body
      |]
;;

(* 0 healthy; 1 alarm logged and notified; 2 alarm logged, notification failed. *)
let run ~alarms ~log ~notify =
  match alarms with
  | [] -> 0
  | _ ->
    let b = body alarms in
    log b;
    (match notify b with
     | Ok () -> 1
     | Error e ->
       log ("notification failed: " ^ e);
       2)
;;
