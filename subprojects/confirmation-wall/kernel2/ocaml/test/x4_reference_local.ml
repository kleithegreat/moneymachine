(* Build only the externally pinned oracle. Never rerun the old glibc reference.
   See wiki/research/confirmation-wall/index.md. *)

open Events_support
module J = Yojson.Safe
module L = Local_support

let member = J.Util.member
let string value = J.Util.to_string value
let items value = J.Util.to_list value
let path = Filename.concat

let sha file =
  let status, out = command "sha256sum" [ "--"; file ] in
  check "sha256sum" (status = Unix.WEXITED 0);
  List.hd (String.split_on_char ' ' out)
;;

let copy source destination = L.run "cp" [ "--"; source; destination ]

let build_reference source source_hash build stub =
  let manifest = "SOURCE_SHA256SUMS" in
  let entries = lines (read (path source manifest)) in
  Unix.mkdir build 0o700;
  let build = Unix.realpath build in
  (* Copy exactly the certified inputs. In particular no precompiled .lake. *)
  let install line =
    let name = String.sub line 66 (String.length line - 66) in
    check
      "relative frozen input"
      (Filename.is_relative name
       && not
            (List.exists
               (function
                 | ".." | ".lake" -> true
                 | _ -> false)
               (String.split_on_char '/' name)));
    let dest = path build name in
    L.mkdir_p (Filename.dirname dest);
    copy (path source name) dest;
    name, String.sub line 0 64
  in
  let inputs = List.map install entries in
  copy (path source manifest) (path build manifest);
  check "copied manifest hash" (sha (path build manifest) = source_hash);
  L.verify build manifest;
  let compile file obj flags =
    L.run "cc" (flags @ [ "-c"; file; "-o"; path build obj ])
  in
  let cflags =
    L.capture "pkg-config" [ "--cflags"; "mpfr" ]
    |> String.trim
    |> String.split_on_char ' '
    |> List.filter (( <> ) "")
  in
  compile stub "x4-mpfr.o" ("-DMM2_TEST_REFERENCE" :: cflags);
  compile (path (Filename.dirname stub) "x4_reference_wrap.c") "x4-wrap.o" [];
  let args =
    [ path build "x4-mpfr.o"
    ; path build "x4-wrap.o"
    ; "-Wl,--wrap=exp"
    ; "-Wl,--wrap=log"
    ; "-lmpfr"
    ; "-lgmp"
    ]
  in
  let config = path build "lakefile.toml" in
  write
    config
    (read config
     ^ "\nmoreLinkArgs = "
     ^ J.to_string (`List (List.map (fun s -> `String s) args))
     ^ "\n");
  (* Lake's bundled sysroot predates the libc used by pinned MPFR and GMP. *)
  L.in_dir build (fun () ->
    L.run ~stdout:Unix.stderr "env" [ "LEAN_CC=cc"; "lake"; "build"; "refmm" ]);
  let lean = List.filter (fun (name, _) -> Filename.check_suffix name ".lean") inputs in
  check "frozen Lean sources required" (lean <> []);
  List.iter
    (fun (name, hash) -> check ("changed " ^ name) (sha (path build name) = hash))
    lean;
  path build ".lake/build/bin/refmm"
;;

let write_sums dir =
  L.in_dir dir (fun () ->
    let files =
      List.sort String.compare (L.files "out") @ [ "manifest.json"; "raw-sha256.json" ]
    in
    L.output "SHA256SUMS" (fun stdout ->
      let rec batch = function
        | [] -> ()
        | xs ->
          L.run ~stdout "sha256sum" ("--" :: List.take 128 xs);
          batch (List.drop 128 xs)
      in
      batch files))
;;

let () =
  let source, source_hash, old_dir, new_dir, audit =
    match Array.to_list Sys.argv with
    | [ _; source; hash; old_dir; new_dir ] ->
      source, hash, old_dir, new_dir, "audit/stage6"
    | [ _; source; hash; old_dir; new_dir; audit ] ->
      source, hash, old_dir, new_dir, audit
    | _ ->
      failwith
        "usage: x4_reference_local.exe SOURCE SOURCE_HASH OLD_DIR NEW_DIR [AUDIT_DIR]"
  in
  check "new reference directory must be fresh" (not (Sys.file_exists new_dir));
  check
    "externally pinned frozen source"
    (sha (path source "SOURCE_SHA256SUMS") = source_hash);
  L.verify source "SOURCE_SHA256SUMS";
  L.verify old_dir "SHA256SUMS";
  let corpus_path = path audit "c64-corpus.jsonl" in
  let corpus_manifest = J.from_file (path audit "c64-manifest.json") in
  check
    "frozen corpus hash"
    (sha corpus_path = string (member "corpus_sha256" corpus_manifest));
  let corpus = List.map (fun line -> J.from_string line) (lines (read corpus_path)) in
  L.mkdir_p (Filename.dirname new_dir);
  Unix.mkdir new_dir 0o700;
  let stub = path (L.kernel ()) "ocaml/test/x4_mpfr_stubs.c" in
  let executable = build_reference source source_hash (path new_dir "build") stub in
  List.iter
    (fun market ->
       let old_out = path (path old_dir "out") market in
       let new_out = path (path new_dir "out") market in
       L.mkdir_p new_out;
       let mk =
         match
           List.filter
             (fun name ->
                Filename.check_suffix name ".json"
                && String.starts_with ~prefix:"mk-" name)
             (Array.to_list (Sys.readdir old_out))
         with
         | [ name ] -> name
         | _ -> failwith "one frozen market export required"
       in
       copy (path old_out mk) (path new_out mk);
       List.iter
         (fun item ->
            if List.mem market (List.map string (items (member "markets" item)))
            then (
              let name = string (member "name" item) in
              check
                "safe corpus item name"
                (Filename.basename name = name && name <> "." && name <> "..");
              let program = path new_dir "program.json" in
              let programs = path new_dir "programs.txt" in
              write program (string (member "program" item));
              write programs (program ^ "\n");
              let status, _ =
                command executable [ "run"; programs; path old_out mk; new_out ]
              in
              check "run frozen reference with MPFR" (status = Unix.WEXITED 0);
              check
                "reference must produce a verdict"
                (Sys.file_exists (path new_out "0.json"));
              List.iter
                (fun extension ->
                   let generated = path new_out ("0." ^ extension) in
                   if Sys.file_exists generated
                   then (
                     let target = path new_out (name ^ "." ^ extension ^ ".zst") in
                     L.output target (fun stdout ->
                       L.run ~stdout "zstd" [ "-q"; "-c"; "--"; generated ]);
                     Sys.remove generated))
                [ "json"; "bin" ]))
         corpus)
    [ "N1"; "N2"; "N3" ];
  copy (path old_dir "raw-sha256.json") (path new_dir "raw-sha256.json");
  let manifest =
    `Assoc
      [ "numeric_policy", `String "mpfr-binary64"
      ; "reference_source_sha256", `String source_hash
      ; "oracle_stub_sha256", `String (sha stub)
      ; "old_reference_sha256", `String (sha (path old_dir "SHA256SUMS"))
      ; "corpus_sha256", member "corpus_sha256" corpus_manifest
      ]
  in
  write (path new_dir "manifest.json") (J.pretty_to_string manifest ^ "\n");
  write_sums new_dir;
  Printf.printf "MPFR B4 reference SHA256SUMS: %s\n%!" (sha (path new_dir "SHA256SUMS"))
;;
