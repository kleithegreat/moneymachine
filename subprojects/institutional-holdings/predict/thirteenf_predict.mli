(** Predicting the direction of 13F disclosures not yet made
    (audit/context/2026-12-15-astra-run3-nonkalshi.md, Rank 3, steps 2 and 5: "learn historical reporting order and
    co-positioning relationships from pre-window reports only", then "predict the net direction of independent
    managers still undisclosed over the subsequent seven calendar days").

    The registration names those two ingredients and no formula. This is one {b candidate}, kept small enough to
    check by hand, with every free number in {!params} and no default:

    - a node is a family (or a filer) as known when the graph is frozen;
    - the weight of node [u] on node [f] is how much more often than not they moved the same way in the same issuer
      in past quarters, shrunk toward zero: [(2 agree - shared) / (shared + shrink)], zero under [min_shared];
    - a node still undisclosed that held the issuer is expected to vote like the disclosed nodes it has weights on,
      in proportion to them, and counts by how often its past reports fell in the coming seven days;
    - the prediction is the sign of the sum, an abstention when it is zero.

    All arithmetic is on integers in millionths, truncated toward zero, so a prediction and its mirror image are
    exact opposites and nothing depends on summation order.

    {b Separation.} {!learn} takes only past reports and refuses one not certainly known before the freeze.
    {!predict} sees a {!view}: what the caller says was known at one decision. No outcome has a place in either. *)

type params =
  { min_shared : int (** past co-votes a pair needs before it has a weight *)
  ; shrink : int (** nonnegative; added to the denominator *)
  ; lag_slack : int
    (** days by which the seven-day reporting window is widened at each end when past lags are counted *)
  }

(** {1 Learning} *)

(** One filer's past report: its positions' directions against its own previous report, by issuer. *)
type past_report =
  { filer : string
  ; report : Thirteenf.submission
  ; votes : (string * Thirteenf_pairs.direction) list
  }

(** Reports for one past period. *)
type quarter =
  { period : string
  ; reports : past_report list
  }

type graph

exception Not_yet_known of string

(** [learn params ~freeze_at ~node_of ~quarters ~holdings]: [quarters] latest first; [holdings] each filer's
    issuers in its latest report before the window; [node_of] each filer's node, [None] leaving the filer out.
    Several filers of one node vote as {!Thirteenf_pairs} families do: unanimous, or split and worth nothing.
    Raises {!Not_yet_known} for a report whose availability is not wholly before [freeze_at], and
    [Invalid_argument] for bad parameters or a filer twice in one quarter. *)
val learn
  :  params
  -> freeze_at:int
  -> node_of:(string -> string option)
  -> quarters:quarter list
  -> holdings:(string * string list) list
  -> graph

type size =
  { nodes : int
  ; with_history : int (** nodes with a past vote *)
  ; past_votes : int (** nonzero node votes over all quarters *)
  }

val size : graph -> size

(** sha256 over everything the graph learned, in a canonical order: two graphs with one digest predict alike. *)
val digest : graph -> string

(** {1 Predicting} *)

(** What was known at one decision. *)
type view =
  { issuer : string
  ; lag_day : int (** days from the period end to the decision's filing date *)
  ; known : (string * Thirteenf_pairs.direction) list
    (** each filer's direction in the issuer, from disclosures certainly known: one entry per row *)
  ; reported : string -> bool
    (** the filer's report for this period is certainly known by now: it has nothing left to disclose. One that
        only may be known (no acceptance time) still counts as undisclosed, since the decision could not see it *)
  }

type weights =
  | Learned
  | Uniform (** every disclosed node weighs one: co-positioning removed *)
  | Permuted of int
  (** each undisclosed node uses another node's learned weights, by a permutation drawn from this seed: the
        graph's shape without its meaning *)

type variant =
  { weights : weights
  ; reporting_order : bool (** off: every undisclosed node counts fully *)
  }

val full : variant

type answer =
  { prediction : Thirteenf_pairs.prediction
  ; score : int (** the signed sum, in millionths *)
  ; candidates : int
    (** undisclosed nodes that held the issuer and were expected to report *)
  ; informed : int (** those with a nonzero expected vote *)
  }

val predict : graph -> variant -> view -> answer

(** {1 Controls that use no graph} *)

(** Each uses only the frozen past and the view. They are the naive explanations a graph has to beat, beside raw
    and adjusted breadth, which the caller already has. *)
type control =
  | Always_up
  | Always_down
  | Past_majority
  (** the direction most past issuer-quarters netted to: one constant, frozen before the window *)
  | Issuer_persistence
  (** the issuer's net vote in the latest past quarter that has one *)
  | Undisclosed_persistence
  (** the latest past votes, in this issuer, of the nodes still undisclosed: persistence without herding *)

val controls : (string * control) list
val control : graph -> control -> view -> Thirteenf_pairs.prediction
