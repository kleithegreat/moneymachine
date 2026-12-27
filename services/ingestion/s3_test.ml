(* Signature Version 4 against botocore 1.42's S3SigV4Auth (signatures computed offline with it), and the
   S3 XML the client reads. *)

open Support
module S = Ingest.S3
module V = Ingest.Sigv4

(* 2026-12-14T18:50:39Z *)
let time =
  float_of_int
    ((Ingest.Archive.days_from_civil 2026 12 14 * 86400) + (18 * 3600) + (50 * 60) + 39)
;;

let authorization ?session_token ~path ~query () =
  let credentials =
    { V.access_key = "AKIDEXAMPLE"
    ; secret_key = "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY"
    ; session_token
    }
  in
  V.sign
    ~credentials
    ~region:"us-east-1"
    ~service:"s3"
    ~host:"hyperliquid-archive.s3.us-east-1.amazonaws.com"
    ~path
    ~query
    ~headers:[ "x-amz-request-payer", "requester" ]
    ~time
  |> List.assoc "authorization"
;;

let listing =
  [ "list-type", "2"; "prefix", "market_data/20261001/"; "continuation-token", "1/ab+c=" ]
;;

let object_path = "/market_data/20261001/0/l2Book/@107.lz4"

let expected signed signature =
  Printf.sprintf
    "AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20261214/us-east-1/s3/aws4_request, \
     SignedHeaders=%s, Signature=%s"
    signed
    signature
;;

let plain = "host;x-amz-content-sha256;x-amz-date;x-amz-request-payer"
let tokened = plain ^ ";x-amz-security-token"

let () =
  expect "the date" (V.amz_date time = "20261214T185039Z");
  expect
    "ListObjectsV2, as botocore signs it"
    (authorization ~path:"/" ~query:listing ()
     = expected plain "a36077f9ecc7298a783c1b84326a052a8722452c8b26fef96c0313cede0500dd");
  expect
    "GetObject of a key needing encoding"
    (authorization ~path:object_path ~query:[] ()
     = expected plain "581f7ce0d93044eac7cbe5fb8864d73d8bd05c8d60445c14f9e6e7294ae32315");
  expect
    "ListObjectsV2 with a session token"
    (authorization ~session_token:"tok/en+=" ~path:"/" ~query:listing ()
     = expected tokened "a2a3771f1595177631b0004fcd8092cad7f3b92ebeb09b7946374ffa170f444a"
    );
  expect
    "GetObject with a session token"
    (authorization ~session_token:"tok/en+=" ~path:object_path ~query:[] ()
     = expected tokened "5ad6ec2c487e64512602022b6a4302a073b21a020e85f9beadbb68ae2b6d5282"
    )
;;

let () =
  let page =
    S.parse_listing
      {|<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/"><Name>hyperliquid-archive</Name><Prefix>market_data/20261001/</Prefix><KeyCount>2</KeyCount><MaxKeys>1000</MaxKeys><IsTruncated>true</IsTruncated><NextContinuationToken>1/ab+c=</NextContinuationToken><Contents><Key>market_data/20261001/0/l2Book/BTC.lz4</Key><LastModified>2026-10-02T00:00:00.000Z</LastModified><Size>12345</Size><StorageClass>STANDARD</StorageClass></Contents><Contents><Key>market_data/20261001/0/l2Book/A&amp;B.lz4</Key><Size>7</Size></Contents></ListBucketResult>|}
  in
  expect
    "a listing's objects"
    (page.contents
     = [ { key = "market_data/20261001/0/l2Book/BTC.lz4"; size = 12345 }
       ; { key = "market_data/20261001/0/l2Book/A&B.lz4"; size = 7 }
       ]);
  expect "truncated, with its token" (page.truncated && page.next_token = Some "1/ab+c=");
  let last =
    S.parse_listing
      {|<ListBucketResult><IsTruncated>false</IsTruncated><KeyCount>0</KeyCount></ListBucketResult>|}
  in
  expect
    "an empty last page"
    (last.contents = [] && (not last.truncated) && last.next_token = None);
  expect
    "an error code"
    (S.error_code
       404
       {|<?xml version="1.0"?><Error><Code>NoSuchKey</Code><Message>m</Message></Error>|}
     = "NoSuchKey");
  expect "no error document: the status" (S.error_code 403 "" = "403")
;;

(* Empty values are no values: an empty session token is not signed or sent. *)
let () =
  let dir = tmp_dir () in
  let file = Filename.concat dir "credentials" in
  Unix.putenv "AWS_ACCESS_KEY_ID" "AKIDENV";
  Unix.putenv "AWS_SECRET_ACCESS_KEY" "secret";
  Unix.putenv "AWS_SESSION_TOKEN" "";
  expect
    "an empty AWS_SESSION_TOKEN is no token"
    ((V.credentials_from_env ()).session_token = None);
  let headers =
    V.sign
      ~credentials:(V.credentials_from_env ())
      ~region:"us-east-1"
      ~service:"s3"
      ~host:"h"
      ~path:"/"
      ~query:[]
      ~headers:[]
      ~time
  in
  expect "and no token header" (not (List.mem_assoc "x-amz-security-token" headers));
  Unix.putenv "AWS_ACCESS_KEY_ID" "";
  Unix.putenv "AWS_SHARED_CREDENTIALS_FILE" file;
  Unix.putenv "AWS_PROFILE" "lab";
  write_file
    file
    "[default]\n\
     aws_access_key_id = WRONG\n\
     [lab]\n\
     aws_access_key_id = AKIDFILE\n\
     aws_secret_access_key = s\n\
     aws_session_token =\n";
  let c = V.credentials_from_env () in
  expect "the profile's keys" (c.access_key = "AKIDFILE" && c.secret_key = "s");
  expect "a blank token in the file is no token" (c.session_token = None);
  write_file file "[lab]\naws_access_key_id = AKIDFILE\naws_secret_access_key =\n";
  raises "an empty secret is refused" V.credentials_from_env
;;

let () = finish ()
