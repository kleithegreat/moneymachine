(* Fixed, synthetic CAS and point-in-time workload. Report checked throughput,
   including validation. These reads are warm; no BM25 or network traffic. *)
module Cas = Mmfabric.Cas
module Pit = Mmfabric.Pit

let rec remove_tree path =
  match (Unix.lstat path).st_kind with
  | Unix.S_DIR ->
    Array.iter (fun entry -> remove_tree (Filename.concat path entry)) (Sys.readdir path);
    Unix.rmdir path
  | _ -> Unix.unlink path
;;

let unwrap = function
  | Ok x -> x
  | Error msg -> failwith msg
;;

let phase name n f =
  let start = Unix.gettimeofday () in
  let sizes = Array.init n f in
  let seconds = Unix.gettimeofday () -. start in
  if seconds <= 0. then failwith "invalid wall clock interval";
  Printf.printf
    "%-23s %6d ops %9d bytes %8.4f s %9.1f ops/s\n%!"
    name
    n
    (Array.fold_left ( + ) 0 sizes)
    seconds
    (float n /. seconds)
;;

let view : Pit.pod_view =
  { allowed_sources = Some [ "synthetic" ]
  ; allowed_licenses = Some [ "fixture" ]
  ; min_quality = 1
  ; polarity_filter = Some Pit.Obs
  }
;;

let row obs_id : Pit.obs =
  let event_time = 10 * (obs_id / 2) in
  let revision_id = obs_id mod 2 in
  { key =
      { entity = "SYN"
      ; source = "synthetic"
      ; metric = "value"
      ; event_time
      ; polarity = Obs
      }
  ; known_at = event_time + 1 + (4 * revision_id)
  ; revision_id
  ; obs_id
  ; state =
      (if revision_id = 0
       then Original
       else if obs_id mod 10 = 9
       then Retracted
       else Restated)
  ; quality = 1
  ; license = "fixture"
  }
;;

let run root =
  let rng = Random.State.make [| 70402 |] in
  let payloads =
    Array.init 512 (fun i ->
      let header = Printf.sprintf "synthetic-%04d:" i in
      header
      ^ String.init
          (8192 - String.length header)
          (fun _ -> if i mod 2 = 0 then 'x' else Char.chr (Random.State.int rng 256)))
  in
  let digests = Array.map Cas.sha256_hex payloads in
  let write existed i =
    let r = unwrap (Cas.put ~root payloads.(i)) in
    if r.existed <> existed || r.sha256 <> digests.(i) then failwith "CAS write mismatch";
    String.length payloads.(i)
  in
  let read i =
    let bytes = unwrap (Cas.get ~root digests.(i)) in
    if bytes <> payloads.(i) then failwith "CAS read mismatch";
    String.length bytes
  in
  phase "put" 512 (write false);
  phase "put-existing" 512 (write true);
  phase "warm-get" 2048 (fun i -> read (i * 137 mod 512));
  (* Two revisions per key. Query exactly at first receipt or restatement.
     Every fifth key is retracted at its second receipt. ASOF then falls
     back to the preceding key's restatement, while PIT returns nothing. *)
  let queries n =
    let rows = List.init n row in
    let query asof i =
      let i = i * 137 mod n in
      let { Pit.key; known_at = as_of; _ } = row i in
      let got =
        if asof
        then Pit.asof_match rows view ~as_of ~left_event_time:key.event_time
        else Pit.pit_latest rows view ~as_of key
      in
      let expected =
        if i mod 10 <> 9 then Some i else if asof then Some (i - 2) else None
      in
      if Option.map (fun r -> r.Pit.obs_id) got <> expected then failwith "PIT mismatch";
      Option.fold ~none:0 ~some:read expected
    in
    phase (Printf.sprintf "pit-get/%d" n) 1024 (query false);
    phase (Printf.sprintf "asof-get/%d" n) 1024 (query true)
  in
  List.iter queries [ 64; 256; 512 ]
;;

let () =
  let root = Filename.temp_dir "fabric-bench-" "" in
  Fun.protect ~finally:(fun () -> remove_tree root) (fun () -> run root);
  print_endline "synthetic parity passed; payload bytes; warm reads; excludes BM25"
;;
