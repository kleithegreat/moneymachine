(* Synthetic scenarios for the Wikimedia density falsifier; no Wikimedia data is read. *)

open Wiki_attention

let failures = ref 0
let checks = ref 0

let check name ok =
  incr checks;
  if not ok
  then (
    incr failures;
    Printf.printf "FAIL %s\n%!" name)
;;

let hour = 3_600_000
let ms y m d h mi = (day_of_ymd y m d * 86_400_000) + (h * hour) + (mi * 60_000)
let pg ?(project = "en") title = { project; title }
let widget = pg "Widget"
let acme_page = pg "Acme_Corp"
let acme = { issuer = "ACME"; parent_page = acme_page; sector = "Tech" }
let globex = { issuer = "GLOBEX"; parent_page = pg "Globex"; sector = "Energy" }

let link ?(from_ = ms 2020 1 1 0 0) ?to_ ?(known = ms 2020 1 1 0 0) page parent =
  { page; parent; valid_from_ms = from_; valid_to_ms = to_; known_ms = known }
;;

let weekdays a b ~holidays =
  let rec go d acc =
    if d > b
    then List.rev acc
    else (
      let wd = ((d mod 7) + 11) mod 7 in
      go (d + 1) (if wd = 0 || wd = 6 || List.mem d holidays then acc else d :: acc))
  in
  go a []
;;

let lag = 20 * 60_000

(* Every hour in [a, b), received [lag] after it ends, except [missing]. *)
let files_between ?(missing = []) ?(late = []) a b =
  let rec go h acc =
    if h >= b
    then List.rev acc
    else (
      let acc =
        if List.mem h missing
        then acc
        else (
          let extra = Option.value ~default:0 (List.assoc_opt h late) in
          { hour_ms = h; available_ms = h + hour + lag + extra } :: acc)
      in
      go (h + hour) acc)
  in
  go a []
;;

let base_cfg =
  { freeze_ms = ms 2025 6 30 0 0
  ; window_start_ms = ms 2025 7 7 0 0
  ; window_end_ms = ms 2025 7 12 0 0
  ; sessions =
      weekdays
        (day_of_ymd 2025 6 30)
        (day_of_ymd 2025 7 31)
        ~holidays:[ day_of_ymd 2025 7 4 ]
  ; entry_open_min = fst run3_entry
  ; entry_last_min = snd run3_entry
  ; defer = false
  ; rule = { min_views = 100; ratio_num = 3; ratio_den = 1; baseline_weeks = 1 }
  ; parent_lookback_hours = 6
  ; weights = run3_weights
  ; min_episodes = 1
  ; min_neff = 0.
  }
;;

let base_files = files_between (ms 2025 6 30 0 0) (ms 2025 7 15 0 0)

(* 10:00 EDT on Tuesday 2025-07-08; its file arrives at 11:20 EDT. *)
let tue10 = ms 2025 7 8 14 0

let spike_row ?(page = widget) ?(views = 500) h =
  { row_hour_ms = h; row_page = page; views }
;;

let go
      ?(cfg = base_cfg)
      ?(parents = [ acme; globex ])
      ?(links = [ link widget "ACME" ])
      ?(redirects = [])
      ?(files = base_files)
      rows
  =
  run cfg ~parents ~links ~redirects ~files ~rows
;;

let n_eps r = List.length r.episodes
let is_pass r = r.verdict = Density_pass

let is_kill r =
  match r.verdict with
  | Kill _ -> true
  | _ -> false
;;

let is_inconclusive r =
  match r.verdict with
  | Inconclusive _ -> true
  | _ -> false
;;

let is_refused r =
  match r.verdict with
  | Refused _ -> true
  | _ -> false
;;

