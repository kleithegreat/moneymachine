(* External sort; contract in ibit_spill.mli. *)

module C = Ibit_codec

type run =
  { file : string
  ; records : int
  ; bytes : int
  ; sha256 : string
  }

let suffix = ".run"
let hex ctx = Digestif.SHA256.(to_hex (get ctx))

let sync_dir dir =
  let fd = Unix.openfile dir [ Unix.O_RDONLY; O_CLOEXEC ] 0 in
  Fun.protect ~finally:(fun () -> Unix.close fd) (fun () -> Unix.fsync fd)
;;

module Store = struct
  type t =
    { dir : string
    ; prefix : string
    ; durable : bool
    ; on_event : string -> unit
    ; mutable next : int
    ; mutable released : run list
    ; mutable written : int
    ; mutable held : int
    ; mutable peak : int
    }

  let create ?(durable = false) ?(prefix = "") ?(on_event = ignore) dir =
    { dir
    ; prefix
    ; durable
    ; on_event
    ; next = 0
    ; released = []
    ; written = 0
    ; held = 0
    ; peak = 0
    }
  ;;

  let dir t = t.dir
  let path t r = Filename.concat t.dir r.file
  let written t = t.written
  let peak t = t.peak

  let remove t r =
    t.on_event ("remove " ^ r.file);
    (try Sys.remove (path t r) with
     | Sys_error _ when not (Sys.file_exists (path t r)) -> ());
    t.held <- t.held - r.bytes
  ;;

  let release t r = if t.durable then t.released <- r :: t.released else remove t r

  let commit t =
    let rs = List.rev t.released in
    t.released <- [];
    List.iter (remove t) rs
  ;;

  let added t r =
    t.written <- t.written + r.bytes;
    t.held <- t.held + r.bytes;
    t.peak <- max t.peak t.held
  ;;

  (* Run files are PREFIX NAME-NNNNNNNN.run; other names are not ours. *)
  let number t file =
    match Filename.chop_suffix_opt ~suffix file with
    | None -> None
    | Some _ when not (String.starts_with ~prefix:t.prefix file) -> None
    | Some stem ->
      (match String.rindex_opt stem '-' with
       | None -> None
       | Some i ->
         let digits = String.sub stem (i + 1) (String.length stem - i - 1) in
         if digits <> "" && String.for_all (fun c -> c >= '0' && c <= '9') digits
         then int_of_string_opt digits
         else None)
  ;;

  let sweep t ~keep =
    let kept = Hashtbl.create 64 in
    List.iter (fun r -> Hashtbl.replace kept r.file ()) keep;
    Array.iter
      (fun file ->
         match number t file with
         | None -> ()
         | Some n ->
           t.next <- max t.next (n + 1);
           if not (Hashtbl.mem kept file)
           then (
             t.on_event ("sweep " ^ file);
             Sys.remove (Filename.concat t.dir file)))
      (Sys.readdir t.dir);
    t.held <- List.fold_left (fun a r -> a + r.bytes) 0 keep;
    t.peak <- max t.peak t.held
  ;;

  let check t r =
    match open_in_bin (path t r) with
    | exception Sys_error e -> Error e
    | ic ->
      Fun.protect
        ~finally:(fun () -> close_in_noerr ic)
        (fun () ->
           if in_channel_length ic <> r.bytes
           then Error (r.file ^ ": size differs")
           else (
             let b = Bytes.create 65_536 in
             let rec go ctx =
               match input ic b 0 (Bytes.length b) with
               | 0 -> hex ctx
               | n -> go (Digestif.SHA256.feed_bytes ctx ~off:0 ~len:n b)
             in
             if go (Digestif.SHA256.init ()) = r.sha256
             then Ok ()
             else Error (r.file ^ ": bytes differ")))
  ;;

  let fresh t name =
    let n = t.next in
    t.next <- n + 1;
    Printf.sprintf "%s%s-%08d%s" t.prefix name n suffix
  ;;
