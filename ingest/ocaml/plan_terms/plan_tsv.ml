exception Refused of string

let refuse fmt = Printf.ksprintf (fun m -> raise (Refused m)) fmt

let row cells =
  String.concat
    "\t"
    (List.map
       (fun c ->
          if c = "" then "?" else String.map (fun x -> if x < ' ' then ' ' else x) c)
       cells)
  ^ "\n"
;;

let parse ~what ~header ~key text =
  let lines = String.split_on_char '\n' text in
  let lines =
    match List.rev lines with
    | "" :: r -> List.rev r
    | _ -> lines
  in
  match lines with
  | [] -> refuse "%s: empty file" what
  | h :: rest ->
    if h <> String.concat "\t" header
    then refuse "%s: header must be: %s" what (String.concat " " header);
    let seen = Hashtbl.create 64 in
    List.mapi
      (fun i line ->
         let n = i + 2 in
         let cells = Array.of_list (String.split_on_char '\t' line) in
         if Array.length cells <> List.length header
         then
           refuse
             "%s line %d: %d fields, expected %d"
             what
             n
             (Array.length cells)
             (List.length header);
         Array.iter
           (fun c ->
              if String.trim c = "" then refuse "%s line %d: blank field (write ?)" what n;
              if String.exists (fun x -> x < ' ') c
              then refuse "%s line %d: control character" what n)
           cells;
         let k = List.map (fun j -> cells.(j)) key in
         if Hashtbl.mem seen k then refuse "%s line %d: repeated key" what n;
         Hashtbl.replace seen k ();
         cells)
      rest
;;

let date ~what s =
  match Plan_date.of_string s with
  | None -> refuse "%s: not a YYYY-MM-DD date" what
  | Some d when d >= Plan_date.protected_from ->
    refuse "%s: on or after 2026-11-01, the protected window" what
  | Some d -> d
;;

let instant ~what s =
  match Plan_date.instant_of_string s with
  | None -> refuse "%s: not a YYYY-MM-DDTHH:MM:SSZ time" what
  | Some i when i >= Plan_date.protected_instant ->
    refuse "%s: reaches 2026-11-01, the protected window" what
  | Some i -> i
;;
