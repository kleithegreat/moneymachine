(* See thirteenf_family_pairs.mli. *)

let families g : Thirteenf_pairs.families =
  let lookup = Thirteenf_family.label_lookup g in
  fun ~known_at cik ->
    match lookup ~known_at cik with
    | Thirteenf_family.Label l -> Thirteenf_pairs.Family l
    | Thirteenf_family.Unlabeled _ -> Thirteenf_pairs.Unlabeled
;;

let change_instants = Thirteenf_family.label_change_instants
