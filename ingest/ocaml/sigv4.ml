(* AWS Signature Version 4 for S3 GET requests (UNSIGNED-PAYLOAD is not used: a GET's payload hash is that of
   the empty string). *)

type credentials =
  { access_key : string
  ; secret_key : string
  ; session_token : string option
  }

let sha256_hex s = Digestif.SHA256.(to_hex (digest_string s))
let hmac key s = Digestif.SHA256.(to_raw_string (hmac_string ~key s))
let empty_sha256 = sha256_hex ""

(* RFC 3986 percent-encoding of everything but the unreserved characters; '/' kept only in a path. *)
let uri_encode ?(keep_slash = false) s =
  let b = Buffer.create (String.length s * 3) in
  String.iter
    (fun c ->
       match c with
       | 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '_' | '.' | '~' ->
         Buffer.add_char b c
       | '/' when keep_slash -> Buffer.add_char b c
       | c -> Printf.bprintf b "%%%02X" (Char.code c))
    s;
  Buffer.contents b
;;

let amz_date t =
  let tm = Unix.gmtime t in
  Printf.sprintf
    "%04d%02d%02dT%02d%02d%02dZ"
    (tm.tm_year + 1900)
    (tm.tm_mon + 1)
    tm.tm_mday
    tm.tm_hour
    tm.tm_min
    tm.tm_sec
;;

(* The headers to send with a GET of [host][path] and [query] at [time]: the caller's [headers] (lowercase
   names) plus host, x-amz-date, x-amz-content-sha256, any session token, and Authorization. *)
let sign ~credentials ~region ~service ~host ~path ~query ~headers ~time =
  let date = amz_date time in
  let day = String.sub date 0 8 in
  let headers =
    [ "host", host; "x-amz-content-sha256", empty_sha256; "x-amz-date", date ]
    @ Option.fold
        ~none:[]
        ~some:(fun t -> [ "x-amz-security-token", t ])
        credentials.session_token
    @ headers
    |> List.map (fun (k, v) -> String.lowercase_ascii k, String.trim v)
    |> List.sort (fun (a, _) (b, _) -> String.compare a b)
  in
  let canonical_query =
    List.map (fun (k, v) -> uri_encode k, uri_encode v) query
    |> List.sort compare
    |> List.map (fun (k, v) -> k ^ "=" ^ v)
    |> String.concat "&"
  in
  let signed = String.concat ";" (List.map fst headers) in
  let canonical =
    String.concat
      "\n"
      [ "GET"
      ; uri_encode ~keep_slash:true path
      ; canonical_query
      ; String.concat "" (List.map (fun (k, v) -> k ^ ":" ^ v ^ "\n") headers)
      ; signed
      ; empty_sha256
      ]
  in
  let scope = String.concat "/" [ day; region; service; "aws4_request" ] in
  let to_sign =
    String.concat "\n" [ "AWS4-HMAC-SHA256"; date; scope; sha256_hex canonical ]
  in
  let key =
    List.fold_left
      hmac
      ("AWS4" ^ credentials.secret_key)
      [ day; region; service; "aws4_request" ]
  in
  let signature = Digestif.SHA256.(to_hex (hmac_string ~key to_sign)) in
  let authorization =
    Printf.sprintf
      "AWS4-HMAC-SHA256 Credential=%s/%s, SignedHeaders=%s, Signature=%s"
      credentials.access_key
      scope
      signed
      signature
  in
  List.filter (fun (k, _) -> k <> "host") headers @ [ "authorization", authorization ]
;;

(* Credentials as boto3's default chain finds them in the common cases: the environment, then the shared
   credentials file's profile ($AWS_PROFILE, else "default"). SSO, assumed roles and instance metadata are
   not read. *)
(* An empty value is no value: an empty session token must not be sent, and an empty key is no key. *)
let nonempty = function
  | Some v when String.trim v <> "" -> Some (String.trim v)
  | _ -> None
;;

let credentials_from_env () =
  let env = Sys.getenv_opt in
  match env "AWS_ACCESS_KEY_ID", env "AWS_SECRET_ACCESS_KEY" with
  | Some a, Some s when a <> "" && s <> "" ->
    { access_key = a; secret_key = s; session_token = nonempty (env "AWS_SESSION_TOKEN") }
  | _ ->
    let file =
      match env "AWS_SHARED_CREDENTIALS_FILE" with
      | Some f -> f
      | None -> Filename.concat (Option.value (env "HOME") ~default:"") ".aws/credentials"
    in
    let profile = Option.value (env "AWS_PROFILE") ~default:"default" in
    let lines =
      if Sys.file_exists file
      then String.split_on_char '\n' (In_channel.with_open_bin file In_channel.input_all)
      else []
    in
    let _, found =
      List.fold_left
        (fun (section, acc) l ->
           let l = String.trim l in
           if String.starts_with ~prefix:"[" l && String.ends_with ~suffix:"]" l
           then String.trim (String.sub l 1 (String.length l - 2)), acc
           else (
             match String.index_opt l '=' with
             | Some i when section = profile ->
               ( section
               , ( String.trim (String.sub l 0 i)
                 , String.trim (String.sub l (i + 1) (String.length l - i - 1)) )
                 :: acc )
             | _ -> section, acc))
        ("", [])
        lines
    in
    let get k = nonempty (List.assoc_opt k found) in
    (match get "aws_access_key_id", get "aws_secret_access_key" with
     | Some a, Some s ->
       { access_key = a; secret_key = s; session_token = get "aws_session_token" }
     | _ ->
       failwith
         (Printf.sprintf
            "no AWS credentials in the environment or profile %s of %s"
            profile
            file))
;;
