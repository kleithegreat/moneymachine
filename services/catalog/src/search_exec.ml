open! Core

type doc =
  { doc_id : string
  ; entity_id : string option
  ; source_id : string
  ; doc_type : string
  ; title : string
  ; body : string
  ; known_at : Ts.t
  ; raw_hash : string
  ; license_class : string
  }
[@@deriving sexp_of, equal]

let none_entity = "__NONE__"

(* tantivy computes scores in f32. Rounding each double result to f32 gives
   the correctly rounded f32 result for +, -, *, /. *)
module F32 = struct
  let round x = Int32.float_of_bits (Int32.bits_of_float x)
  let add a b = round (a +. b)
  let mul a b = round (a *. b)
  let div a b = round (a /. b)
  let of_int n = round (Float.of_int n)

  (* Rust's [f32::ln] calls glibc's [logf], which is not correctly rounded.
     This is Arm optimized-routines' [math/logf.c] (MIT), as shipped in glibc
     2.42 and built for x86-64 CPUs with FMA (the ifunc-selected [__logf_fma],
     where GCC contracts each [a * b + c]); it agrees with that libm on every
     float >= 1. Only finite x >= 1 reach it. *)
  let logf_table =
    [| 0x1.661ec79f8f3bep+0, -0x1.57bf7808caadep-2
     ; 0x1.571ed4aaf883dp+0, -0x1.2bef0a7c06ddbp-2
     ; 0x1.49539f0f010bp+0, -0x1.01eae7f513a67p-2
     ; 0x1.3c995b0b80385p+0, -0x1.b31d8a68224e9p-3
     ; 0x1.30d190c8864a5p+0, -0x1.6574f0ac07758p-3
     ; 0x1.25e227b0b8eap+0, -0x1.1aa2bc79c81p-3
     ; 0x1.1bb4a4a1a343fp+0, -0x1.a4e76ce8c0e5ep-4
     ; 0x1.12358f08ae5bap+0, -0x1.1973c5a611cccp-4
     ; 0x1.0953f419900a7p+0, -0x1.252f438e10c1ep-5
     ; 0x1p+0, 0x0p+0
     ; 0x1.e608cfd9a47acp-1, 0x1.aa5aa5df25984p-5
     ; 0x1.ca4b31f026aap-1, 0x1.c5e53aa362eb4p-4
     ; 0x1.b2036576afce6p-1, 0x1.526e57720db08p-3
     ; 0x1.9c2d163a1aa2dp-1, 0x1.bc2860d22477p-3
     ; 0x1.886e6037841edp-1, 0x1.1058bc8a07ee1p-2
     ; 0x1.767dcf5534862p-1, 0x1.4043057b6ee09p-2
    |]
  ;;

  let ln x =
    let bits v = Int32.to_int_trunc (Int32.bits_of_float v) land 0xFFFF_FFFF in
    let ix = bits x in
    if ix = 0x3f80_0000
    then 0.
    else if (ix - 0x0080_0000) land 0xFFFF_FFFF >= 0x7f80_0000 - 0x0080_0000
    then (* Zero, subnormal, negative, infinite or NaN: unused here. *)
      round (Float.log x)
    else (
      let tmp = (ix - 0x3f33_0000) land 0xFFFF_FFFF in
      let i = (tmp lsr 19) land 15 in
      let k = (if tmp >= 0x8000_0000 then tmp - 0x1_0000_0000 else tmp) asr 23 in
      let iz = (ix - (tmp land 0xff80_0000)) land 0xFFFF_FFFF in
      let invc, logc = logf_table.(i) in
      let z = Int32.float_of_bits (Int32.of_int_trunc iz) in
      let fma = Stdlib.Float.fma in
      let r = fma z invc (-1.) in
      let y0 = fma (Float.of_int k) 0x1.62e42fefa39efp-1 logc in
      let r2 = r *. r in
      let y = fma 0x1.5575b0be00b6ap-2 r (-0x1.ffffef20a4123p-2) in
      let y = fma (-0x1.00ea348b88334p-2) r2 y in
      round (fma y r2 (y0 +. r)))
  ;;
end

[@@@ocamlformat "disable"]

