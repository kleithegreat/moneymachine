(* Named workloads over Thirteenf_perf_gen. [prepare n] builds the input (not timed) and returns [run]; [run ()]
   does the measured work and returns a renderer whose lines are digested afterwards (not timed). *)

open Thirteenf_perf_gen
module P = Thirteenf_pairs
module F = Thirteenf_family
module R = Thirteenf_reconcile
module G = Thirteenf_gates

type workload =
  { name : string
  ; base : int (* the size at scale 1 *)
  ; unit_ : string (* what the size counts *)
  ; perm_of :
      string
        option (* same input permuted: compare digests with this workload at one size *)
  ; prepare : int -> unit -> unit -> string list
  }

let seed = 7

let pairs_spread_input n =
  pairs_input ~seed ~managers:(max 1 (n / 8)) ~rows:8 ~issuers:(max 1 (n / 16)) ()
;;

let graph_input n =
  let managers = max 1 (n / 8) in
  let i =
    pairs_input
      ~cik_base:fam_cik_base
      ~seed
      ~managers
      ~rows:8
      ~issuers:(max 1 (n / 16))
      ()
  in
  i, F.build (family_facts ~seed ~ciks:managers)
;;

let all =
  [ { name = "pairs_spread"
    ; base = 4000
    ; unit_ = "disclosures (n/8 managers x 8 rows, n/16 issuers)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let i = pairs_spread_input n in
          fun () ->
            let b = pairs_build i in
            fun () -> built_lines b)
    }
  ; { name = "pairs_spread_perm"
    ; base = 4000
    ; unit_ = "disclosures, input order shuffled"
    ; perm_of = Some "pairs_spread"
    ; prepare =
        (fun n ->
          let i = pairs_spread_input n in
          let i =
            { disclosures = shuffle 1 i.disclosures; labels = shuffle 2 i.labels }
          in
          fun () ->
            let b = pairs_build i in
            fun () -> built_lines b)
    }
  ; { name = "pairs_hot_issuer"
    ; base = 250
    ; unit_ = "disclosures of ONE issuer (n managers, distinct times)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let i = pairs_input ~seed ~managers:n ~rows:1 ~issuers:1 () in
          fun () ->
            let b = pairs_build i in
            fun () -> built_lines b)
    }
  ; { name = "pairs_hot_minimal_increase"
    ; base = 1000
    ; unit_ = "disclosures of ONE issuer, all Increase, 30 s apart, family per manager"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let i = hot_minimal ~direction:P.Increase n in
          fun () ->
            let b = pairs_build i in
            fun () -> built_lines b)
    }
  ; { name = "pairs_hot_minimal_increase_slow"
    ; base = 1000
    ; unit_ = "as pairs_hot_minimal_increase, without ?family_changes (per-instant path)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let i = hot_minimal ~direction:P.Increase n in
          fun () ->
            let b = pairs_build ~slow:true i in
            fun () -> built_lines b)
    }
  ; { name = "pairs_hot_minimal_unchanged"
    ; base = 1000
    ; unit_ = "disclosures of ONE issuer, all Unchanged (never crosses)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let i = hot_minimal ~direction:P.Unchanged n in
          fun () ->
            let b = pairs_build i in
            fun () -> built_lines b)
    }
  ; { name = "pairs_graph_lookup"
    ; base = 1000
    ; unit_ = "disclosures, families from Thirteenf_family_pairs.families (n/8 CIK graph)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let i, g = graph_input n in
          fun () ->
            let b =
              pairs_build
                ~families:(Thirteenf_family_pairs.families g)
                ~family_changes:(Thirteenf_family_pairs.change_instants g)
                i
            in
            fun () -> built_lines b)
    }
  ; { name = "pairs_graph_lookup_slow"
    ; base = 1000
    ; unit_ = "as pairs_graph_lookup, without ?family_changes (per-instant path)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let i, g = graph_input n in
          fun () ->
            let b = pairs_build ~families:(Thirteenf_family_pairs.families g) i in
            fun () -> built_lines b)
    }
  ; { name = "pairs_graph_one_snapshot"
    ; base = 1000
    ; unit_ =
        "disclosures, same graph labelled once (perf control only, not point-in-time)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let i, g = graph_input n in
          let ciks = family_ciks (max 1 (n / 8)) in
          fun () ->
            let ok, _ = F.labels_at g ~known_at:fam_query ciks in
            let b =
              pairs_build ~families:(P.families_known_since ~known_at:min_int ok) i
            in
            fun () -> built_lines b)
    }
  ; { name = "pairs_pair"
    ; base = 8000
    ; unit_ = "events (two arms)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let ws, _ = gates_windows ~seed n in
          let events = List.concat_map (fun (w : G.window) -> w.events) ws in
          let a = "a", List.concat_map (fun (w : G.window) -> snd w.baseline) ws in
          let b = "b", List.concat_map (fun (w : G.window) -> snd w.structural) ws in
          fun () ->
            let r = P.pair events ~a ~b in
            fun () ->
              match r with
              | Ok r -> [ json (P.report_to_json r) ]
              | Error ps -> List.map P.problem_to_string ps)
    }
  ; { name = "family_build"
    ; base = 4000
    ; unit_ = "CIKs (~3.4 facts each)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let facts = family_facts ~seed ~ciks:n in
          fun () ->
            let g = F.build facts in
            fun () ->
              families_lines (F.families_at g ~known_at:fam_query (family_ciks 50)))
    }
  ; { name = "family_families_at"
    ; base = 4000
    ; unit_ = "CIKs, all asked in one families_at"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let g = F.build (family_facts ~seed ~ciks:n) in
          let ciks = family_ciks n in
          fun () ->
            let l = F.families_at g ~known_at:fam_query ciks in
            fun () -> families_lines l)
    }
  ; { name = "family_families_at_perm"
    ; base = 4000
    ; unit_ = "CIKs, facts and CIK list shuffled"
    ; perm_of = Some "family_families_at"
    ; prepare =
        (fun n ->
          let g = F.build (shuffle 3 (family_facts ~seed ~ciks:n)) in
          let ciks = shuffle 4 (family_ciks n) in
          fun () ->
            let l = F.families_at g ~known_at:fam_query ciks in
            fun () -> families_lines l)
    }
  ; { name = "family_labels_at"
    ; base = 4000
    ; unit_ = "CIKs"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let g = F.build (family_facts ~seed ~ciks:n) in
          let ciks = family_ciks n in
          fun () ->
            let ok, other = F.labels_at g ~known_at:fam_query ciks in
            fun () ->
              List.map (fun (c, l) -> c ^ "\t" ^ l) ok @ ("--" :: families_lines other))
    }
  ; { name = "family_label_lookup_one_instant"
    ; base = 4000
    ; unit_ = "CIKs asked one by one at one instant"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let g = F.build (family_facts ~seed ~ciks:n) in
          let ciks = family_ciks n in
          fun () ->
            let look = F.label_lookup g in
            let l =
              List.map
                (fun c ->
                   match look ~known_at:fam_query c with
                   | F.Label l -> c ^ "\t" ^ l
                   | F.Unlabeled f -> c ^ "\t?" ^ json (F.family_to_json f))
                ciks
            in
            fun () -> l)
    }
  ; { name = "family_label_lookup_two_instants"
    ; base = 250
    ; unit_ = "CIKs asked alternately at two instants (one snapshot per call)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let g = F.build (family_facts ~seed ~ciks:n) in
          let ciks = family_ciks n in
          fun () ->
            let look = F.label_lookup g in
            let l =
              List.mapi
                (fun k c ->
                   match look ~known_at:(fam_query - (k mod 2)) c with
                   | F.Label l -> c ^ "\t" ^ l
                   | F.Unlabeled _ -> c ^ "\t?")
                ciks
            in
            fun () -> l)
    }
  ; { name = "family_duplicate_portfolios"
    ; base = 2000
    ; unit_ = "portfolios of 10 positions (~90% unique)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let ps = portfolios ~seed n in
          fun () ->
            let d = F.duplicate_portfolios ~family:synthetic_family ps in
            fun () -> List.map (fun x -> json (F.duplicate_to_json x)) d)
    }
  ; { name = "family_duplicate_portfolios_perm"
    ; base = 2000
    ; unit_ = "portfolios, list shuffled"
    ; perm_of = Some "family_duplicate_portfolios"
    ; prepare =
        (fun n ->
          let ps = shuffle 5 (portfolios ~seed n) in
          fun () ->
            let d = F.duplicate_portfolios ~family:synthetic_family ps in
            fun () -> List.map (fun x -> json (F.duplicate_to_json x)) d)
    }
  ; { name = "family_dup_minimal_distinct"
    ; base = 2000
    ; unit_ = "one-position portfolios, all distinct (n exact groups)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let ps = portfolios_minimal ~distinct:true n in
          fun () ->
            let d = F.duplicate_portfolios ~family:singleton_family ps in
            fun () -> List.map (fun x -> json (F.duplicate_to_json x)) d)
    }
  ; { name = "family_dup_minimal_identical"
    ; base = 2000
    ; unit_ = "one-position portfolios, all identical (one exact group)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let ps = portfolios_minimal ~distinct:false n in
          fun () ->
            let d = F.duplicate_portfolios ~family:singleton_family ps in
            fun () -> List.map (fun x -> json (F.duplicate_to_json x)) d)
    }
  ; { name = "family_separate_chain"
    ; base = 250
    ; unit_ = "chain links = contradicted separations"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let g = F.build (separate_chain n) in
          fun () ->
            let f = F.family_at g ~known_at:fam_query (cik fam_cik_base) in
            fun () -> [ json (F.family_to_json f) ])
    }
  ; { name = "family_shared_crd"
    ; base = 250
    ; unit_ = "CIKs holding one CRD"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let g = F.build (shared_crd n) in
          fun () ->
            let f = F.family_at g ~known_at:fam_query (cik fam_cik_base) in
            fun () -> [ json (F.family_to_json f) ])
    }
  ; { name = "reconcile_spread"
    ; base = 500
    ; unit_ = "managers x 30 positions, pool 2n issuers (~15 disclosures/issuer)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let i =
            reconcile_input ~seed ~managers:n ~issuers:(max 60 (2 * n)) ~positions:30
          in
          fun () ->
            let s = R.run i reconcile_base in
            fun () -> step_lines s)
    }
  ; { name = "reconcile_spread_perm"
    ; base = 500
    ; unit_ = "managers, manager list shuffled (no order promise: observed only)"
    ; perm_of = Some "reconcile_spread"
    ; prepare =
        (fun n ->
          let i =
            reconcile_input ~seed ~managers:n ~issuers:(max 60 (2 * n)) ~positions:30
          in
          let i = { i with managers = shuffle 6 i.managers } in
          fun () ->
            let s = R.run i reconcile_base in
            fun () -> step_lines s)
    }
  ; { name = "reconcile_hot"
    ; base = 250
    ; unit_ = "managers x 30 positions, fixed pool of 200 issuers"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let i = reconcile_input ~seed ~managers:n ~issuers:200 ~positions:30 in
          fun () ->
            let s = R.run i reconcile_base in
            fun () -> step_lines s)
    }
  ; { name = "reconcile_hot_minimal"
    ; base = 250
    ; unit_ = "managers all doubling one shared CUSIP (one issuer, n disclosures)"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let i = reconcile_minimal n in
          fun () ->
            let s = R.run i reconcile_minimal_convention in
            fun () -> step_lines s)
    }
  ; { name = "reconcile_waterfall4"
    ; base = 500
    ; unit_ = "managers (as reconcile_spread), 4-step waterfall"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let i =
            reconcile_input ~seed ~managers:n ~issuers:(max 60 (2 * n)) ~positions:30
          in
          let path = R.path reconcile_base reconcile_target in
          fun () ->
            let steps = R.waterfall i path in
            fun () -> [ json (R.waterfall_to_json steps) ])
    }
  ; { name = "gates_evaluate"
    ; base = 4000
    ; unit_ = "events over two windows"
    ; perm_of = None
    ; prepare =
        (fun n ->
          let ws, n_eff = gates_windows ~seed n in
          fun () ->
            let r = G.evaluate gates_conventions ~n_eff ws in
            fun () -> gates_lines r)
    }
  ; { name = "gates_evaluate_perm"
    ; base = 4000
    ; unit_ = "events, every list in each window shuffled"
    ; perm_of = Some "gates_evaluate"
    ; prepare =
        (fun n ->
          let ws, n_eff = gates_windows ~seed n in
          let ws = permute_windows 8 ws in
          fun () ->
            let r = G.evaluate gates_conventions ~n_eff ws in
            fun () -> gates_lines r)
    }
  ]
;;

let find name = List.find (fun w -> w.name = name) all

(* One measurement in this process: wall seconds, allocated words, live words after setup, digest, line count. *)
type measure =
  { seconds : float
  ; alloc_words : float
  ; live_words_input : int
  ; top_heap_words : int
  ; digest : string
  ; lines : int
  }

let measure w n =
  let run = w.prepare n in
  Gc.compact ();
  let live = (Gc.stat ()).live_words in
  let q0 = Gc.quick_stat () in
  let t0 = Unix.gettimeofday () in
  let render = run () in
  let t1 = Unix.gettimeofday () in
  let q1 = Gc.quick_stat () in
  let lines = render () in
  let alloc (q : Gc.stat) = q.minor_words +. q.major_words -. q.promoted_words in
  { seconds = t1 -. t0
  ; alloc_words = alloc q1 -. alloc q0
  ; live_words_input = live
  ; top_heap_words = q1.top_heap_words
  ; digest = digest_lines lines
  ; lines = List.length lines
  }
;;
