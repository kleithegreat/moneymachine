(* Synthetic checks for the codecs and the external sort: order and completeness at tiny
   run sizes and fan-ins, records larger than every buffer, damaged runs, deferred
   deletion and restart. *)

module C = Ibit_codec
module Sp = Ibit_spill

let failures = ref 0

let check name ok =
  if ok
  then Printf.printf "ok   %s\n" name
  else (
    incr failures;
    Printf.printf "FAIL %s\n" name)
;;

let rng = Random.State.make [| 23; 1 |]

(* ---- Codecs ---- *)

(* Decode [s], handing the decoder at most [step] bytes at a time. *)
let decode dec step s =
  let pos = ref 0 in
  let fill b =
    let n = min (min step (Bytes.length b)) (String.length s - !pos) in
    Bytes.blit_string s !pos b 0 n;
    pos := !pos + n;
    n
  in
  let out = Buffer.create 1024 in
  let rec go () =
    match C.pull dec ~fill with
    | 0 -> Ok (Buffer.contents out, C.frames dec)
    | n ->
      Buffer.add_subbytes out (C.output dec) 0 n;
      go ()
  in
  match go () with
  | r -> r
  | exception C.Truncated _ -> Error `Truncated
  | exception C.Corrupt _ -> Error `Corrupt
;;

let codecs =
  [ (("zstd", fun s -> C.zstd_compress s), fun () -> C.zstd_decoder ~buffer:97 ())
  ; (("lz4", fun s -> C.lz4_compress s), fun () -> C.lz4_decoder ~buffer:97 ())
  ]
;;

let random_text n =
  String.init n (fun _ -> "abcdefgh\n{}:,0123456789".[Random.State.int rng 23])
;;

let decode_ok s dec =
  match decode (dec ()) 50 s with
  | Ok (t, _) -> t
  | Error _ -> failwith "clean input refused"
;;

let test_codecs () =
  List.iter
    (fun ((name, compress), dec) ->
       let texts = [ ""; "x"; random_text 5_000; String.make 400_000 'a' ] in
       check
         (name ^ ": round trip at input steps 1, 7 and 97")
         (List.for_all
            (fun s ->
               List.for_all
                 (fun k -> decode (dec ()) k (compress s) = Ok (s, 1))
                 [ 1; 7; 97 ])
            texts);
       let two = compress "first\n" ^ compress "second\n" in
       check
         (name ^ ": every frame is decoded, not only the first")
         (decode (dec ()) 5 two = Ok ("first\nsecond\n", 2));
       let one = String.length (compress "first\n") in
       check
         (name ^ ": a later frame cut anywhere is truncated")
         (List.for_all
            (fun n ->
               n = one || decode (dec ()) 5 (String.sub two 0 n) = Error `Truncated)
            (List.init (String.length two) Fun.id));
       let s = compress (random_text 3_000) in
       check
         (name ^ ": every proper prefix is truncated, never a short read")
         (List.for_all
            (fun n -> decode (dec ()) 50 (String.sub s 0 n) = Error `Truncated)
            (List.init (String.length s) Fun.id));
       check
         (name ^ ": bytes after the last frame are refused")
         (List.for_all
            (fun tail -> Result.is_error (decode (dec ()) 50 (s ^ tail)))
            [ "x"; "\000"; "garbage after the frame"; String.make 600 '\000' ]);
       let silent = ref 0 in
       for i = 0 to String.length s - 1 do
         let b = Bytes.of_string s in
         Bytes.set b i (Char.chr (Char.code (Bytes.get b i) lxor 0x10));
         match decode (dec ()) 50 (Bytes.to_string b) with
         | Ok (t, _) when t <> decode_ok s dec -> incr silent
         | _ -> ()
       done;
       check
         (name ^ ": with a checksum, no flipped byte changes the text silently")
         (!silent = 0))
    codecs
;;

(* ---- Sorting ---- *)

module Rec = struct
  type t = int * string

  let compare (a : t) b = compare a b

  let put b (n, s) =
    Sp.Put.int b n;
    Sp.Put.string b s
  ;;

  let get g =
    let n = Sp.Get.int g in
    let s = Sp.Get.string g in
    n, s
  ;;
end

module Sort = Sp.Make (Rec)

let temp () = Filename.temp_dir "ibit_spill" ""

let collect f =
  let l = ref [] in
  f (fun x -> l := x :: !l);
  List.rev !l
;;

let sort ~run ~fan_in l =
  let dir = temp () in
  let store = Sp.Store.create dir in
  let t = Sort.create ~run ~fan_in ~name:"t" store in
  List.iter (Sort.add t) l;
  let out = collect (Sort.drain t) in
  let left = Array.length (Sys.readdir dir) in
  if left = 0 then Sys.rmdir dir;
  out, left
;;

let random_records n =
  List.init n (fun i ->
    ( Random.State.int rng (max 1 (n / 3))
    , String.make (Random.State.int rng 9) 'k' ^ string_of_int (i mod 5) ))
;;

let test_sort () =
  let ok = ref true in
  let clean = ref true in
  List.iter
    (fun n ->
       let l = random_records n in
       let want = List.sort Rec.compare l in
       List.iter
         (fun run ->
            List.iter
              (fun fan_in ->
                 let got, left = sort ~run ~fan_in l in
                 if got <> want then ok := false;
                 if left > 0 then clean := false)
              [ 2; 3; 5 ])
         [ 1; 2; 3; 4; 5; 6; 7; 1000 ])
    [ 0; 1; 2; 7; 50; 333 ];
  check "sorted and complete for run sizes 1-7 and fan-ins 2, 3 and 5" !ok;
  check "no run file left behind" !clean;
  let big =
    List.init 40 (fun i ->
      i mod 7, String.make (40_000 + (i * 7919)) (Char.chr (97 + (i mod 26))))
  in
  check
    "records larger than the read buffers survive"
    (fst (sort ~run:3 ~fan_in:2 big) = List.sort Rec.compare big)
