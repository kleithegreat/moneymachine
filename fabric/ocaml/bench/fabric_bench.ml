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
  List.iter queries [ 64; 256; 512 ];
  (* One fixed cutoff in mid-timeline, so later receipts must stay hidden, and
     varying left event times. Scan and index run the same checked workload
     with the same warm CAS reads; index construction is timed separately. *)
  let fixed_cutoff n =
    let rows = List.init n row in
    let as_of = (5 * n / 2) + 3 in
    let keys = n / 2 in
    (* Key k has event time 10k, an original at 10k+1 and a second revision at
       10k+5 that is retracted when k mod 5 = 4. *)
    let pit_expected k =
      if (10 * k) + 5 <= as_of
      then if k mod 5 = 4 then None else Some ((2 * k) + 1)
      else if (10 * k) + 1 <= as_of
      then Some (2 * k)
      else None
    in
    (* A hidden or retracted key falls back to the preceding key. The start is
       clamped to the last received key, so this takes at most a few steps. *)
    let rec asof_expected k =
      if k < 0
      then None
      else (
        match pit_expected k with
        | None -> asof_expected (k - 1)
        | found -> found)
    in
    let left_of i = (i * 7919 mod ((5 * n) + 20)) - 5 in
    let checked got expected =
      if Option.map (fun r -> r.Pit.obs_id) got <> expected
      then failwith "fixed-cutoff mismatch";
      Option.fold ~none:0 ~some:(fun id -> read (id mod 512)) expected
    in
    let pit lookup i =
      let k = i * 137 mod keys in
      checked (lookup (row (2 * k)).key) (pit_expected k)
    in
    let asof lookup i =
      let left = left_of i in
      let start =
        if left < 0 then -1 else min (left / 10) (min (keys - 1) (as_of / 10))
      in
      checked (lookup left) (asof_expected start)
    in
    let build () = Pit.Index.build rows view ~as_of in
    phase (Printf.sprintf "index-build/%d" n) 16 (fun _ ->
      ignore (build () : Pit.Index.t);
      0);
    let index = build () in
    let name kind = Printf.sprintf "%s/%d@%d" kind n as_of in
    phase (name "pit-scan") 1024 (pit (Pit.pit_latest rows view ~as_of));
    phase (name "pit-index") 1024 (pit (Pit.Index.pit_latest index));
    phase
      (name "asof-scan")
      1024
      (asof (fun left_event_time -> Pit.asof_match rows view ~as_of ~left_event_time));
    phase
      (name "asof-index")
      1024
      (asof (fun left_event_time -> Pit.Index.asof_match index ~left_event_time))
  in
  List.iter fixed_cutoff [ 64; 512; 4096 ]
;;

let () =
  let root = Filename.temp_dir "fabric-bench-" "" in
  Fun.protect ~finally:(fun () -> remove_tree root) (fun () -> run root);
  print_endline "synthetic parity passed; payload bytes; warm reads; excludes BM25"
;;
