type t =
  { by : string
  ; at_ns : int
  ; texts : (string * string) list
  }

let parse ~what ~schema ~hashes ~decision ~by ~at ~texts ~flags text =
  match Yojson.Safe.from_string text with
  | exception Yojson.Json_error _ -> Error [ what ^ " is not JSON" ]
  | `Assoc l ->
    let names = [ "schema"; "decision"; by; at ] @ List.map fst hashes @ texts @ flags in
    if List.sort compare (List.map fst l) <> List.sort compare names
    then Error [ what ^ " must have exactly the fields " ^ String.concat ", " names ]
    else (
      let faults = ref [] in
      let fault k why = faults := Printf.sprintf "%s: %s %s" what k why :: !faults in
      let expect k v why = if List.assoc k l <> v then fault k why in
      let words k =
        match List.assoc k l with
        | `String s when String.trim s <> "" -> s
        | _ ->
          fault k "is blank";
          ""
      in
      expect "schema" (`String schema) ("is not " ^ schema);
      expect "decision" (`String decision) ("is not " ^ decision);
      List.iter (fun (k, v) -> expect k (`String v) ("is not " ^ v)) hashes;
      List.iter (fun k -> expect k (`Bool true) "is not true") flags;
      let texts = List.map (fun k -> k, words k) texts in
      let by = words by in
      let at_ns =
        match List.assoc at l with
        | `String s when Ibit_sip.ns_of_rfc3339 s <> None ->
          Option.get (Ibit_sip.ns_of_rfc3339 s)
        | _ ->
          fault at "is not an RFC-3339 time";
          0
      in
      match List.rev !faults with
      | [] -> Ok { by; at_ns; texts }
      | l -> Error l)
  | _ -> Error [ what ^ " is not an object" ]
;;