end

(* ---- Records ---- *)

module Put = struct
  let rec int b n =
    if n < 0 then invalid_arg "Ibit_spill.Put.int: negative";
    if n < 128
    then Buffer.add_char b (Char.unsafe_chr n)
    else (
      Buffer.add_char b (Char.unsafe_chr (128 lor (n land 127)));
      int b (n lsr 7))
  ;;

  let bool b v = Buffer.add_char b (if v then '\001' else '\000')

  let string b s =
    int b (String.length s);
    Buffer.add_string b s
  ;;
end

module Get = struct
  type t =
    { mutable buf : bytes
    ; mutable pos : int
    ; mutable stop : int (* end of the current record *)
    }

  let past () = raise (C.Corrupt "record ends early")

  let byte t =
    if t.pos >= t.stop then past ();
    let c = Char.code (Bytes.unsafe_get t.buf t.pos) in
    t.pos <- t.pos + 1;
    c
  ;;

  let int t =
    let rec go shift acc =
      if shift > 56 then raise (C.Corrupt "integer too long");
      let c = byte t in
      let acc = acc lor ((c land 127) lsl shift) in
      if c < 128 then acc else go (shift + 7) acc
    in
    go 0 0
  ;;

  let bool t =
    match byte t with
    | 0 -> false
    | 1 -> true
    | _ -> raise (C.Corrupt "bad boolean")
  ;;

  let string t =
    let n = int t in
    if n < 0 || n > t.stop - t.pos then past ();
    let s = Bytes.sub_string t.buf t.pos n in
    t.pos <- t.pos + n;
    s
  ;;
end

module type Record = sig
  type t

  val compare : t -> t -> int
  val put : Buffer.t -> t -> unit
  val get : Get.t -> t
end

let default_run = 131_072
let default_fan_in = 64

(* A run is one zstd frame of records, each preceded by its length. A 128 KiB window keeps
   [fan_in] open decoders small. *)
let window_log = 17
let io_buffer = 32_768

module Writer = struct
  type t =
    { store : Store.t
    ; file : string
    ; oc : out_channel
    ; enc : C.encoder
    ; raw : Buffer.t
    ; one : Buffer.t
    ; mutable ctx : Digestif.SHA256.ctx
    ; mutable bytes : int
    ; mutable records : int
    }

  let create (store : Store.t) name =
    let file = Store.fresh store name in
    store.on_event ("create " ^ file);
    let oc =
      open_out_gen
        [ Open_wronly; Open_creat; Open_excl; Open_binary ]
        0o600
        (Filename.concat store.dir file)
    in
    { store
    ; file
    ; oc
    ; enc = C.zstd_encoder ~level:1 ~window_log ()
    ; raw = Buffer.create (2 * io_buffer)
    ; one = Buffer.create 512
    ; ctx = Digestif.SHA256.init ()
    ; bytes = 0
    ; records = 0
    }
  ;;

  let out w b n =
    output w.oc b 0 n;
    w.ctx <- Digestif.SHA256.feed_bytes w.ctx ~off:0 ~len:n b;
    w.bytes <- w.bytes + n
  ;;

  let push w =
    let b = Buffer.to_bytes w.raw in
    Buffer.clear w.raw;
    C.encode w.enc b 0 (Bytes.length b) (out w)
  ;;

  let add w put r =
    Buffer.clear w.one;
    put w.one r;
    Put.int w.raw (Buffer.length w.one);
    Buffer.add_buffer w.raw w.one;
    w.records <- w.records + 1;
    if Buffer.length w.raw >= io_buffer then push w
  ;;

  let abort w = close_out_noerr w.oc

  let close w =
    push w;
    C.close w.enc (out w);
    w.store.on_event ("finish " ^ w.file);
    flush w.oc;
    if w.store.durable then Unix.fsync (Unix.descr_of_out_channel w.oc);
    close_out w.oc;
    let r = { file = w.file; records = w.records; bytes = w.bytes; sha256 = hex w.ctx } in
    Store.added w.store r;
    r
  ;;