let calendar () =
  check "ymd round trip" (ymd_of_day (day_of_ymd 2025 7 8) = (2025, 7, 8));
  check "epoch" (day_of_ymd 1970 1 1 = 0);
  check "leap day" (ymd_of_day (day_of_ymd 2024 2 29) = (2024, 2, 29));
  for d = -800 to 30_000 do
    if
      day_of_ymd
        (let y, _, _ = ymd_of_day d in
         y)
        (let _, m, _ = ymd_of_day d in
         m)
        (let _, _, x = ymd_of_day d in
         x)
      <> d
    then check (Printf.sprintf "round trip %d" d) false
  done;
  check "EST in January" (et_offset_ms (ms 2025 1 15 12 0) = -5 * hour);
  check "EDT in July" (et_offset_ms (ms 2025 7 8 12 0) = -4 * hour);
  check "EDT starts 2025-03-09 07:00 UTC" (et_offset_ms (ms 2025 3 9 7 0) = -4 * hour);
  check "EST just before" (et_offset_ms (ms 2025 3 9 7 0 - 1) = -5 * hour);
  check "EST from 2025-11-02 06:00 UTC" (et_offset_ms (ms 2025 11 2 6 0) = -5 * hour);
  check "EDT just before" (et_offset_ms (ms 2025 11 2 6 0 - 1) = -4 * hour);
  check "ET minute" (et_of_utc (ms 2025 7 8 15 20) = (day_of_ymd 2025 7 8, (11 * 60) + 20));
  check
    "ET date before UTC midnight"
    (fst (et_of_utc (ms 2025 7 9 2 0)) = day_of_ymd 2025 7 8);
  check
    "Monday weeks"
    (week_of_day (day_of_ymd 2025 7 7) = week_of_day (day_of_ymd 2025 7 13));
  check
    "next Monday new week"
    (week_of_day (day_of_ymd 2025 7 14) = week_of_day (day_of_ymd 2025 7 13) + 1)
;;

let basic () =
  let r = go [ spike_row tue10 ] in
  check "one episode" (n_eps r = 1 && is_pass r);
  (match r.episodes with
   | [ e ] ->
     check "session is the ET day" (e.e_session = day_of_ymd 2025 7 8);
     check "decision is the file receipt" (e.e_decision_ms = tue10 + hour + lag)
   | _ -> ());
  check "no spike, no episode" (n_eps (go [ spike_row ~views:99 tue10 ]) = 0);
  (* Ratio exactness: 3 x baseline is enough, one view less is not. *)
  let base v = spike_row ~views:v (tue10 - (168 * hour)) in
  check "exact ratio passes" (n_eps (go [ spike_row ~views:300 tue10; base 100 ]) = 1);
  check "one view short fails" (n_eps (go [ spike_row ~views:299 tue10; base 100 ]) = 0);
  let r = go [] in
  check "empty is a certain zero: KILL" (is_kill r && r.upper_bound = 0)
;;

let mappings () =
  let late = link ~known:(ms 2025 7 1 0 0) widget "ACME" in
  let r = go ~links:[ late ] [ spike_row tue10 ] in
  check "link learned after freeze is unused" (n_eps r = 0 && r.counts.unmapped = 1);
  let ended = link ~to_:(ms 2025 7 1 0 0) ~known:(ms 2025 6 1 0 0) widget "ACME" in
  let r = go ~links:[ link widget "ACME"; ended ] [ spike_row tue10 ] in
  check "end known at freeze drops the link" (n_eps r = 0 && r.counts.unmapped = 1);
  let ended_late = link ~to_:(ms 2025 7 1 0 0) ~known:(ms 2025 8 1 0 0) widget "ACME" in
  let r = go ~links:[ link widget "ACME"; ended_late ] [ spike_row tue10 ] in
  check
    "end learned later: counted, stale in hindsight"
    (n_eps r = 1 && r.stale_in_hindsight = 1);
  let r = go ~links:[ link widget "ACME"; link widget "GLOBEX" ] [ spike_row tue10 ] in
  check "two parents is ambiguous" (n_eps r = 0 && r.counts.ambiguous = 1);
  let starts_later = link ~from_:(ms 2025 7 9 0 0) widget "ACME" in
  check "link not yet valid" (n_eps (go ~links:[ starts_later ] [ spike_row tue10 ]) = 0);
  let r = go ~links:[ link acme_page "ACME" ] [ spike_row ~page:acme_page tue10 ] in
  check "product page is the parent page" (r.counts.product_is_parent = 1 && n_eps r = 0);
  let clash =
    [ link widget "ACME"
    ; { (link widget "ACME") with valid_to_ms = Some (ms 2024 1 1 0 0) }
    ]
  in
  check "conflicting versions refuse" (is_refused (go ~links:clash [ spike_row tue10 ]));
  check
    "unknown parent refuses"
    (is_refused (go ~links:[ link widget "NOPE" ] [ spike_row tue10 ]));
  let later = ms 2025 8 1 0 0 in
  let late_clash =
    [ link widget "ACME"
    ; link ~known:later ~to_:(ms 2025 7 1 0 0) widget "ACME"
    ; link ~known:later ~to_:(ms 2025 7 2 0 0) widget "ACME"
    ]
  in
  check "conflicting later versions refuse" (is_refused (go ~links:late_clash []))
