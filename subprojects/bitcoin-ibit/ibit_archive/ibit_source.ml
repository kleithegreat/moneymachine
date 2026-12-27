(* Hour sources; contract in ibit_source.mli. *)

module R = Ibit_replay
module H = Hl_flow_shock

type hour = R.file

let rank = function
  | R.Fills -> 0
  | R.Books -> 1
;;

let compare_hour (a : hour) (b : hour) =
  compare (a.date, a.hour, rank a.kind) (b.date, b.hour, rank b.kind)
;;

let canonical_path (h : hour) =
  let y, m, d = H.civil_of_days h.date in
  let dir =
    match h.kind with
    | R.Fills -> "fills"
    | R.Books -> "books"
  in
  Printf.sprintf "%s/%04d%02d%02d/%02d.jsonl" dir y m d h.hour
;;

let admissible (h : hour) =
  Ibit_admit.era_of_date h.date <> None && h.hour >= 0 && h.hour <= 23
;;

type digest =
  { sha256 : string
  ; bytes : int
  }

type codec =
  | Zstd
  | Lz4

let codec_name = function
  | Zstd -> "zstd"
  | Lz4 -> "lz4"
;;

type stored =
  { member : string
  ; codec : codec
  ; compressed : digest
  ; frames : int
  }

type summary =
  { path : string
  ; logical : digest
  ; lines : int
  ; stored : stored option
  }

type fault =
  | Unlisted
  | Unsafe of string
  | Protected of string
  | Truncated of string
  | Corrupt of string
  | Too_large of string
  | Changed of string
  | Unreadable of string

type refusal =
  { where : string
  ; fault : fault
  }

let refusal_name { where; fault } =
  let kind, detail =
    match fault with
    | Unlisted -> "unlisted", ""
    | Unsafe s -> "unsafe", s
    | Protected s -> "protected", s
    | Truncated s -> "truncated", s
    | Corrupt s -> "corrupt", s
    | Too_large s -> "too_large", s
    | Changed s -> "changed", s
    | Unreadable s -> "unreadable", s
  in
  if detail = ""
  then Printf.sprintf "%s %s" kind where
  else Printf.sprintf "%s %s: %s" kind where detail
;;

type t =
  { listed : hour list
  ; known : (hour, unit) Hashtbl.t
  ; read : hour -> (int -> string -> unit) -> (summary, refusal) result
  ; check : hour -> summary -> (unit, refusal) result
  }

let hours t = t.listed

let guarded t h f =
  if Hashtbl.mem t.known h
  then f ()
  else Error { where = canonical_path h; fault = Unlisted }
;;

let iter t h f = guarded t h (fun () -> t.read h f)
let recheck t h s = guarded t h (fun () -> t.check h s)

let make ~hours ~iter ~recheck =
  let listed = List.sort compare_hour hours in
  let known = Hashtbl.create 1024 in
  let rec go = function
    | [] -> Ok { listed; known; read = iter; check = recheck }
    | h :: rest ->
      let where = canonical_path h in
      if not (admissible h)
      then Error { where; fault = Protected "outside the archival interval" }
      else if Hashtbl.mem known h
      then Error { where; fault = Corrupt "two objects for one hour" }
      else (
        Hashtbl.replace known h ();
        go rest)
  in
  go listed
;;

let max_line = 256 * 1024 * 1024
let max_object = 16 * 1024 * 1024 * 1024

module Splitter = struct
  type s =
    { emit : int -> string -> unit
    ; line_cap : int
    ; object_cap : int
    ; part : Buffer.t (* the open line's bytes from earlier chunks *)
    ; mutable ctx : Digestif.SHA256.ctx
    ; mutable total : int
    ; mutable n : int
    }

  exception Over of string

  let create ?(max_line = max_line) ?(max_object = max_object) emit =
    { emit
    ; line_cap = max_line
    ; object_cap = max_object
    ; part = Buffer.create 4096
    ; ctx = Digestif.SHA256.init ()
    ; total = 0
    ; n = 0
    }
  ;;

  let line s l =
    let n = s.n in
    s.n <- n + 1;
    s.emit n l
  ;;

  let over_line s k =
    if Buffer.length s.part + k > s.line_cap
    then raise (Over (Printf.sprintf "line %d is over %d bytes" s.n s.line_cap))
  ;;

  let feed s b off len =
    s.total <- s.total + len;
    if s.total > s.object_cap
    then raise (Over (Printf.sprintf "object is over %d bytes" s.object_cap));
    s.ctx <- Digestif.SHA256.feed_bytes s.ctx ~off ~len b;
    let stop = off + len in
    let rec go from =
      if from < stop
      then (
        match Bytes.index_from_opt b from '\n' with
        | Some i when i < stop ->
          over_line s (i - from);
          if Buffer.length s.part = 0
          then line s (Bytes.sub_string b from (i - from))
          else (
            Buffer.add_subbytes s.part b from (i - from);
            let l = Buffer.contents s.part in
            Buffer.clear s.part;
            line s l);
          go (i + 1)
        | _ ->
          over_line s (stop - from);
          Buffer.add_subbytes s.part b from (stop - from))
    in
    go off
  ;;

  let finish s =
    if Buffer.length s.part > 0
    then (
      let l = Buffer.contents s.part in
      Buffer.clear s.part;
      line s l);
    { sha256 = Digestif.SHA256.(to_hex (get s.ctx)); bytes = s.total }, s.n
  ;;
end

let of_strings l =
  let tbl = Hashtbl.create 64 in
  List.iter (fun (h, s) -> Hashtbl.replace tbl h s) l;
  let iter h f =
    let s = Hashtbl.find tbl h in
    let sp = Splitter.create f in
    Splitter.feed sp (Bytes.unsafe_of_string s) 0 (String.length s);
    let logical, lines = Splitter.finish sp in
    Ok { path = canonical_path h; logical; lines; stored = None }
  in
  let recheck h (before : summary) =
    match iter h (fun _ _ -> ()) with
    | Ok now when now.logical = before.logical -> Ok ()
    | Ok _ -> Error { where = before.path; fault = Changed "bytes differ" }
    | Error e -> Error e
  in
  make ~hours:(List.map fst l) ~iter ~recheck
;;
