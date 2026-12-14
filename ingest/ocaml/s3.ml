(* The two S3 calls the archive makes, on a requester-pays bucket: ListObjectsV2 pages and GetObject. *)

type obj =
  { key : string
  ; size : int
  }

type page =
  { contents : obj list
  ; truncated : bool
  ; next_token : string option
  }

(* [get_object] returns the bytes, or the S3 error code (botocore's [ClientError] code). [list_objects]
   raises [Failure] on an error, as boto3's call raises. *)
type client =
  { list_objects : prefix:string -> token:string option -> page
  ; get_object : key:string -> (string, string) result
  }

(* Text of the elements named by [path] (outermost first) in an XML document, in document order. *)
let texts path xml =
  let i = Xmlm.make_input ~strip:false (`String (0, xml)) in
  let out = ref [] in
  let rec go stack buf =
    if not (Xmlm.eoi i)
    then (
      match Xmlm.input i with
      | `El_start ((_, name), _) -> go (name :: stack) (Buffer.create 16)
      | `Data d ->
        Buffer.add_string buf d;
        go stack buf
      | `El_end ->
        if List.rev stack = path then out := Buffer.contents buf :: !out;
        go
          (match stack with
           | _ :: s -> s
           | [] -> [])
          (Buffer.create 16)
      | `Dtd _ -> go stack buf)
  in
  go [] (Buffer.create 16);
  List.rev !out
;;

(* A ListBucketResult's objects, whether it is truncated, and its continuation token. *)
let parse_listing xml =
  let i = Xmlm.make_input ~strip:false (`String (0, xml)) in
  let contents = ref [] in
  let truncated = ref false in
  let next = ref None in
  let rec go stack buf key size =
    if not (Xmlm.eoi i)
    then (
      match Xmlm.input i with
      | `El_start ((_, name), _) -> go (name :: stack) (Buffer.create 16) key size
      | `Data d ->
        Buffer.add_string buf d;
        go stack buf key size
      | `El_end ->
        let text = Buffer.contents buf in
        let key, size =
          match stack with
          | [ "Key"; "Contents"; "ListBucketResult" ] -> Some text, size
          | [ "Size"; "Contents"; "ListBucketResult" ] ->
            key, Some (int_of_string (String.trim text))
          | [ "Contents"; "ListBucketResult" ] ->
            (match key, size with
             | Some k, Some s -> contents := { key = k; size = s } :: !contents
             | _ -> failwith "S3 listing: an object without its key or size");
            None, None
          | [ "IsTruncated"; "ListBucketResult" ] ->
            truncated := String.trim text = "true";
            key, size
          | [ "NextContinuationToken"; "ListBucketResult" ] ->
            next := Some text;
            key, size
          | _ -> key, size
        in
        go
          (match stack with
           | _ :: s -> s
           | [] -> [])
          (Buffer.create 16)
          key
          size
      | `Dtd _ -> go stack buf key size)
  in
  go [] (Buffer.create 16) None None;
  { contents = List.rev !contents; truncated = !truncated; next_token = !next }
;;

(* An S3 error document's code, or the HTTP status when it has none (as botocore names it). *)
let error_code status body =
  match texts [ "Error"; "Code" ] body with
  | code :: _ when code <> "" -> code
  | _ | (exception Xmlm.Error _) -> string_of_int status
;;

let retryable status code =
  status = 429
  || status >= 500
  || List.mem
       code
       [ "SlowDown"
       ; "Throttling"
       ; "ThrottlingException"
       ; "RequestTimeout"
       ; "InternalError"
       ]
;;

let ca_file () =
  Option.value
    (Sys.getenv_opt "SSL_CERT_FILE")
    ~default:"/etc/ssl/certs/ca-certificates.crt"
;;

let perform url headers =
  let h = Curl.init () in
  Fun.protect
    ~finally:(fun () -> Curl.cleanup h)
    (fun () ->
       let buf = Buffer.create 65536 in
       Curl.set_url h url;
       Curl.set_protocols h [ Curl.CURLPROTO_HTTPS ];
       Curl.set_followlocation h false;
       Curl.set_nosignal h true;
       Curl.set_connecttimeout h 60;
       Curl.set_lowspeedlimit h 1;
       Curl.set_lowspeedtime h 60;
       Curl.set_sslverifypeer h true;
       Curl.set_sslverifyhost h Curl.SSLVERIFYHOST_HOSTNAME;
       Curl.set_cainfo h (ca_file ());
       Curl.set_httpheader
         h
         (List.map (fun (k, v) -> k ^ ": " ^ v) headers @ [ "Expect:" ]);
       Curl.set_writefunction h (fun s ->
         Buffer.add_string buf s;
         String.length s);
       Curl.perform h;
       Curl.get_responsecode h, Buffer.contents buf)
;;

(* A signed requester-pays GET, retried as botocore's legacy mode retries: up to 5 attempts on throttling, a
   5xx or a transport error, after a random delay below 2^(attempt-1) seconds. *)
let request ~credentials ~region ~bucket ~path ~query =
  let host = Printf.sprintf "%s.s3.%s.amazonaws.com" bucket region in
  let url =
    Printf.sprintf
      "https://%s%s%s"
      host
      (Sigv4.uri_encode ~keep_slash:true path)
      (match query with
       | [] -> ""
       | q ->
         "?"
         ^ String.concat
             "&"
             (List.map (fun (k, v) -> Sigv4.uri_encode k ^ "=" ^ Sigv4.uri_encode v) q))
  in
  let rec attempt n =
    let headers =
      Sigv4.sign
        ~credentials
        ~region
        ~service:"s3"
        ~host
        ~path
        ~query
        ~headers:[ "x-amz-request-payer", "requester" ]
        ~time:(Unix.gettimeofday ())
    in
    let again () =
      Unix.sleepf (Random.float (2. ** float_of_int (n - 1)));
      attempt (n + 1)
    in
    match perform url headers with
    | status, body when status = 200 -> Ok body
    | status, body ->
      let code = error_code status body in
      if n < 5 && retryable status code then again () else Error code
    | exception Curl.CurlException (_, _, msg) ->
      if n < 5 then again () else failwith ("S3: " ^ msg)
  in
  attempt 1
;;

let client ?(region = "us-east-1") ~bucket credentials =
  { list_objects =
      (fun ~prefix ~token ->
        let query =
          [ "list-type", "2"; "prefix", prefix ]
          @ Option.fold ~none:[] ~some:(fun t -> [ "continuation-token", t ]) token
        in
        match request ~credentials ~region ~bucket ~path:"/" ~query with
        | Ok xml -> parse_listing xml
        | Error code -> failwith ("S3 ListObjectsV2: " ^ code))
  ; get_object =
      (fun ~key -> request ~credentials ~region ~bucket ~path:("/" ^ key) ~query:[])
  }
;;