end

module Reader = struct
  type t =
    { run : run
    ; ic : in_channel
    ; dec : C.decoder
    ; ctx : Digestif.SHA256.ctx ref (* of the file's bytes as they are read *)
    ; g : Get.t
    ; mutable lim : int (* end of the decoded bytes in [g.buf] *)
    ; mutable seen : int
    }

  let create (store : Store.t) (run : run) =
    let ic = open_in_bin (Filename.concat store.dir run.file) in
    { run
    ; ic
    ; dec = C.zstd_decoder ~buffer:io_buffer ~max_window_log:window_log ()
    ; ctx = ref (Digestif.SHA256.init ())
    ; g = { Get.buf = Bytes.create (2 * io_buffer); pos = 0; stop = 0 }
    ; lim = 0
    ; seen = 0
    }
  ;;

  let close r = close_in_noerr r.ic

  (* Decode one more chunk after the unread bytes; false at the end. *)
  let more r =
    let fill b =
      let n = input r.ic b 0 (Bytes.length b) in
      r.ctx := Digestif.SHA256.feed_bytes !(r.ctx) ~off:0 ~len:n b;
      n
    in
    let n = C.pull r.dec ~fill in
    if n = 0
    then false
    else (
      let g = r.g in
      let left = r.lim - g.pos in
      if left + n > Bytes.length g.buf
      then (
        let b = Bytes.create (max (left + n) (2 * Bytes.length g.buf)) in
        Bytes.blit g.buf g.pos b 0 left;
        g.buf <- b)
      else if g.pos > 0
      then Bytes.blit g.buf g.pos g.buf 0 left;
      g.pos <- 0;
      Bytes.blit (C.output r.dec) 0 g.buf left n;
      r.lim <- left + n;
      true)
  ;;

  let rec length r shift acc =
    if r.g.pos >= r.lim
    then if more r then length r shift acc else raise (C.Corrupt "run ends in a length")
    else (
      let c = Char.code (Bytes.get r.g.buf r.g.pos) in
      r.g.pos <- r.g.pos + 1;
      let acc = acc lor ((c land 127) lsl shift) in
      if c < 128
      then acc
      else if shift > 28
      then raise (C.Corrupt "record too long")
      else length r (shift + 7) acc)
  ;;

  let next r get =
    if r.g.pos >= r.lim && not (more r)
    then
      if r.seen <> r.run.records
      then raise (C.Corrupt (r.run.file ^ ": record count differs"))
      else if hex !(r.ctx) <> r.run.sha256
      then raise (C.Corrupt (r.run.file ^ ": bytes differ"))
      else None
    else (
      let n = length r 0 0 in
      while r.lim - r.g.pos < n do
        if not (more r) then raise (C.Corrupt "run ends inside a record")
      done;
      r.g.stop <- r.g.pos + n;
      let v = get r.g in
      if r.g.pos <> r.g.stop then raise (C.Corrupt "record has trailing bytes");
      r.seen <- r.seen + 1;
      Some v)
  ;;
end

module Make (R : Record) = struct
  type t =
    { store : Store.t
    ; name : string
    ; run : int
    ; fan_in : int
    ; mutable buf : R.t list (* newest first *)
    ; mutable held : int
    ; mutable total : int
    ; mutable levels : run list array
      (* level i holds runs made by i merges, newest first; each below [fan_in] long
         between additions *)
    }

  let create ?(run = default_run) ?(fan_in = default_fan_in) ~name store =
    if run < 1 then invalid_arg "Ibit_spill: run size below 1";
    if fan_in < 2 then invalid_arg "Ibit_spill: fan-in below 2";
    { store; name; run; fan_in; buf = []; held = 0; total = 0; levels = [||] }
  ;;

  let length t = t.total

  (* Merge readers through a binary heap of their heads. *)
  let merge t runs f =
    let readers = List.map (Reader.create t.store) runs in
    Fun.protect
      ~finally:(fun () -> List.iter Reader.close readers)
      (fun () ->
         let heap =
           List.filter_map
             (fun r -> Option.map (fun v -> ref v, r) (Reader.next r R.get))
             readers
           |> Array.of_list
         in
         let n = ref (Array.length heap) in
         let less i j = R.compare !(fst heap.(i)) !(fst heap.(j)) < 0 in
         let swap i j =
           let x = heap.(i) in
           heap.(i) <- heap.(j);
           heap.(j) <- x
         in
         let rec down i =
           let l = (2 * i) + 1 in
           if l < !n
           then (
             let m = if l + 1 < !n && less (l + 1) l then l + 1 else l in
             if less m i
             then (
               swap m i;
               down m))
         in
         for i = (!n / 2) - 1 downto 0 do
           down i
         done;
         while !n > 0 do
           let head, r = heap.(0) in
           f !head;
           (match Reader.next r R.get with
            | Some v -> head := v
            | None ->
              decr n;
              swap 0 !n);
           down 0
         done)
  ;;

  let write t each =
    let w = Writer.create t.store t.name in
    match each (Writer.add w R.put) with
    | () -> Writer.close w
    | exception e ->
      Writer.abort w;
      raise e
  ;;

  let merge_to_run t runs =
    let r = write t (merge t runs) in
    List.iter (Store.release t.store) runs;
    r
  ;;

  let rec push_run t level r =
    if level >= Array.length t.levels then t.levels <- Array.append t.levels [| [] |];
    let l = r :: t.levels.(level) in
    if List.length l < t.fan_in
    then t.levels.(level) <- l
    else (
      let merged = merge_to_run t l in
      t.levels.(level) <- [];
      push_run t (level + 1) merged)
  ;;

  let sorted t =
    let a = Array.of_list t.buf in
    t.buf <- [];
    t.held <- 0;
    Array.stable_sort R.compare a;
    a
  ;;

  let spill t =
    if t.held > 0
    then (
      let a = sorted t in
      push_run t 0 (write t (fun add -> Array.iter add a)))
  ;;

  let add t r =
    t.buf <- r :: t.buf;
    t.held <- t.held + 1;
    t.total <- t.total + 1;
    if t.held >= t.run then spill t
  ;;

  let drain t f =
    if Array.for_all (fun l -> l = []) t.levels
    then Array.iter f (sorted t)
    else (
      spill t;
      (* Merge the smallest runs first until one merge can take them all. *)
      let by_size =
        List.sort (fun a b -> compare (a.records, a.file) (b.records, b.file))
      in
      let rec reduce runs =
        let n = List.length runs in
        if n <= t.fan_in
        then runs
        else (
          let take = min t.fan_in (n - t.fan_in + 1) in
          let small = List.filteri (fun i _ -> i < take) runs in
          let rest = List.filteri (fun i _ -> i >= take) runs in
          reduce (by_size (merge_to_run t small :: rest)))
      in
      let runs = reduce (by_size (List.concat (Array.to_list t.levels))) in
      t.levels <- [||];
      merge t runs f;
      List.iter (Store.release t.store) runs)
  ;;

  type state =
    { s_levels : run list array
    ; s_total : int
    }

  let runs s = List.concat (Array.to_list s.s_levels)

  let save t =
    spill t;
    if t.store.durable then sync_dir t.store.dir;
    { s_levels = Array.copy t.levels; s_total = t.total }
  ;;

  let restore ?run ?fan_in ~name store s =
    let t = create ?run ?fan_in ~name store in
    t.levels <- Array.copy s.s_levels;
    t.total <- s.s_total;
    t
  ;;
end
