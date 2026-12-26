(* The Rank 3 harness on worlds whose families trade independently: nothing disclosed
   predicts another family. [rt_13f_harness SEEDS FAMILIES] prints each arm's accuracy
   with hidden affiliates known, collapsed as near-identical portfolios, and unknown.
   Synthetic only; see wiki/systems/red-team-w23.md. *)

module W = Thirteenf_world
module H = Thirteenf_harness
module Rel = Thirteenf_relations
module P = Thirteenf_pairs
module R = Thirteenf_reconcile

let rec remove p =
  if Sys.is_directory p
  then (
    Array.iter (fun f -> remove (Filename.concat p f)) (Sys.readdir p);
    Sys.rmdir p)
  else Sys.remove p
;;

let with_dir f =
  let d = Filename.temp_dir "rt13f" "" in
  Fun.protect ~finally:(fun () -> remove d) (fun () -> f d)
;;

let settings ~families ~near =
  { H.windows = [ { H.label = "summer"; period = "2025-06-30" } ]
  ; history_quarters = 2
  ; convention = { Rt_13f.base with families }
  ; issuers = Thirteenf_develop.Security
  ; family_policy =
      { Rel.shared_crd = true
      ; notice_manager = Rel.Any_listing
      ; included_manager = Rel.Any_listing
      ; shared_discretion = Rel.No_link
      }
  ; near_identical =
      (if near
       then Some { Rel.measure = Rel.Same_cusips; num = 9; den = 10; min_positions = 10 }
       else None)
  ; ambiguous_families = H.Use_partial
  ; graph = { Thirteenf_predict.min_shared = 3; shrink = 2; lag_slack = 3 }
  ; votes = `Adjusted
  ; when_silent = H.Follow_raw
  ; identity = H.Lineage
  ; timing = P.Acceptance_time
  ; gates = Thirteenf_gates.unresolved
  ; n_eff = None
  }
;;

let arms_shown =
  [ "raw_breadth"
  ; "adjusted_breadth"
  ; "undisclosed_persistence"
  ; "graph"
  ; "graph_permuted_weights"
  ]
;;

(* One synthetic extract, handed to [f] as a loader. *)
let with_extract (config : W.config) f =
  with_dir (fun dir ->
    let paths = W.write ~zip:false (W.generate config) dir in
    let out = Filename.concat dir "extract" in
    Sys.mkdir out 0o700;
    ignore
      (Thirteenf_extract.run ~receipts:(Filename.concat dir "receipts.tsv") ~out paths);
    f (fun s -> Thirteenf_data.load out ~periods:(H.periods s)))
;;

(* Correct, answered and decided counts per arm, summed over seeds. *)
let run ~seeds ~families cases =
  let tally = Hashtbl.create 32 in
  List.iter
    (fun seed ->
       with_extract
         { W.default with
           seed
         ; families
         ; securities = families * 3 / 2
         ; follow_pct = 0
         ; irregular = false
         ; quarters = 4
         }
         (fun load ->
            List.iter
              (fun (name, s) ->
                 let d = load s in
                 let frozen_text =
                   Yojson.Safe.to_string (H.frozen_to_json (H.freeze d s))
                 in
                 let r = H.score d s ~frozen_text in
                 List.iter
                   (fun (w : H.scored_window) ->
                      List.iter
                        (fun (a : H.arm_score) ->
                           let c, x, n =
                             Option.value
                               (Hashtbl.find_opt tally (name, a.arm))
                               ~default:(0, 0, 0)
                           in
                           Hashtbl.replace
                             tally
                             (name, a.arm)
                             (c + a.correct, x + a.abstain, n + w.s_decided))
                        w.s_arms)
                   r.r_windows)
              cases))
    seeds;
  fun case arm -> Hashtbl.find tally (case, arm)
;;

let cases =
  [ "every filer a family", settings ~families:R.Cik_is_family ~near:false
  ; "disclosed links only", settings ~families:R.Supplied_families ~near:false
  ; "disclosed links and copies", settings ~families:R.Supplied_families ~near:true
  ]
;;

let accuracy (c, x, n) =
  100. *. (float_of_int c +. (0.5 *. float_of_int x)) /. float_of_int (max 1 n)
;;
