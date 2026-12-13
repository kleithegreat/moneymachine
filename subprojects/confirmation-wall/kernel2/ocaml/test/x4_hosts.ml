(* Test 12 requires two actual machines and an observable glibc path change.
   See wiki/research/confirmation-wall/index.md for prerequisites. *)
open Local_support

let check = Events_support.check
let parent = Filename.dirname
let fixture exe = path (parent exe) "lean_fixture.exe"

let check_build ~exe ~bin ~lib ~check_object ~contains =
  let newer a b = (Unix.stat a).st_mtime > (Unix.stat b).st_mtime in
  check "absolute MM2_ENGINE_LIB required" (not (Filename.is_relative lib));
  List.iter (fun file -> Unix.access file [ Unix.X_OK ]) [ exe; bin; fixture exe ];
  check "set-id executable" ((Unix.stat exe).st_perm land 0o6000 = 0);
  check "stale test executable" (not (newer lib exe));
  if contains bin "/_build/" then check "stale mm2 binary" (not (newer lib bin));
  List.iter
    (fun name ->
       let file = path (parent lib) ("lean/Engine/" ^ name ^ ".olean") in
       if Sys.file_exists file then check "stale Engine:static" (not (newer file lib)))
    [ "Exact"; "Laws" ];
  let inspect dir accept =
    if Sys.file_exists dir
    then List.iter (fun file -> if accept file then check_object file) (files dir)
  in
  inspect (path (parent lib) "../ir") (fun f -> Filename.check_suffix f ".o");
  inspect
    (path (parent bin) "../src")
    (fun f ->
       contains (Filename.basename f) "mm2_lean"
       && (Filename.check_suffix f ".a" || Filename.check_suffix f ".o"));
  let syms =
    String.lowercase_ascii (capture "nm" [ exe ] ^ capture "nm" [ "-D"; "-u"; exe ])
  in
  check
    "forbidden numerical oracle in test executable"
    (not (List.exists (contains syms) [ "crlibm"; "core_math"; " cr_exp"; " cr_log" ]))
;;

(* SSH accepts a command string. Quote each argument for the remote login shell;
   individual tools perform the probes and x4_local streams the transcript. *)
let ssh host args =
  check
    "invalid SSH destination"
    (host <> "" && host.[0] <> '-' && not (String.exists (fun c -> c <= ' ') host));
  [ "--"; host; String.concat " " (List.map Filename.quote args) ]
;;

let remote host args = String.trim (capture "ssh" (ssh host args))

let cpu_field lines key =
  List.find_map
    (fun line ->
       match String.split_on_char ':' line with
       | [ k; value ] when String.trim k = key -> Some (String.trim value)
       | _ -> None)
    lines
  |> Option.value ~default:""
;;

let exp_probe log =
  In_channel.with_open_text log In_channel.input_lines
  |> List.find (String.starts_with ~prefix:"exp: this host's glibc differs from MPFR")
;;

let check_recipe expected =
  let bytes =
    capture
      "git"
      [ "show"
      ; "3d7992e1b1b379458c43a301317b70cf865dc3cc:audit/program/arithmetic.py.txt"
      ]
  in
  let digest = Digestif.SHA256.(to_hex (digest_string bytes)) in
  check "frozen recipe differs from pin" (digest = expected)
;;

let run ~exe ~lib ~sha ~recipe ~first ~second ~dir ~pin ~out =
  check "absolute input directory required" (not (Filename.is_relative dir));
  check_recipe recipe;
  let manifest = Yojson.Basic.from_file (path dir "manifest.json") in
  check
    "frozen recipe differs from manifest"
    (Events_support.text_field "recipe_sha256" manifest = recipe);
  let id host = remote host [ "cat"; "/etc/machine-id" ] in
  let a = id first
  and b = id second in
  check "two distinct machine identities required" (a <> "" && b <> "" && a <> b);
  let exe_hash = sha exe
  and lib_hash = sha lib in
  let probe label host =
    let get = remote host in
    let mode = int_of_string ("0o" ^ get [ "stat"; "-Lc"; "%a"; exe ]) in
    check "set-id executable" (mode land 0o6000 = 0);
    let hashes =
      get [ "sha256sum"; "--"; exe; lib; path dir "SHA256SUMS" ]
      |> String.split_on_char '\n'
      |> List.map (fun line -> List.hd (String.split_on_char ' ' line))
    in
    check
      (label ^ ": executable, library or input hash mismatch")
      (hashes = [ exe_hash; lib_hash; pin ]);
    let arch = get [ "uname"; "-m" ]
    and version = get [ "uname"; "-r" ] in
    let field = cpu_field (String.split_on_char '\n' (get [ "cat"; "/proc/cpuinfo" ])) in
    let flags = field "flags" in
    check "x86_64 CPU flags required" (arch = "x86_64" && flags <> "");
    if label = "host1"
    then check "first host lacks FMA" (List.mem "fma" (String.split_on_char ' ' flags));
    Printf.sprintf
      "%s\thost=%s\tuname_m=%s\tkernel=%s\texe=%s\tlib=%s\tsums=%s\tmodel=%s\tflags=%s\n"
      label
      host
      arch
      version
      exe_hash
      lib_hash
      pin
      (field "model name")
      flags
  in
  let info = probe "host1" first ^ probe "host2" second in
  mkdir_p out;
  output (path out "hosts.txt") (fun fd ->
    let bytes = Bytes.of_string info in
    check
      "short host record"
      (Unix.write fd bytes 0 (Bytes.length bytes) = Bytes.length bytes));
  let launch label host tunable =
    let transcript = path out (label ^ ".tsv")
    and log = path out (label ^ ".err") in
    let args =
      [ "env"
      ; "GLIBC_TUNABLES=" ^ tunable
      ; "MM2_ENGINE_LIB=" ^ lib
      ; exe
      ; "--stream"
      ; dir
      ; pin
      ]
    in
    output transcript (fun stdout ->
      output log (fun stderr -> Local_support.run ~stdout ~stderr "ssh" (ssh host args)));
    check "empty X4 transcript" ((Unix.stat transcript).st_size > 0);
    transcript, log
  in
  let one, normal = launch "host1" first "" in
  let two, _ = launch "host2" second "" in
  let three, disabled = launch "no-fma" first "glibc.cpu.hwcaps=-FMA" in
  check "disabling FMA had no observable effect" (exp_probe normal <> exp_probe disabled);
  List.iter (fun other -> Local_support.run "cmp" [ "--"; one; other ]) [ two; three ];
  Local_support.run "sha256sum" [ "--"; one; two; three ];
  Local_support.run
    (fixture exe)
    [ "shared"; path (kernel ()) "ocaml/test/fixtures/x4-specials.lean" ]
;;