;;

let redirects_tests () =
  let alias = pg "Widget_(gadget)" in
  let rd ?(known = ms 2025 1 1 0 0) ?(target = Some widget) source =
    { source; target; redirect_known_ms = known }
  in
  let r = go ~redirects:[ rd alias ] [ spike_row ~page:alias tue10 ] in
  check "views on a frozen redirect count" (n_eps r = 1);
  let r =
    go ~redirects:[ rd ~known:(ms 2025 7 2 0 0) alias ] [ spike_row ~page:alias tue10 ]
  in
  check "redirect learned after freeze is unused" (n_eps r = 0);
  let r =
    go
      ~redirects:[ rd alias; rd ~known:(ms 2025 3 1 0 0) ~target:None alias ]
      [ spike_row ~page:alias tue10 ]
  in
  check "removed redirect is unused" (n_eps r = 0);
  let r =
    go
      ~redirects:[ rd alias ]
      [ spike_row ~page:alias ~views:60 tue10; spike_row ~views:60 tue10 ]
  in
  check "redirect and target views add" (n_eps r = 1);
  let cyc = [ rd ~target:(Some alias) widget; rd alias ] in
  check "redirect cycle refuses" (is_refused (go ~redirects:cyc [ spike_row tue10 ]));
  (* The link names the redirect title; the product is still the canonical page. *)
  let r = go ~links:[ link alias "ACME" ] ~redirects:[ rd alias ] [ spike_row tue10 ] in
  check "link through redirect" (n_eps r = 1)
;;

let timing () =
  (* 15:00 EDT spike: file at 16:20 EDT, after the 15:45 last entry. *)
  let late_spike = ms 2025 7 8 19 0 in
  let r = go [ spike_row late_spike ] in
  check "late receipt is outside the window" (n_eps r = 0 && r.counts.outside_window = 1);
  let r = go ~cfg:{ base_cfg with defer = true } [ spike_row late_spike ] in
  check
    "deferral moves it to the next open"
    (match r.episodes with
     | [ e ] -> e.e_session = day_of_ymd 2025 7 9 && e.e_decision_ms = ms 2025 7 9 14 0
     | _ -> false);
  (* Overnight parent spike before the deferred open is visible then. *)
  let r =
    go
      ~cfg:{ base_cfg with defer = true; parent_lookback_hours = 24 }
      [ spike_row late_spike; spike_row ~page:acme_page (ms 2025 7 9 3 0) ]
  in
  check
    "deferred decision sees overnight parent spike"
    (r.counts.visible_parent = 1 && n_eps r = 0);
  (* A delayed file pushes the same spike out of the entry window. *)
  let files =
    files_between
      ~late:[ ms 2025 7 8 18 0, 50 * 60_000 ]
      (ms 2025 6 30 0 0)
      (ms 2025 7 15 0 0)
  in
  check
    "publication delay"
    ((go ~files [ spike_row (ms 2025 7 8 18 0) ]).counts.outside_window = 1);
  check "same hour without delay" (n_eps (go [ spike_row (ms 2025 7 8 18 0) ]) = 1);
  (* Friday 2025-07-04 is a holiday: its spike has no entry window. *)
  let r =
    go
      ~cfg:{ base_cfg with window_start_ms = ms 2025 7 4 0 0 }
      ~files:(files_between (ms 2025 6 27 0 0) (ms 2025 7 15 0 0))
      [ spike_row (ms 2025 7 4 14 0) ]
  in
  check "holiday is not a session" (r.counts.outside_window = 1 && n_eps r = 0);
  let r =
    go
      ~cfg:{ base_cfg with defer = true; window_end_ms = ms 2025 7 13 0 0 }
      [ spike_row (ms 2025 7 12 14 0) ]
  in
  check
    "Saturday defers to Monday"
    (match r.episodes with
     | [ e ] -> e.e_session = day_of_ymd 2025 7 14
     | _ -> false)
