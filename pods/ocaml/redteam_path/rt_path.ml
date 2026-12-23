(* Error rate of the whole IBIT path: synthetic exchange archive, source stage, frozen
   manifest, target join and verdict, over many worlds in which H-1 is false. Everything
   but the planted quotes is production code. Synthetic only; see
   wiki/systems/red-team-w23.md. *)

module Hd = Ibit_handoff
module Mf = Ibit_manifest
module Mk = Ibit_market
module Q = Ibit_quotes
module J = Ibit_judge
module V = Ibit_verdict

(* Books every 5.4 s in both eras: a tenth of the fast era's lines, the same events. *)
let params seed = { Mk.default with seed; book_gap_fast_s = 5.4 }

let freeze ?(step_ms = Ibit_design.default_pool.step_ms) seed =
  let options =
    { Hd.coin = "BTC"
    ; lag_ms = 0
    ; documented = []
    ; reuse = []
    ; candidates = Mk.candidates
    ; code = { Mf.rev = String.make 40 '0'; target = ".#mmpods"; dirty = false }
    ; license = "synthetic-market"
    }
  in
  let pool = { Ibit_design.default_pool with step_ms } in
  match Hd.run ~pool options (Mk.archive (params seed)) with
  | Error e -> Error (Hd.error_name e)
  | Ok { manifest = None; stage = Hd.Hold l; _ } ->
    Error (String.concat ", " (List.map Hd.hold_name l))
  | Ok { manifest = None; _ } -> Error "no manifest"
  | Ok { manifest = Some m; _ } -> Ok m
;;

(* What stops a frozen archive before any quote is asked for; empty when nothing does. *)
let blocked m =
  match
    J.pre_target
      { J.rights_resolved = true; additions = [] }
      ~frozen_digest:(Mf.digest m)
      m
  with
  | Ok _ -> []
  | Error l -> List.map (fun (f : V.finding) -> f.name ^ ": " ^ f.detail) l
;;

(* {1 Worlds in which H-1 is false} *)

let flat =
  { (List.find (fun (w : Mk.world) -> w.name = "null") Mk.worlds) with own_vol_bp = 0. }
;;

let worlds =
  [ flat
  ; { flat with
      name = "generic"
    ; about = "the same large move whether or not the book refills"
    ; thin_buy_bp = 45.
    ; thin_sell_bp = -45.
    ; refilled_buy_bp = 45.
    ; refilled_sell_bp = -45.
    }
  ; { flat with
      name = "break-even"
    ; about = "a move after a thin book that only pays the costs"
    ; thin_buy_bp = 7.
    ; thin_sell_bp = -7.
    }
  ]
;;

(* IBIT noise that gives twelve-minute returns the 40 bp standard deviation the study was
   planned with; BTC's own path supplies the other 17 bp. *)
let noise_bp = 10.4

let cents =
  let t = Hashtbl.create 4_096 in
  fun c ->
    match Hashtbl.find_opt t c with
    | Some p -> p
    | None ->
      let p =
        Ibit_cost.price_of_string (Printf.sprintf "%d.%02d" (c / 100) (c mod 100))
        |> Result.get_ok
      in
      Hashtbl.replace t c p;
      p
;;

let to_cents p = Ibit_cost.micros p / 10_000

let normal r =
  let u = 1. -. Random.State.float r 1. in
  sqrt (-2. *. log u) *. cos (2. *. Float.pi *. Random.State.float r 1.)
;;

(* A day's quotes with a fresh random walk of [noise_bp] on top; spreads, sizes, times and
   corrections stay. *)
let shake r (events : Q.event list) =
  let walk = ref 0.
  and last = ref 0
  and moved = Hashtbl.create 64 in
  let at bid (q : Q.quote) =
    { q with bid = cents bid; ask = cents (bid + to_cents q.ask - to_cents q.bid) }
  in
  List.map
    (fun (e : Q.event) ->
       match e.kind with
       | Q.Quote q ->
         if !last > 0
         then
           walk
           := !walk
              +. (noise_bp
                  /. 1e4
                  *. sqrt (float_of_int (e.event_ms - !last) /. 60_000.)
                  *. normal r);
         last := e.event_ms;
         let bid =
           int_of_float
             ((float_of_int (to_cents q.bid) +. Random.State.float r 1.) *. exp !walk)
         in
         Hashtbl.replace moved e.seq bid;
         { e with kind = Q.Quote (at bid q) }
       | Q.Correction { target; replacement = Some q } ->
         { e with
           kind =
             Q.Correction
               { target; replacement = Some (at (Hashtbl.find moved target) q) }
         }
       | _ -> e)
    events
;;

type study =
  { verdict : string
  ; why : string list (** findings that failed or could not be measured *)
  ; net_s : float * float (** mean and lower bound, bp *)
  ; s_b0 : float * float
  ; s_b1 : float * float
  ; beta : float * float
  }

(* [studies m seed world n]: n independent IBIT noise paths over one frozen archive. *)
let studies m seed (w : Mk.world) ns =
  let base = Hashtbl.create 137 in
  let quotes_of day =
    match Hashtbl.find_opt base day with
    | Some l -> l
    | None ->
      let l = Mk.quotes (params seed) w ~day in
      Hashtbl.replace base day l;
      l
  in
  List.map
    (fun n ->
       let quotes day =
         let r = Random.State.make [| seed; n; day |] in
         (* The digest is provenance only, and hashing the text is most of a study's time. *)
         Ok { Ibit_quote_file.events = shake r (quotes_of day); sha256 = "synthetic" }
       in
       let judged reps =
         J.run
           ?reps
           ~domains:1
           { J.rights_resolved = true; additions = [] }
           ~frozen_digest:(Mf.digest m)
           m
           ~quotes
       in
       (* The placebos take minutes. A short run leaves them unmeasured and holds; when a
          bound has already failed, the registered run could only be inconclusive. *)
       let short = judged (Some 9) in
       let failed (r : J.result) o =
         List.filter_map
           (fun (f : V.finding) -> if f.outcome = o then Some f.name else None)
           r.decision.judged
       in
       let r, verdict =
         match short.decision.verdict, List.mem V.Inference short.decision.not_judged with
         | V.Hold _, false when failed short V.Fail = [] ->
           let r = judged None in
           r, V.verdict_name r.decision.verdict
         | V.Hold _, false -> short, "INCONCLUSIVE HOLD"
         | v, _ -> short, V.verdict_name v
       in
       let open Yojson.Safe.Util in
       let ends = member "endpoints" r.report in
       let get name mean =
         let j = if ends = `Null then `Null else member name ends in
         if j = `Null
         then Float.nan, Float.nan
         else to_number (member mean j), to_number (member "lcb95_bps" j)
       in
       { verdict
       ; why = failed r V.Fail @ failed r V.Unmeasurable
       ; net_s = get "net_s" "mean_bps"
       ; s_b0 = get "delta_b0" "mean_bps"
       ; s_b1 = get "delta_b1" "mean_bps"
       ; beta = get "structural_beta" "beta_bps"
       })
    ns
;;
