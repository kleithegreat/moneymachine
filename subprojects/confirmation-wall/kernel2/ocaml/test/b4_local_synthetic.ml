(* b4_local against synthetic references of both machines: a stage 6 + MPFR manifest and a v2 manifest
   (reference/replay's `refreplay seal` layout). One coin, four hourly ticks, two programs: a plain one
   (`neg close`) and a window (`sum close` over 2 hours). The expected streams are written here by hand
   from the closes 1, 2, 3, 4, so the run checks the plumbing and these two programs, nothing more. *)
open Local_support

let write file text =
  mkdir_p (Filename.dirname file);
  Out_channel.with_open_bin file (fun oc -> output_string oc text)
;;

let sha256 file = String.sub (capture "sha256sum" [ "--"; file ]) 0 64

let sha256_text text =
  let file = Filename.temp_file "b4-synthetic" ".txt" in
  write file text;
  let hash = sha256 file in
  Sys.remove file;
  hash
;;

let compress file text =
  let raw = file ^ ".raw" in
  write raw text;
  output file (fun stdout -> run ~stdout "zstd" [ "-q"; "-c"; "--"; raw ]);
  Sys.remove raw
;;

let sums dir names =
  let names = List.sort String.compare names in
  in_dir dir (fun () ->
    let listing = capture "sha256sum" ("--" :: names) in
    write "SHA256SUMS" listing);
  sha256 (path dir "SHA256SUMS")
;;

let hour = 3_600_000
let ticks = 4
let markets = [ "N1"; "N2"; "N3" ]
let bits value = Printf.sprintf "%Lu" (Int64.bits_of_float value)

(* Closes 1, 2, 3, 4 at the hours 0 to 3, each known when it happens. *)
let market =
  let bar t =
    let v = bits (float_of_int (t + 1)) in
    Printf.sprintf "[0,0,%d,%d,%s,%s,%s,%s,%s,1]" (t * hour) (t * hour) v v v v v
  in
  Printf.sprintf
    {|{"policy":{"delta":0,"end":%d,"w_start":0,"bar":%d},"intervals":[[0,%d]],"present":[],"venue":{"sz_decimals":[2]},"funding":[],"bars":[%s],"events":[]}|}
    (ticks * hour)
    hour
    (ticks * hour)
    (String.concat "," (List.init ticks bar))
;;

let plain = {|{"dsl":1,"name":"plain","weight":{"op":"neg","args":[{"input":"close"}]}}|}

let window =
  {|{"dsl":1,"name":"window","weight":{"op":"sum","args":[{"input":"close"}],"hours":2}}|}
;;

(* A stream: per tick, per node, per coin, 0 for undefined or 1 and the value's bits. *)
let stream values =
  let buffer = Buffer.create 128 in
  List.iter
    (function
      | None -> Buffer.add_char buffer '\000'
      | Some value ->
        Buffer.add_char buffer '\001';
        Buffer.add_int64_le buffer (Int64.bits_of_float value))
    values;
  Buffer.contents buffer
;;

let plain_stream =
  stream (List.concat_map (fun c -> [ Some c; Some (-.c) ]) [ 1.; 2.; 3.; 4. ])
;;

let window_stream last =
  stream [ Some 1.; None; Some 2.; Some 3.; Some 3.; Some 5.; Some 4.; Some last ]
;;

(* The out/ tree of a reference: each market's export and each item's verdict and stream. *)
let tree dir ~window_last =
  List.iter
    (fun m ->
       let out = path (path dir "out") m in
       write (path out "mk-synthetic.json") market;
       List.iter
         (fun (name, bin) ->
            mkdir_p out;
            compress (path out (name ^ ".json.zst")) {|{"trace":[]}|};
            compress (path out (name ^ ".bin.zst")) bin)
         [ "plain", plain_stream; "window", window_stream window_last ])
    markets
;;

let out_files dir = in_dir dir (fun () -> files "out")

let expect_failure args message =
  let exe = path (kernel ()) "ocaml/_build/default/test/b4_local.exe" in
  let log = Filename.temp_file "b4-expected" ".log" in
  let fd = Unix.openfile log [ Unix.O_WRONLY ] 0o600 in
  let null = Unix.openfile "/dev/null" [ Unix.O_WRONLY ] 0 in
  let pid = Unix.create_process exe (Array.of_list (exe :: args)) Unix.stdin null fd in
  List.iter Unix.close [ fd; null ];
  let status = snd (Unix.waitpid [] pid) in
  let errors = In_channel.with_open_bin log In_channel.input_lines in
  Sys.remove log;
  if
    status <> Unix.WEXITED 2
    || not (List.mem (Printf.sprintf "Fatal error: exception Failure(%S)" message) errors)
  then
    failwith ("b4_local: missing rejection: " ^ message ^ "\n" ^ String.concat "\n" errors)
;;

let expect_lines args wanted =
  let exe = path (kernel ()) "ocaml/_build/default/test/b4_local.exe" in
  let printed = String.split_on_char '\n' (capture exe args) in
  List.iter
    (fun line ->
       if not (List.mem line printed)
       then
         failwith
           ("b4_local: missing line: "
            ^ line
            ^ "\nprinted:\n"
            ^ String.concat "\n" printed))
    wanted
;;

let test () =
  let root = "b4-synthetic" in
  let audit = path root "audit" in
  write
    (path audit "c64-corpus.jsonl")
    (String.concat
       ""
       (List.map
          (fun (name, program) ->
             Yojson.Safe.to_string
               (`Assoc
                   [ "name", `String name
                   ; "program", `String program
                   ; "markets", `List (List.map (fun m -> `String m) markets)
                   ])
             ^ "\n")
          [ "plain", plain; "window", window ]));
  let corpus = sha256 (path audit "c64-corpus.jsonl") in
  write
    (path audit "c64-manifest.json")
    (Printf.sprintf {|{"corpus_sha256":"%s"}|} corpus);
  (* Stage 6's glibc streams: the window's last value differs from the MPFR references'. *)
  let old = path root "old" in
  tree old ~window_last:7.5;
  let old_pin = sums old (out_files old) in
  let export = sha256 (path old "out/N1/mk-synthetic.json") in
  let source =
    "0000000000000000000000000000000000000000000000000000000000000000  Main.lean\n"
  in
  let v2_fields =
    [ "numeric_policy", `String "mpfr-binary64"
    ; "machine", `String "v2"
    ; "refmm_sha256", `String (String.make 64 'a')
    ; "reference_source_sha256", `String (sha256_text source)
    ; "reference_source", `String source
    ; "corpus_sha256", `String corpus
    ; "market_exports_sha256", `Assoc (List.map (fun m -> m, `String export) markets)
    ; "old_reference_sha256", `String old_pin
    ]
  in
  let reference ?(window_last = 7.) ?(seal_manifest = true) name fields =
    let dir = path root name in
    tree dir ~window_last;
    write (path dir "manifest.json") (Yojson.Safe.pretty_to_string (`Assoc fields));
    ignore
      (sums dir (out_files dir @ if seal_manifest then [ "manifest.json" ] else [])
       : string);
    dir
  in
  let with_field key value =
    List.map (fun (k, v) -> if k = key then k, value else k, v) v2_fields
  in
  let args dir = [ dir; old; audit ] in
  let v2 = reference "v2" v2_fields in
  expect_lines
    (args v2)
    [ "b4 against the v2 reference (stage 6 + MPFR + SWAG/Chan): shard 0 of 1: 6 streams \
       bit-identical over 24 ticks, 0 refused alike by start and the reference, 0 with \
       sum/mean/std left to the v2 reference"
    ; "stage6-vs-v2: 3 stream items differ, 3 of them in programs with sum/mean/std \
       (reported separately from arguments)"
    ];
  expect_lines
    (args v2 @ [ "1"; "1"; "2" ])
    [ "b4 against the v2 reference (stage 6 + MPFR + SWAG/Chan): shard 1 of 2: 0 streams \
       bit-identical over 0 ticks, 0 refused alike by start and the reference, 0 with \
       sum/mean/std left to the v2 reference"
    ];
  (* Stage 6 + MPFR, as x4_reference_local writes it: only the plain program is judged. *)
  let stub = sha256 (path (kernel ()) "ocaml/test/x4_mpfr_stubs.c") in
  let v1_fields =
    [ "numeric_policy", `String "mpfr-binary64"
    ; "reference_source_sha256", `String (String.make 64 'b')
    ; "oracle_stub_sha256", `String stub
    ; "old_reference_sha256", `String old_pin
    ; "corpus_sha256", `String corpus
    ]
  in
  let v1 = reference ~window_last:99. "v1" v1_fields in
  expect_failure
    (args v1)
    "raw-sha256.json is missing: the reference's run is not finished";
  write (path v1 "raw-sha256.json") "{}";
  ignore (sums v1 (out_files v1 @ [ "manifest.json"; "raw-sha256.json" ]) : string);
  expect_lines
    (args v1)
    [ "b4 against stage 6 + MPFR: shard 0 of 1: 3 streams bit-identical over 12 ticks, 0 \
       refused alike by start and the reference, 3 with sum/mean/std left to the v2 \
       reference"
    ; "stage6-vs-MPFR: 0 stream items differ, 0 of them in programs with sum/mean/std \
       (reported separately from arguments)"
    ];
  (* The v2 run judges windows too. *)
  expect_failure
    (args (reference ~window_last:7.25 "v2-window" v2_fields))
    "N1/window: first divergence at tick 3, node 1, coin 0: the reference has \
     401d000000000000, version 2 has 401c000000000000";
  let rejected name fields message =
    expect_failure (args (reference name fields)) message
  in
  rejected
    "v3"
    (with_field "machine" (`String "v3"))
    {|manifest.json names an unknown machine "v3"|};
  rejected
    "glibc"
    (with_field "numeric_policy" (`String "glibc"))
    "B4 requires the MPFR reference, not the old glibc streams";
  rejected
    "corpus"
    (with_field "corpus_sha256" (`String (String.make 64 'c')))
    "the reference ran this corpus";
  rejected
    "source"
    (with_field "reference_source" (`String "other\n"))
    "the reference's source list is the one it hashed";
  rejected
    "refmm"
    (List.remove_assoc "refmm_sha256" v2_fields)
    "missing provenance: refmm_sha256";
  rejected
    "export"
    (with_field
       "market_exports_sha256"
       (`Assoc (List.map (fun m -> m, `String (String.make 64 'd')) markets)))
    "market export pinned: N1";
  rejected
    "unpinned"
    (List.remove_assoc "old_reference_sha256" v2_fields)
    "missing provenance: old_reference_sha256";
  rejected
    "mispinned"
    (with_field "old_reference_sha256" (`String (String.make 64 'e')))
    "stage-6 evidence is pinned";
  expect_failure
    (args (reference ~seal_manifest:false "unsealed" v2_fields))
    "SHA256SUMS covers manifest.json";
  print_endline "synthetic B4 references (stage 6 + MPFR and v2) passed"
;;