let fieldnorm_table =
  [| 0; 1; 2; 3; 4; 5; 6; 7; 8; 9; 10; 11; 12; 13; 14; 15; 16; 17; 18; 19; 20; 21; 22;
     23; 24; 25; 26; 27; 28; 29; 30; 31; 32; 33; 34; 35; 36; 37; 38; 39; 40; 42; 44;
     46; 48; 50; 52; 54; 56; 60; 64; 68; 72; 76; 80; 84; 88; 96; 104; 112; 120; 128;
     136; 144; 152; 168; 184; 200; 216; 232; 248; 264; 280; 312; 344; 376; 408; 440;
     472; 504; 536; 600; 664; 728; 792; 856; 920; 984; 1048; 1176; 1304; 1432; 1560;
     1688; 1816; 1944; 2072; 2328; 2584; 2840; 3096; 3352; 3608; 3864; 4120; 4632;
     5144; 5656; 6168; 6680; 7192; 7704; 8216; 9240; 10264; 11288; 12312; 13336; 14360;
     15384; 16408; 18456; 20504; 22552; 24600; 26648; 28696; 30744; 32792; 36888;
     40984; 45080; 49176; 53272; 57368; 61464; 65560; 73752; 81944; 90136; 98328;
     106520; 114712; 122904; 131096; 147480; 163864; 180248; 196632; 213016; 229400;
     245784; 262168; 294936; 327704; 360472; 393240; 426008; 458776; 491544; 524312;
     589848; 655384; 720920; 786456; 851992; 917528; 983064; 1048600; 1179672; 1310744;
     1441816; 1572888; 1703960; 1835032; 1966104; 2097176; 2359320; 2621464; 2883608;
     3145752; 3407896; 3670040; 3932184; 4194328; 4718616; 5242904; 5767192; 6291480;
     6815768; 7340056; 7864344; 8388632; 9437208; 10485784; 11534360; 12582936;
     13631512; 14680088; 15728664; 16777240; 18874392; 20971544; 23068696; 25165848;
     27263000; 29360152; 31457304; 33554456; 37748760; 41943064; 46137368; 50331672;
     54525976; 58720280; 62914584; 67108888; 75497496; 83886104; 92274712; 100663320;
     109051928; 117440536; 125829144; 134217752; 150994968; 167772184; 184549400;
     201326616; 218103832; 234881048; 251658264; 268435480; 301989912; 335544344;
     369098776; 402653208; 436207640; 469762072; 503316504; 536870936; 603979800;
     671088664; 738197528; 805306392; 872415256; 939524120; 1006632984; 1073741848;
     1207959576; 1342177304; 1476395032; 1610612760; 1744830488; 1879048216; 2013265944 |]
;;
[@@@ocamlformat "enable"]

(* [fieldnorm_to_id]: index of the largest table entry <= [n]. *)
let fieldnorm_id n =
  let rec go lo hi =
    (* Invariant: table.(lo) <= n < table.(hi + 1) once lo = hi. *)
    if lo >= hi
    then lo
    else (
      let mid = (lo + hi + 1) / 2 in
      if fieldnorm_table.(mid) <= n then go mid hi else go lo (mid - 1))
  in
  go 0 255
;;

type postings =
  { pdocs : int array
  ; tfs : int array
  ; positions : int array array
  }

type field_index =
  { terms : (string, postings) Hashtbl.t
  ; norm_ids : int array
  ; total_tokens : int
  }

type segment =
  { seg_docs : doc array
  ; seg_alive : bool array
  ; title_index : field_index
  ; body_index : field_index
  ; known_us : int array
  ; min_known : int
  ; max_known : int
  }

let docs seg = seg.seg_docs
let alive seg = seg.seg_alive

