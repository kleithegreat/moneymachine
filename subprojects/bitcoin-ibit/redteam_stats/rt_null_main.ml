(* [rt_null_main SIMS REPS PART PARTS]: false-positive rates, percent. PART selects every
   PARTS-th world so runs can go side by side. *)
open Rt_null

let () =
  let arg i = int_of_string Sys.argv.(i) in
  let sims = arg 1
  and reps = arg 2
  and part = arg 3
  and parts = arg 4 in
  List.iteri
    (fun i w ->
       if i mod parts = part
       then (
         let show tag (t : tally) =
           let pc a b = 100. *. float_of_int a /. float_of_int (max 1 b) in
           Printf.printf
             "%-32s%-12s N_eff med %5.1f supported %5.1f | mean LCB>0 %4.1f given \
              support %4.1f | reg LCB>0 %4.1f flip %4.1f wild %4.1f all three %4.1f \
              failed %d\n\
              %!"
             w.name
             tag
             (median t.n_eff)
             (pc t.supported t.sims)
             (pc t.mean_lcb t.sims)
             (pc t.mean_and_support t.supported)
             (pc t.reg_lcb t.sims)
             (pc t.flip t.sims)
             (pc t.wild t.sims)
             (pc t.structural t.sims)
             t.failed
         in
         show "" (simulate ~seed:1 ~sims ~reps w);
         if w.name = "independent normal" || w.name = "floor: independent normal"
         then show "worst 5% lost" (simulate ~missing:0.05 ~seed:1 ~sims ~reps w)))
    worlds
;;
