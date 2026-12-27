(* Compressed archive reader; contract in ibit_archive.mli. *)

module S = Ibit_source
module C = Ibit_codec
module H = Hl_flow_shock

type tar = string list

type volume =
  { file : string
  ; bytes : int
  ; sha256 : string option
  }

exception Refuse of S.refusal

let refuse where fault = raise (Refuse { where; fault })

(* ---- A tar's parts as one byte range ---- *)

type part =
  { fd : Unix.file_descr
  ; name : string
  ; start : int (* offset of its first byte in the whole tar *)
  ; size : int
  }

type stream =
  { label : string (* first part's name, for messages *)
  ; parts : part array
  ; total : int
  }

let unreadable where e = refuse where (S.Unreadable (Unix.error_message e))

let open_part start path =
  let name = Filename.basename path in
  match Unix.lstat path with
  | exception Unix.Unix_error (e, _, _) -> unreadable path e
  | { st_kind = S_REG; _ } ->
    (match Unix.openfile path [ O_RDONLY; O_CLOEXEC ] 0 with
     | exception Unix.Unix_error (e, _, _) -> unreadable path e
     | fd -> { fd; name; start; size = (Unix.LargeFile.fstat fd).st_size |> Int64.to_int })
  | _ -> refuse path (S.Unsafe "not a regular file")
;;

let open_stream paths =
  let parts, total =
    List.fold_left
      (fun (acc, start) path ->
         let p = open_part start path in
         p :: acc, start + p.size)
      ([], 0)
      paths
  in
  match List.rev parts with
  | [] -> refuse "tar" (S.Truncated "no part files")
  | first :: _ as parts -> { label = first.name; parts = Array.of_list parts; total }
;;

(* Last part starting at or before [off] and holding it; empty parts are passed over. *)
let part_at s off =
  let rec go lo hi =
    if lo >= hi
    then lo
    else (
      let mid = (lo + hi + 1) / 2 in
      if s.parts.(mid).start <= off then go mid hi else go lo (mid - 1))
  in
  go 0 (Array.length s.parts - 1)
;;

(* Up to [len] bytes at [off], 0 only at the end of the tar. *)
let read_at s off b pos len =
  if off >= s.total || len = 0
  then 0
  else (
    let p = s.parts.(part_at s off) in
    let inside = off - p.start in
    let len = min len (p.size - inside) in
    match
      ignore (Unix.LargeFile.lseek p.fd (Int64.of_int inside) SEEK_SET);
      Unix.read p.fd b pos len
    with
    | 0 -> refuse p.name (S.Changed "shorter than when it was opened")
    | n -> n
    | exception Unix.Unix_error (e, _, _) -> unreadable p.name e)
;;

(* Exactly [len] bytes; the caller has checked the range. *)
let read_exactly s off len =
  let b = Bytes.create len in
  let rec go k =
    if k < len
    then (
      match read_at s (off + k) b k (len - k) with
      | 0 -> refuse s.label (S.Truncated "ends inside a header")
      | n -> go (k + n))
  in
  go 0;
  Bytes.unsafe_to_string b
;;

(* ---- Tar headers (POSIX ustar and pax, GNU long names) ---- *)

let block = 512
let zero_block = String.make block '\000'

let cstring h pos len =
  let s = String.sub h pos len in
  match String.index_opt s '\000' with
  | Some i -> String.sub s 0 i
  | None -> s
;;

(* Octal text, or GNU base-256 when the top bit is set. *)
let number ~where h pos len =
  let bad () = refuse where (S.Corrupt "bad number in a tar header") in
  let first = Char.code h.[pos] in
  if first land 0x80 <> 0
  then (
    if first <> 0x80 then bad ();
    let v = ref 0 in
    for i = pos + 1 to pos + len - 1 do
      if !v > max_int lsr 9 then bad ();
      v := (!v lsl 8) lor Char.code h.[i]
    done;
    !v)
  else (
    let s = String.trim (cstring h pos len) in
    if s = "" || not (String.for_all (fun c -> c >= '0' && c <= '7') s) then bad ();
    match int_of_string_opt ("0o" ^ s) with
    | Some n -> n
    | None -> bad ())
;;

let checksum h =
  let sum = ref 0 in
  String.iteri
    (fun i c -> sum := !sum + if i >= 148 && i < 156 then 32 else Char.code c)
    h;
  !sum
;;

(* pax records: "LENGTH KEY=VALUE\n", LENGTH counting the whole record. *)
let pax_records ~where s =
  let bad () = refuse where (S.Corrupt "bad pax record") in
  let n = String.length s in
  let rec go pos acc =
    if pos >= n
    then List.rev acc
    else (
      let sp =
        match String.index_from_opt s pos ' ' with
        | Some i -> i
        | None -> bad ()
      in
      match int_of_string_opt (String.sub s pos (sp - pos)) with
      | Some len when len > sp - pos + 1 && len <= n - pos && s.[pos + len - 1] = '\n' ->
        let body = String.sub s (sp + 1) (pos + len - sp - 2) in
        (match String.index_opt body '=' with
         | Some e ->
           let key = String.sub body 0 e in
           let v = String.sub body (e + 1) (String.length body - e - 1) in
           go (pos + len) ((key, v) :: acc)
         | None -> bad ())
      | _ -> bad ())
  in
  go 0 []
;;

type entry =
  { path : string
  ; dir : bool
  ; data : int (* offset in the tar *)
  ; size : int
  }

let max_meta = 1 lsl 20
let padded n = (n + block - 1) / block * block

(* Every member in order. *)
let entries s =
  let rec tail off =
    (* After the end marker only zero padding may follow. *)
    if off < s.total
    then (
      let len = min 65_536 (s.total - off) in
      if String.exists (fun c -> c <> '\000') (read_exactly s off len)
      then refuse s.label (S.Corrupt "data after the tar's end marker")
      else tail (off + len))
  in
  let rec go off ~long ~pax acc =
    if off = s.total then refuse s.label (S.Truncated "no end marker");
    if s.total - off < block then refuse s.label (S.Truncated "ends inside a header");
    let h = read_exactly s off block in
    if h = zero_block
    then (
      if long <> None || pax <> []
      then refuse s.label (S.Truncated "ends after an extended header");
      tail (off + block);
      List.rev acc)
    else (
      let where = Printf.sprintf "%s header at %d" s.label off in
      if number ~where h 148 8 <> checksum h
      then refuse where (S.Corrupt "bad header checksum");
      let magic = String.sub h 257 6 in
      if magic <> "ustar\000" && magic <> "ustar "
      then refuse where (S.Corrupt "not a ustar header");
      let size =
        match List.assoc_opt "size" pax with
        | None -> number ~where h 124 12
        | Some v ->
          (match int_of_string_opt v with
           | Some n when n >= 0 -> n
           | _ -> refuse where (S.Corrupt "bad pax size"))
      in
      let data = off + block in
      let name = cstring h 0 100 in
      if size > s.total - data
      then refuse (where ^ " " ^ name) (S.Truncated "ends inside a member");
      let next = data + padded size in
      let meta () =
        if size > max_meta then refuse where (S.Too_large "extended header");
        read_exactly s data size
      in
      match h.[156] with
      | 'L' -> go next ~long:(Some (cstring (meta ()) 0 size)) ~pax acc
      | 'K' -> go next ~long ~pax acc
      | 'x' ->
        let r = pax_records ~where (meta ()) in
        (* Other readers take the last of repeated records, so either choice here could hide
           the name or the length that they see. *)
        let repeated key = List.length (List.filter (fun (k, _) -> k = key) r) > 1 in
        if repeated "path" || repeated "size"
        then refuse where (S.Corrupt "repeated pax path or size");
        if List.exists (fun (k, _) -> String.starts_with ~prefix:"GNU.sparse" k) r
        then refuse where (S.Unsafe "sparse member");
        go next ~long ~pax:r acc
      | 'g' ->
        let r = pax_records ~where (meta ()) in
        if
          List.exists
            (fun (k, _) -> k <> "comment" && not (String.ends_with ~suffix:"time" k))
            r
        then refuse where (S.Unsafe "global pax header sets member fields");
        go next ~long ~pax acc
      | ('0' | '\000' | '5') as kind ->
        let path =
          match List.assoc_opt "path" pax, long with
          | Some p, _ -> p
          | None, Some p -> p
          | None, None ->
            let prefix = if magic = "ustar\000" then cstring h 345 155 else "" in
            if prefix = "" then name else prefix ^ "/" ^ name
        in
        go next ~long:None ~pax:[] ({ path; dir = kind = '5'; data; size } :: acc)
      | c -> refuse (where ^ " " ^ name) (S.Unsafe (Printf.sprintf "entry type %C" c)))
  in
  go 0 ~long:None ~pax:[] []
;;

(* ---- Names ---- *)

(* Components of a safe relative path. A leading "./" and a directory's trailing "/" are
   dropped. *)
let components (e : entry) =
  let unsafe why = refuse (String.escaped e.path) (S.Unsafe why) in
  if e.path = "" then unsafe "empty name";
  if e.path.[0] = '/' then unsafe "absolute name";
  if not (String.for_all (fun c -> c > ' ' && c < '\127' && c <> '\\') e.path)
  then unsafe "name is not printable ASCII";
  let l = String.split_on_char '/' e.path in
  let l =
    match l with
    | "." :: rest -> rest
    | l -> l
  in
  let l =
    match List.rev l with
    | "" :: rest when e.dir -> List.rev rest
    | _ -> l
  in
  if List.exists (fun c -> c = "" || c = "." || c = "..") l
  then unsafe "empty, . or .. component";
  l
;;

let digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s

(* A component that begins with a real date, such as 20261101 or 20261101.parquet or
   2026-11-01. *)
let leading_date c =
  let at n = if String.length c >= n then H.days_of_date (String.sub c 0 n) else None in
  match at 10 with
  | Some d -> Some d
  | None -> at 8
;;

let hour_of s =
  if digits s && String.length s <= 2
  then (
    let h = int_of_string s in
    if h <= 23 then Some h else None)
  else None
;;

let day_of s = if String.length s = 8 then H.days_of_date s else None

type member =
  | Hour of S.hour * string (* directory prefix *)
  | Other_coin
  | Early
  | Unrelated

let classify ~coin parts =
  let dated kind date hour prefix =
    match day_of date, hour with
    | Some d, Some h ->
      let hour = { Ibit_replay.kind; date = d; hour = h } in
      if S.admissible hour
      then Hour (hour, String.concat "/" (List.rev prefix))
      else Early
    | _ -> Unrelated
  in
  match List.rev parts with
  | file :: date :: "fills_by_block" :: prefix ->
    let hour = Option.bind (Filename.chop_suffix_opt ~suffix:".jsonl.zst" file) hour_of in
    dated Ibit_replay.Fills date hour prefix
  | file :: hour :: date :: "raw" :: prefix ->
    (match Filename.chop_suffix_opt ~suffix:".lz4" file with
     | Some c when c = coin -> dated Ibit_replay.Books date (hour_of hour) prefix
     | Some _ -> Other_coin
     | None -> Unrelated)
  | _ -> Unrelated
;;

(* ---- Opening ---- *)

type place =
  { from : stream
  ; entry : entry
  }

type t =
  { streams : stream list
  ; index : (S.hour, place) Hashtbl.t
  ; skips : (string * string) list
  ; vols : volume list
  ; src : S.t
  }

let volumes t = t.vols
let skipped t = t.skips
let source t = t.src

let close_stream s =
  Array.iter
    (fun p ->
       try Unix.close p.fd with
       | Unix.Unix_error _ -> ())
    s.parts
;;

let close t = List.iter close_stream t.streams

let listing t =
  let b = Buffer.create 65_536 in
  List.iter (fun v -> Printf.bprintf b "part\t%s\t%d\n" v.file v.bytes) t.vols;
  List.iter
    (fun h ->
       let p = Hashtbl.find t.index h in
       Printf.bprintf
         b
         "hour\t%s\t%s:%d\t%d\n"
         p.entry.path
         p.from.label
         p.entry.data
         p.entry.size)
    (S.hours t.src);
  Buffer.contents b
;;

(* The compressed bytes of an object, hashed as they are read. *)
let reader place =
  let ctx = ref (Digestif.SHA256.init ()) in
  let pos = ref 0 in
  let fill b =
    let want = min (Bytes.length b) (place.entry.size - !pos) in
    let n =
      if want = 0 then 0 else read_at place.from (place.entry.data + !pos) b 0 want
    in
    ctx := Digestif.SHA256.feed_bytes !ctx ~off:0 ~len:n b;
    pos := !pos + n;
    n
  in
  let digest () = { S.sha256 = Digestif.SHA256.(to_hex (get !ctx)); bytes = !pos } in
  fill, digest
;;

exception Caller of exn * Printexc.raw_backtrace

let read_hour index (h : S.hour) f =
  let place = Hashtbl.find index h in
  let where = place.entry.path in
  let error fault = Error { S.where; fault } in
  let fill, digest = reader place in
  let codec, dec =
    match h.kind with
    | Ibit_replay.Fills -> S.Zstd, C.zstd_decoder ()
    | Ibit_replay.Books -> S.Lz4, C.lz4_decoder ()
  in
  let guarded n l =
    try f n l with
    | e -> raise (Caller (e, Printexc.get_raw_backtrace ()))
  in
  let sp = S.Splitter.create guarded in
  let rec go () =
    let n = C.pull dec ~fill in
    if n > 0
    then (
      S.Splitter.feed sp (C.output dec) 0 n;
      go ())
  in
  match
    go ();
    S.Splitter.finish sp
  with
  | logical, lines ->
    Ok
      { S.path = S.canonical_path h
      ; logical
      ; lines
      ; stored =
          Some { member = where; codec; compressed = digest (); frames = C.frames dec }
      }
  | exception Caller (e, bt) -> Printexc.raise_with_backtrace e bt
  | exception C.Truncated m -> error (S.Truncated m)
  | exception C.Corrupt m -> error (S.Corrupt m)
  | exception S.Splitter.Over m -> error (S.Too_large m)
  | exception Refuse r -> Error r
;;

let recheck_hour index h (before : S.summary) =
  let place = Hashtbl.find index h in
  let where = place.entry.path in
  let fill, digest = reader place in
  let b = Bytes.create 65_536 in
  match
    while fill b > 0 do
      ()
    done
  with
  | exception Refuse r -> Error r
  | () ->
    (match before.stored with
     | Some s when s.compressed = digest () && s.member = where -> Ok ()
     | _ -> Error { S.where; fault = S.Changed "compressed bytes differ" })
;;

let open_tars ~coin tars =
  let opened = ref [] in
  try
    if tars = [] then refuse "archive" (S.Truncated "no tar given");
    let index = Hashtbl.create 16_384 in
    let prefixes = Hashtbl.create 2 in
    let skips = ref [] in
    let others = ref 0 in
    let take from (e : entry) =
      let parts = components e in
      List.iter
        (fun c ->
           match leading_date c with
           | Some d when d >= Ibit_witness.embargo_day ->
             refuse e.path (S.Protected "dated 2026-11-01 or later")
           | _ -> ())
        parts;
      if not e.dir
      then (
        match classify ~coin parts with
        | Other_coin -> incr others
        | Early -> skips := (e.path, "before the archival interval") :: !skips
        | Unrelated -> skips := (e.path, "not an hour object") :: !skips
        | Hour (h, prefix) ->
          (match Hashtbl.find_opt prefixes h.kind with
           | None -> Hashtbl.replace prefixes h.kind prefix
           | Some p when p = prefix -> ()
           | Some p ->
             refuse
               e.path
               (S.Corrupt (Printf.sprintf "hour objects under %S and %S" p prefix)));
          if Hashtbl.mem index h then refuse e.path (S.Corrupt "two members for one hour");
          Hashtbl.replace index h { from; entry = e })
    in
    List.iter
      (fun paths ->
         let s = open_stream paths in
         opened := s :: !opened;
         List.iter (take s) (entries s))
      tars;
    let streams = List.rev !opened in
    let hours = Hashtbl.fold (fun h _ l -> h :: l) index [] in
    match S.make ~hours ~iter:(read_hour index) ~recheck:(recheck_hour index) with
    | Error r -> raise (Refuse r)
    | Ok src ->
      Ok
        { streams
        ; index
        ; skips =
            (List.rev !skips
             @
             if !others = 0
             then []
             else [ "raw", Printf.sprintf "%d objects of other coins" !others ])
        ; vols =
            List.concat_map
              (fun s ->
                 Array.to_list s.parts
                 |> List.map (fun (p : part) ->
                   { file = p.name; bytes = p.size; sha256 = None }))
              streams
        ; src
        }
  with
  | Refuse r ->
    List.iter close_stream !opened;
    Error r
;;

(* ---- Published hashes ---- *)

let parse_sums text =
  String.split_on_char '\n' text
  |> List.filter_map (fun l ->
    let l = String.trim l in
    if l = ""
    then None
    else (
      match String.index_opt l ' ' with
      | Some 64 ->
        let name = String.sub l 65 (String.length l - 65) in
        let name =
          if name <> "" && (name.[0] = ' ' || name.[0] = '*')
          then String.sub name 1 (String.length name - 1)
          else name
        in
        Some (Filename.basename name, String.lowercase_ascii (String.sub l 0 64))
      | _ -> refuse "sha256 list" (S.Corrupt ("bad line " ^ String.escaped l))))
;;

let verify_volumes t ~sums =
  try
    let listed = parse_sums sums in
    let b = Bytes.create 1_048_576 in
    let hash (s : stream) (p : part) =
      let rec go off ctx =
        if off = p.start + p.size
        then Digestif.SHA256.(to_hex (get ctx))
        else (
          let n = read_at s off b 0 (min (Bytes.length b) (p.start + p.size - off)) in
          go (off + n) (Digestif.SHA256.feed_bytes ctx ~off:0 ~len:n b))
      in
      go p.start (Digestif.SHA256.init ())
    in
    let vols =
      List.concat_map
        (fun s ->
           Array.to_list s.parts
           |> List.map (fun (p : part) ->
             match List.filter (fun (n, _) -> n = p.name) listed with
             | [ (_, want) ] ->
               let got = hash s p in
               if got <> want then refuse p.name (S.Changed ("sha256 is " ^ got));
               { file = p.name; bytes = p.size; sha256 = Some got }
             | [] -> refuse p.name (S.Corrupt "not in the sha256 list")
             | _ -> refuse p.name (S.Corrupt "listed twice in the sha256 list")))
        t.streams
    in
    Ok { t with vols }
  with
  | Refuse r -> Error r
;;
