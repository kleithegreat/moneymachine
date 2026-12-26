(** Matching that never looks ahead, for synthetic diagnostics beside the registered matcher
    (Wave 26E). A control is taken the moment it qualifies: whether it is chosen depends on
    nothing after its own decision, so nothing it goes on to earn can have chosen it. The
    nearest control in time or in features has no such guarantee.

    Not registered, and read by no H-1 command. *)

(** [first_after ~holding ~events ~candidates ~time ~eligible] walks the [candidates] in
    time order and gives each to the earliest event still waiting that finds it [eligible].
    [events] are decision times, ascending. An event waits from the end of its own holding,
    closed on both sides: a candidate more than [holding] after the decision. A candidate
    inside the holding of an event already decided, or of a control already taken, is
    passed over. An event decided {e later} excludes nothing, since it is not known yet. *)
val first_after
  :  holding:int
  -> events:int list
  -> candidates:'c list
  -> time:('c -> int)
  -> eligible:(int -> 'c -> bool)
  -> (int * 'c) list
