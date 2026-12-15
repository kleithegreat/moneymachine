(* What the libcurl clients share: one global initialisation, and the CA file. *)

let initialised = Atomic.make false

(* [curl_global_init] once, before any handle: call it while the program has a single thread. *)
let init () =
  if not (Atomic.exchange initialised true) then Curl.global_init Curl.CURLINIT_GLOBALALL
;;

let ca_file () =
  Option.value
    (Sys.getenv_opt "SSL_CERT_FILE")
    ~default:"/etc/ssl/certs/ca-certificates.crt"
;;