;;

let parent_visibility () =
  let r = go [ spike_row tue10; spike_row ~page:acme_page tue10 ] in
  check "same-hour parent spike is visible" (r.counts.visible_parent = 1 && n_eps r = 0);
  let r = go [ spike_row tue10; spike_row ~page:acme_page (tue10 - (5 * hour)) ] in
  check "inside lookback" (r.counts.visible_parent = 1);
  let r = go [ spike_row tue10; spike_row ~page:acme_page (tue10 - (6 * hour)) ] in
  check "outside lookback" (n_eps r = 1);
  let r = go [ spike_row tue10; spike_row ~page:acme_page (tue10 + hour) ] in
  check "later parent spike is not visible" (n_eps r = 1);
  let quiet =
    [ spike_row tue10
    ; spike_row ~page:acme_page ~views:1000 tue10
    ; spike_row ~page:acme_page ~views:1000 (tue10 - (168 * hour))
    ]
  in
  check "busy but unspiked parent" (n_eps (go quiet) = 1)
;;

let independence () =
  let gadget = pg "Gadget"
  and widget_de = pg ~project:"de" "Widget" in
  let links = [ link widget "ACME"; link gadget "ACME"; link widget_de "ACME" ] in
  let r = go ~links [ spike_row tue10; spike_row ~page:gadget (tue10 + hour) ] in
  check "two products one parent one session" (n_eps r = 1 && r.counts.candidates = 2);
  (match r.episodes with
   | [ e ] -> check "first decision kept" (e.e_page = widget)
   | _ -> ());
  let r = go ~links [ spike_row tue10; spike_row ~page:widget_de tue10 ] in
  check "cross-language pages collapse" (n_eps r = 1);
  let r = go ~links [ spike_row tue10; spike_row ~page:gadget (tue10 + (24 * hour)) ] in
  check "different sessions count twice" (n_eps r = 2)
;;

