(* Plain stdlib Unix: Core's Unix modules live in libraries this package does not link. *)

type result =
  { status : int
  ; stdout : string
  ; stderr : string
  }

let retry = function
  | Unix.EAGAIN | Unix.EWOULDBLOCK | Unix.EINTR -> true
  | _ -> false
;;

(* Feed [input] and drain stdout and stderr together through pipes, so neither
   side blocks on a full pipe and nothing is spooled to disk. *)
let pump ~input ~to_child ~from_child =
  let chunk = Bytes.create 65536 in
  let pos = ref 0 in
  let writing = ref (Some to_child) in
  let finish_writing fd =
    Unix.close fd;
    writing := None
  in
  if String.length input = 0 then finish_writing to_child;
  let reading = ref from_child in
  while !reading <> [] || Option.is_some !writing do
    let readable, writable, _ =
      try Unix.select (List.map fst !reading) (Option.to_list !writing) [] (-1.0) with
      | Unix.Unix_error (Unix.EINTR, _, _) -> [], [], []
    in
    List.iter
      (fun fd ->
         let len = min 65536 (String.length input - !pos) in
         match Unix.single_write_substring fd input !pos len with
         | n ->
           pos := !pos + n;
           if !pos >= String.length input then finish_writing fd
         | exception Unix.Unix_error (err, _, _) when retry err -> ()
         | exception Unix.Unix_error (Unix.EPIPE, _, _) -> finish_writing fd)
      writable;
    List.iter
      (fun fd ->
         let buf = List.assoc fd !reading in
         match Unix.read fd chunk 0 (Bytes.length chunk) with
         | 0 ->
           Unix.close fd;
           reading := List.remove_assoc fd !reading
         | n -> Buffer.add_subbytes buf chunk 0 n
         | exception Unix.Unix_error (err, _, _) when retry err -> ())
      readable
  done
;;

let run prog args ~stdin =
  (* A child that exits early must surface as EPIPE, not kill this process. *)
  let previous = Sys.signal Sys.sigpipe Sys.Signal_ignore in
  Fun.protect
    ~finally:(fun () -> Sys.set_signal Sys.sigpipe previous)
    (fun () ->
       let in_r, in_w = Unix.pipe ~cloexec:true () in
       let out_r, out_w = Unix.pipe ~cloexec:true () in
       let err_r, err_w = Unix.pipe ~cloexec:true () in
       let pid =
         Fun.protect
           ~finally:(fun () -> List.iter Unix.close [ in_r; out_w; err_w ])
           (fun () ->
              try
                Unix.create_process prog (Array.of_list (prog :: args)) in_r out_w err_w
              with
              | Unix.Unix_error (err, _, _) ->
                List.iter Unix.close [ in_w; out_r; err_r ];
                failwith
                  (Printf.sprintf "cannot run %s: %s" prog (Unix.error_message err)))
       in
       Unix.set_nonblock in_w;
       let out = Buffer.create 65536 in
       let err = Buffer.create 1024 in
       pump ~input:stdin ~to_child:in_w ~from_child:[ out_r, out; err_r, err ];
       let rec wait () =
         match Unix.waitpid [] pid with
         | _, status -> status
         | exception Unix.Unix_error (Unix.EINTR, _, _) -> wait ()
       in
       let status =
         match wait () with
         | Unix.WEXITED n -> n
         | Unix.WSIGNALED n | Unix.WSTOPPED n -> 128 + abs n
       in
       { status; stdout = Buffer.contents out; stderr = Buffer.contents err })
;;

let gunzip raw =
  let r = run "gzip" [ "-dc" ] ~stdin:raw in
  if r.status = 0 then Some r.stdout else None
;;

let unzstd raw =
  let r = run "zstd" [ "-dcq" ] ~stdin:raw in
  if r.status = 0 then r.stdout else failwith ("zstd: " ^ String.trim r.stderr)
;;
