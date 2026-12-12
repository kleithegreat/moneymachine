open Core

let field obj key =
  match obj with
  | `Assoc pairs ->
    (match
       List.filter_map pairs ~f:(fun (k, v) -> Option.some_if (String.equal k key) v)
     with
     | [ x ] -> x
     | _ -> failwith ("missing or duplicate field: " ^ key))
  | _ -> failwith "expected object"
;;

let text = function
  | `String s -> s
  | _ -> failwith "expected string"
;;

let decimal x =
  let s = text x in
  let digits s = (not (String.is_empty s)) && String.for_all s ~f:Char.is_digit in
  let unsigned = Option.value (String.chop_prefix s ~prefix:"-") ~default:s in
  (match String.split unsigned ~on:'.' with
   | [ a ] when digits a -> ()
   | [ a; b ] when digits a && digits b -> ()
   | _ -> failwith "invalid decimal");
  let v = Float.of_string s in
  if not (Float.is_finite v) then failwith "nonfinite";
  v
;;

let date s =
  let d = Date.of_string s in
  if not (String.equal s (Date.to_string d)) then failwith "expected ISO date";
  d
;;

let decode ~feed ~received_date raw =
  try
    let receipt = date received_date in
    let body = Yojson.Safe.from_string raw in
    let rows, extract =
      match feed with
      | "boc-fx" ->
        ( field body "observations"
        , fun row ->
            let fx series unit =
              let v = decimal (field (field row series) "v") in
              if Float.(v <= 0.) then failwith "nonpositive FX";
              series, unit, v
            in
            ( date (text (field row "d"))
            , [ fx "FXUSDCAD" "CAD/USD"; fx "FXEURCAD" "CAD/EUR" ] ) )
      | "bcb-selic" ->
        ( body
        , fun row ->
            let d =
              match String.split (text (field row "data")) ~on:'/' with
              | [ d; m; y ] -> date (y ^ "-" ^ m ^ "-" ^ d)
              | _ -> failwith "expected DD/MM/YYYY"
            in
            ( d
            , [ "selic_effective", "PERCENT_PER_BUSINESS_DAY", decimal (field row "valor")
              ] ) )
      | _ -> failwith "unknown daily series"
    in
    let rows =
      match rows with
      | `List (_ :: _ as rows) when List.length rows <= 5 -> List.map rows ~f:extract
      | _ -> failwith "expected one to five dates"
    in
    if List.contains_dup (List.map rows ~f:fst) ~compare:Date.compare
    then failwith "duplicate date";
    let points =
      List.concat_map rows ~f:(fun (d, values) ->
        if Date.(d > receipt) then failwith "date after receipt";
        List.map values ~f:(fun (metric, unit, v) ->
          `Assoc
            [ "event_time", `String (Date.to_string d ^ "T00:00:00Z")
            ; "metric", `String metric
            ; "unit", `String unit
            ; "value_num", `Float v
            ]))
    in
    Ok (`List points)
  with
  | _ -> Error "invalid daily observation snapshot"
;;
