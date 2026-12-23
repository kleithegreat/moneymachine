(* rt_path_main freeze SEED FILE | blocked FILE ... | judge SEED FILE FIRST LAST
   One tab-separated line per study: world, archive, noise path, verdict, then mean and
   lower bound of net S, S-B0, S-B1 and beta, then what stopped it. *)

open Rt_path

let () =
  match Array.to_list Sys.argv |> List.tl with
  | [ "freeze"; seed; file ] ->
    (match freeze (int_of_string seed) with
     | Error e ->
       prerr_endline ("seed " ^ seed ^ ": " ^ e);
       exit 1
     | Ok m -> Out_channel.with_open_bin file (fun oc -> output_string oc (Mf.render m)))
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
      "rt_path_main freeze SEED FILE | blocked FILE ... | judge SEED FILE FIRST LAST";
    exit 2
;;
