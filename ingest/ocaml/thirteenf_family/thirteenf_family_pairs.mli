(* The family graph as Thirteenf_pairs' as-of lookup (PR 23 at 1c3c65e, leakage audit PR 36). *)

(** [families g] is a {!Thirteenf_pairs.families}: asked for a CIK at [known_at], it answers that CIK's family
    from the facts of [g] certainly known by [known_at] ({!Thirteenf_family.label_lookup}), so a link documented
    after a decision never reaches that decision. An {!Thirteenf_family.Assigned} family is [Family label] (its
    smallest member CIK); an ambiguous or invalid one, which the graph never labels, is [Unlabeled], so
    {!Thirteenf_pairs.build} sets the filer aside at that instant rather than guessing. It never answers
    [Conflicting]: the graph reports conflicts as ambiguous or invalid families. [known_at] is read on the
    caller's clock as given (on [Filing_day], UTC midnight of the date, so only facts known before the date
    began apply). Raises [Invalid_argument] for a malformed CIK and {!Thirteenf.Fatal} for an instant in the
    protected window. *)
val families : Thirteenf_family.t -> Thirteenf_pairs.families
