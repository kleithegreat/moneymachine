(** Synthetic 13F windows whose dependence is planted, to see what each count and test makes of it
    (wiki/research/thirteenf-effective-sample.md). Invented layouts and Gaussian outcomes: nothing here is evidence
    about real filings. The same seed always gives the same numbers. *)

module P = Thirteenf_power

(** {1 Layouts} *)

type bunching =
  | Even (** events spread evenly over 30 filing days *)
  | Synthetic_market
  (** the profile of [gen13fworld]'s market of 1,500 families: about 12% on the busiest of 39 days *)
  | Deadline (** 40% on one day, 25% on the two around it: a guess at a filing deadline *)

val bunching_name : bunching -> string

type layout =
  { events : int
  ; sources : (string * P.source) list
    (** [day], [week], [sector_day], [batch], [family], [portfolio], [graph], [issuer], [window] *)
  ; side : float array (** [1.] to buy, [-1.] to sell *)
  }

(** [layout rng bunching ~events ~buys] with a share [buys] of buy decisions. Three to four families per event drawn
    from 1,500 of unequal reach, 15 common portfolios, a neighbour graph of eight issuers around each, batches of four
    decisions of one day, and each issuer seen twice. *)
val layout : Random.State.t -> bunching -> events:int -> buys:float -> layout

(** {1 Counting and testing under a known truth} *)

type shock =
  { source : string
  ; rho : float
  ; on_price : bool (** hits the price, so the trade's side signs it *)
  }

type scenario =
  { label : string
  ; shocks : shock list
  }

val scenarios : scenario list

(** The effective sample the shocks imply. *)
val truth : layout -> scenario -> float

type spread =
  { low : float (** 10th percentile *)
  ; middle : float
  ; high : float (** 90th *)
  ; at_floor : float (** share of windows with at least 450 *)
  }

type row =
  { scenario : string
  ; true_n_eff : float
  ; counts : (string * spread) list
  ; false_positives : (string * float) list
    (** share of windows with no effect whose test passes at one-sided 2.5% *)
  ; power : (string * float) list
    (** the same with a true mean of 3.24 standard deviations over the root of 450: the effect that Run 3's floor is
        meant to find four times in five *)
  }

val count_names : string list
val test_names : string list

(** [run ~seed ~reps layout scenario] *)
val run : seed:int -> reps:int -> layout -> scenario -> row

(** {1 Accuracy differences against trades}

    One set of decisions, one set of price shocks. The harness measures [d], the graph's correctness less raw
    breadth's, which is zero wherever the two agree. A trade earns the signed price move. *)

type paired =
  { buys : float
  ; day_rho : float
  ; disagree : float (** share of decisions on which the two differ *)
  ; differences : float (** true effective sample of the mean of [d], by simulation *)
  ; trades : float (** the same for the mean trade *)
  ; formula : float (** Run 3's day and week terms, as the harness computes them *)
  ; measured_low : float
    (** 10th and 90th percentile of the harness's day-clustered measure of [d] *)
  ; measured_high : float
  ; three_points_by_luck : float
    (** share of windows in which a graph no better than breadth gains three points *)
  }

val paired
  :  seed:int
  -> reps:int
  -> bunching
  -> events:int
  -> buys:float
  -> day_rho:float
  -> disagree:float
  -> paired