let build_field_index texts =
  let acc = Hashtbl.create (module String) in
  let norms =
    Array.mapi texts ~f:(fun d text ->
      let toks = Search_text.tokenize text in
      Array.iter toks ~f:(fun (tok : Search_text.token) ->
        Hashtbl.update acc tok.text ~f:(function
          | Some ((d', positions) :: rest) when d' = d ->
            (d, tok.position :: positions) :: rest
          | Some rest -> (d, [ tok.position ]) :: rest
          | None -> [ d, [ tok.position ] ]));
      Array.length toks)
  in
  let terms =
    Hashtbl.map acc ~f:(fun rev ->
      let entries = Array.of_list (List.rev rev) in
      { pdocs = Array.map entries ~f:fst
      ; tfs = Array.map entries ~f:(fun (_, ps) -> List.length ps)
      ; positions = Array.map entries ~f:(fun (_, ps) -> Array.of_list (List.rev ps))
      })
  in
  { terms
  ; norm_ids = Array.map norms ~f:fieldnorm_id
  ; total_tokens = Array.sum (module Int) norms ~f:Fn.id
  }
;;

let segment_of_docs docs =
  let known_us = Array.map docs ~f:(fun d -> d.known_at) in
  { seg_docs = docs
  ; seg_alive = Array.map docs ~f:(fun _ -> true)
  ; title_index = build_field_index (Array.map docs ~f:(fun d -> d.title))
  ; body_index = build_field_index (Array.map docs ~f:(fun d -> d.body))
  ; known_us
  ; min_known = Array.fold known_us ~init:Int.max_value ~f:Int.min
  ; max_known = Array.fold known_us ~init:Int.min_value ~f:Int.max
  }
;;

let field_index seg : Search_query.field -> field_index = function
  | Title -> seg.title_index
  | Body -> seg.body_index
;;

let max_doc seg = Array.length seg.seg_docs
let num_alive seg = Array.count seg.seg_alive ~f:Fn.id

(* --- DocSet / Scorer -------------------------------------------------- *)

let terminated = 0x7FFF_FFFF
let horizon = 4096

type danger =
  | Found
  | Lower_bound of int
[@@deriving equal]

type kind =
  | K_term
  | K_empty
  | K_all
  | K_other

type scorer =
  { doc : unit -> int
  ; advance : unit -> int
  ; seek : int -> int
  ; seek_danger : int -> danger
  ; score : unit -> float
  ; size_hint : unit -> int
  ; cost : unit -> int
  ; kind : kind
  }

(* [DocSet::seek_danger]'s default implementation. *)
let default_seek_danger ~doc ~seek target =
  if target >= terminated
  then Lower_bound target
  else (
    let d = doc () in
    let d = if d < target then seek target else d in
    if d = target then Found else Lower_bound d)
;;

let empty_scorer =
  let t () = terminated in
  { doc = t
  ; advance = t
  ; seek = (fun _ -> terminated)
  ; seek_danger = (fun _ -> Lower_bound terminated)
  ; score = (fun () -> 0.)
  ; size_hint = (fun () -> 0)
  ; cost = (fun () -> 0)
  ; kind = K_empty
  }
;;

(* A sorted doc array; [size_hint]/[cost] and [score] are supplied. *)
let array_scorer docs ~size_hint ~cost ~score ~kind =
  let n = Array.length docs in
  let idx = ref 0 in
  let doc () = if !idx < n then docs.(!idx) else terminated in
  let advance () =
    if !idx < n then incr idx;
    doc ()
  in
  let seek target =
    while !idx < n && docs.(!idx) < target do
      incr idx
    done;
    doc ()
  in
  { doc
  ; advance
  ; seek
  ; seek_danger = default_seek_danger ~doc ~seek
  ; score = (fun () -> score !idx)
  ; size_hint
  ; cost
  ; kind
  }
;;

let const_scorer docs ~size_hint ~cost =
  array_scorer docs ~size_hint ~cost ~score:(fun _ -> 1.0) ~kind:K_other
;;

let all_scorer max_doc =
  { (const_scorer
       (Array.init max_doc ~f:Fn.id)
       ~size_hint:(fun () -> max_doc)
       ~cost:(fun () -> max_doc))
    with
    kind = K_all
  }
;;

let estimate_intersection sizes max_docs =
  match sizes with
  | [] -> 0
  | _ when max_docs = 0 -> 0
  | first :: rest ->
    let estimate, smallest, _ =
      List.fold
        rest
        ~init:(Float.of_int first, Float.of_int first, 1.3)
        ~f:(fun (estimate, smallest, co_loc) size ->
          let co_loc = Float.max (co_loc -. 0.1) 1.0 in
          ( estimate *. (Float.of_int size /. Float.of_int max_docs *. co_loc)
          , Float.min smallest (Float.of_int size)
          , co_loc ))
    in
    Float.to_int (Float.min (Float.round estimate) smallest)
;;

let estimate_union sizes max_docs =
  let not_in_any =
    List.fold sizes ~init:1.0 ~f:(fun acc size ->
      acc *. (1.0 -. (Float.of_int size /. Float.of_int max_docs *. 0.8)))
  in
  let estimate = Float.round (Float.of_int max_docs *. (1.0 -. not_in_any)) in
  (* Rust's [f64::min] ignores NaN; [as u32] saturates. *)
  let m = Float.of_int max_docs in
  let v = if Float.is_nan estimate then m else Float.min estimate m in
  if Float.is_nan v || Float.( <= ) v 0. then 0 else Float.to_int v
;;

(* [go_to_first_doc]. *)
let align (docsets : scorer list) =
  let rec loop candidate =
    let rec pass = function
      | [] -> candidate
      | (ds : scorer) :: rest ->
        if ds.seek candidate > candidate then loop (ds.doc ()) else pass rest
    in
    pass docsets
  in
  loop (List.fold docsets ~init:0 ~f:(fun m ds -> Int.max m (ds.doc ())))
;;

let intersection_of (left : scorer) (right : scorer) (others : scorer list) ~num_docs =
  let advance () =
    let rec outer candidate =
      if candidate >= terminated
      then (
        ignore (left.seek terminated : int);
        terminated)
      else (
        let candidate = left.seek candidate in
        match right.seek_danger candidate with
        | Lower_bound b -> outer b
        | Found ->
          let rec check = function
            | [] -> candidate
            | (o : scorer) :: rest ->
              (match o.seek_danger candidate with
               | Lower_bound b -> outer b
               | Found -> check rest)
          in
          check others)
    in
    outer (left.doc () + 1)
  in
  let seek target =
    ignore (left.seek target : int);
    align (left :: right :: others)
  in
  let seek_danger target =
    let rec go = function
      | [] -> Found
      | (ds : scorer) :: rest ->
        (match ds.seek_danger target with
         | Lower_bound _ as lb -> lb
         | Found -> go rest)
    in
    go (left :: right :: others)
  in
  { doc = left.doc
  ; advance
  ; seek
  ; seek_danger
  ; score =
      (fun () ->
        let lr = F32.add (left.score ()) (right.score ()) in
        F32.add
          lr
          (List.fold others ~init:(-0.) ~f:(fun acc o -> F32.add acc (o.score ()))))
  ; size_hint =
      (fun () ->
        estimate_intersection
          (List.map (left :: right :: others) ~f:(fun ds -> ds.size_hint ()))
          num_docs)
  ; cost = left.cost
  ; kind = K_other
  }
;;

(* [intersect_scorers]. *)
let intersect_scorers scorers ~num_docs =
  match scorers with
  | [] -> empty_scorer
  | [ single ] -> single
  | _ ->
    let sorted =
      List.stable_sort scorers ~compare:(fun a b -> Int.compare (a.cost ()) (b.cost ()))
    in
    if align sorted = terminated
    then empty_scorer
    else (
      match sorted with
      | left :: right :: others -> intersection_of left right others ~num_docs
      | [] | [ _ ] -> empty_scorer)
;;

(* [BufferedUnionScorer] with [SumCombiner]. The order in which child scores
   are added depends on [swap_remove] in [unordered_drain_filter], so this
   follows the Rust code step by step. *)
let union_scorer (children : scorer list) ~num_docs =
  let docsets =
    ref (Array.of_list (List.filter children ~f:(fun c -> c.doc () <> terminated)))
  in
  let len = ref (Array.length !docsets) in
  let present = Array.create ~len:horizon false in
  let acc = Array.create ~len:horizon 0. in
  let buckets = horizon / 64 in
  let bucket_idx = ref buckets in
  let window_start = ref 0 in
  let doc = ref 0 in
  let score = ref 0. in
  let drain_filter pred =
    let i = ref 0 in
    while !i < !len do
      if pred !docsets.(!i)
      then (
        !docsets.(!i) <- !docsets.(!len - 1);
        decr len)
      else incr i
    done
  in
  let refill () =
    if !len = 0
    then false
    else (
      let min_doc = ref terminated in
      for i = 0 to !len - 1 do
        min_doc := Int.min !min_doc (!docsets.(i).doc ())
      done;
      let min_doc = !min_doc in
      window_start := min_doc;
      bucket_idx := 0;
      doc := min_doc;
      drain_filter (fun (sc : scorer) ->
        let limit = min_doc + horizon in
        let rec loop () =
          let d = sc.doc () in
          if d >= limit
          then false
          else (
            let delta = d - min_doc in
            present.(delta) <- true;
            acc.(delta) <- F32.add acc.(delta) (sc.score ());
            if sc.advance () = terminated then true else loop ())
        in
        loop ());
      true)
  in
  let advance_buffered () =
    let rec go () =
      if !bucket_idx >= buckets
      then false
      else (
        let base = !bucket_idx * 64 in
        let rec lowest d =
          if d >= base + 64 then None else if present.(d) then Some d else lowest (d + 1)
        in
        match lowest base with
        | Some delta ->
          present.(delta) <- false;
          doc := !window_start + delta;
          score := acc.(delta);
          acc.(delta) <- 0.;
          true
        | None ->
          incr bucket_idx;
          go ())
    in
    go ()
  in
  let advance () =
    if advance_buffered ()
    then !doc
    else if not (refill ())
    then (
      doc := terminated;
      terminated)
    else if not (advance_buffered ())
    then terminated
    else !doc
  in
  let clear_slots lo hi =
    for d = lo to hi - 1 do
      present.(d) <- false;
      acc.(d) <- 0.
    done
  in
  let seek target =
    if !doc >= target
    then !doc
    else (
      let gap = target - !window_start in
      if gap < horizon
      then (
        let new_bucket = gap / 64 in
        clear_slots (!bucket_idx * 64) (new_bucket * 64);
        bucket_idx := new_bucket;
        let d = ref !doc in
        while !d < target do
          d := advance ()
        done;
        !d)
      else (
        clear_slots 0 horizon;
        drain_filter (fun (ds : scorer) ->
          if ds.doc () < target then ignore (ds.seek target : int);
          ds.doc () = terminated);
        if not (refill ())
        then (
          doc := terminated;
          terminated)
        else advance ()))
  in
  let seek_danger target =
    if target >= terminated
    then Lower_bound terminated
    else if (target - !window_start) land 0xFFFF_FFFF < horizon
    then (
      let d = seek target in
      if d = target then Found else Lower_bound d)
    else (
      let rec probe i min_new =
        if i >= !len
        then Lower_bound min_new
        else (
          match !docsets.(i).seek_danger target with
          | Found ->
            ignore (seek target : int);
            Found
          | Lower_bound b -> probe (i + 1) (Int.min min_new b))
      in
      probe 0 terminated)
  in
  let live () = List.init !len ~f:(fun i -> !docsets.(i)) in
  if refill () then ignore (advance () : int) else doc := terminated;
  { doc = (fun () -> !doc)
  ; advance
  ; seek
  ; seek_danger
  ; score = (fun () -> !score)
  ; size_hint =
      (fun () ->
        estimate_union (List.map (live ()) ~f:(fun ds -> ds.size_hint ())) num_docs)
  ; cost = (fun () -> List.sum (module Int) (live ()) ~f:(fun ds -> ds.cost ()))
  ; kind = K_other
  }
;;

let exclude_scorer (underlying : scorer) (exclusions : scorer list) =
  let contains d =
    List.exists exclusions ~f:(fun (e : scorer) -> equal_danger (e.seek_danger d) Found)
  in
  while underlying.doc () <> terminated && contains (underlying.doc ()) do
    ignore (underlying.advance () : int)
  done;
  let rec advance () =
    let c = underlying.advance () in
    if c = terminated then terminated else if not (contains c) then c else advance ()
  in
  let seek target =
    let c = underlying.seek target in
    if c = terminated then terminated else if not (contains c) then c else advance ()
  in
  { doc = underlying.doc
  ; advance
  ; seek
  ; seek_danger = default_seek_danger ~doc:underlying.doc ~seek
  ; score = underlying.score
  ; size_hint = underlying.size_hint
  ; cost = underlying.size_hint
  ; kind = K_other
  }
;;

let req_opt_scorer (req : scorer) (opt : scorer) =
  let cache = ref None in
  let reset f x =
    cache := None;
    f x
  in
  { doc = req.doc
  ; advance = reset req.advance
  ; seek = reset req.seek
  ; seek_danger = reset req.seek_danger
  ; score =
      (fun () ->
        match !cache with
        | Some s -> s
        | None ->
          let d = req.doc () in
          let s = F32.add 0. (req.score ()) in
          let s =
            if opt.doc () <= d && opt.seek d = d then F32.add s (opt.score ()) else s
          in
          cache := Some s;
          s)
  ; size_hint = req.size_hint
  ; cost = req.cost
  ; kind = K_other
  }
;;

(* --- BM25 ------------------------------------------------------------- *)

let k1 = F32.round 1.2
let b = F32.round 0.75

type bm25 =
  { weight : float
  ; cache : float array
  }

let idf ~doc_freq ~num_docs =
  let x =
    F32.div
      (F32.add (F32.of_int (num_docs - doc_freq)) 0.5)
      (F32.add (F32.of_int doc_freq) 0.5)
  in
  F32.ln (F32.add 1.0 x)
;;

let bm25 ~idf ~avg =
  { weight = F32.mul idf (F32.add 1.0 k1)
  ; cache =
      Array.map fieldnorm_table ~f:(fun norm ->
        F32.mul
          k1
          (F32.add (F32.add 1.0 (-.b)) (F32.div (F32.mul b (F32.of_int norm)) avg)))
  }
;;

let bm25_score w ~norm_id ~tf =
  let tf = F32.of_int tf in
  F32.mul w.weight (F32.div tf (F32.add tf w.cache.(norm_id)))
;;

(* --- Weights ---------------------------------------------------------- *)

type raw_field =
  | F_source
  | F_license
  | F_doc_type
  | F_entity

type weight =
  | W_term of Search_query.field * string * bm25
  | W_phrase of Search_query.field * (int * string) list * bm25
  | W_bool of (Search_query.occur * weight) list * int
  | W_empty
  | W_range of int
  | W_set of raw_field * String.Set.t

let lookup seg field term = Hashtbl.find (field_index seg field).terms term

let rec build_weight segments (q : Search_query.t) =
  let num_docs = List.sum (module Int) segments ~f:max_doc in
  let avg field =
    F32.div
      (F32.of_int
         (List.sum (module Int) segments ~f:(fun s -> (field_index s field).total_tokens)))
      (F32.of_int num_docs)
  in
  let doc_freq field term =
    List.sum
      (module Int)
      segments
      ~f:(fun s ->
        match lookup s field term with
        | Some p -> Array.length p.pdocs
        | None -> 0)
  in
  match q with
  | Term { field; term } ->
    W_term
      ( field
      , term
      , bm25 ~idf:(idf ~doc_freq:(doc_freq field term) ~num_docs) ~avg:(avg field) )
  | Phrase { field; terms } ->
    let idf_sum =
      List.fold terms ~init:0. ~f:(fun acc (_, term) ->
        F32.add acc (idf ~doc_freq:(doc_freq field term) ~num_docs))
    in
    W_phrase (field, terms, bm25 ~idf:idf_sum ~avg:(avg field))
  | Boolean { clauses; minimum_should_match } ->
    W_bool
      ( List.map clauses ~f:(fun (occur, q) -> occur, build_weight segments q)
      , minimum_should_match )
  | Empty -> W_empty
;;

let raw_value (d : doc) = function
  | F_source -> d.source_id
  | F_license -> d.license_class
  | F_doc_type -> d.doc_type
  | F_entity -> Option.value d.entity_id ~default:none_entity
;;

let term_scorer seg field term w =
  match lookup seg field term with
  | None -> empty_scorer
  | Some p ->
    let n = Array.length p.pdocs in
    let norm_ids = (field_index seg field).norm_ids in
    array_scorer
      p.pdocs
      ~size_hint:(fun () -> n)
      ~cost:(fun () -> n)
      ~score:(fun i -> bm25_score w ~norm_id:norm_ids.(p.pdocs.(i)) ~tf:p.tfs.(i))
      ~kind:K_term
;;

let phrase_scorer seg field terms w =
  let postings =
    List.map terms ~f:(fun (offset, term) -> offset, lookup seg field term)
  in
  if List.exists postings ~f:(fun (_, p) -> Option.is_none p)
  then empty_scorer
  else (
    let max_offset = List.fold terms ~init:0 ~f:(fun m (o, _) -> Int.max m o) in
    (* Each docset pairs a doc cursor with its postings and offset. *)
    let cursors =
      List.filter_map postings ~f:(fun (offset, p) ->
        Option.map p ~f:(fun p ->
          let n = Array.length p.pdocs in
          let idx = ref 0 in
          let sc =
            let doc () = if !idx < n then p.pdocs.(!idx) else terminated in
            let seek target =
              while !idx < n && p.pdocs.(!idx) < target do
                incr idx
              done;
              doc ()
            in
            { doc
            ; advance =
                (fun () ->
                  if !idx < n then incr idx;
                  doc ())
            ; seek
            ; seek_danger = default_seek_danger ~doc ~seek
            ; score = (fun () -> 0.)
            ; size_hint = (fun () -> n)
            ; cost = (fun () -> n)
            ; kind = K_other
            }
          in
          ( sc
          , fun () ->
              Array.map p.positions.(!idx) ~f:(fun pos -> pos + (max_offset - offset)) )))
    in
    let num_terms = List.length cursors in
    let max_doc = max_doc seg in
    let sorted =
      List.stable_sort cursors ~compare:(fun (a, _) (b, _) ->
        Int.compare (a.cost ()) (b.cost ()))
    in
    ignore (align (List.map sorted ~f:fst) : int);
    let inter =
      match List.map sorted ~f:fst with
      | left :: right :: others -> intersection_of left right others ~num_docs:max_doc
      | [] | [ _ ] -> empty_scorer
    in
    let phrase_count = ref 0 in
    let phrase_match () =
      let sets = List.map cursors ~f:(fun (_, positions) -> positions ()) in
      let count =
        match sets with
        | [] -> 0
        | first :: rest ->
          let common =
            List.fold rest ~init:(Int.Set.of_array first) ~f:(fun acc s ->
              Set.inter acc (Int.Set.of_array s))
          in
          Set.length common
      in
      phrase_count := count;
      count > 0
    in
    let rec advance () =
      let d = inter.advance () in
      if d = terminated || phrase_match () then d else advance ()
    in
    if inter.doc () <> terminated && not (phrase_match ()) then ignore (advance () : int);
    let norm_ids = (field_index seg field).norm_ids in
    { doc = inter.doc
    ; advance
    ; seek =
        (fun target ->
          let d = inter.seek target in
          if d = terminated || phrase_match () then d else advance ())
    ; seek_danger =
        (fun target ->
          match inter.seek_danger target with
          | Lower_bound _ as lb -> lb
          | Found -> if phrase_match () then Found else Lower_bound (target + 1))
    ; score = (fun () -> bm25_score w ~norm_id:norm_ids.(inter.doc ()) ~tf:!phrase_count)
    ; size_hint = (fun () -> inter.size_hint () / (10 * num_terms))
    ; cost = (fun () -> inter.size_hint () * 10 * num_terms)
    ; kind = K_other
    })
;;

let range_scorer seg upper =
  let lo = seg.min_known in
  if upper < lo
  then empty_scorer
  else if seg.max_known <= upper
  then all_scorer (max_doc seg)
  else (
    let docs =
      Array.filter_mapi seg.known_us ~f:(fun i v -> if v <= upper then Some i else None)
    in
    let n = max_doc seg in
    const_scorer
      docs
      ~size_hint:(fun () -> n / 10)
      ~cost:(fun () -> Float.to_int (Float.of_int n *. 0.8)))
;;

let set_scorer seg field values =
  let docs =
    Array.filter_mapi seg.seg_docs ~f:(fun i d ->
      if Set.mem values (raw_value d field) then Some i else None)
  in
  let n = Array.length docs in
  const_scorer docs ~size_hint:(fun () -> n) ~cost:(fun () -> n)
;;

let is_kind k (s : scorer) =
  match k, s.kind with
  | K_all, K_all | K_empty, K_empty | K_term, K_term | K_other, K_other -> true
  | (K_all | K_empty | K_term | K_other), _ -> false
;;

(* [remove_and_count_all_and_empty_scorers]. *)
let split_special scorers =
  let kept =
    List.filter scorers ~f:(fun s -> not (is_kind K_all s || is_kind K_empty s))
  in
  kept, List.count scorers ~f:(is_kind K_all), List.count scorers ~f:(is_kind K_empty)
;;

let union_of scorers ~num_docs =
  match scorers with
  | [ single ] -> single
  | _ -> union_scorer scorers ~num_docs
;;

let rec scorer_of seg = function
  | W_term (field, term, w) -> term_scorer seg field term w
  | W_phrase (field, terms, w) -> phrase_scorer seg field terms w
  | W_empty -> empty_scorer
  | W_range upper -> range_scorer seg upper
  | W_set (field, values) -> set_scorer seg field values
  | W_bool ([], _) -> empty_scorer
  | W_bool ([ (Must_not, _) ], _) -> empty_scorer
  | W_bool ([ ((Must | Should), w) ], _) -> scorer_of seg w
  | W_bool (clauses, minimum_should_match) ->
    boolean_scorer seg clauses minimum_should_match

(* [BooleanWeight::complex_scorer] with scoring enabled. *)
and boolean_scorer seg clauses minimum_should_match =
  let num_docs = num_alive seg in
  let max_doc = max_doc seg in
  let subs = List.map clauses ~f:(fun (occur, w) -> occur, scorer_of seg w) in
  let of_occur o =
    List.filter_map subs ~f:(fun (occur, s) ->
      if Search_query.equal_occur occur o then Some s else None)
  in
  let must, must_all, must_empty = split_special (of_occur Must) in
  let should, should_all, _ = split_special (of_occur Should) in
  let excl, excl_all, _ = split_special (of_occur Must_not) in
  let effective_min = Int.max 0 (minimum_should_match - should_all) in
  let effective_must must count =
    match must with
    | [] -> if count > 0 then Some (all_scorer max_doc) else None
    | _ -> Some (intersect_scorers must ~num_docs)
  in
  if must_empty > 0 || excl_all > 0 || effective_min > List.length should
  then empty_scorer
  else (
    let include_ =
      if effective_min = 0 && List.is_empty should
      then
        Option.value (effective_must must (must_all + should_all)) ~default:empty_scorer
      else if effective_min = 0
      then (
        let should = union_of should ~num_docs in
        match effective_must must must_all with
        | None ->
          if should_all > 0
          then union_scorer [ should; all_scorer max_doc ] ~num_docs
          else should
        | Some m -> req_opt_scorer m should)
      else if effective_min = 1
      then (
        let should = union_of should ~num_docs in
        match effective_must must must_all with
        | None -> should
        | Some m -> intersect_scorers [ m; should ] ~num_docs)
      else
        (* Only [minimum_should_match] in {0, 1} arise from the query parser. *)
        Option.value
          (effective_must (must @ should) (must_all + should_all))
          ~default:empty_scorer
    in
    match excl with
    | [] -> include_
    | _ -> exclude_scorer include_ excl)
;;

type filter =
  | Source_ids of string list
  | License_classes of string list
  | Doc_types of string list
  | Entity_ids of string list

let search segments q ~as_of ~filters ~top_k =
  if List.for_all segments ~f:(fun s -> max_doc s = 0)
  then []
  else (
    let text = build_weight segments q in
    let filter_weight = function
      | Source_ids v -> W_set (F_source, String.Set.of_list v)
      | License_classes v -> W_set (F_license, String.Set.of_list v)
      | Doc_types v -> W_set (F_doc_type, String.Set.of_list v)
      | Entity_ids v -> W_set (F_entity, String.Set.of_list v)
    in
    let top =
      W_bool
        ( (Search_query.Must, text)
          :: (Must, W_range as_of)
          :: List.map filters ~f:(fun f -> Search_query.Must, filter_weight f)
        , 0 )
    in
    let hits =
      List.concat_mapi segments ~f:(fun seg_ord seg ->
        let sc = scorer_of seg top in
        let rec collect d acc =
          if d = terminated
          then List.rev acc
          else (
            let s = sc.score () in
            let acc = if seg.seg_alive.(d) then (seg_ord, d, s) :: acc else acc in
            collect (sc.advance ()) acc)
        in
        collect (sc.doc ()) [])
    in
    List.stable_sort hits ~compare:(fun (s1, d1, x1) (s2, d2, x2) ->
      match Float.compare x2 x1 with
      | 0 -> [%compare: int * int] (s1, d1) (s2, d2)
      | c -> c)
    |> Fn.flip List.take top_k)
;;

(* --- Snippets --------------------------------------------------------- *)

let max_num_chars = 150

let snippet segments q body =
  let terms =
    Search_query.terms_on q Body
    |> List.dedup_and_sort ~compare:String.compare
    |> List.filter_map ~f:(fun term ->
      let df =
        List.sum
          (module Int)
          segments
          ~f:(fun s ->
            match lookup s Body term with
            | Some p -> Array.length p.pdocs
            | None -> 0)
      in
      if df > 0 then Some (term, F32.div 1.0 (F32.add 1.0 (F32.of_int df))) else None)
    |> String.Map.of_alist_exn
  in
  (* tantivy-py joins the field's values with " " and does not trim. *)
  let text = body in
  (* Fragment candidates: (score, start, stop). *)
  let finish (score, start, stop) acc =
    if Float.( > ) score 0. then (score, start, stop) :: acc else acc
  in
  let current, done_ =
    Array.fold
      (Search_text.tokenize text)
      ~init:((0., 0, 0), [])
      ~f:(fun (frag, acc) (tok : Search_text.token) ->
        let _, start, _ = frag in
        let (score, start, _), acc =
          if tok.offset_to - start > max_num_chars
          then (0., tok.offset_from, tok.offset_from), finish frag acc
          else frag, acc
        in
        let score =
          match Map.find terms tok.text with
          | Some s -> F32.add score s
          | None -> score
        in
        (score, start, tok.offset_to), acc)
  in
  let fragments = List.rev (finish current done_) in
  (* [max_by] keeps the earliest fragment among equal scores. *)
  match
    List.fold fragments ~init:None ~f:(fun best ((score, _, _) as frag) ->
      match best with
      | Some (best_score, _, _) when Float.( >= ) best_score score -> best
      | Some _ | None -> Some frag)
  with
  | None -> ""
  | Some (_, start, stop) -> String.sub text ~pos:start ~len:(stop - start)
;;

module Private = struct
  let ln = F32.ln
end
