type kind =
  | Count
  | Mean

type t =
  { hypothesis : Fz_event.hypothesis
  ; claim : string
  ; kind : kind
  ; registration : string
  ; registered : int option
  ; measured : int option
  ; data_through : int option
  ; source_sha256 : string option
  ; value : float
  ; error : float
  ; unresolved : float
  ; gate : float
  ; synthetic : bool
  }

type rejection = t

let columns =
  [ "hypothesis"
  ; "claim"
  ; "kind"
  ; "registration"
  ; "registered_on"
  ; "measured_on"
  ; "data_through"
  ; "source_sha256"
  ; "value"
  ; "standard_error"
  ; "unresolved"
  ; "gate"
  ; "synthetic"
  ]
;;

let header = String.concat "\t" columns
let refuse fmt = Printf.ksprintf (fun s -> raise (Fz_event.Refused s)) fmt

let hex64 s =
  String.length s = 64
  && String.for_all (fun c -> (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) s
;;

let parse_line ~at line =
  let cells = String.split_on_char '\t' line in
  if List.length cells <> List.length columns
  then refuse "%s: %d columns, expected %d" at (List.length cells) (List.length columns);
  let table = List.combine columns cells in
  let cell c =
    match List.assoc c table with
    | "" -> refuse "%s: %s is blank" at c
    | v -> v
  in
  let day c =
    match cell c with
    | "?" -> None
    | v ->
      (match Fz_event.day_of_string v with
       | Some d -> Some d
       | None -> refuse "%s: %s is not a date" at c)
  in
  let number ~signed c =
    let v = cell c in
    let body =
      if signed && String.length v > 1 && v.[0] = '-'
      then String.sub v 1 (String.length v - 1)
      else v
    in
    if String.for_all (fun ch -> (ch >= '0' && ch <= '9') || ch = '.') body
    then (
      match float_of_string_opt v with
      | Some x when Float.is_finite x -> x
      | Some _ | None -> refuse "%s: %s is not a number" at c)
    else refuse "%s: %s is not a number" at c
  in
  let data_through = day "data_through" in
  (match data_through with
   | Some d when Fz_event.protected d ->
     refuse "%s: data_through is inside the protected window" at
   | _ -> ());
  { hypothesis =
      (match Fz_event.hypothesis_of_name (cell "hypothesis") with
       | Some h -> h
       | None -> refuse "%s: unknown hypothesis" at)
  ; claim = cell "claim"
  ; kind =
      (match cell "kind" with
       | "count" -> Count
       | "mean" -> Mean
       | _ -> refuse "%s: kind is not count or mean" at)
  ; registration = cell "registration"
  ; registered = day "registered_on"
  ; measured = day "measured_on"
  ; data_through
  ; source_sha256 =
      (match cell "source_sha256" with
       | "?" -> None
       | v when hex64 v -> Some v
       | _ -> refuse "%s: source_sha256 is not 64 lowercase hex digits" at)
  ; value = number ~signed:true "value"
  ; error = number ~signed:false "standard_error"
  ; unresolved = number ~signed:false "unresolved"
  ; gate = number ~signed:true "gate"
  ; synthetic =
      (match cell "synthetic" with
       | "yes" -> true
       | "no" -> false
       | _ -> refuse "%s: synthetic must be yes or no" at)
  }
;;

let parse ~file text =
  match String.split_on_char '\n' text with
  | first :: rest when String.equal first header ->
    let n = List.length rest in
    List.concat
      (List.mapi
         (fun i line ->
            if String.equal line "" && i = n - 1
            then []
            else [ parse_line ~at:(Printf.sprintf "%s line %d" file (i + 2)) line ])
         rest)
  | _ -> refuse "%s: the header row is not the agreed one" file
;;

let admit ~events e =
  let mine = List.filter (fun (x : Fz_event.t) -> x.hypothesis = e.hypothesis) events in
  if e.synthetic
  then Error "the evidence is synthetic"
  else if List.exists (fun (x : Fz_event.t) -> x.synthetic) mine
  then Error "the events are synthetic"
  else if String.equal e.registration "?"
  then Error "no frozen registration is named"
  else (
    match e.registered, e.measured, e.data_through, e.source_sha256 with
    | Some r, Some m, Some d, Some _ ->
      if r >= m
      then Error "the gate was not frozen on an earlier date than the measurement"
      else if d > m
      then Error "the data run past the measurement date"
      else (
        match e.kind with
        | Mean when e.error <= 0. -> Error "a mean needs a standard error"
        | Mean when e.value +. (2.1280452341849 *. e.error) >= e.gate ->
          Error "the measured mean is still compatible with an effect worth having"
        | Count when e.value +. e.unresolved >= e.gate ->
          Error "the count reaches its gate, or could once unresolved units are settled"
        | Mean | Count -> Ok e)
    | _ -> Error "a date or the source hash is missing")
;;
