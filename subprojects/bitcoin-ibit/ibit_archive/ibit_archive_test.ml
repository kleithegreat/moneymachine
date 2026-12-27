(* Synthetic checks for the compressed archive reader: the stored layout cut anywhere into
   parts, GNU tar's own output, cut, altered and hostile archives, protected dates, and
   equality with the same lines held raw. Nothing here is real archive data. *)

module S = Ibit_source
module A = Ibit_archive
module Syn = Ibit_archive_synth
module T = Syn.Tar
module C = Ibit_codec
module R = Ibit_replay

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let st = Random.State.make [| 23; 2 |]
let temp () = Filename.temp_dir "ibit_archive" ""
let day y m d = Hl_flow_shock.days_of_civil y m d
let read_file p = In_channel.with_open_bin p In_channel.input_all
let write_file p s = Out_channel.with_open_bin p (fun oc -> output_string oc s)

let text n =
  String.init n (fun _ ->
    if Random.State.int st 40 = 0 then '\n' else Char.chr (97 + Random.State.int st 26))
;;

(* Two days with every kind of line ending. *)
let fixture =
  List.concat_map
    (fun date ->
       List.concat_map
         (fun hour ->
            [ { R.kind = R.Fills; date; hour }, text (Random.State.int st 4000)
            ; { R.kind = R.Books; date; hour }, text (Random.State.int st 900) ^ "\n"
            ])
         [ 0; 1; 9; 10; 23 ])
    [ day 2026 4 3; day 2026 10 31 ]
  @ [ { R.kind = R.Fills; date = day 2026 6 1; hour = 0 }, ""
    ; { R.kind = R.Fills; date = day 2026 6 1; hour = 1 }, "\n"
    ; { R.kind = R.Fills; date = day 2026 6 1; hour = 2 }, "a\n\n"
    ; { R.kind = R.Fills; date = day 2026 6 1; hour = 3 }, "\n\nb"
    ]
;;

let hours = List.map fst fixture

let write ?prefix ?part_bytes () =
  let dir = temp () in
  ( dir
  , Syn.write ?prefix ?part_bytes ~dir ~coin:"BTC" ~hours (fun h -> List.assoc h fixture)
  )
;;

let lines_of src h =
  let l = ref [] in
  match S.iter src h (fun n s -> l := (n, s) :: !l) with
  | Ok s -> Ok (List.rev !l, s)
  | Error e -> Error e
;;

let raw = Result.get_ok (S.of_strings fixture)

let same_as_raw src =
  S.hours src = S.hours raw
  && List.for_all
       (fun h ->
          match lines_of src h, lines_of raw h with
          | Ok (a, sa), Ok (b, sb) ->
            a = b && sa.logical = sb.logical && sa.path = sb.path && sa.lines = sb.lines
          | _ -> false)
       (S.hours raw)
;;

let opened tars f =
  match A.open_tars ~coin:"BTC" tars with
  | Error e -> Error e
  | Ok a -> Fun.protect ~finally:(fun () -> A.close a) (fun () -> Ok (f a))
;;

let reads_like_raw tars = opened tars (fun a -> same_as_raw (A.source a)) = Ok true

(* ---- The stored layout ---- *)

