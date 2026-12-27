(* Density falsifier for the Wikimedia attention reserve; the contract is in the mli. *)

let hour = 3_600_000
let day_ms = 86_400_000
let floor_div a b = if a >= 0 then a / b else -((-a + b - 1) / b)

(* Days-from-civil and its inverse (proleptic Gregorian, March-based eras). *)
let day_of_ymd y m d =
  let y = if m <= 2 then y - 1 else y in
  let era = floor_div y 400 in
  let yoe = y - (era * 400) in
  let mp = (m + 9) mod 12 in
  let doy = (((153 * mp) + 2) / 5) + d - 1 in
  let doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy in
  (era * 146097) + doe - 719468
;;

let ymd_of_day z =
  let z = z + 719468 in
  let era = floor_div z 146097 in
  let doe = z - (era * 146097) in
  let yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365 in
  let doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100)) in
  let mp = ((5 * doy) + 2) / 153 in
  let d = doy - (((153 * mp) + 2) / 5) + 1 in
  let m = if mp < 10 then mp + 3 else mp - 9 in
  let y = yoe + (era * 400) in
  (if m <= 2 then y + 1 else y), m, d
;;

(* 0 = Sunday; day 0 (1970-01-01) was a Thursday. *)
let weekday d = ((d mod 7) + 11) mod 7
let first_sunday_from d = d + ((7 - weekday d) mod 7)

(* US rules since 2007: EDT from the second Sunday of March at 07:00 UTC to the first
   Sunday of November at 06:00 UTC. *)
let et_offset_ms t =
  let y, _, _ = ymd_of_day (floor_div t day_ms) in
  let start = ((first_sunday_from (day_of_ymd y 3 1) + 7) * day_ms) + (7 * hour) in
  let stop = (first_sunday_from (day_of_ymd y 11 1) * day_ms) + (6 * hour) in
  if start <= t && t < stop then -4 * hour else -5 * hour
;;

let et_of_utc t =
  let l = t + et_offset_ms t in
  let d = floor_div l day_ms in
  d, (l - (d * day_ms)) / 60_000
;;

(* Only used for entry opens, which are never near a 02:00 transition. *)
let utc_of_et d minute =
  let local = (d * day_ms) + (minute * 60_000) in
  let t = local + (4 * hour) in
  if et_offset_ms t = -4 * hour then t else local + (5 * hour)
;;

let week_of_day d = floor_div (d + 3) 7

type page =
  { project : string
  ; title : string
  }

type link =
  { page : page
  ; parent : string
  ; valid_from_ms : int
  ; valid_to_ms : int option
  ; known_ms : int
  }

type redirect =
  { source : page
  ; target : page option
  ; redirect_known_ms : int
  }

type parent =
  { issuer : string
  ; parent_page : page
  ; sector : string
  }

type file =
  { hour_ms : int
  ; available_ms : int
  }

type row =
  { row_hour_ms : int
  ; row_page : page
  ; views : int
  }

type rule =
  { min_views : int
  ; ratio_num : int
  ; ratio_den : int
  ; baseline_weeks : int
  }

type weights =
  { w_issuer : float
  ; w_day : float
  ; w_sector_day : float
  ; w_week : float
  ; w_batch : float
  }

type config =
  { freeze_ms : int
  ; window_start_ms : int
  ; window_end_ms : int
  ; sessions : int list
  ; entry_open_min : int
  ; entry_last_min : int
  ; defer : bool
  ; rule : rule
  ; parent_lookback_hours : int
  ; weights : weights
  ; min_episodes : int
  ; min_neff : float
  }

let run3_weights =
  { w_issuer = 0.18; w_day = 0.01; w_sector_day = 0.04; w_week = 0.003; w_batch = 0.05 }
;;

let run3_min_episodes = 2_100
let run3_min_neff = 450.
let run3_entry = 600, 945

type episode =
  { e_parent : string
  ; e_session : int
  ; e_spike_hour_ms : int
  ; e_decision_ms : int
  ; e_page : page
  ; e_sector : string
  }

type counts =
  { spikes : int
  ; outside_window : int
  ; no_session : int
  ; unmapped : int
  ; ambiguous : int
  ; product_is_parent : int
  ; visible_parent : int
  ; unevaluable : int
  ; candidates : int
  }

