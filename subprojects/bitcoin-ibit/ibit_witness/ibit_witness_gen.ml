(* Synthetic leg streams; contract in ibit_witness_gen.mli. *)

module W = Ibit_witness

type profile =
  { copy_same_line : int
  ; copy_other_line : int
  ; conflict : int
  ; missing_leg : int
  ; tid_reuse : int
  ; repeat_pair : int
  ; repeat_pair_other_size : int
  ; other_dir : int
  ; inverted : int
  ; mismatched : int
  ; malformed : int
  ; never_known : int
  }

let clean =
  { copy_same_line = 0
  ; copy_other_line = 0
  ; conflict = 0
  ; missing_leg = 0
  ; tid_reuse = 0
  ; repeat_pair = 0
  ; repeat_pair_other_size = 0
  ; other_dir = 0
  ; inverted = 0
  ; mismatched = 0
  ; malformed = 0
  ; never_known = 0
  }
;;

let hostile =
  { copy_same_line = 40
  ; copy_other_line = 60
  ; conflict = 20
  ; missing_leg = 30
  ; tid_reuse = 40
  ; repeat_pair = 60
  ; repeat_pair_other_size = 30
  ; other_dir = 40
  ; inverted = 20
  ; mismatched = 50
  ; malformed = 20
  ; never_known = 20
  }
;;

let day_ms = 86_400_000
let day0 = W.days_of_civil 2026 6 13

(* [bits] of hex, [width] digits. *)
let hex st width =
  String.init width (fun _ -> "0123456789abcdef".[Random.State.int st 16])
;;

(* One line is one block. Block [b] of the stream has a fixed identity, so [documented]
   needs no seed. *)
let block_number b = string_of_int (1_000_000_000 + b)
let block_time b = Printf.sprintf "2026-06-13T00:00:00.%09d" b
let is_documented b = b mod 10 = 3

let documented ~trades =
  List.init (trades + 1) Fun.id
  |> List.filter is_documented
  |> List.map (fun b -> block_number b, block_time b)
;;

let pool_size = 4096

let iter ?(far = false) ?(days = 6) p ~seed ~trades f =
  let st = Random.State.make [| 23; seed |] in
  let pool = Array.make (if far then pool_size else 64) None in
  let hit k = k > 0 && Random.State.int st 1000 < k in
  let line = ref 0 in
  let pos = ref 0 in
  let line_day = ref (-1) in
  let step = days * day_ms / max 1 trades in
  let emit (l : W.leg) day =
    let y, m, d = Hl_flow_shock.civil_of_days day in
    let date = Printf.sprintf "%04d%02d%02d" y m d in
    f { l with source = { W.date; hour = 0; line = !line; pos = !pos } };
    incr pos
  in
  let new_line day =
    if day <> !line_day then line_day := day;
    incr line;
    pos := 0
  in
  for i = 0 to trades - 1 do
    let ms = (day0 * day_ms) + (i * step) + Random.State.int st (max 1 step) in
    let day = ms / day_ms in
    let receipt = ms + 150 + Random.State.int st 100 in
    let buy = Random.State.bool st in
    let old () = pool.(Random.State.int st (Array.length pool)) in
    let fresh_line = i = 0 || day <> !line_day || Random.State.int st 3 > 0 in
    if fresh_line then new_line day;
    let block = !line in
    let tside, tdir, mside, mdir =
      if buy
      then "B", "Open Long", "A", "Close Long"
      else "A", "Open Short", "B", "Close Short"
    in
    let taker =
      { W.coin = "BTC"
      ; user = "0x" ^ hex st 40
      ; oid = string_of_int (300_000_000_000 + (2 * i))
      ; block_number = block_number block
      ; block_time = block_time block
      ; side = tside
      ; dir = tdir
      ; crossed = true
      ; px = Printf.sprintf "%d.0" (100_000 + Random.State.int st 5000)
      ; sz = Printf.sprintf "0.%05d" (1 + Random.State.int st 99_998)
      ; time = string_of_int ms
      ; tid = string_of_int (100_000_000_000_000 + Random.State.int st 1_000_000_000)
      ; hash = "0x" ^ hex st 64
      ; receipt_ms = Some receipt
      ; source = { W.date = ""; hour = 0; line = 0; pos = 0 }
      }
    in
    let maker =
      { taker with
        user = "0x" ^ hex st 40
      ; oid = string_of_int (300_000_000_001 + (2 * i))
      ; side = mside
      ; dir = mdir
      ; crossed = false
      }
    in
    let both f (a, b) = f a, f b in
    let taker, maker =
      match old () with
      | Some ((t : W.leg), _) when hit p.tid_reuse ->
        both (fun (l : W.leg) -> { l with tid = t.tid }) (taker, maker)
      | Some (t, m) when hit p.repeat_pair || hit p.repeat_pair_other_size ->
        let sz = if hit 300 then "0.77777" else t.sz in
        let again (o : W.leg) (l : W.leg) =
          { l with user = o.user; oid = o.oid; side = o.side; dir = o.dir; px = o.px; sz }
        in
        again t taker, again m maker
      | _ -> taker, maker
    in
    let taker = if hit p.other_dir then { taker with dir = "Long > Short" } else taker in
    let taker, maker =
      if hit p.inverted
      then { taker with side = maker.side }, { maker with side = taker.side }
      else taker, maker
    in
    let maker =
      if not (hit p.mismatched)
      then maker
      else (
        match Random.State.int st 5 with
        | 0 -> { maker with side = taker.side }
        | 1 -> { maker with px = taker.px ^ "0" }
        | 2 -> { maker with sz = taker.sz ^ "0" }
        | 3 -> { maker with block_time = taker.block_time ^ "0" }
        | _ -> { maker with oid = taker.oid })
    in
    let maker = if hit p.malformed then { maker with sz = "0.0" } else maker in
    let taker = if hit p.never_known then { taker with receipt_ms = None } else taker in
    emit taker day;
    if hit p.copy_same_line then emit taker day;
    if not (hit p.missing_leg) then emit maker day;
    (match old () with
     | Some ((t : W.leg), (m : W.leg)) when hit p.copy_other_line || hit p.conflict ->
       new_line day;
       let again (l : W.leg) = { l with receipt_ms = Some receipt } in
       let sz = if hit 250 then "0.55555" else t.sz in
       emit { (again t) with sz } day;
       emit (again m) day;
       new_line day
     | _ -> ());
    let slot = Random.State.int st (Array.length pool) in
    if (not far) || i < pool_size || Random.State.int st (1 + (i / pool_size)) = 0
    then pool.(slot) <- Some (taker, maker)
  done
;;

let list ?far ?days p ~seed ~trades =
  let acc = ref [] in
  iter ?far ?days p ~seed ~trades (fun l -> acc := l :: !acc);
  List.rev !acc
;;

let peak_rss_mib () =
  match In_channel.with_open_bin "/proc/self/status" In_channel.input_all with
  | exception Sys_error _ -> 0.
  | s ->
    String.split_on_char '\n' s
    |> List.find_map (fun l ->
      match Scanf.sscanf l "VmHWM: %d kB" Fun.id with
      | kb -> Some (float_of_int kb /. 1024.)
      | exception _ -> None)
    |> Option.value ~default:0.
;;
