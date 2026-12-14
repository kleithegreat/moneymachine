open Core

type blinding_mode =
  | None_
  | Blinded_entities
  | Prospective_only
[@@deriving sexp, compare, equal]

let blinding_mode_of_string = function
  | "NONE" -> Ok None_
  | "BLINDED_ENTITIES" -> Ok Blinded_entities
  | "PROSPECTIVE_ONLY" -> Ok Prospective_only
  | other -> Error (sprintf "invalid blinding_mode: %S" other)
;;

let blinding_mode_to_string = function
  | None_ -> "NONE"
  | Blinded_entities -> "BLINDED_ENTITIES"
  | Prospective_only -> "PROSPECTIVE_ONLY"
;;

type pod_view =
  { pod_id : string
  ; allowed_sources : string list option
  ; allowed_licenses : string list option
  ; min_confidence : float
  ; min_quality : float
  ; blinding_mode : blinding_mode
  ; blind_salt : string
  }
[@@deriving sexp_of, equal]

let unit_interval name v =
  if Float.is_nan v || Float.( < ) v 0.0 || Float.( > ) v 1.0
  then Error (sprintf "%s must be in [0.0, 1.0], got %s" name (Float.to_string v))
  else Ok v
;;

let create
      ?allowed_sources
      ?allowed_licenses
      ?(min_confidence = 0.0)
      ?(min_quality = 0.0)
      ?(blinding_mode = None_)
      ?(blind_salt = "")
      pod_id
  =
  let open Result.Let_syntax in
  let%bind () =
    if String.is_empty pod_id then Error "pod_id must be nonempty" else Ok ()
  in
  let%bind min_confidence = unit_interval "min_confidence" min_confidence in
  let%map min_quality = unit_interval "min_quality" min_quality in
  { pod_id
  ; allowed_sources
  ; allowed_licenses
  ; min_confidence
  ; min_quality
  ; blinding_mode
  ; blind_salt
  }
;;

let create_exn
      ?allowed_sources
      ?allowed_licenses
      ?min_confidence
      ?min_quality
      ?blinding_mode
      ?blind_salt
      pod_id
  =
  match
    create
      ?allowed_sources
      ?allowed_licenses
      ?min_confidence
      ?min_quality
      ?blinding_mode
      ?blind_salt
      pod_id
  with
  | Ok v -> v
  | Error msg -> invalid_arg msg
;;

let pod_view_of_json (json : Yojson.Safe.t) =
  let open Result.Let_syntax in
  match json with
  | `Assoc fields ->
    let known =
      [ "pod_id"
      ; "allowed_sources"
      ; "allowed_licenses"
      ; "min_confidence"
      ; "min_quality"
      ; "blinding_mode"
      ; "blind_salt"
      ]
    in
    let%bind () =
      match
        List.find fields ~f:(fun (k, _) -> not (List.mem known k ~equal:String.equal))
      with
      | Some (k, _) -> Error (sprintf "unknown pod view field: %S" k)
      | None -> Ok ()
    in
    let field k = List.Assoc.find fields k ~equal:String.equal in
    let str k =
      match field k with
      | None -> Ok None
      | Some (`String s) -> Ok (Some s)
      | Some _ -> Error (sprintf "%s must be a string" k)
    in
    let num k =
      match field k with
      | None -> Ok None
      | Some (`Float f) -> Ok (Some f)
      | Some (`Int i) -> Ok (Some (Float.of_int i))
      | Some _ -> Error (sprintf "%s must be a number" k)
    in
    let strings k =
      match field k with
      | None | Some `Null -> Ok None
      | Some (`List items) ->
        List.map items ~f:(function
          | `String s -> Ok s
          | _ -> Error (sprintf "%s must contain only strings" k))
        |> Result.all
        |> Result.map ~f:Option.some
      | Some _ -> Error (sprintf "%s must be a list or null" k)
    in
    let%bind pod_id = str "pod_id" in
    let%bind pod_id = Result.of_option pod_id ~error:"pod_id is required" in
    let%bind allowed_sources = strings "allowed_sources" in
    let%bind allowed_licenses = strings "allowed_licenses" in
    let%bind min_confidence = num "min_confidence" in
    let%bind min_quality = num "min_quality" in
    let%bind blinding_mode =
      match%bind str "blinding_mode" with
      | None -> Ok None
      | Some s -> blinding_mode_of_string s |> Result.map ~f:Option.some
    in
    let%bind blind_salt = str "blind_salt" in
    create
      ?allowed_sources
      ?allowed_licenses
      ?min_confidence
      ?min_quality
      ?blinding_mode
      ?blind_salt
      pod_id
  | _ -> Error "pod view must be a JSON object"
;;

let pod_view_to_json v : Yojson.Safe.t =
  let strings = function
    | None -> `Null
    | Some l -> `List (List.map l ~f:(fun s -> `String s))
  in
  `Assoc
    [ "pod_id", `String v.pod_id
    ; "allowed_sources", strings v.allowed_sources
    ; "allowed_licenses", strings v.allowed_licenses
    ; "min_confidence", `Float v.min_confidence
    ; "min_quality", `Float v.min_quality
    ; "blinding_mode", `String (blinding_mode_to_string v.blinding_mode)
    ; "blind_salt", `String v.blind_salt
    ]