type verdict =
  | Refused of string list
  | Kill of string list
  | Inconclusive of string list
  | Density_pass

type report =
  { counts : counts
  ; episodes : episode list
  ; upper_bound : int
  ; k : float * float * float * float * float
  ; neff : float
  ; stale_in_hindsight : int
  ; verdict : verdict
  }

let verdict_to_string = function
  | Refused r -> "HOLD (machinery): " ^ String.concat "; " r
  | Kill r -> "KILL (density): " ^ String.concat "; " r
  | Inconclusive r -> "INCONCLUSIVE HOLD: " ^ String.concat "; " r
  | Density_pass -> "DENSITY PASS (feasibility only; prediction gate not measured)"
;;

(* Mean number of other episodes sharing a key: sum over groups of s (s - 1), over n. *)
let mean_sharing key eps n =
  let tbl = Hashtbl.create 64 in
  List.iter
    (fun e ->
       let k = key e in
       Hashtbl.replace tbl k (1 + Option.value ~default:0 (Hashtbl.find_opt tbl k)))
    eps;
  let pairs = Hashtbl.fold (fun _ s acc -> acc + (s * (s - 1))) tbl 0 in
  float_of_int pairs /. float_of_int n
;;

let neff w eps =
  let n = List.length eps in
  if n = 0
  then 0., (0., 0., 0., 0., 0.)
  else (
    let ki = mean_sharing (fun e -> e.e_parent) eps n in
    let kd = mean_sharing (fun e -> e.e_session) eps n in
    let ks = mean_sharing (fun e -> e.e_sector, e.e_session) eps n in
    let kf = mean_sharing (fun e -> week_of_day e.e_session) eps n in
    let kb = mean_sharing (fun e -> e.e_spike_hour_ms) eps n in
    let den =
      1.
      +. (w.w_issuer *. ki)
      +. (w.w_day *. kd)
      +. (w.w_sector_day *. ks)
      +. (w.w_week *. kf)
      +. (w.w_batch *. kb)
    in
    float_of_int n /. den, (ki, kd, ks, kf, kb))
;;

(* [2026-11-01, 2027-01-31) at UTC midnight: no input instant may fall inside. *)
let protected_start = day_of_ymd 2026 11 1 * day_ms
let protected_end = day_of_ymd 2027 1 31 * day_ms
let protected t = protected_start <= t && t < protected_end

let zero_counts =
  { spikes = 0
  ; outside_window = 0
  ; no_session = 0
  ; unmapped = 0
  ; ambiguous = 0
  ; product_is_parent = 0
  ; visible_parent = 0
  ; unevaluable = 0
  ; candidates = 0
  }
;;

let refused errs =
  { counts = zero_counts
  ; episodes = []
  ; upper_bound = 0
  ; k = 0., 0., 0., 0., 0.
  ; neff = 0.
  ; stale_in_hindsight = 0
  ; verdict = Refused errs
  }
;;

