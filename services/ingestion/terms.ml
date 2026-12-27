(* Source catalog metadata and pragmatic license classification from [venue/sources.toml] (ingest/terms.py,
   wiki/adrs/0003-pragmatic-licensing-metadata.md): six explicit license classes, defaulting to
   PERSONAL_RESEARCH, and the host allowlists derived from the terms records. *)

let registry_path = "venue/sources.toml"

let license_classes =
  [ "PUBLIC_DOMAIN"
  ; "CC_BY"
  ; "PERSONAL_RESEARCH"
  ; "NON_COMMERCIAL"
  ; "COMMERCIAL_API"
  ; "RESTRICTED_INTERNAL"
  ]
;;

let public_domain_sources =
  [ "treasury"
  ; "treasury-yields"
  ; "sec"
  ; "bls"
  ; "bea"
  ; "eia"
  ; "cftc"
  ; "fed"
  ; "fed-ddp"
  ; "nyfed"
  ; "philadelphia-fed-rtdsm"
  ; "nws"
  ; "openfda"
  ; "gdelt"
  ; "ecb"
  ; "bis"
  ]
;;

(* The registry's top-level entries, in file order. *)
let registry ?(path = registry_path) () =
  match Otoml.Parser.from_file_result path with
  | Ok (Otoml.TomlTable kv | Otoml.TomlInlineTable kv) -> kv
  | Ok _ -> []
  | Error e -> failwith (Printf.sprintf "%s: %s" path e)
;;

let as_table = function
  | Otoml.TomlTable kv | Otoml.TomlInlineTable kv -> Some kv
  | _ -> None
;;

let section reg name = Option.bind (List.assoc_opt name reg) as_table

(* Python's [str] of a TOML value, for the quote and notes a classification searches. *)
let rec py_str = function
  | Otoml.TomlString s -> s
  | Otoml.TomlInteger i -> string_of_int i
  | Otoml.TomlFloat f -> Pyjson.repr_float f
  | Otoml.TomlBoolean b -> if b then "True" else "False"
  | Otoml.TomlOffsetDateTime s
  | Otoml.TomlLocalDateTime s
  | Otoml.TomlLocalDate s
  | Otoml.TomlLocalTime s -> s
  | Otoml.TomlArray l | Otoml.TomlTableArray l ->
    "[" ^ String.concat ", " (List.map py_str l) ^ "]"
  | Otoml.TomlTable kv | Otoml.TomlInlineTable kv ->
    "{"
    ^ String.concat
        ", "
        (List.map (fun (k, v) -> Pyjson.repr_string k ^ ": " ^ py_str v) kv)
    ^ "}"
;;

(* Python truthiness of a TOML value. *)
let truthy = function
  | Otoml.TomlBoolean b -> b
  | Otoml.TomlString s -> s <> ""
  | Otoml.TomlInteger i -> i <> 0
  | Otoml.TomlFloat f -> f <> 0.
  | Otoml.TomlArray l | Otoml.TomlTableArray l -> l <> []
  | Otoml.TomlTable kv | Otoml.TomlInlineTable kv -> kv <> []
  | Otoml.TomlOffsetDateTime _
  | Otoml.TomlLocalDateTime _
  | Otoml.TomlLocalDate _
  | Otoml.TomlLocalTime _ -> true
;;

(* A section's [terms] records; anything that is not a table is skipped, as terms.py skips it. *)
let terms_of kv =
  match List.assoc_opt "terms" kv with
  | Some (Otoml.TomlArray l | Otoml.TomlTableArray l) -> List.filter_map as_table l
  | _ -> []
;;

(* [source] itself if it names a section, else the longest section name it extends with "-" or "_". *)
let resolve_source_key source reg =
  if Option.is_some (section reg source)
  then source
  else
    List.fold_left
      (fun best (name, v) ->
         let extends =
           Option.is_some (as_table v)
           && (String.starts_with ~prefix:(name ^ "-") source
               || String.starts_with ~prefix:(name ^ "_") source)
         in
         match best with
         | Some b when not (extends && String.length name > String.length b) -> best
         | _ -> if extends then Some name else best)
      None
      reg
    |> Option.value ~default:source
;;

let contains s sub =
  let n = String.length s
  and m = String.length sub in
  let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
  go 0
;;

let classify reg source =
  let resolved = resolve_source_key source reg in
  let sec = section reg resolved in
  let declared =
    match Option.bind sec (List.assoc_opt "license_class") with
    | Some (Otoml.TomlString c) when List.mem c license_classes -> Some c
    | _ -> None
  in
  match declared, sec with
  | Some c, _ -> c
  | None, _
    when List.mem source public_domain_sources || List.mem resolved public_domain_sources
    -> "PUBLIC_DOMAIN"
  | None, None -> "PERSONAL_RESEARCH"
  | None, Some kv ->
    let field t k = Option.fold ~none:"" ~some:py_str (List.assoc_opt k t) in
    (* Only ASCII needles are searched, so ASCII lowercasing finds what Python's [str.lower] finds. *)
    let text =
      String.lowercase_ascii
        (String.concat
           " "
           (List.map (fun t -> field t "quote" ^ " " ^ field t "notes") (terms_of kv)))
    in
    if contains text "cc by" || contains text "cc-by" || contains text "cc0"
    then "CC_BY"
    else "PERSONAL_RESEARCH"
;;

(* The license class of [source], defaulting to PERSONAL_RESEARCH. *)
let license_class ?path source = classify (registry ?path ()) source

(* The host[/prefix] entries of [source] (every source if none), only those marked for retrieval if
   [retrieval], and only from sources whose class is in [allowed_licenses]; sorted. *)
let allowlist ?source ?(retrieval = false) ?allowed_licenses ?path () =
  let reg = registry ?path () in
  List.concat_map
    (fun (name, v) ->
       match as_table v with
       | None -> []
       | Some _ when Option.fold ~none:false ~some:(fun s -> s <> name) source -> []
       | Some _
         when Option.fold
                ~none:false
                ~some:(fun allowed -> not (List.mem (classify reg name) allowed))
                allowed_licenses -> []
       | Some kv ->
         List.filter_map
           (fun t ->
              match List.assoc_opt "host" t with
              | Some (Otoml.TomlString host)
                when host <> ""
                     && ((not retrieval)
                         || Option.fold
                              ~none:false
                              ~some:truthy
                              (List.assoc_opt "retrieval" t)) -> Some host
              | _ -> None)
           (terms_of kv))
    reg
  |> List.sort_uniq String.compare
;;

(* Whether some entry covers this host and path: a bare host covers all of it, [host/prefix] only that prefix. *)
let admits entries host path =
  List.exists
    (fun e ->
       e = host
       || (String.starts_with ~prefix:(host ^ "/") e
           && String.starts_with ~prefix:e (host ^ path)))
    entries
;;
