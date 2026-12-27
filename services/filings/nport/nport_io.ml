(* See nport_io.mli. *)

module T = Thirteenf
module H = Digestif.SHA256

exception Refused of string

let refuse fmt = Printf.ksprintf (fun m -> raise (Refused m)) fmt

let sha256_file path =
  In_channel.with_open_bin path (fun ic ->
    let buf = Bytes.create 65536 in
    let rec go ctx =
      match In_channel.input ic buf 0 65536 with
      | 0 -> H.to_hex (H.get ctx)
      | n -> go (H.feed_bytes ctx ~len:n buf)
    in
    go H.empty)
;;

let with_lines ic f =
  let ctx = ref H.empty in
  let buf = Bytes.create 65536 in
  let pos = ref 0
  and len = ref 0
  and eof = ref false
  and first = ref true in
  let line = Buffer.create 256 in
  let refill () =
    match In_channel.input ic buf 0 65536 with
    | 0 -> eof := true
    | n ->
      ctx := H.feed_bytes !ctx ~len:n buf;
      pos := 0;
      len := n
  in
  let finish () =
    let s = Buffer.contents line in
    Buffer.clear line;
    let s =
      if String.ends_with ~suffix:"\r" s then String.sub s 0 (String.length s - 1) else s
    in
    if !first
    then (
      first := false;
      if String.starts_with ~prefix:"\xEF\xBB\xBF" s
      then String.sub s 3 (String.length s - 3)
      else s)
    else s
  in
  let rec next () =
    if !pos >= !len && not !eof then refill ();
    if !eof
    then if Buffer.length line = 0 then None else Some (finish ())
    else (
      match Bytes.index_from_opt buf !pos '\n' with
      | Some i when i < !len ->
        Buffer.add_subbytes line buf !pos (i - !pos);
        pos := i + 1;
        Some (finish ())
      | _ ->
        Buffer.add_subbytes line buf !pos (!len - !pos);
        pos := !len;
        next ())
  in
  let r = f next in
  while not !eof do
    refill ()
  done;
  r, H.to_hex (H.get !ctx)
;;

let with_file path f = In_channel.with_open_bin path (fun ic -> with_lines ic f)

(* --- Archives ------------------------------------------------------------------------------------------ *)

type archive =
  | Zip_file of Zip.in_file
  | Folder of string

let open_archive p =
  if not (Sys.file_exists p) then refuse "%s does not exist" (Filename.basename p);
  if Sys.is_directory p
  then Folder p
  else (
    match Zip.open_in p with
    | z -> Zip_file z
    | exception (Zip.Error _ | End_of_file | Failure _ | Invalid_argument _) ->
      refuse "%s is not a readable ZIP" (Filename.basename p))
;;

let close_archive = function
  | Zip_file z -> Zip.close_in z
  | Folder _ -> ()
;;

let base n = String.uppercase_ascii (Filename.basename n)

