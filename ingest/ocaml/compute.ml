(* Pools bounded by host and cgroup available memory (ingest/compute.py). *)

let read_file p = In_channel.with_open_bin p In_channel.input_all

(* Bytes free to this process: the host's available memory, and its cgroup's memory.max less what the cgroup
   uses. *)
let available () =
  let meminfo = String.split_on_char '\n' (read_file "/proc/meminfo") in
  let free =
    List.find_map
      (fun l ->
         match String.split_on_char ':' l with
         | [ "MemAvailable"; v ] ->
           Scanf.sscanf (String.trim v) "%d" (fun kb -> Some (kb * 1024))
         | _ -> None)
      meminfo
    |> Option.get
  in
  let cgroup =
    match String.split_on_char '\n' (read_file "/proc/self/cgroup") with
    | first :: _ ->
      (match String.index_opt first ':' with
       | Some _ ->
         let parts = String.split_on_char ':' first in
         let rel = String.concat ":" (List.tl (List.tl parts)) in
         let rel =
           if String.starts_with ~prefix:"/" rel
           then String.sub rel 1 (String.length rel - 1)
           else rel
         in
         Some (Filename.concat "/sys/fs/cgroup" rel)
       | None -> None)
    | [] -> None
  in
  match cgroup with
  | Some dir when Sys.file_exists (Filename.concat dir "memory.max") ->
    let cap = String.trim (read_file (Filename.concat dir "memory.max")) in
    if cap = "max"
    then free
    else
      min
        free
        (int_of_string cap
         - int_of_string (String.trim (read_file (Filename.concat dir "memory.current")))
        )
  | _ -> free
;;

(* As many workers as cores, but only as many as fit in [available ()] at [per_task] bytes each, a task's
   measured peak. Results never depend on it: every task is computed alone. *)
let workers per_task =
  max 1 (min (Domain.recommended_domain_count ()) (available () / per_task))
;;

(* [f] over [items] on up to [n] domains, results in input order; the first exception raised is re-raised. *)
let map_parallel n f items =
  let items = Array.of_list items in
  let results = Array.make (Array.length items) None in
  let next = Atomic.make 0 in
  let rec work () =
    let i = Atomic.fetch_and_add next 1 in
    if i < Array.length items
    then (
      results.(i)
      <- Some
           (try Ok (f items.(i)) with
            | e -> Error e);
      work ())
  in
  let domains =
    List.init (max 0 (min n (Array.length items) - 1)) (fun _ -> Domain.spawn work)
  in
  work ();
  List.iter Domain.join domains;
  Array.to_list results
  |> List.map (function
    | Some (Ok v) -> v
    | Some (Error e) -> raise e
    | None -> assert false)
;;