;;

let make_runs dir =
  let store = Sp.Store.create ~durable:true dir in
  let t = Sort.create ~run:4 ~fan_in:3 ~name:"t" store in
  let l = random_records 60 in
  List.iter (Sort.add t) l;
  store, t, l
;;

let test_damage () =
  let outcomes =
    List.map
      (fun damage ->
         let dir = temp () in
         let store, t, _ = make_runs dir in
         let state = Sort.save t in
         let r = List.hd (Sort.runs state) in
         let path = Filename.concat dir r.file in
         let s = In_channel.with_open_bin path In_channel.input_all in
         Out_channel.with_open_bin path (fun oc -> output_string oc (damage s));
         let caught = Result.is_error (Sp.Store.check store r) in
         let t = Sort.restore ~run:4 ~fan_in:3 ~name:"t" store state in
         let refused =
           match Sort.drain t ignore with
           | () -> false
           | exception (C.Corrupt _ | C.Truncated _) -> true
         in
         caught && refused)
      [ (fun s -> String.sub s 0 (String.length s - 1))
      ; (fun s ->
          String.mapi (fun i c -> if i = 20 then Char.chr (Char.code c lxor 1) else c) s)
      ; (fun s -> s ^ s)
      ; (fun _ -> "")
      ]
  in
  check
    "a cut, altered, doubled or emptied run is refused, both by hash and on reading"
    (List.for_all Fun.id outcomes)
;;

(* Every full run holds the same number of records, so the count alone does not tell one
   run from another. *)
let test_substituted () =
  let dir = temp () in
  let store, t, _ = make_runs dir in
  let state = Sort.save t in
  let path (r : Sp.run) = Filename.concat dir r.file in
  let read p = In_channel.with_open_bin p In_channel.input_all in
  let runs = Sort.runs state in
  let a, b =
    List.concat_map (fun a -> List.map (fun b -> a, b) runs) runs
    |> List.find (fun ((a : Sp.run), (b : Sp.run)) ->
      a.records = b.records && a.sha256 <> b.sha256)
  in
  let s = read (path b) in
  Out_channel.with_open_bin (path a) (fun oc -> output_string oc s);
  let t = Sort.restore ~run:4 ~fan_in:3 ~name:"t" store state in
  check
    "another whole run of the same length under a run's name is refused"
    (match Sort.drain t ignore with
     | () -> false
     | exception C.Corrupt _ -> true)
;;

let test_restart () =
  let dir = temp () in
  let store, t, l = make_runs dir in
  let state = Sort.save t in
  Sp.Store.commit store;
  (* Work done after the state was saved: more records, merges and orphan files. *)
  List.iter (Sort.add t) (random_records 200);
  ignore (Sort.save t);
  check
    "runs named by a saved state survive later merges until a commit"
    (List.for_all (fun r -> Sp.Store.check store r = Ok ()) (Sort.runs state));
  let store = Sp.Store.create ~durable:true dir in
  Sp.Store.sweep store ~keep:(Sort.runs state);
  check
    "sweep leaves exactly the saved runs"
    (List.sort compare (Array.to_list (Sys.readdir dir))
     = List.sort compare (List.map (fun (r : Sp.run) -> r.file) (Sort.runs state)));
  (* A different run size and fan-in after the restart. *)
  let t = Sort.restore ~run:7 ~fan_in:2 ~name:"t" store state in
  let more = random_records 30 in
  List.iter (Sort.add t) more;
  check "restored sorter counts what it holds" (Sort.length t = 90);
  check
    "restored sorter continues to the same order"
    (collect (Sort.drain t) = List.sort Rec.compare (l @ more));
  check
    "a durable store keeps consumed runs until the commit"
    (Array.length (Sys.readdir dir) > 0);
  Sp.Store.commit store;
  check "and then deletes them" (Sys.readdir dir = [||])
;;

let test_disk_error () =
  (* An error in any file-system step leaves the state saved before it usable. *)
  let ok = ref true in
  let steps = ref 0 in
  let rec go fail_at =
    let dir = temp () in
    let n = ref 0 in
    let armed = ref false in
    let on_event _ =
      if !armed
      then (
        incr n;
        if !n = fail_at then raise (Sys_error "synthetic: no space left"))
    in
    let store = Sp.Store.create ~durable:true ~on_event dir in
    let t = Sort.create ~run:4 ~fan_in:3 ~name:"t" store in
    let l = random_records 40 in
    List.iter (Sort.add t) l;
    let state = Sort.save t in
    Sp.Store.commit store;
    armed := true;
    match List.iter (Sort.add t) (random_records 60) with
    | () -> steps := fail_at - 1
    | exception Sys_error _ ->
      let store = Sp.Store.create ~durable:true dir in
      Sp.Store.sweep store ~keep:(Sort.runs state);
      let t = Sort.restore ~run:4 ~fan_in:3 ~name:"t" store state in
      if collect (Sort.drain t) <> List.sort Rec.compare l then ok := false;
      go (fail_at + 1)
  in
  go 1;
  check
    (Printf.sprintf "failure at each of %d file-system steps loses nothing saved" !steps)
    (!ok && !steps > 20)
;;

let () =
  test_codecs ();
  test_sort ();
  test_damage ();
  test_substituted ();
  test_restart ();
  test_disk_error ();
  if !failures > 0
  then (
    Printf.printf "%d ibit_spill checks FAILED\n" !failures;
    exit 1)
  else print_endline "all ibit_spill checks passed"
;;
