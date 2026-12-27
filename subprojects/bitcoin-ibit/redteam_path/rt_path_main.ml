(* rt_path_main freeze SEED FILE [POOL_STEP_MS] | blocked FILE ... | judge SEED FILE FIRST LAST |
   summary TSV ...
   One tab-separated line per study: world, archive, noise path, verdict, then mean and
   lower bound of net S, S-B0, S-B1 and beta, then what stopped it. *)

open Rt_path

(* Mean over studies and its standard error with archives as clusters. *)
let clustered l =
  let archives = List.sort_uniq compare (List.map fst l) in
  let n = float_of_int (List.length l) in
  let m = List.fold_left (fun s (_, x) -> s +. x) 0. l /. n in
  let sums =
    List.map
      (fun a -> List.fold_left (fun s (b, x) -> if a = b then s +. x -. m else s) 0. l)
      archives
  in
  let g = float_of_int (List.length archives) in
  m, sqrt (g /. (g -. 1.) *. List.fold_left (fun s x -> s +. (x *. x)) 0. sums) /. n
;;

let summary files =
  let rows =
    List.concat_map
      (fun f ->
         In_channel.with_open_bin f In_channel.input_all
         |> String.split_on_char '\n'
         |> List.filter_map (fun l ->
           match String.split_on_char '\t' l with
           | world :: archive :: _ :: verdict :: rest when List.length rest = 9 ->
             Some (world, archive, verdict, Array.of_list rest)
           | _ -> None))
      files
  in
  List.iter
    (fun (w : Mk.world) ->
       let mine = List.filter (fun (n, _, _, _) -> n = w.name) rows in
       let over f = clustered (List.map (fun (_, a, v, r) -> a, f v r) mine) in
       let share f =
         let m, se = over (fun v r -> if f v r then 1. else 0.) in
         Printf.sprintf "%5.1f%% +- %.1f" (100. *. m) (100. *. se)
       in
       Printf.printf
         "%s: %d studies on %d archives\n"
         w.name
         (List.length mine)
         (List.length (List.sort_uniq compare (List.map (fun (_, a, _, _) -> a) mine)));
       List.iter
         (fun v ->
            Printf.printf
              "  %-18s %s\n"
              v
              (share (fun v' _ -> String.starts_with ~prefix:v v')))
         [ "ARCHIVE PASS"; "INCONCLUSIVE HOLD"; "ARCHIVE KILL"; "HOLD" ];
       List.iteri
         (fun i name ->
            let m, se = over (fun _ r -> float_of_string r.(2 * i)) in
            Printf.printf
              "  %-8s mean %6.2f +- %.2f bp, bound above zero %s\n"
              name
              m
              se
              (share (fun _ r -> float_of_string r.((2 * i) + 1) > 0.)))
         [ "net S"; "S-B0"; "S-B1"; "beta" ];
       Printf.printf
         "  all four bounds above zero %s\n"
         (share (fun _ r ->
            List.for_all (fun i -> float_of_string r.(i) > 0.) [ 1; 3; 5; 7 ]));
       let tally = Hashtbl.create 32 in
       List.iter
         (fun (_, _, _, r) ->
            List.iter
              (fun k ->
                 Hashtbl.replace
                   tally
                   k
                   (1 + Option.value ~default:0 (Hashtbl.find_opt tally k)))
              (List.filter (( <> ) "") (String.split_on_char ',' r.(8))))
         mine;
       Hashtbl.fold (fun k n l -> (n, k) :: l) tally []
       |> List.sort (fun a b -> compare b a)
       |> List.iter (fun (n, k) -> Printf.printf "  stopped by %s: %d\n" k n))
    worlds
;;

let () =
  match Array.to_list Sys.argv |> List.tl with
  | "freeze" :: seed :: file :: step ->
    let step_ms = Option.map int_of_string (List.nth_opt step 0) in
    (match freeze ?step_ms (int_of_string seed) with
     | Error e ->
       prerr_endline ("seed " ^ seed ^ ": " ^ e);
       exit 1
     | Ok m -> Out_channel.with_open_bin file (fun oc -> output_string oc (Mf.render m)))
  | "summary" :: files -> summary files
  | "blocked" :: files ->
    List.iter
      (fun file ->
         let m =
           Result.get_ok (Mf.parse (In_channel.with_open_bin file In_channel.input_all))
         in
         Printf.printf "%s\t%s\n%!" file (String.concat "; " (blocked m)))
      files
  | [ "judge"; seed; file; first; last ] ->
    let m =
      Result.get_ok (Mf.parse (In_channel.with_open_bin file In_channel.input_all))
    in
    let first = int_of_string first in
    let ns = List.init (int_of_string last - first + 1) (fun i -> first + i) in
    List.iter
      (fun (w : Mk.world) ->
         List.iter2
           (fun n s ->
              Printf.printf "%s\t%s\t%d\t%s" w.name seed n s.verdict;
              List.iter
                (fun (a, b) -> Printf.printf "\t%.4f\t%.4f" a b)
                [ s.net_s; s.s_b0; s.s_b1; s.beta ];
              Printf.printf "\t%s\n%!" (String.concat "," s.why))
           ns
           (studies m (int_of_string seed) w ns))
      worlds
  | _ ->
    prerr_endline
      "rt_path_main freeze SEED FILE [POOL_STEP_MS] | blocked FILE ... | judge SEED FILE \
       FIRST LAST";
    exit 2
;;
