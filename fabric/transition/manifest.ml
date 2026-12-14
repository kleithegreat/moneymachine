(* Scientific vs. operational manifest identity split. Interface: manifest.mli. *)

type scientific =
  { model : string
  ; briefs : (string * string) list
  ; tool_surface : string list
  ; scoring : string
  ; allowlist : string list
  }

type operational =
  { commit : string
  ; image : string
  }

type t =
  { scientific : scientific
  ; operational : operational
  }

type error =
  | Empty_field of string
  | Empty_briefs
  | Duplicate_entry of string * string
  | Canonical_error of Ledger.error
  | Invalid_manifest of string

let error_to_string = function
  | Empty_field field -> Printf.sprintf "manifest field %s must be non-empty" field
  | Empty_briefs -> "manifest field briefs must contain at least one entry"
  | Duplicate_entry (field, item) ->
    Printf.sprintf "manifest field %s contains duplicate entry: %s" field item
  | Canonical_error e -> "canonical JSON error: " ^ Ledger.error_to_string e
  | Invalid_manifest msg -> "invalid manifest: " ^ msg
;;

let schema_id = "ablation-manifest/1"

let require_non_empty field value =
  if String.trim value = "" then Error (Empty_field field) else Ok value
;;

let canonical_string_list field items =
  let rec check_non_empty = function
    | [] -> Ok ()
    | x :: rest ->
      if String.trim x = "" then Error (Empty_field field) else check_non_empty rest
  in
  match check_non_empty items with
  | Error _ as e -> e
  | Ok () ->
    let sorted = List.sort String.compare items in
    let rec check_unique = function
      | a :: (b :: _ as rest) ->
        if a = b then Error (Duplicate_entry (field, a)) else check_unique rest
      | _ -> Ok sorted
    in
    check_unique sorted
;;

let canonical_briefs briefs =
  if briefs = []
  then Error Empty_briefs
  else (
    let rec check_entries = function
      | [] -> Ok ()
      | (k, v) :: rest ->
        if String.trim k = ""
        then Error (Empty_field "briefs.key")
        else if String.trim v = ""
        then Error (Empty_field ("briefs." ^ k))
        else check_entries rest
    in
    match check_entries briefs with
    | Error _ as e -> e
    | Ok () ->
      let sorted = List.sort (fun (a, _) (b, _) -> String.compare a b) briefs in
      let rec check_unique = function
        | (a, _) :: ((b, _) :: _ as rest) ->
          if a = b then Error (Duplicate_entry ("briefs", a)) else check_unique rest
        | _ -> Ok sorted
      in
      check_unique sorted)
;;

let encode_canonical json =
  match Ledger.Impl.canonical_json json with
  | Ok s -> Ok s
  | Error e -> Error (Canonical_error e)
;;

let ( let* ) = Result.bind

