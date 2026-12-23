(* Bounded-memory archive witness; contract in ibit_witness_stream.mli. *)

module W = Ibit_witness
module Sp = Ibit_spill
module Put = Sp.Put
module Get = Sp.Get

type summary =
  { legs : int
  ; matches : int
  ; buys : int
  ; sells : int
  ; dates : int list
  ; fast : int
  ; slow : int
  ; explained_retransmissions : int
  ; explained_order_pairs : int
  ; late_taker_copies : int
  ; other_actions : (string * int) list
  ; tid_reuse : int
  ; order_pairs_across_blocks : int
  ; discrepancies : (string * int) list
  ; verdict : W.verdict
  ; match_digest : string
  }

(* ---- Order-free digest of the match set ---- *)

let lanes () = Array.make 8 0

let absorb a (key : W.trade_key) sign known_ms =
  let s =
    Printf.sprintf
      "%S %s %s %s %d"
      key.k_coin
      key.k_time
      key.k_tid
      (match sign with
       | W.Buy -> "buy"
       | W.Sell -> "sell")
      known_ms
  in
  let d = Digestif.SHA256.(to_raw_string (digest_string s)) in
  for i = 0 to 7 do
    let word = Int32.to_int (String.get_int32_be d (4 * i)) land 0xffff_ffff in
    a.(i) <- (a.(i) + word) land 0xffff_ffff
  done
;;

let lanes_hex a = String.concat "" (Array.to_list (Array.map (Printf.sprintf "%08x") a))

let sorted_counts tbl =
  Hashtbl.fold (fun k n l -> (k, n) :: l) tbl [] |> List.sort compare
;;

let bump tbl k n =
  Hashtbl.replace tbl k (n + Option.value ~default:0 (Hashtbl.find_opt tbl k))
;;

let summarize (r : W.report) =
  let ds = Hashtbl.create 8 in
  List.iter (fun d -> bump ds (W.discrepancy_name d) 1) r.discrepancies;
  let a = lanes () in
  List.iter (fun (m : W.witness_match) -> absorb a m.key m.sign m.known_ms) r.matches;
  { legs = r.legs
  ; matches = List.length r.matches
  ; buys = r.buys
  ; sells = r.sells
  ; dates = r.dates
  ; fast = r.fast
  ; slow = r.slow
  ; explained_retransmissions = r.explained_retransmissions
  ; explained_order_pairs = r.explained_order_pairs
  ; late_taker_copies = r.late_taker_copies
  ; other_actions = r.other_actions
  ; tid_reuse = List.length r.tid_reuse
  ; order_pairs_across_blocks = r.order_pairs_across_blocks
  ; discrepancies = sorted_counts ds
  ; verdict = r.verdict
  ; match_digest = lanes_hex a
  }
;;

type examples = (string * string list) list

(* ---- Sorted records ---- *)

let put_source b (s : W.source) =
  Put.string b s.date;
  Put.int b s.hour;
  Put.int b s.line;
  Put.int b s.pos
;;

let get_source g : W.source =
  let date = Get.string g in
  let hour = Get.int g in
  let line = Get.int g in
  let pos = Get.int g in
  { date; hour; line; pos }
;;

let ( <?> ) c next = if c <> 0 then c else next ()

(* A usable leg. The sort brings together all uses of one tid, then one event time (one
   trade), then one role, then copies in source order. *)
module Leg = struct
  type t =
    { l : W.leg (* without its receipt: [known] is all that is used *)
    ; event_ms : int
    ; known : int
    ; day : int
    }

  let compare a b =
    String.compare a.l.coin b.l.coin
    <?> fun () ->
    String.compare a.l.tid b.l.tid
    <?> fun () ->
    Int.compare a.event_ms b.event_ms
    <?> fun () ->
    String.compare a.l.time b.l.time
    <?> fun () ->
    Bool.compare a.l.crossed b.l.crossed
    <?> fun () ->
    W.compare_source a.l.source b.l.source
    <?> fun () ->
    (* one position holds one leg; this only makes the order total *)
    Stdlib.compare a b
  ;;

  let put b t =
    let l = t.l in
    Put.string b l.coin;
    Put.string b l.tid;
    Put.string b l.time;
    Put.bool b l.crossed;
    put_source b l.source;
    Put.int b t.known;
    Put.string b l.user;
    Put.string b l.oid;
    Put.string b l.block_number;
    Put.string b l.block_time;
    Put.string b l.side;
    Put.string b l.dir;
    Put.string b l.px;
    Put.string b l.sz;
    Put.string b l.hash;
    Put.int b t.event_ms;
    Put.int b t.day
  ;;

  let get g =
    let coin = Get.string g in
    let tid = Get.string g in
    let time = Get.string g in
    let crossed = Get.bool g in
    let source = get_source g in
    let known = Get.int g in
    let user = Get.string g in
    let oid = Get.string g in
    let block_number = Get.string g in
    let block_time = Get.string g in
    let side = Get.string g in
    let dir = Get.string g in
    let px = Get.string g in
    let sz = Get.string g in
    let hash = Get.string g in
    let event_ms = Get.int g in
    let day = Get.int g in
    { l =
        { coin
        ; user
        ; oid
        ; block_number
        ; block_time
        ; side
        ; dir
        ; crossed
        ; px
        ; sz
        ; time
        ; tid
        ; hash
        ; receipt_ms = None
        ; source
        }
    ; event_ms
    ; known
    ; day
    }
  ;;
