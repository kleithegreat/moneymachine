(* Scale bench for the 13F modules (task 21E). Synthetic, deterministic inputs only.

   thirteenf_perf_bench.exe [SCALE] [BUDGET_SECONDS] [WORKLOAD ...]

   For each workload (all by default) it measures sizes base*SCALE, doubling, each in a fresh child process (so
   top_heap_words belongs to that size alone), until the next size would exceed BUDGET_SECONDS (default 60) of
   measured time for that workload or a single run passes a third of it. It then repeats the first size and, for a
   permuted twin, compares digests. Columns: size, seconds, ratio to the previous size's seconds, allocated
   megawords, live input megabytes after setup, top heap megabytes, output lines, digest prefix.

   thirteenf_perf_bench.exe --one WORKLOAD N   one measurement, one line, in this process. *)

module W = Thirteenf_perf_workloads

let mb words = float_of_int words *. float_of_int (Sys.word_size / 8) /. 1048576.

let one name n =
  let m = W.measure (W.find name) n in
  Printf.printf
    "%d %.6f %.0f %d %d %d %s\n%!"
    n
    m.seconds
    m.alloc_words
    m.live_words_input
    m.top_heap_words
    m.lines
    m.digest
;;

type row =
  { n : int
  ; seconds : float
  ; alloc : float
  ; live : int
  ; top : int
  ; lines : int
  ; digest : string
  }

let child name n =
  let ic =
    Unix.open_process_args_in
      Sys.executable_name
      [| Sys.executable_name; "--one"; name; string_of_int n |]
  in
  let line = In_channel.input_line ic in
  match Unix.close_process_in ic, line with
  | Unix.WEXITED 0, Some l ->
    Scanf.sscanf l "%d %f %f %d %d %d %s" (fun n seconds alloc live top lines digest ->
      Ok { n; seconds; alloc; live; top; lines; digest })
  | _, _ -> Error (Printf.sprintf "%s n=%d: child failed" name n)
;;

let print_row prev r =
  Printf.printf
    "  %9d  %9.4f s  %6s  alloc %9.2f Mw  input %8.1f MB  top_heap %8.1f MB  lines %7d  %s\n\
     %!"
    r.n
    r.seconds
    (match prev with
     | Some p when p.seconds > 0. -> Printf.sprintf "x%.2f" (r.seconds /. p.seconds)
     | _ -> "")
    (r.alloc /. 1e6)
    (mb r.live)
    (mb r.top)
    r.lines
    (String.sub r.digest 0 12)
;;

let firsts : (string, row) Hashtbl.t = Hashtbl.create 16

let run_workload scale budget (w : W.workload) =
  let n0 = max 1 (w.base * scale) in
  Printf.printf "%s  [%s]\n%!" w.name w.unit_;
  let rec go n prev spent =
    match child w.name n with
    | Error e -> Printf.printf "  %s\n%!" e
    | Ok r ->
      print_row prev r;
      if prev = None then Hashtbl.replace firsts w.name r;
      let spent = spent +. r.seconds in
      (* a quadratic next step costs about 4x; stop before the budget, or after a run that alone is large *)
      if r.seconds < budget /. 3. && spent +. (4.5 *. r.seconds) < budget && n < 1 lsl 22
      then go (2 * n) (Some r) spent
  in
  go n0 None 0.;
  (match child w.name n0, Hashtbl.find_opt firsts w.name with
   | Ok r, Some f ->
     Printf.printf
       "  repeat n=%d: digest %s\n%!"
       n0
       (if r.digest = f.digest then "identical" else "DIFFERS")
   | _ -> ());
  match w.perm_of with
  | None -> ()
  | Some base ->
    let f =
      match Hashtbl.find_opt firsts base with
      | Some f when f.n = n0 -> Ok f
      | _ -> child base n0
    in
    (match Hashtbl.find_opt firsts w.name, f with
     | Some p, Ok f ->
       Printf.printf
         "  permuted vs %s at n=%d: digest %s\n%!"
         base
         n0
         (if p.digest = f.digest then "identical" else "DIFFERS")
     | _ -> ())
;;

let () =
  match Array.to_list Sys.argv with
  | _ :: "--one" :: name :: n :: _ -> one name (int_of_string n)
  | _ :: "--show" :: name :: n :: _ ->
    (* the output lines one measurement digests *)
    let w = W.find name in
    List.iter print_endline (w.prepare (int_of_string n) () ())
  | _ :: "--count-lookups" :: n :: _ ->
    (* Distinct (instant, CIK) family lookups Thirteenf_pairs.build makes on the minimal hot issuer: each miss of
       its per-build cache is one call here, so this counts the cache entries it retains until build returns. *)
    let n = int_of_string n in
    List.iter
      (fun (name, direction) ->
         let i = Thirteenf_perf_gen.hot_minimal ~direction n in
         let inner = Thirteenf_pairs.families_known_since ~known_at:min_int i.labels in
         let count family_changes =
           let calls = ref 0 in
           let families ~known_at c =
             incr calls;
             inner ~known_at c
           in
           ignore (Thirteenf_perf_gen.pairs_build ~families ?family_changes i);
           !calls
         in
         Printf.printf
           "%s n=%d: %d family lookups without ?family_changes (n*(n+1)/2 = %d), %d with \
            []\n\
            %!"
           name
           n
           (count None)
           (n * (n + 1) / 2)
           (count (Some [])))
      [ "increase", Thirteenf_pairs.Increase; "unchanged", Thirteenf_pairs.Unchanged ]
  | _ :: rest ->
    let scale, rest =
      match rest with
      | s :: r when int_of_string_opt s <> None -> int_of_string s, r
      | r -> 1, r
    in
    let budget, names =
      match rest with
      | s :: r when float_of_string_opt s <> None -> float_of_string s, r
      | r -> 60., r
    in
    let ws =
      if names = []
      then W.all
      else List.filter (fun (w : W.workload) -> List.mem w.name names) W.all
    in
    Printf.printf
      "thirteenf_perf_bench scale=%d budget=%.0fs word=%d bits\n%!"
      scale
      budget
      Sys.word_size;
    List.iter (run_workload scale budget) ws
  | [] -> ()
;;