let scientific_to_json (s : scientific) =
  let* model = require_non_empty "model" s.model in
  let* scoring = require_non_empty "scoring" s.scoring in
  let* briefs = canonical_briefs s.briefs in
  let* tool_surface = canonical_string_list "tool_surface" s.tool_surface in
  let* allowlist = canonical_string_list "allowlist" s.allowlist in
  let json =
    `Assoc
      [ "allowlist", `List (List.map (fun x -> `String x) allowlist)
      ; "briefs", `Assoc (List.map (fun (k, v) -> k, `String v) briefs)
      ; "model", `String model
      ; "scoring", `String scoring
      ; "tool_surface", `List (List.map (fun x -> `String x) tool_surface)
      ]
  in
  let* _ = encode_canonical json in
  Ok json
;;

let scientific_json (s : scientific) =
  let* json = scientific_to_json s in
  encode_canonical json
;;

let scientific_digest (s : scientific) =
  let* raw = scientific_json s in
  Ok (Ledger.Impl.sha256_hex raw)
;;

let operational_to_json (o : operational) =
  let* commit = require_non_empty "commit" o.commit in
  let* image = require_non_empty "image" o.image in
  let json = `Assoc [ "commit", `String commit; "image", `String image ] in
  let* _ = encode_canonical json in
  Ok json
;;

let operational_json (o : operational) =
  let* json = operational_to_json o in
  encode_canonical json
;;

let digest (m : t) =
  let* _ = operational_to_json m.operational in
  scientific_digest m.scientific
;;

let to_json (m : t) =
  let* sci_json = scientific_to_json m.scientific in
  let* sci_raw = encode_canonical sci_json in
  let sci_digest = Ledger.Impl.sha256_hex sci_raw in
  let* op_json = operational_to_json m.operational in
  let json =
    `Assoc
      [ "operational", op_json
      ; "schema", `String schema_id
      ; "scientific", sci_json
      ; "scientific_digest", `String sci_digest
      ]
  in
  let* _ = encode_canonical json in
  Ok json
;;

let canonical_json (m : t) =
  let* json = to_json m in
  encode_canonical json
;;

let field_of_assoc name kv =
  match List.assoc_opt name kv with
  | Some v -> Ok v
  | None -> Error (Invalid_manifest ("missing field: " ^ name))
;;

let expect_assoc label = function
  | `Assoc kv -> Ok kv
  | _ -> Error (Invalid_manifest (label ^ " must be a JSON object"))
;;

let expect_string label = function
  | `String s -> Ok s
  | _ -> Error (Invalid_manifest (label ^ " must be a JSON string"))
;;

let expect_string_list label = function
  | `List xs ->
    let rec go acc = function
      | [] -> Ok (List.rev acc)
      | `String s :: rest -> go (s :: acc) rest
      | _ -> Error (Invalid_manifest (label ^ " must be a list of strings"))
    in
    go [] xs
  | _ -> Error (Invalid_manifest (label ^ " must be a JSON list"))
;;

let expect_briefs = function
  | `Assoc kv ->
    let rec go acc = function
      | [] -> Ok (List.rev acc)
      | (k, `String v) :: rest -> go ((k, v) :: acc) rest
      | (k, _) :: _ -> Error (Invalid_manifest ("briefs." ^ k ^ " must be a JSON string"))
    in
    go [] kv
  | _ -> Error (Invalid_manifest "briefs must be a JSON object")
;;

let check_known_keys label allowed kv =
  match List.find_opt (fun (k, _) -> not (List.mem k allowed)) kv with
  | None -> Ok ()
  | Some (k, _) -> Error (Invalid_manifest (label ^ " has unexpected field: " ^ k))
;;

let of_json json =
  let* _ = encode_canonical json in
  let* root = expect_assoc "manifest" json in
  let* () =
    check_known_keys
      "manifest"
      [ "schema"; "scientific"; "scientific_digest"; "operational" ]
      root
  in
  let* schema_v = field_of_assoc "schema" root in
  let* schema = expect_string "schema" schema_v in
  if schema <> schema_id
  then Error (Invalid_manifest ("unexpected schema: " ^ schema))
  else
    let* sci_v = field_of_assoc "scientific" root in
    let* sci_kv = expect_assoc "scientific" sci_v in
    let* () =
      check_known_keys
        "scientific"
        [ "model"; "briefs"; "tool_surface"; "scoring"; "allowlist" ]
        sci_kv
    in
    let* model_v = field_of_assoc "model" sci_kv in
    let* model = expect_string "scientific.model" model_v in
    let* briefs_v = field_of_assoc "briefs" sci_kv in
    let* briefs = expect_briefs briefs_v in
    let* tools_v = field_of_assoc "tool_surface" sci_kv in
    let* tool_surface = expect_string_list "scientific.tool_surface" tools_v in
    let* scoring_v = field_of_assoc "scoring" sci_kv in
    let* scoring = expect_string "scientific.scoring" scoring_v in
    let* allow_v = field_of_assoc "allowlist" sci_kv in
    let* allowlist = expect_string_list "scientific.allowlist" allow_v in
    let* op_v = field_of_assoc "operational" root in
    let* op_kv = expect_assoc "operational" op_v in
    let* () = check_known_keys "operational" [ "commit"; "image" ] op_kv in
    let* commit_v = field_of_assoc "commit" op_kv in
    let* commit = expect_string "operational.commit" commit_v in
    let* image_v = field_of_assoc "image" op_kv in
    let* image = expect_string "operational.image" image_v in
    let* digest_v = field_of_assoc "scientific_digest" root in
    let* claimed_digest = expect_string "scientific_digest" digest_v in
    let m =
      { scientific = { model; briefs; tool_surface; scoring; allowlist }
      ; operational = { commit; image }
      }
    in
    let* computed_digest = digest m in
    if computed_digest <> claimed_digest
    then
      Error
        (Invalid_manifest
           (Printf.sprintf
              "scientific_digest mismatch: claimed %s, computed %s"
              claimed_digest
              computed_digest))
    else Ok m
;;

let same_scientific_identity a b =
  let* da = digest a in
  let* db = digest b in
  Ok (String.equal da db)
;;