;;

module Blinder = struct
  type t = { key : string }

  let create ~salt = { key = salt }

  let pseudonym t ~prefix real_id =
    let mac = Digestif.SHA256.hmac_string ~key:t.key (prefix ^ ":" ^ real_id) in
    prefix ^ "_" ^ String.prefix (Digestif.SHA256.to_hex mac) 12
  ;;

  let entity_alias t id = pseudonym t ~prefix:"ENT" id
  let doc_alias t id = pseudonym t ~prefix:"DOC" id

  (* Python's \w is Unicode-aware. Counting every non-ASCII byte as a non-word
     character only adds word boundaries, so it can only add matches. *)
  let is_word c = Char.is_alphanum c || Char.equal c '_'

  let is_space c =
    match c with
    | ' ' | '\t' | '\n' | '\r' | '\011' | '\012' -> true
    | _ -> false
  ;;

  let code_points s = String.count s ~f:(fun c -> Char.to_int c land 0xC0 <> 0x80)

  (* Fold each code point to lower case where the upper and lower forms have
     the same UTF-8 length, so byte offsets in the folded copy stay valid. *)
  let fold s =
    let b = Bytes.of_string s in
    let n = Bytes.length b in
    let put2 i cp =
      Bytes.set b i (Char.of_int_exn (0xC0 lor (cp lsr 6)));
      Bytes.set b (i + 1) (Char.of_int_exn (0x80 lor (cp land 0x3F)))
    in
    let i = ref 0 in
    while !i < n do
      let c = Char.to_int (Bytes.get b !i) in
      if c < 0x80
      then (
        Bytes.set b !i (Char.lowercase (Char.of_int_exn c));
        incr i)
      else if c land 0xE0 = 0xC0 && !i + 1 < n
      then (
        let c2 = Char.to_int (Bytes.get b (!i + 1)) in
        let cp = ((c land 0x1F) lsl 6) lor (c2 land 0x3F) in
        let lower =
          if
            (cp >= 0xC0 && cp <= 0xDE && cp <> 0xD7)
            || (cp >= 0x391 && cp <= 0x3A9 && cp <> 0x3A2)
            || (cp >= 0x410 && cp <= 0x42F)
          then cp + 0x20
          else if cp >= 0x400 && cp <= 0x40F
          then cp + 0x50
          else if cp = 0x3C2
          then 0x3C3
          else if cp = 0x178
          then 0xFF
          else if
            ((cp >= 0x100 && cp <= 0x12F)
             || (cp >= 0x132 && cp <= 0x137)
             || (cp >= 0x14A && cp <= 0x177))
            && cp land 1 = 0
          then cp + 1
          else if
            ((cp >= 0x139 && cp <= 0x148) || (cp >= 0x179 && cp <= 0x17E))
            && cp land 1 = 1
          then cp + 1
          else cp
        in
        if lower <> cp then put2 !i lower;
        i := !i + 2)
      else incr i
    done;
    Bytes.to_string b
  ;;

  let word_before s i = i > 0 && is_word s.[i - 1]
  let word_at s i = i < String.length s && is_word s.[i]

  (* re.sub over a literal, case-insensitive pattern, optionally wrapped in \b. *)
  let replace_term text ~term ~alias =
    let bounded =
      (not (String.is_empty term))
      && Char.is_alphanum term.[0]
      && Char.is_alphanum term.[String.length term - 1]
    in
    let folded_text = fold text in
    let folded_term = fold term in
    let tlen = String.length term in
    let n = String.length text in
    let buf = Buffer.create n in
    let rec loop i last =
      if i + tlen > n
      then Buffer.add_substring buf text ~pos:last ~len:(n - last)
      else if
        String.is_substring_at folded_text ~pos:i ~substring:folded_term
        && ((not bounded) || ((not (word_before text i)) && not (word_at text (i + tlen))))
      then (
        Buffer.add_substring buf text ~pos:last ~len:(i - last);
        Buffer.add_string buf alias;
        loop (i + tlen) (i + tlen))
      else loop (i + 1) last
    in
    loop 0 0;
    Buffer.contents buf
  ;;

  let is_digit_at s i = i < String.length s && Char.is_digit s.[i]

  let digits_at s i k =
    let rec go j = j >= k || (is_digit_at s (i + j) && go (j + 1)) in
    go 0
  ;;

  (* Ends of \b(?:19|20)\d{2}(?:-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?Z?)?)?\b
     starting at [i], in the order a backtracking matcher tries them. *)
  let date_candidates s i =
    let n = String.length s in
    let at j c = j < n && Char.equal s.[j] c in
    if
      not
        ((at i '1' && at (i + 1) '9')
         || ((at i '2' && at (i + 1) '0') && digits_at s (i + 2) 2))
    then []
    else (
      let year_end = i + 4 in
      let with_z e = if at e 'Z' then [ e + 1; e ] else [ e ] in
      let time_part q =
        if
          (at q 'T' || at q ' ')
          && digits_at s (q + 1) 2
          && at (q + 3) ':'
          && digits_at s (q + 4) 2
        then (
          let r = q + 6 in
          let seconds =
            if at r ':' && digits_at s (r + 1) 2
            then (
              let sec_end = r + 3 in
              let fractions =
                if at sec_end '.'
                then (
                  let k = ref 0 in
                  while is_digit_at s (sec_end + 1 + !k) do
                    incr k
                  done;
                  List.concat_map (List.range ~stride:(-1) !k 0) ~f:(fun k ->
                    with_z (sec_end + 1 + k)))
                else []
              in
              fractions @ with_z sec_end)
            else []
          in
          seconds @ with_z r)
        else []
      in
      let date_part =
        if
          at year_end '-'
          && digits_at s (year_end + 1) 2
          && at (year_end + 3) '-'
          && digits_at s (year_end + 4) 2
        then (
          let q = year_end + 6 in
          time_part q @ [ q ])
        else []
      in
      date_part @ [ year_end ])
  ;;

  let mask_dates_in text =
    let n = String.length text in
    let buf = Buffer.create n in
    let rec loop i last =
      if i >= n
      then Buffer.add_substring buf text ~pos:last ~len:(n - last)
      else (
        let ends = if word_before text i then [] else date_candidates text i in
        match List.find ends ~f:(fun e -> not (word_at text e)) with
        | Some e ->
          Buffer.add_substring buf text ~pos:last ~len:(i - last);
          Buffer.add_string buf "[DATE]";
          loop e e
        | None -> loop (i + 1) last)
    in
    loop 0 0;
    Buffer.contents buf
  ;;

  let redact_text ?(mask_dates = true) ?(extra_terms = []) t ~entity_aliases text =
    let aliases = Pyfmt.dict_of_pairs entity_aliases in
    let long_enough term = code_points (String.strip ~drop:is_space term) >= 2 in
    let terms =
      List.filter aliases ~f:(fun (term, _) -> long_enough term)
      @ List.filter_map extra_terms ~f:(fun term ->
        if long_enough term && not (List.Assoc.mem aliases term ~equal:String.equal)
        then Some (term, pseudonym t ~prefix:"TERM" term)
        else None)
    in
    let ordered =
      List.stable_sort terms ~compare:(fun (a, _) (b, _) ->
        Int.compare (code_points b) (code_points a))
    in
    let out =
      List.fold ordered ~init:text ~f:(fun acc (term, alias) ->
        replace_term acc ~term ~alias)
    in
    if mask_dates then mask_dates_in out else out
  ;;
end
