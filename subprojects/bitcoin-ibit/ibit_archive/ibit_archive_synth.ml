(* Synthetic archive writer; contract in ibit_archive_synth.mli. *)

module Tar = struct
  type w =
    { dir : string
    ; base : string
    ; part_bytes : int
    ; mutable oc : out_channel option
    ; mutable in_part : int
    ; mutable paths : string list (* newest first *)
    ; mutable total : int
    }

  let create ?(part_bytes = max_int) ~dir base =
    if part_bytes < 1 then invalid_arg "Ibit_archive_synth: part_bytes";
    { dir; base; part_bytes; oc = None; in_part = 0; paths = []; total = 0 }
  ;;

  let rec raw w s =
    if s <> ""
    then (
      let oc =
        match w.oc with
        | Some oc when w.in_part < w.part_bytes -> oc
        | previous ->
          Option.iter close_out previous;
          let path =
            Filename.concat w.dir (Printf.sprintf "%s.%03d" w.base (List.length w.paths))
          in
          let oc = open_out_bin path in
          w.oc <- Some oc;
          w.in_part <- 0;
          w.paths <- path :: w.paths;
          oc
      in
      let n = min (String.length s) (w.part_bytes - w.in_part) in
      output_substring oc s 0 n;
      w.in_part <- w.in_part + n;
      w.total <- w.total + n;
      raw w (String.sub s n (String.length s - n)))
  ;;

  let pad n = String.make (((n + 511) / 512 * 512) - n) '\000'

  let header ?(magic = "ustar\00000") name ~kind ~size ~target =
    let h = Bytes.make 512 '\000' in
    let put pos s = Bytes.blit_string s 0 h pos (String.length s) in
    put 0 (String.sub name 0 (min 100 (String.length name)));
    put 100 "0000644\000";
    put 108 "0001750\000";
    put 116 "0001750\000";
    put 124 (Printf.sprintf "%011o\000" size);
    put 136 "15000000000\000";
    put 148 "        ";
    Bytes.set h 156 kind;
    put 157 (String.sub target 0 (min 100 (String.length target)));
    put 257 magic;
    let sum = ref 0 in
    Bytes.iter (fun c -> sum := !sum + Char.code c) h;
    put 148 (Printf.sprintf "%06o\000 " !sum);
    Bytes.to_string h
  ;;

  let body w s =
    raw w s;
    raw w (pad (String.length s))
  ;;

  let long_name ~pax w name =
    if String.length name > 100 || pax
    then
      if pax
      then (
        let rec record n =
          let r = Printf.sprintf "%d path=%s\n" n name in
          if String.length r = n then r else record (String.length r)
        in
        let r = record (String.length name + 8) in
        raw w (header "PaxHeader" ~kind:'x' ~size:(String.length r) ~target:"");
        body w r)
      else (
        let s = name ^ "\000" in
        raw w (header "././@LongLink" ~kind:'L' ~size:(String.length s) ~target:"");
        body w s)
  ;;

  let file ?(pax = false) w name data =
    long_name ~pax w name;
    raw w (header name ~kind:'0' ~size:(String.length data) ~target:"");
    body w data
  ;;

  let special w name ~kind ~target = raw w (header name ~kind ~size:0 ~target)
  let directory w name = special w (name ^ "/") ~kind:'5' ~target:""

  let close w =
    raw w (String.make 1024 '\000');
    let left = w.total mod 10_240 in
    if left > 0 then raw w (String.make (10_240 - left) '\000');
    Option.iter close_out w.oc;
    List.rev w.paths
  ;;
end

let date d =
  let y, m, dd = Hl_flow_shock.civil_of_days d in
  Printf.sprintf "%04d%02d%02d" y m dd
;;

let folder ?prefix kind =
  let base =
    match kind with
    | Ibit_replay.Fills -> "fills_by_block"
    | Ibit_replay.Books -> "raw"
  in
  match prefix with
  | None -> base
  | Some p -> p ^ "/" ^ base
;;

let member ?prefix ~coin (h : Ibit_source.hour) =
  let f = folder ?prefix h.kind in
  match h.kind with
  | Ibit_replay.Fills -> Printf.sprintf "%s/%s/%d.jsonl.zst" f (date h.date) h.hour
  | Ibit_replay.Books -> Printf.sprintf "%s/%s/%d/%s.lz4" f (date h.date) h.hour coin
;;

let write ?prefix ?part_bytes ~dir ~coin ~hours f =
  let one kind base compress =
    let w = Tar.create ?part_bytes ~dir base in
    Tar.directory w (folder ?prefix kind);
    let day = ref min_int in
    List.iter
      (fun (h : Ibit_source.hour) ->
         if h.kind = kind
         then (
           if h.date <> !day
           then (
             day := h.date;
             Tar.directory w (folder ?prefix kind ^ "/" ^ date h.date));
           Tar.file w (member ?prefix ~coin h) (compress (f h))))
      hours;
    Tar.close w
  in
  let fills = one Ibit_replay.Fills "fills.tar" (fun s -> Ibit_codec.zstd_compress s) in
  let books = one Ibit_replay.Books "raw.tar" Ibit_codec.lz4_compress in
  [ fills; books ]
;;