let test_layout () =
  (* What ibit_handoff's string splitting gave for the same bytes. *)
  let split s =
    match List.rev (String.split_on_char '\n' s) with
    | "" :: rest -> List.rev rest
    | l -> List.rev l
  in
  check
    "lines are those of splitting the whole text"
    (List.for_all
       (fun (h, s) ->
          match lines_of raw h with
          | Ok (l, _) -> List.map snd l = split s
          | Error _ -> false)
       fixture);
  let _, tars = write () in
  check "an uncut archive reads like the raw lines" (reads_like_raw tars);
  check
    "parts of 511, 512, 700, 4,096 and 20,001 bytes read alike"
    (List.for_all
       (fun part_bytes -> reads_like_raw (snd (write ~part_bytes ())))
       [ 511; 512; 700; 4096; 20_001 ]);
  check
    "under a directory prefix and with ./"
    (List.for_all
       (fun prefix -> reads_like_raw (snd (write ~prefix ())))
       [ "data/hl-archive"; "." ]);
  ignore
    (opened tars (fun a ->
       let src = A.source a in
       let h = List.hd hours in
       let _, s = Result.get_ok (lines_of src h) in
       let stored = Option.get s.stored in
       check
         "an object's identity: member, codec, compressed hash and size, one frame"
         (stored.member = "fills_by_block/20260403/0.jsonl.zst"
          && stored.codec = S.Zstd
          && stored.frames = 1
          && stored.compressed.bytes
             = String.length (C.zstd_compress (List.assoc h fixture))
          && stored.compressed.sha256
             = Digestif.SHA256.(
                 to_hex (digest_string (C.zstd_compress (List.assoc h fixture)))));
       check "recheck accepts the same bytes" (S.recheck src h s = Ok ());
       check
         "recheck refuses another summary"
         (Result.is_error
            (S.recheck src h (snd (Result.get_ok (lines_of src (List.nth hours 2))))));
       check
         "an hour the archive lacks is refused"
         (Result.is_error
            (S.iter
               src
               { R.kind = R.Books; date = day 2026 6 1; hour = 5 }
               (fun _ _ -> ())));
       check
         "an exception from the caller passes through"
         (match S.iter src h (fun _ _ -> raise Exit) with
          | exception Exit -> true
          | _ -> false)));
  let joined = [ List.concat tars ] in
  check
    "two complete tars joined as one are refused at the first end marker"
    (match A.open_tars ~coin:"BTC" joined with
     | Error { fault = S.Corrupt _; _ } -> true
     | _ -> false)
;;

(* GNU tar, split and their formats, as the archive was probably made. *)
let test_gnu_tar () =
  let dir = temp () in
  let root = Filename.concat dir "tree" in
  let rec mkdir p =
    if not (Sys.file_exists p)
    then (
      mkdir (Filename.dirname p);
      Sys.mkdir p 0o755)
  in
  List.iter
    (fun ((h : S.hour), s) ->
       let p = Filename.concat root (Syn.member ~coin:"BTC" h) in
       mkdir (Filename.dirname p);
       write_file p (if h.kind = R.Fills then C.zstd_compress s else C.lz4_compress s))
    fixture;
  mkdir (Filename.concat root "fills_by_block/__pycache__");
  write_file (Filename.concat root "fills_by_block/__pycache__/pull.cpython-313.pyc") "x";
  write_file (Filename.concat root "raw/20260403/0/ETH.lz4") "not read";
  List.iter
    (fun format ->
       let out = Filename.concat dir format in
       Sys.mkdir out 0o755;
       let run fmt =
         Printf.ksprintf (fun c -> if Sys.command c <> 0 then failwith c) fmt
       in
       run
         "tar --format=%s -C %s -cf - fills_by_block raw | split -b 3000 -d -a 4 - \
          %s/part."
         format
         (Filename.quote root)
         (Filename.quote out);
       let parts =
         Sys.readdir out
         |> Array.to_list
         |> List.sort compare
         |> List.map (Filename.concat out)
       in
       check
         (Printf.sprintf
            "GNU tar --format=%s cut by split into %d parts"
            format
            (List.length parts))
         (reads_like_raw [ parts ]);
       ignore
         (opened [ parts ] (fun a ->
            check
              "stray files and other coins are listed, not read"
              (List.sort compare (A.skipped a)
               = [ "fills_by_block/__pycache__/pull.cpython-313.pyc", "not an hour object"
                 ; "raw", "1 objects of other coins"
                 ]))))
    [ "gnu"; "pax"; "ustar" ]
;;

(* ---- Damage ---- *)

let test_cuts () =
  let dir = temp () in
  let small = [ List.nth fixture 0; List.nth fixture 2 ] in
  let tars =
    Syn.write ~dir ~coin:"BTC" ~hours:(List.map fst small) (fun h -> List.assoc h small)
  in
  let whole = read_file (List.hd (List.hd tars)) in
  let n = String.length whole in
  let path = Filename.concat dir "cut" in
  let try_bytes s =
    write_file path s;
    opened [ [ path ] ] (fun a ->
      let src = A.source a in
      List.map (fun h -> Result.map fst (lines_of src h)) (S.hours src))
  in
  let good = try_bytes whole in
  let end_of_members =
    (* the first zero block *)
    let rec go i =
      if String.sub whole i 512 = String.make 512 '\000' then i else go (i + 512)
    in
    go 0
  in
  let short = ref 0 in
  let tail = ref true in
  let i = ref 0 in
  while !i < n do
    (match try_bytes (String.sub whole 0 !i) with
     | Error _ -> if !i >= end_of_members + 512 then tail := false
     | Ok _ as r -> if !i < end_of_members + 512 || r <> good then incr short);
    i := !i + 13
  done;
  check "a tar cut at any point before its end marker is refused" (!short = 0);
  check "a cut inside the zero padding loses nothing" !tail;
  let silent = ref 0 in
  for _ = 1 to 1500 do
    let b = Bytes.of_string whole in
    let i = Random.State.int st n in
    Bytes.set
      b
      i
      (Char.chr (Char.code (Bytes.get b i) lxor (1 lsl Random.State.int st 8)));
    match try_bytes (Bytes.to_string b) with
    | Error _ -> ()
    | Ok r when Ok r = good -> () (* padding after a member *)
    | Ok r -> if List.for_all Result.is_ok r then incr silent
  done;
  check "1,500 flipped bits: refused, or in padding and harmless" (!silent = 0)
;;

let one ?(name = "fills_by_block/20260610/7.jsonl.zst") data =
  let dir = temp () in
  let w = T.create ~dir "t" in
  T.file w name data;
  [ T.close w ]
;;

let read_one tars =
  match A.open_tars ~coin:"BTC" tars with
  | Error e -> Error e
  | Ok a ->
    let src = A.source a in
    lines_of src (List.hd (S.hours src))
;;

let fault = function
  | Error { S.fault; _ } ->
    (match fault with
     | S.Unlisted -> "unlisted"
     | Unsafe _ -> "unsafe"
     | Protected _ -> "protected"
     | Truncated _ -> "truncated"
     | Corrupt _ -> "corrupt"
     | Too_large _ -> "too_large"
     | Changed _ -> "changed"
     | Unreadable _ -> "unreadable")
  | Ok _ -> "ok"
;;

let test_objects () =
  let z = C.zstd_compress "one\ntwo\n" in
  let cases =
    [ "whole", z, "ok"
    ; "cut", String.sub z 0 (String.length z - 3), "truncated"
    ; "empty", "", "truncated"
    ; "trailing junk", z ^ "junk!", "corrupt"
    ; "not zstd", "{\"local_time\":1}\n", "corrupt"
    ; "lz4 under a zst name", C.lz4_compress "one\n", "corrupt"
    ]
  in
  List.iter
    (fun (name, data, want) ->
       check
         (Printf.sprintf "object %s: %s" name want)
         (fault (read_one (one data)) = want))
    cases;
  check
    "an object of two frames gives the lines of both and says so"
    (match read_one (one (z ^ C.zstd_compress "three\n")) with
     | Ok (l, { stored = Some { frames = 2; _ }; _ }) ->
       List.map snd l = [ "one"; "two"; "three" ]
     | _ -> false);
  check
    "a line that spans two frames is one line"
    (match read_one (one (C.zstd_compress "ab" ^ C.zstd_compress "cd\n")) with
     | Ok (l, _) -> List.map snd l = [ "abcd" ]
     | _ -> false);
  check
    "line and object caps raise"
    (let over f =
       match f () with
       | () -> false
       | exception S.Splitter.Over _ -> true
     in
     let feed s t = S.Splitter.feed s (Bytes.of_string t) 0 (String.length t) in
     let mk ?max_line ?max_object () =
       S.Splitter.create ?max_line ?max_object (fun _ _ -> ())
     in
     over (fun () ->
       let s = mk ~max_line:5 () in
       feed s "abc";
       feed s "def")
     && over (fun () -> feed (mk ~max_line:2 ()) "abc\n")
     && over (fun () -> feed (mk ~max_object:3 ()) "a\nb\n")
     && not (over (fun () -> feed (mk ~max_line:3 ~max_object:4 ()) "abc\n")))
;;

let test_names () =
  let z = C.zstd_compress "x\n" in
  let good = "fills_by_block/20260610/7.jsonl.zst" in
  let build f =
    let dir = temp () in
    let w = T.create ~dir "t" in
    T.file w good z;
    f w;
    fault (A.open_tars ~coin:"BTC" [ T.close w ])
  in
  List.iter
    (fun (name, want) ->
       check
         (Printf.sprintf "name %S: %s" name want)
         (build (fun w -> T.file w name z) = want))
    [ "/etc/passwd", "unsafe"
    ; "../x", "unsafe"
    ; "fills_by_block/../../x", "unsafe"
    ; "fills_by_block//20260611/7.jsonl.zst", "unsafe"
    ; "a\\b", "unsafe"
    ; "a b", "unsafe"
    ; "fills_by_block/20261101/0.jsonl.zst", "protected"
    ; "fills_by_block/20270115/0.jsonl.zst", "protected"
    ; "raw/20261101/0/ETH.lz4", "protected"
    ; "snapshots/BTC/20261101.parquet", "protected"
    ; "notes/2026-11-02.txt", "protected"
    ; "fills_by_block/20260402/23.jsonl.zst", "ok"
    ; "fills_by_block/20260610/24.jsonl.zst", "ok"
    ; "fills_by_block/20260610/07.jsonl.zst", "corrupt"
    ; good, "corrupt"
    ; "other/fills_by_block/20260611/7.jsonl.zst", "corrupt"
    ; "fills_by_block/20260611/7.jsonl.zst", "ok"
    ];
  List.iter
    (fun (kind, what) ->
       check
         ("a " ^ what ^ " is refused")
         (build (fun w ->
            T.special w "fills_by_block/20260611/7.jsonl.zst" ~kind ~target:"/etc/passwd")
          = "unsafe"))
    [ '1', "hard link"
    ; '2', "symbolic link"
    ; '3', "device"
    ; '6', "FIFO"
    ; 'S', "sparse member"
    ];
  check
    "a protected directory entry alone is refused"
    (build (fun w -> T.directory w "raw/20261101") = "protected");
  let deep =
    String.concat "/" (List.init 12 (fun i -> Printf.sprintf "directory%02d" i))
  in
  check
    "names over 100 bytes, GNU and pax"
    (List.for_all
       (fun pax ->
          let dir = temp () in
          let w = T.create ~dir "t" in
          T.file ~pax w (deep ^ "/fills_by_block/20260610/7.jsonl.zst") z;
          match read_one [ T.close w ] with
          | Ok (l, { stored = Some s; _ }) ->
            l = [ 0, "x" ] && s.member = deep ^ "/fills_by_block/20260610/7.jsonl.zst"
          | _ -> false)
       [ false; true ]);
  check
    "a protected date in a long name is refused"
    (build (fun w -> T.file ~pax:true w (deep ^ "/raw/20261130/1/BTC.lz4") z)
     = "protected");
  (* A pax header with these records, then the good member. *)
  let pax records =
    build (fun w ->
      let s = String.concat "" records in
      let h = Bytes.make 512 '\000' in
      let put at v = Bytes.blit_string v 0 h at (String.length v) in
      put 0 "PaxHeader";
      put 124 (Printf.sprintf "%011o" (String.length s));
      put 148 "        x";
      put 257 "ustar\00000";
      put 148 (Printf.sprintf "%06o" (Bytes.fold_left (fun n c -> n + Char.code c) 0 h));
      T.raw w (Bytes.to_string h);
      T.raw w s;
      T.raw w (String.make (512 - (String.length s mod 512)) '\000');
      T.file w "fills_by_block/20260612/7.jsonl.zst" z)
  in
  check "a pax header without a name is passed over" (pax [ "11 mtime=1\n" ] = "ok");
  check
    "a second pax path or size is refused: other readers use the last one"
    (List.for_all
       (fun l -> pax l = "corrupt")
       [ [ "16 path=notes/1\n"; "31 path=raw/20261110/0/BTC.lz4\n" ]
       ; [ "9 size=1\n"; "9 size=2\n" ]
       ]);
  check
    "a pax record length past every bound is refused"
    (pax [ "11 mtime=1\n"; "4611686018427387903 a=b\n" ] = "corrupt");
  check
    "nothing after an end marker"
    (build (fun w ->
       T.raw w (String.make 1024 '\000');
       T.file w "x" "y")
     = "corrupt")
;;

let test_volumes () =
  let dir, tars = write ~part_bytes:9_000 () in
  let paths = List.concat tars in
  let sums mark =
    String.concat
      ""
      (List.map
         (fun p ->
            Printf.sprintf
              "%s %c%s\n"
              Digestif.SHA256.(to_hex (digest_string (read_file p)))
              mark
              (Filename.basename p))
         paths)
  in
  let a = Result.get_ok (A.open_tars ~coin:"BTC" tars) in
  (match A.verify_volumes a ~sums:(sums ' ') with
   | Ok v ->
     check
       "every part verified against a sha256sum list"
       (List.for_all (fun (v : A.volume) -> v.sha256 <> None) (A.volumes v)
        && List.length (A.volumes v) = List.length paths)
   | Error _ -> check "every part verified against a sha256sum list" false);
  check "binary-mode list accepted" (Result.is_ok (A.verify_volumes a ~sums:(sums '*')));
  check
    "a part missing from the list is refused"
    (fault (A.verify_volumes a ~sums:"") = "corrupt");
  let last = List.nth paths (List.length paths - 1) in
  let s = read_file last in
  let good = sums ' ' in
  write_file last (String.map (fun c -> if c = '\000' then '\001' else c) s);
  check "an altered part is refused" (fault (A.verify_volumes a ~sums:good) = "changed");
  Unix.symlink last (Filename.concat dir "link");
  check
    "a symbolic link as a part is refused"
    (fault (A.open_tars ~coin:"BTC" [ [ Filename.concat dir "link" ] ]) = "unsafe")
;;

let test_changed_object () =
  let _, tars = write () in
  let a = Result.get_ok (A.open_tars ~coin:"BTC" tars) in
  let src = A.source a in
  let h = List.hd hours in
  let _, before = Result.get_ok (lines_of src h) in
  let path = List.hd (List.hd tars) in
  let s = Bytes.of_string (read_file path) in
  (* 1,536: two directory headers and the first member's header *)
  let at = 1536 + 40 in
  Bytes.set s at (Char.chr (Char.code (Bytes.get s at) lxor 1));
  write_file path (Bytes.to_string s);
  check
    "an object altered between reads fails recheck"
    (fault (S.recheck src h before) = "changed");
  check "and is refused on a second read" (fault (lines_of src h) = "corrupt")
;;

let () =
  test_layout ();
  test_gnu_tar ();
  test_cuts ();
  test_objects ();
  test_names ();
  test_volumes ();
  test_changed_object ();
  if !failures > 0
  then (
    Printf.printf "%d ibit_archive checks FAILED\n" !failures;
    exit 1)
  else print_endline "all ibit_archive checks passed"
;;