end

(* A reconciled trade. The sort brings together one order pair, then one economics class
   within it, then orders copies as the witness does: known time, event time, source. *)
module Pair = struct
  type t =
    { coin : string
    ; taker_oid : string
    ; maker_oid : string
    ; economics : string list (* taker user, maker user, taker side, px, sz *)
    ; known : int
    ; event_ms : int
    ; source : W.source (* the taker's *)
    ; time : string
    ; tid : string
    ; block : string * string
    ; day : int
    ; taker_dir : string
    ; maker_dir : string
    ; maker_side : string
    }

  let compare a b =
    String.compare a.coin b.coin
    <?> fun () ->
    String.compare a.taker_oid b.taker_oid
    <?> fun () ->
    String.compare a.maker_oid b.maker_oid
    <?> fun () ->
    List.compare String.compare a.economics b.economics
    <?> fun () ->
    Int.compare a.known b.known
    <?> fun () ->
    Int.compare a.event_ms b.event_ms
    <?> fun () -> W.compare_source a.source b.source <?> fun () -> Stdlib.compare a b
  ;;

  let put b t =
    Put.string b t.coin;
    Put.string b t.taker_oid;
    Put.string b t.maker_oid;
    Put.int b (List.length t.economics);
    List.iter (Put.string b) t.economics;
    Put.int b t.known;
    Put.int b t.event_ms;
    put_source b t.source;
    Put.string b t.time;
    Put.string b t.tid;
    Put.string b (fst t.block);
    Put.string b (snd t.block);
    Put.int b t.day;
    Put.string b t.taker_dir;
    Put.string b t.maker_dir;
    Put.string b t.maker_side
  ;;

  let get g =
    let coin = Get.string g in
    let taker_oid = Get.string g in
    let maker_oid = Get.string g in
    let n = Get.int g in
    if n > 16 then raise (Ibit_codec.Corrupt "pair economics");
    let economics = List.init n (fun _ -> Get.string g) in
    let known = Get.int g in
    let event_ms = Get.int g in
    let source = get_source g in
    let time = Get.string g in
    let tid = Get.string g in
    let number = Get.string g in
    let btime = Get.string g in
    let day = Get.int g in
    let taker_dir = Get.string g in
    let maker_dir = Get.string g in
    let maker_side = Get.string g in
    { coin
    ; taker_oid
    ; maker_oid
    ; economics
    ; known
    ; event_ms
    ; source
    ; time
    ; tid
    ; block = number, btime
    ; day
    ; taker_dir
    ; maker_dir
    ; maker_side
    }
  ;;
end

module Legs = Sp.Make (Leg)
module Pairs = Sp.Make (Pair)

(* ---- Tallies ---- *)

let max_examples = 5

type tally =
  { found : (string, int) Hashtbl.t
  ; shown : (string, string list) Hashtbl.t (* newest first, at most [max_examples] *)
  ; mutable explained : int
  ; mutable explained_pairs : int
  ; mutable late : int
  }

let note t ?(n = 1) name detail =
  if n > 0
  then (
    bump t.found name n;
    let l = Option.value ~default:[] (Hashtbl.find_opt t.shown name) in
    if List.length l < max_examples then Hashtbl.replace t.shown name (detail () :: l))
;;

let source_text (s : W.source) =
  Printf.sprintf "%s/%02d line %d pos %d" s.date s.hour s.line s.pos
;;

let key_text coin time tid = Printf.sprintf "%s time %s tid %s" coin time tid

type t =
  { config : W.config
  ; documented : (string * string, unit) Hashtbl.t
  ; store : Sp.Store.t
  ; spill : int option
  ; fan_in : int option
  ; legs : Legs.t
  ; tally : tally (* discrepancies of single legs *)
  ; mutable n : int
  ; mutable refused : W.error option
  }

let make ?spill ?fan_in store (config : W.config) legs tally n refused =
  let documented = Hashtbl.create 16 in
  List.iter (fun b -> Hashtbl.replace documented b ()) config.documented;
  { config; documented; store; spill; fan_in; legs; tally; n; refused }
;;

let new_tally () =
  { found = Hashtbl.create 16
  ; shown = Hashtbl.create 16
  ; explained = 0
  ; explained_pairs = 0
  ; late = 0
  }
;;

let legs_name = "legs"
let pairs_name = "pairs"

let create ?spill ?fan_in store config =
  make
    ?spill
    ?fan_in
    store
    config
    (Legs.create ?run:spill ?fan_in ~name:legs_name store)
    (new_tally ())
    0
    None
;;

let add t (leg : W.leg) =
  t.n <- t.n + 1;
  match W.check_leg ~lag_ms:t.config.lag_ms leg with
  | W.Refused e ->
    t.refused
    <- Some
         (match t.refused with
          | None -> e
          | Some e' -> W.later_error e e')
  (* After a refusal only later refusals matter. *)
  | (W.Unusable _ | W.Usable _) when t.refused <> None -> ()
  | W.Unusable d ->
    note t.tally (W.discrepancy_name d) (fun () ->
      match d with
      | W.Malformed { source; reason } -> source_text source ^ ": " ^ reason
      | _ -> source_text leg.source)
  | W.Usable { event_ms; known_ms; day } ->
    Legs.add
      t.legs
      { l = { leg with receipt_ms = None }; event_ms; known = known_ms; day }
;;

(* ---- First merge: copies, pairing, tid reuse ---- *)

(* Copies of one role of one trade, in source order. The kept copy is the one known
   earliest, ties by source. Lines are counted as they close because a repeat inside a
   line is never explained. *)
type role =
  { mutable first : Leg.t option (* any copy, to compare contents with *)
  ; mutable kept : Leg.t option
  ; mutable conflict : bool
  ; mutable line_of : W.source option (* open line *)
  ; mutable line_size : int
  ; mutable line_has_kept : bool
  ; mutable kept_shares_line : bool
  ; mutable sharing : int (* copies in lines holding two or more *)
  ; mutable alone : int
  ; mutable late : int (* copies filed long after the one before *)
  }

let new_role () =
  { first = None
  ; kept = None
  ; conflict = false
  ; line_of = None
  ; line_size = 0
  ; line_has_kept = false
  ; kept_shares_line = false
  ; sharing = 0
  ; alone = 0
  ; late = 0
  }
;;

let close_line r =
  let shares = r.line_size > 1 in
  if shares
  then r.sharing <- r.sharing + r.line_size
  else r.alone <- r.alone + r.line_size;
  if r.line_has_kept then r.kept_shares_line <- shares;
  r.line_size <- 0;
  r.line_has_kept <- false
;;

(* Every recorded field except position and receipt. *)
let same_content (a : W.leg) (b : W.leg) =
  { a with source = b.source; receipt_ms = b.receipt_ms } = b
;;

let same_line (a : W.source) (b : W.source) =
  a.date = b.date && a.hour = b.hour && a.line = b.line
;;

let add_copy r (v : Leg.t) =
  (match r.first with
   | None -> r.first <- Some v
   | Some f -> if not (same_content f.l v.l) then r.conflict <- true);
  (match r.line_of with
   | Some s when same_line s v.l.source -> ()
   | Some s ->
     if W.filed_day v.l.source - W.filed_day s >= W.files_apart then r.late <- r.late + 1;
     close_line r
   | None -> ());
  r.line_of <- Some v.l.source;
  r.line_size <- r.line_size + 1;
  match r.kept with
  | Some k when k.known <= v.known -> ()
  | _ ->
    r.kept <- Some v;
    r.line_has_kept <- true
;;

let is_documented t (l : W.leg) = Hashtbl.mem t.documented (l.block_number, l.block_time)

(* The representative copy, [None] after a conflict or when the role has no copy. *)
let close_role t tally r =
  match r.kept with
  | None -> None
  | Some k ->
    close_line r;
    let key () = key_text k.l.coin k.l.time k.l.tid in
    let detail () =
      Printf.sprintf
        "%s %s first %s"
        (key ())
        (if k.l.crossed then "crossed" else "resting")
        (source_text (Option.get r.first).l.source)
    in
    if r.conflict
    then (
      note tally "content_conflict" detail;
      None)
    else (
      let within = r.sharing - Bool.to_int r.kept_shares_line in
      let across = r.alone - Bool.to_int (not r.kept_shares_line) in
      note tally ~n:within "repeat_within_line" detail;
      if is_documented t k.l
      then tally.explained <- tally.explained + across
      else note tally ~n:across "repeat_across_lines" detail;
      Some k)
;;

let fault_name = function
  | W.Same_side -> "pair_same_side"
  | W.Price -> "pair_price"
  | W.Size -> "pair_size"
  | W.Block_differs -> "pair_block"
  | W.Same_oid -> "pair_same_oid"
;;

let close_trade t tally pairs ~taker ~maker =
  let present r = r.first <> None in
  let tk = close_role t tally taker in
  let mk = close_role t tally maker in
  tally.late <- tally.late + taker.late;
  let missing (v : Leg.t) =
    note tally "missing_leg" (fun () ->
      Printf.sprintf
        "%s only %s at %s"
        (key_text v.l.coin v.l.time v.l.tid)
        (if v.l.crossed then "crossed" else "resting")
        (source_text v.l.source))
  in
  match tk, mk with
  | Some tk, Some mk ->
    (match W.pair_fault tk.l mk.l with
     | Some f ->
       note tally (fault_name f) (fun () ->
         Printf.sprintf
           "%s at %s"
           (key_text tk.l.coin tk.l.time tk.l.tid)
           (source_text tk.l.source))
     | None ->
       Pairs.add
         pairs
         { coin = tk.l.coin
         ; taker_oid = tk.l.oid
         ; maker_oid = mk.l.oid
         ; economics = [ tk.l.user; mk.l.user; tk.l.side; tk.l.px; tk.l.sz ]
         ; known = max tk.known mk.known
         ; event_ms = tk.event_ms
         ; source = tk.l.source
         ; time = tk.l.time
         ; tid = tk.l.tid
         ; block = tk.l.block_number, tk.l.block_time
         ; day = tk.day
         ; taker_dir = tk.l.dir
         ; maker_dir = mk.l.dir
         ; maker_side = mk.l.side
         })
  | Some v, None when not (present maker) -> missing v
  | None, Some v when not (present taker) -> missing v
  | _ -> ()
;;

(* Returns the number of (coin, tid) keys seen at more than one time. *)
let reconcile t tally pairs =
  let reuse = ref 0 in
  let current = ref None in
  let taker = ref (new_role ()) in
  let maker = ref (new_role ()) in
  let times = ref 0 in
  let close () = close_trade t tally pairs ~taker:!taker ~maker:!maker in
  Legs.drain t.legs (fun v ->
    (match !current with
     | Some (c, tid, time) when c = v.l.coin && tid = v.l.tid && time = v.l.time -> ()
     | previous ->
       (match previous with
        | None -> times := 1
        | Some (c, tid, _) ->
          close ();
          if c = v.l.coin && tid = v.l.tid
          then (
            incr times;
            if !times = 2 then incr reuse)
          else times := 1);
       taker := new_role ();
       maker := new_role ();
       current := Some (v.l.coin, v.l.tid, v.l.time));
    add_copy (if v.l.crossed then !taker else !maker) v);
  if !current <> None then close ();
  !reuse
;;

(* ---- Second merge: order pairs, direction, counts ---- *)

type counts =
  { mutable matched : int
  ; mutable buy : int
  ; mutable sell : int
  ; mutable fast_n : int
  ; mutable slow_n : int
  ; mutable across : int
  ; days : (int, unit) Hashtbl.t
  ; others : (string, int) Hashtbl.t
  ; digest : int array
  }

let judge tally c (p : Pair.t) =
  let taker_side = List.nth p.economics 2 in
  let disagrees dir side role =
    match W.decode_dir dir with
    | Some d when Some d <> W.side_direction side ->
      note tally "side_disagreement" (fun () ->
        Printf.sprintf "%s %s dir %S side %S" (key_text p.coin p.time p.tid) role dir side);
      true
    | _ -> false
  in
  let bad_t = disagrees p.taker_dir taker_side "crossed" in
  let bad_m = disagrees p.maker_dir p.maker_side "resting" in
  match W.decode_dir p.taker_dir with
  | None -> bump c.others p.taker_dir 1
  | Some sign when not (bad_t || bad_m) ->
    c.matched <- c.matched + 1;
    (match sign with
     | W.Buy -> c.buy <- c.buy + 1
     | W.Sell -> c.sell <- c.sell + 1);
    (match W.era_of_day p.day with
     | W.Fast -> c.fast_n <- c.fast_n + 1
     | W.Slow -> c.slow_n <- c.slow_n + 1);
    Hashtbl.replace c.days p.day ();
    absorb c.digest { k_coin = p.coin; k_time = p.time; k_tid = p.tid } sign p.known
  | Some _ -> ()
;;

(* Within one order pair, trades of one economics class arrive in known order. The first
   is kept with its block; later ones in that block are kept, and ones in any other block
   repeat it. *)
let count_pairs t tally pairs c =
  let pair = ref None in
  (* (coin, taker oid, maker oid), first block, whether another block was seen *)
  let cls = ref None in
  (* economics, kept block, latest kept trade *)
  Pairs.drain pairs (fun p ->
    let id = p.coin, p.taker_oid, p.maker_oid in
    (match !pair with
     | Some (id', block, crossed_blocks) when id' = id ->
       if (not crossed_blocks) && block <> p.block
       then (
         c.across <- c.across + 1;
         pair := Some (id', block, true))
     | _ ->
       pair := Some (id, p.block, false);
       cls := None);
    match !cls with
    | Some (e, block, (kept : Pair.t)) when e = p.economics && block <> p.block ->
      if Hashtbl.mem t.documented p.block
      then (
        tally.explained <- tally.explained + 1;
        tally.explained_pairs <- tally.explained_pairs + 1)
      else
        note tally "repeated_order_pair" (fun () ->
          Printf.sprintf
            "%s repeats %s"
            (key_text p.coin p.time p.tid)
            (key_text kept.coin kept.time kept.tid))
    | _ ->
      cls := Some (p.economics, p.block, p);
      judge tally c p)
;;

let finish t =
  match t.refused with
  | Some e -> Error e
  | None ->
    let tally =
      { found = Hashtbl.copy t.tally.found
      ; shown = Hashtbl.copy t.tally.shown
      ; explained = t.tally.explained
      ; explained_pairs = 0
      ; late = 0
      }
    in
    let pairs = Pairs.create ?run:t.spill ?fan_in:t.fan_in ~name:pairs_name t.store in
    let tid_reuse = reconcile t tally pairs in
    let c =
      { matched = 0
      ; buy = 0
      ; sell = 0
      ; fast_n = 0
      ; slow_n = 0
      ; across = 0
      ; days = Hashtbl.create 256
      ; others = Hashtbl.create 8
      ; digest = lanes ()
      }
    in
    count_pairs t tally pairs c;
    let dates = Hashtbl.fold (fun d () l -> d :: l) c.days [] |> List.sort compare in
    let discrepancies = sorted_counts tally.found in
    let unexplained = List.fold_left (fun a (_, n) -> a + n) 0 discrepancies in
    let verdict =
      W.verdict_of
        ~unexplained
        (W.shortfalls
           t.config.criteria
           ~matches:c.matched
           ~dates:(List.length dates)
           ~buys:c.buy
           ~sells:c.sell
           ~fast:c.fast_n
           ~slow:c.slow_n)
    in
    let examples =
      Hashtbl.fold (fun k l acc -> (k, List.rev l) :: acc) tally.shown []
      |> List.sort compare
    in
    Ok
      ( { legs = t.n
        ; matches = c.matched
        ; buys = c.buy
        ; sells = c.sell
        ; dates
        ; fast = c.fast_n
        ; slow = c.slow_n
        ; explained_retransmissions = tally.explained
        ; explained_order_pairs = tally.explained_pairs
        ; late_taker_copies = tally.late
        ; other_actions = sorted_counts c.others
        ; tid_reuse
        ; order_pairs_across_blocks = c.across
        ; discrepancies
        ; verdict
        ; match_digest = lanes_hex c.digest
        }
      , examples )
;;

(* ---- Restart ---- *)

type state =
  { s_legs : Legs.state
  ; s_found : (string * int) list
  ; s_shown : (string * string list) list
  ; s_n : int
  ; s_refused : W.error option
  }

let save t =
  { s_legs = Legs.save t.legs
  ; s_found = sorted_counts t.tally.found
  ; s_shown = Hashtbl.fold (fun k l acc -> (k, l) :: acc) t.tally.shown []
  ; s_n = t.n
  ; s_refused = t.refused
  }
;;

let runs s = Legs.runs s.s_legs

let restore ?spill ?fan_in store config s =
  let tally = new_tally () in
  List.iter (fun (k, n) -> Hashtbl.replace tally.found k n) s.s_found;
  List.iter (fun (k, l) -> Hashtbl.replace tally.shown k l) s.s_shown;
  make
    ?spill
    ?fan_in
    store
    config
    (Legs.restore ?run:spill ?fan_in ~name:legs_name store s.s_legs)
    tally
    s.s_n
    s.s_refused
;;
