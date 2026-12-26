(* The registered H-1 detector, matching, statistics, costs, labels, verdict and judge are
   the bytes of main 6298f579, where Wave 26 began. The diagnostics here sit beside them. If
   one of these files has to change, that is a decision about H-1: change its line in
   registered.sha256 in the same commit, and say why. *)

let () =
  let lines =
    In_channel.with_open_bin "registered.sha256" In_channel.input_all
    |> String.split_on_char '\n'
    |> List.filter (( <> ) "")
  in
  let differ =
    List.filter
      (fun l ->
         let want = String.sub l 0 64
         and file = String.sub l 66 (String.length l - 66) in
         let text =
           In_channel.with_open_bin (Filename.concat ".." file) In_channel.input_all
         in
         Digestif.SHA256.(to_hex (digest_string text)) <> want)
      lines
  in
  List.iter (fun l -> prerr_endline ("changed since 6298f579: " ^ l)) differ;
  if List.length lines <> 24 || differ <> [] then exit 1;
  print_endline "ok   24 registered files are unchanged"
;;