let members = function
  | Zip_file z ->
    List.filter_map
      (fun (e : Zip.entry) ->
         if e.is_directory then None else Some (base e.filename, `Entry (z, e)))
      (Zip.entries z)
  | Folder d ->
    List.map
      (fun f -> base f, `File (Filename.concat d f))
      (List.sort compare (Array.to_list (Sys.readdir d)))
;;

let member_names a = List.sort compare (List.map fst (members a))
let has_member a name = List.mem_assoc name (members a)

let read_member a name f =
  match List.filter (fun (n, _) -> n = name) (members a) with
  | [] -> refuse "no member %s" name
  | _ :: _ :: _ -> refuse "two members named %s" name
  | [ (_, `File p) ] -> with_file p f
  | [ (_, `Entry (z, e)) ] ->
    let r, w = Unix.pipe ~cloexec:true () in
    let failed = ref None in
    let th =
      Thread.create
        (fun () ->
           let oc = Unix.out_channel_of_descr w in
           (try Zip.copy_entry_to_channel z e oc with
            | exn -> failed := Some exn);
           try close_out oc with
           | Sys_error _ as exn -> if !failed = None then failed := Some exn)
        ()
    in
    let ic = Unix.in_channel_of_descr r in
    let result =
      match with_lines ic f with
      | v -> Ok v
      | exception exn -> Error exn
    in
    close_in_noerr ic;
    Thread.join th;
    (match result, !failed with
     | Error exn, _ -> raise exn
     | Ok _, Some exn -> refuse "%s: %s" name (Printexc.to_string exn)
     | Ok v, None -> v)
;;

let table ~name ~need ~want next f =
  let cols =
    match next () with
    | None -> refuse "%s: empty" name
    | Some h ->
      List.map
        (fun c -> String.uppercase_ascii (String.trim c))
        (String.split_on_char '\t' h)
  in
  if List.length (List.sort_uniq compare cols) <> List.length cols
  then refuse "%s: a repeated column" name;
  let position c = List.find_index (( = ) c) cols in
  let known =
    List.map
      (fun c ->
         match position c with
         | Some i -> c, i
         | None -> refuse "%s: no column %s" name c)
      need
    @ List.filter_map (fun c -> Option.map (fun i -> c, i) (position c)) want
  in
  let width = List.length cols in
  let line = ref 1
  and n = ref 0 in
  let rec go () =
    match next () with
    | None -> ()
    | Some "" ->
      incr line;
      go ()
    | Some l ->
      incr line;
      incr n;
      let a = Array.of_list (String.split_on_char '\t' l) in
      let get c =
        match List.assoc_opt c known with
        | Some i -> if i < Array.length a then String.trim a.(i) else ""
        | None ->
          if List.mem c want
          then ""
          else invalid_arg (name ^ ": column " ^ c ^ " was not declared")
      in
      f !line get (Array.length a = width);
      go ()
  in
  go ();
  !n, List.filter (fun c -> not (List.mem_assoc c known)) cols
;;

(* --- Output -------------------------------------------------------------------------------------------- *)

type writer =
  { oc : out_channel
  ; mutable ctx : H.ctx
  ; mutable bytes : int
  }

let create path =
  { oc = open_out_gen [ Open_wronly; Open_creat; Open_excl; Open_binary ] 0o644 path
  ; ctx = H.empty
  ; bytes = 0
  }
;;

let write_line w s =
  output_string w.oc s;
  output_char w.oc '\n';
  w.ctx <- H.feed_string (H.feed_string w.ctx s) "\n";
  w.bytes <- w.bytes + String.length s + 1
;;

let finish w =
  flush w.oc;
  Unix.fsync (Unix.descr_of_out_channel w.oc);
  close_out w.oc;
  H.to_hex (H.get w.ctx), w.bytes
;;

(* --- Sort ---------------------------------------------------------------------------------------------- *)

module Sort = struct
  type t =
    { dir : string
    ; budget : int
    ; mutable held : string list
    ; mutable bytes : int
    ; mutable runs : string list (* newest first *)
    }

  let fan = 32
  let create ~dir ~budget = { dir; budget; held = []; bytes = 0; runs = [] }

  (* A heap word per list cell, a header and padding: what a held line costs beyond its bytes. *)
  let overhead = 48
  let new_run t = Filename.temp_file ~temp_dir:t.dir "sort" ".run"

  let sorted t =
    let a = Array.of_list t.held in
    t.held <- [];
    t.bytes <- 0;
    Array.sort String.compare a;
    a
  ;;

  module Q = Set.Make (struct
      type t = string * int

      let compare (a, i) (b, j) =
        match String.compare a b with
        | 0 -> Int.compare i j
        | c -> c
      ;;
    end)

  let merge paths f =
    let ics = Array.of_list (List.map open_in_bin paths) in
    Fun.protect ~finally:(fun () ->
      Array.iter close_in_noerr ics;
      List.iter Sys.remove paths)
    @@ fun () ->
    let push i q =
      match In_channel.input_line ics.(i) with
      | None -> q
      | Some l -> Q.add (l, i) q
    in
    let q = ref Q.empty in
    Array.iteri (fun i _ -> q := push i !q) ics;
    while not (Q.is_empty !q) do
      let ((l, i) as top) = Q.min_elt !q in
      f l;
      q := push i (Q.remove top !q)
    done
  ;;

  let to_run t emit =
    let p = new_run t in
    Out_channel.with_open_bin p (fun oc ->
      emit (fun l ->
        output_string oc l;
        output_char oc '\n'));
    p
  ;;

  let spill t =
    if t.held <> []
    then (
      let a = sorted t in
      t.runs <- to_run t (fun put -> Array.iter put a) :: t.runs;
      if List.length t.runs >= fan
      then (
        let runs = t.runs in
        t.runs <- [ to_run t (merge runs) ]))
  ;;

  let add t l =
    t.held <- l :: t.held;
    t.bytes <- t.bytes + String.length l + overhead;
    if t.bytes >= t.budget then spill t
  ;;

  let drain t f =
    if t.runs = []
    then Array.iter f (sorted t)
    else (
      spill t;
      let runs = t.runs in
      t.runs <- [];
      merge runs f)
  ;;

  let discard t =
    t.held <- [];
    List.iter
      (fun p ->
         try Sys.remove p with
         | Sys_error _ -> ())
      t.runs;
    t.runs <- []
  ;;
end

(* --- Fields -------------------------------------------------------------------------------------------- *)

let day_number d =
  Scanf.sscanf d "%4d-%2d-%2d" (fun y m d ->
    let y = if m <= 2 then y - 1 else y in
    let era = y / 400 in
    let yoe = y - (era * 400) in
    let doy = (((153 * if m > 2 then m - 3 else m + 9) + 2) / 5) + d - 1 in
    (era * 146097) + (yoe * 365) + (yoe / 4) - (yoe / 100) + doy - 719468)
;;

let date_of_day n = String.sub (T.iso_of_utc (n * 86400)) 0 10
let add_days d n = date_of_day (day_number d + n)
let days_between a b = day_number b - day_number a

let eastern d h m s =
  match T.utc_of_eastern d h m s with
  | Ok t -> t
  | Error e -> refuse "%s" e
;;

let end_of_day d = eastern (add_days d 1) 0 0 0
let embargo = eastern T.embargo_start 0 0 0

let check_clock t =
  if t >= embargo
  then refuse "clock %s is in the protected forward window" (T.iso_of_utc t)
;;

let eastern_date t =
  let d = date_of_day ((t - (4 * 3600)) / 86400) in
  if eastern d 0 0 0 <= t then d else add_days d (-1)
;;

let guarded_date ~name ~line raw =
  match T.parse_date raw with
  | None -> Error ()
  | Some d when d >= T.embargo_start ->
    refuse
      "%s line %d: date in the protected forward window (on or after %s)"
      name
      line
      T.embargo_start
  | Some d -> Ok d
;;

let known_at ~name ~line raw =
  match guarded_date ~name ~line raw with
  | Ok d when String.length raw = 10 -> end_of_day d
  | Ok _ | Error () ->
    let bad () = refuse "%s line %d: unreadable known_at" name line in
    if String.length raw <> 20 || raw.[10] <> 'T' || raw.[19] <> 'Z' then bad ();
    let day =
      match guarded_date ~name ~line (String.sub raw 0 10) with
      | Ok d -> d
      | Error () -> bad ()
    in
    (match Scanf.sscanf (String.sub raw 11 8) "%2d:%2d:%2d%!" (fun h m s -> h, m, s) with
     | h, m, s when h < 24 && m < 60 && s < 60 && h >= 0 && m >= 0 && s >= 0 ->
       let t = (day_number day * 86400) + (h * 3600) + (m * 60) + s in
       if t >= embargo
       then refuse "%s line %d: known_at in the protected forward window" name line;
       t
     | _ -> bad ()
     | exception (Scanf.Scan_failure _ | Failure _ | End_of_file) -> bad ())
;;

let micro raw =
  let digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s in
  let neg, s =
    if String.starts_with ~prefix:"-" raw
    then true, String.sub raw 1 (String.length raw - 1)
    else false, raw
  in
  let mant, exp =
    match String.index_opt (String.uppercase_ascii s) 'E' with
    | None -> s, Some 0
    | Some i ->
      ( String.sub s 0 i
      , let e = String.sub s (i + 1) (String.length s - i - 1) in
        let e' =
          if e <> "" && (e.[0] = '+' || e.[0] = '-')
          then String.sub e 1 (String.length e - 1)
          else e
        in
        if digits e' && String.length e' <= 3
        then Some (int_of_string e' * if e.[0] = '-' then -1 else 1)
        else None )
  in
  let whole, frac =
    match String.index_opt mant '.' with
    | None -> mant, ""
    | Some i -> String.sub mant 0 i, String.sub mant (i + 1) (String.length mant - i - 1)
  in
  let all = whole ^ frac in
  match exp with
  | Some e when digits all && String.length all <= 60 ->
    (* value = all * 10^(e - |frac|); wanted: all * 10^(e - |frac| + 6), truncated *)
    let shift = e - String.length frac + 6 in
    let kept, cut =
      if shift >= 0
      then all ^ String.make (min shift 100) '0', ""
      else (
        let k = String.length all + shift in
        if k <= 0
        then "0", all
        else String.sub all 0 k, String.sub all k (String.length all - k))
    in
    let rec strip i =
      if i < String.length kept - 1 && kept.[i] = '0' then strip (i + 1) else i
    in
    let i = strip 0 in
    let kept = String.sub kept i (String.length kept - i) in
    if String.length kept > 18
    then None
    else (
      let n = int_of_string ("0u" ^ kept) in
      Some ((if neg then -n else n), String.exists (fun c -> c <> '0') cut))
  | _ -> None
;;