let validate cfg ~parents ~links ~redirects ~files ~rows =
  let errs = ref []
  and n = ref 0 in
  let err fmt =
    Printf.ksprintf
      (fun s ->
         incr n;
         if !n <= 20 then errs := s :: !errs)
      fmt
  in
  let prot what t =
    if protected t then err "%s at %d is in the protected window" what t
  in
  prot "freeze" cfg.freeze_ms;
  if cfg.window_end_ms <= cfg.window_start_ms then err "empty replay window";
  if cfg.window_start_ms < protected_end && cfg.window_end_ms > protected_start
  then err "replay window overlaps the protected window";
  if cfg.freeze_ms > cfg.window_start_ms
  then err "mapping freeze follows the window start";
  let r = cfg.rule in
  if r.min_views < 0 || r.ratio_num < 0 || r.ratio_den <= 0 || r.baseline_weeks < 1
  then err "malformed spike rule";
  if cfg.parent_lookback_hours < 1 then err "parent lookback must be at least one hour";
  if
    not
      (0 <= cfg.entry_open_min
       && cfg.entry_open_min < cfg.entry_last_min
       && cfg.entry_last_min <= 1440)
  then err "malformed entry window";
  let issuers = Hashtbl.create 64 in
  List.iter
    (fun p ->
       if Hashtbl.mem issuers p.issuer then err "duplicate parent %s" p.issuer;
       Hashtbl.replace issuers p.issuer ())
    parents;
  List.iter
    (fun (l : link) ->
       prot "link known time" l.known_ms;
       prot "link start" l.valid_from_ms;
       Option.iter (prot "link end") l.valid_to_ms;
       (match l.valid_to_ms with
        | Some e when e <= l.valid_from_ms ->
          err "link %s -> %s ends before it starts" l.page.title l.parent
        | _ -> ());
       if not (Hashtbl.mem issuers l.parent) then err "link to unknown parent %s" l.parent)
    links;
  List.iter (fun r -> prot "redirect known time" r.redirect_known_ms) redirects;
  let file_tbl = Hashtbl.create 4096 in
  List.iter
    (fun f ->
       prot "file hour" f.hour_ms;
       prot "file receipt" f.available_ms;
       if f.hour_ms mod hour <> 0 then err "file hour %d is not aligned" f.hour_ms;
       if f.available_ms < f.hour_ms + hour
       then err "file %d received before its hour ended" f.hour_ms;
       if Hashtbl.mem file_tbl f.hour_ms then err "duplicate file %d" f.hour_ms;
       Hashtbl.replace file_tbl f.hour_ms f.available_ms)
    files;
  let seen = Hashtbl.create 4096 in
  List.iter
    (fun w ->
       prot "row hour" w.row_hour_ms;
       if w.views < 0 then err "negative views for %s" w.row_page.title;
       if not (Hashtbl.mem file_tbl w.row_hour_ms)
       then err "row for %s at %d has no received file" w.row_page.title w.row_hour_ms;
       let key = w.row_hour_ms, w.row_page in
       if Hashtbl.mem seen key
       then err "duplicate row for %s at %d" w.row_page.title w.row_hour_ms;
       Hashtbl.replace seen key ())
    rows;
  if !n > 20 then errs := Printf.sprintf "and %d more" (!n - 20) :: !errs;
  List.rev !errs, file_tbl
;;

(* Latest version per key among those [known] by [cut]; two versions of one key at the
   same known time must agree. *)
let latest ~key ~known ~cut ~err xs =
  let tbl = Hashtbl.create 64 in
  List.iter
    (fun x ->
       if known x <= cut
       then (
         match Hashtbl.find_opt tbl (key x) with
         | Some y when known y > known x -> ()
         | Some y when known y = known x && y <> x -> err (key x)
         | _ -> Hashtbl.replace tbl (key x) x))
    xs;
  tbl
;;