let gaps () =
  let missing = [ tue10 - (168 * hour) ] in
  let files = files_between ~missing (ms 2025 6 30 0 0) (ms 2025 7 15 0 0) in
  let r = go ~files [ spike_row tue10 ] in
  check "missing baseline is unevaluable" (r.counts.unevaluable = 1 && n_eps r = 0);
  check "upper bound counts it" (r.upper_bound = 1);
  check "could clear: inconclusive" (is_inconclusive r);
  let r = go ~cfg:{ base_cfg with min_episodes = 2 } ~files [ spike_row tue10 ] in
  check "cannot clear even with it: kill" (is_kill r);
  let r = go ~files [ spike_row ~views:50 tue10 ] in
  check "below min views needs no baseline" (r.counts.unevaluable = 0);
  let files = files_between ~missing:[ tue10 ] (ms 2025 6 30 0 0) (ms 2025 7 15 0 0) in
  let gadget = pg "Gadget" in
  let r = go ~links:[ link widget "ACME"; link gadget "ACME" ] ~files [] in
  check
    "missing spike-hour file: one per product page"
    (r.upper_bound = 2 && r.counts.unevaluable = 2);
  (* Parent gaps sit before the window (window from Monday 12:00 UTC), so they make no
     product hour unevaluable; only the parent check is undecidable. *)
  let mon10 = ms 2025 7 7 14 0
  and mon13 = ms 2025 7 7 17 0 in
  let cfg = { base_cfg with window_start_ms = ms 2025 7 7 12 0 } in
  let files =
    files_between ~missing:[ ms 2025 7 7 10 0 ] (ms 2025 6 30 0 0) (ms 2025 7 15 0 0)
  in
  let r = go ~cfg ~files [ spike_row mon10 ] in
  check
    "missing parent file is unevaluable, keyed"
    (r.counts.unevaluable = 1 && r.upper_bound = 1 && n_eps r = 0 && is_inconclusive r);
  let r =
    go ~cfg ~files [ spike_row mon10; spike_row ~page:acme_page (ms 2025 7 7 11 0) ]
  in
  check
    "visible spike settles despite a gap"
    (r.counts.visible_parent = 1 && r.counts.unevaluable = 0);
  (* Gadget's check hits the gap; Widget, later the same session, is certain. *)
  let gadget_links = [ link widget "ACME"; link gadget "ACME" ] in
  let r =
    go ~cfg ~links:gadget_links ~files [ spike_row ~page:gadget mon10; spike_row mon13 ]
  in
  check
    "keyed gap in a session already counted adds nothing"
    (r.counts.unevaluable = 1 && n_eps r = 1 && r.upper_bound = 1 && is_pass r);
  let r =
    go
      ~cfg
      ~links:gadget_links
      ~files
      [ spike_row ~page:gadget mon10; spike_row (mon13 + (24 * hour)) ]
  in
  check
    "keyed gap in another session widens the bound"
    (n_eps r = 1 && r.upper_bound = 2 && is_inconclusive r)
;;

let refusals () =
  let prot = ms 2026 11 2 14 0 in
  check
    "protected row refuses"
    (is_refused
       (go
          ~files:(base_files @ [ { hour_ms = prot; available_ms = prot + hour } ])
          [ spike_row prot ]));
  check
    "protected link time refuses"
    (is_refused (go ~links:[ link ~known:(ms 2026 12 1 0 0) widget "ACME" ] []));
  check
    "window over protected refuses"
    (is_refused
       (go
          ~cfg:
            { base_cfg with
              window_start_ms = ms 2026 10 1 0 0
            ; window_end_ms = ms 2026 12 1 0 0
            }
          []));
  check
    "freeze after window start refuses"
    (is_refused (go ~cfg:{ base_cfg with freeze_ms = ms 2025 7 8 0 0 } []));
  check "duplicate row refuses" (is_refused (go [ spike_row tue10; spike_row tue10 ]));
  check "row without file refuses" (is_refused (go [ spike_row (ms 2025 8 20 14 0) ]));
  check
    "early receipt refuses"
    (is_refused
       (go
          ~files:
            (base_files
             @ [ { hour_ms = ms 2025 8 1 0 0; available_ms = ms 2025 8 1 0 30 } ])
          []));
  check "negative views refuse" (is_refused (go [ spike_row ~views:(-1) tue10 ]));
  check
    "bad rule refuses"
    (is_refused
       (go ~cfg:{ base_cfg with rule = { base_cfg.rule with ratio_den = 0 } } []));
  (* Deferral never lands in the protected window. *)
  let cfg =
    { base_cfg with
      defer = true
    ; window_start_ms = ms 2026 10 30 0 0
    ; window_end_ms = ms 2026 10 31 0 0
    ; freeze_ms = ms 2026 10 1 0 0
    ; sessions = [ day_of_ymd 2026 10 23; day_of_ymd 2026 10 30; day_of_ymd 2026 11 2 ]
    }
  in
  let h = ms 2026 10 30 19 0 in
  let files = files_between (ms 2026 10 23 0 0) (ms 2026 10 31 0 0) in
  let r = go ~cfg ~files [ spike_row h ] in
  check "no deferral into the protected window" (r.counts.no_session = 1 && n_eps r = 0)
;;

let neff_formula () =
  let e parent session hour_ms sector =
    { e_parent = parent
    ; e_session = session
    ; e_spike_hour_ms = hour_ms
    ; e_decision_ms = 0
    ; e_page = widget
    ; e_sector = sector
    }
  in
  let d = day_of_ymd 2025 7 8 in
  (* Two ACME on two days, one GLOBEX on the first day sharing its file hour. *)
  let eps = [ e "ACME" d 1 "Tech"; e "ACME" (d + 1) 2 "Tech"; e "GLOBEX" d 1 "Energy" ] in
  let v, (ki, kd, ks, kf, kb) = neff run3_weights eps in
  let close a b = Float.abs (a -. b) < 1e-12 in
  check "k issuer" (close ki (2. /. 3.));
  check "k day" (close kd (2. /. 3.));
  check "k sector-day" (close ks 0.);
  check "k week" (close kf 2.);
  check "k batch" (close kb (2. /. 3.));
  let den =
    1. +. (0.18 *. 2. /. 3.) +. (0.01 *. 2. /. 3.) +. (0.003 *. 2.) +. (0.05 *. 2. /. 3.)
  in
  check "N_eff" (close v (3. /. den));
  check "empty N_eff" (fst (neff run3_weights []) = 0.)
;;

(* Full Run 3 scale: July to September 2025, Run 3's floors and weights. Rows exist only at
   planted spikes; every other hour of every page has zero views. *)
let full_scale ~parents_n ~per_parent ~sectors =
  let start = ms 2025 7 1 0 0
  and stop = ms 2025 9 29 0 0 in
  let sessions =
    weekdays
      (day_of_ymd 2025 6 23)
      (day_of_ymd 2025 10 3)
      ~holidays:[ day_of_ymd 2025 7 4; day_of_ymd 2025 9 1 ]
  in
  let in_window =
    List.filter (fun d -> d >= day_of_ymd 2025 7 1 && d < day_of_ymd 2025 9 29) sessions
  in
  let ns = List.length in_window in
  let sess = Array.of_list in_window in
  let parents =
    List.init parents_n (fun i ->
      { issuer = Printf.sprintf "P%03d" i
      ; parent_page = pg (Printf.sprintf "Parent_%03d" i)
      ; sector = Printf.sprintf "S%02d" (i mod sectors)
      })
  in
  let links =
    List.concat_map (fun p -> [ link (pg ("Product_of_" ^ p.issuer)) p.issuer ]) parents
  in
  let rows =
    List.concat
      (List.mapi
         (fun i p ->
            List.init per_parent (fun j ->
              let d = sess.(((i * 7) + (j * (ns / per_parent))) mod ns) in
              (* 10:00 to 13:00 EDT spike hours, never the same hour a week earlier;
                 files arrive by 14:20 EDT. *)
              let h = (d * 86_400_000) + ((14 + ((d + i) mod 4)) * hour) in
              spike_row ~page:(pg ("Product_of_" ^ p.issuer)) h))
         parents)
  in
  let cfg =
    { base_cfg with
      freeze_ms = ms 2025 6 30 0 0
    ; window_start_ms = start
    ; window_end_ms = stop
    ; sessions
    ; min_episodes = run3_min_episodes
    ; min_neff = run3_min_neff
    }
  in
  run
    cfg
    ~parents
    ~links
    ~redirects:[]
    ~files:(files_between (ms 2025 6 23 0 0) (ms 2025 10 4 0 0))
    ~rows
;;

let scale () =
  let r = full_scale ~parents_n:220 ~per_parent:10 ~sectors:11 in
  check "broad parents clear both floors" (n_eps r = 2_200 && r.neff >= 450. && is_pass r);
  let r = full_scale ~parents_n:40 ~per_parent:60 ~sectors:11 in
  check
    "concentrated parents: enough episodes, N_eff too low"
    (n_eps r = 2_400 && r.neff < 450. && is_kill r);
  let r = full_scale ~parents_n:200 ~per_parent:10 ~sectors:11 in
  check "2,000 episodes fail the count floor" (n_eps r = 2_000 && is_kill r)
;;

let () =
  calendar ();
  basic ();
  mappings ();
  redirects_tests ();
  timing ();
  parent_visibility ();
  independence ();
  gaps ();
  refusals ();
  neff_formula ();
  scale ();
  Printf.printf "wiki_attention: %d checks, %d failures\n" !checks !failures;
  if !failures > 0 then exit 1
;;