let run cfg ~parents ~links ~redirects ~files ~rows =
  match validate cfg ~parents ~links ~redirects ~files ~rows with
  | (_ :: _ as errs), _ -> refused errs
  | [], file_tbl ->
    let errs = ref [] in
    let conflict what = errs := what :: !errs in
    let link_key (l : link) = l.page, l.parent in
    let frozen_links =
      latest
        ~key:link_key
        ~known:(fun l -> l.known_ms)
        ~cut:cfg.freeze_ms
        ~err:(fun (p, i) ->
          conflict ("conflicting link versions " ^ p.title ^ " -> " ^ i))
        links
    in
    let hindsight_links =
      latest
        ~key:link_key
        ~known:(fun l -> l.known_ms)
        ~cut:max_int
        ~err:(fun (p, i) ->
          conflict ("conflicting link versions " ^ p.title ^ " -> " ^ i))
        links
    in
    let frozen_redirects =
      latest
        ~key:(fun r -> r.source)
        ~known:(fun r -> r.redirect_known_ms)
        ~cut:cfg.freeze_ms
        ~err:(fun p -> conflict ("conflicting redirect versions " ^ p.title))
        redirects
    in
    (* Canonical page through frozen redirects; a cycle or a chain of 32 refuses. *)
    let canon_memo = Hashtbl.create 256 in
    let rec canon depth p =
      match Hashtbl.find_opt canon_memo p with
      | Some c -> c
      | None ->
        let c =
          match Hashtbl.find_opt frozen_redirects p with
          | Some { target = Some q; _ } when depth < 32 -> canon (depth + 1) q
          | Some { target = Some _; _ } ->
            conflict ("redirect cycle or chain over 32 at " ^ p.title);
            p
          | _ -> p
        in
        Hashtbl.replace canon_memo p c;
        c
    in
    let canon = canon 0 in
    let views = Hashtbl.create 4096 in
    List.iter
      (fun w ->
         let key = w.row_hour_ms, canon w.row_page in
         Hashtbl.replace
           views
           key
           (w.views + Option.value ~default:0 (Hashtbl.find_opt views key)))
      rows;
    let parent_of = Hashtbl.create 64 in
    List.iter (fun p -> Hashtbl.replace parent_of p.issuer p) parents;
    (* Canonical product page -> link versions, for the frozen and hindsight views. *)
    let by_page tbl =
      let out = Hashtbl.create 64 in
      Hashtbl.iter (fun _ (l : link) -> Hashtbl.add out (canon l.page) l) tbl;
      out
    in
    let frozen_by_page = by_page frozen_links in
    let hindsight_by_page = by_page hindsight_links in
    let parents_at tbl p t =
      Hashtbl.find_all tbl p
      |> List.filter (fun (l : link) ->
        l.valid_from_ms <= t
        &&
        match l.valid_to_ms with
        | None -> true
        | Some e -> t < e)
      |> List.map (fun (l : link) -> l.parent)
      |> List.sort_uniq compare
    in
    (* Pages named by any link version are evaluated, so a spike on a page linked only
       later is visible as unmapped; only frozen versions can map it. *)
    let products =
      Hashtbl.fold (fun p _ acc -> p :: acc) hindsight_by_page []
      |> List.sort_uniq compare
    in
    let frozen_products =
      Hashtbl.fold (fun p _ acc -> p :: acc) frozen_by_page [] |> List.sort_uniq compare
    in
    if !errs <> []
    then refused (List.rev !errs)
    else (
      let r = cfg.rule in
      let view h p = Option.value ~default:0 (Hashtbl.find_opt views (h, p)) in
      let received_by h by =
        match Hashtbl.find_opt file_tbl h with
        | Some a -> a <= by
        | None -> false
      in
      (* Spike rule at hour [h], using only baseline files received by [by]. *)
      let spike h p ~by =
        let v = view h p in
        if v < r.min_views
        then `No
        else (
          let rec base k sum =
            if k > r.baseline_weeks
            then Some sum
            else (
              let hk = h - (k * 168 * hour) in
              if received_by hk by then base (k + 1) (sum + view hk p) else None)
          in
          match base 1 0 with
          | None -> `Unknown
          | Some sum ->
            if v * r.ratio_den * r.baseline_weeks >= r.ratio_num * sum then `Yes else `No)
      in
      let sessions = List.sort_uniq compare cfg.sessions |> Array.of_list in
      let is_session d =
        let rec go lo hi =
          lo < hi
          &&
          let mid = (lo + hi) / 2 in
          if sessions.(mid) = d
          then true
          else if sessions.(mid) < d
          then go (mid + 1) hi
          else go lo mid
        in
        go 0 (Array.length sessions)
      in
      let in_window t =
        let d, m = et_of_utc t in
        is_session d && cfg.entry_open_min <= m && m < cfg.entry_last_min
      in
      let next_open t =
        let day, _ = et_of_utc t in
        Array.to_list sessions
        |> List.find_map (fun d ->
          if d < day
          then None
          else (
            let o = utc_of_et d cfg.entry_open_min in
            if o > t && o < protected_start then Some o else None))
      in
      let c = ref zero_counts in
      let certain = Hashtbl.create 1024 in
      let potential = Hashtbl.create 64 in
      let unkeyed = ref 0 in
      let better a b =
        compare
          (a.e_decision_ms, a.e_spike_hour_ms, a.e_page)
          (b.e_decision_ms, b.e_spike_hour_ms, b.e_page)
        < 0
      in
      let first_hour = floor_div (cfg.window_start_ms + hour - 1) hour * hour in
      let rec hours h =
        if h < cfg.window_end_ms
        then (
          (match Hashtbl.find_opt file_tbl h with
           | None ->
             (* No file: any product page might have spiked; each could add one episode. *)
             let n = List.length frozen_products in
             c := { !c with unevaluable = !c.unevaluable + n };
             unkeyed := !unkeyed + n
           | Some avail -> List.iter (evaluate h avail) products);
          hours (h + hour))
      and evaluate h avail p =
        match spike h p ~by:avail with
        | `No -> ()
        | `Unknown ->
          c := { !c with unevaluable = !c.unevaluable + 1 };
          incr unkeyed
        | `Yes ->
          c := { !c with spikes = !c.spikes + 1 };
          let decision =
            if in_window avail
            then `At avail
            else if not cfg.defer
            then `Outside
            else (
              match next_open avail with
              | Some o -> `At o
              | None -> `No_session)
          in
          (match decision with
           | `Outside -> c := { !c with outside_window = !c.outside_window + 1 }
           | `No_session -> c := { !c with no_session = !c.no_session + 1 }
           | `At dec ->
             (match parents_at frozen_by_page p dec with
              | [] -> c := { !c with unmapped = !c.unmapped + 1 }
              | _ :: _ :: _ -> c := { !c with ambiguous = !c.ambiguous + 1 }
              | [ issuer ] ->
                let par = Hashtbl.find parent_of issuer in
                let pp = canon par.parent_page in
                if pp = p
                then c := { !c with product_is_parent = !c.product_is_parent + 1 }
                else (
                  (* Parent hours from h - lookback + 1 whose hour ended by the decision. *)
                  let rec look g unknown =
                    if g + hour > dec
                    then if unknown then `Unknown else `Clear
                    else (
                      match Hashtbl.find_opt file_tbl g with
                      | None -> look (g + hour) true
                      | Some a when a > dec -> look (g + hour) unknown
                      | Some _ ->
                        (match spike g pp ~by:dec with
                         | `Yes -> `Visible
                         | `Unknown -> look (g + hour) true
                         | `No -> look (g + hour) unknown))
                  in
                  let session, _ = et_of_utc dec in
                  match look (h - ((cfg.parent_lookback_hours - 1) * hour)) false with
                  | `Visible -> c := { !c with visible_parent = !c.visible_parent + 1 }
                  | `Unknown ->
                    c := { !c with unevaluable = !c.unevaluable + 1 };
                    Hashtbl.replace potential (issuer, session) ()
                  | `Clear ->
                    c := { !c with candidates = !c.candidates + 1 };
                    let e =
                      { e_parent = issuer
                      ; e_session = session
                      ; e_spike_hour_ms = h
                      ; e_decision_ms = dec
                      ; e_page = p
                      ; e_sector = par.sector
                      }
                    in
                    (match Hashtbl.find_opt certain (issuer, session) with
                     | Some old when not (better e old) -> ()
                     | _ -> Hashtbl.replace certain (issuer, session) e))))
      in
      hours first_hour;
      let episodes =
        Hashtbl.fold (fun _ e acc -> e :: acc) certain []
        |> List.sort (fun a b -> if better a b then -1 else if better b a then 1 else 0)
      in
      let n = List.length episodes in
      let extra_keys =
        Hashtbl.fold
          (fun k () acc -> if Hashtbl.mem certain k then acc else acc + 1)
          potential
          0
      in
      let upper = n + extra_keys + !unkeyed in
      let neff_v, k = neff cfg.weights episodes in
      let stale =
        List.length
          (List.filter
             (fun e ->
                not
                  (List.mem
                     e.e_parent
                     (parents_at hindsight_by_page e.e_page e.e_decision_ms)))
             episodes)
      in
      let verdict =
        if upper < cfg.min_episodes
        then
          Kill
            [ Printf.sprintf
                "%d episodes, at most %d with missing files, below %d"
                n
                upper
                cfg.min_episodes
            ]
        else if upper > n
        then
          Inconclusive
            [ Printf.sprintf
                "%d certain episodes, up to %d if missing files were present"
                n
                upper
            ]
        else if neff_v < cfg.min_neff
        then Kill [ Printf.sprintf "planning N_eff %.1f below %.1f" neff_v cfg.min_neff ]
        else Density_pass
      in
      { counts = !c
      ; episodes
      ; upper_bound = upper
      ; k
      ; neff = neff_v
      ; stale_in_hindsight = stale
      ; verdict
      })
;;
