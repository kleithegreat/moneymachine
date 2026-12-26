(** Historical IBIT association experiment (H-1, W23 23D): the rehearsal from synthetic
    exchange archives to a verdict, through production interfaces only.

    {!Ibit_market} plants a market process and nothing else. Its hour files go through the
    source stage ({!Ibit_handoff}), which freezes a manifest; the manifest's text is read
    back, explained and cleared by {!Ibit_freeze_report}; and {!Ibit_judge} joins the
    world's IBIT quotes to it and decides. No event, control, match, support count or gate
    result is supplied by this module, and no threshold is changed. The 14 cases of
    {!Ibit_rehearsal} remain the test of verdict precedence on planted designs.

    Every market parameter was chosen by the author. A verdict here shows whether the
    machinery can reach that verdict; it is never evidence about any market. *)

type archive =
  | Clean
  | Sparse (** three metaorders a session: too few events *)
  | Faulty of Ibit_market.fault

type target =
  | Events of string
  (** a world's quote events, from a provider that documents sequence and availability *)
  | Responses of
      { world : string
      ; documented : bool
      }
  (** the same world as response pages of a quote endpoint through {!Ibit_sip}, with
      every open question answered by an invented document, or with none answered *)

type expected =
  | Pass
  | Kill
  | Inconclusive
  | Hold_after_target
  | Hold_before_target (** no quote may be requested *)

type case =
  { name : string
  ; about : string
  ; archive : archive
  ; target : target
  ; rights_resolved : bool
  ; edit_after_freeze : bool (** one admitted S event dropped from the frozen text *)
  ; expected : expected
  }

val expected_name : expected -> string

(** Expectations were written down before the cases were run; wiki/systems/ibit-rehearsal.md
    records what each did. *)
val cases : case list

(** {1 Source stage} *)

type source =
  { manifest : string (** the frozen text *)
  ; digest : string
  ; handoff : Yojson.Safe.t
  ; provenance : Yojson.Safe.t (** the handoff's source.json *)
  ; ready : bool
  ; seconds : float
  }

(** [fast_gap_s] replaces the market's fast-era book spacing. With [tar_dir], an existing
    empty directory, the hours are first written there as the exchange stores them
    (compressed objects in split tars) and read back in place with the bounded witness;
    the files are removed afterwards. Without it the hours are read as raw text and the
    witness is held in memory. Both give the same manifest. *)
val source : ?fast_gap_s:float -> ?tar_dir:string -> archive -> (source, string) result

(** {1 Judging} *)

type outcome =
  { case : case
  ; verdict : string
  ; targets_requested : bool
  ; sessions_requested : int (** times a session's quotes were asked for *)
  ; matches : bool
  ; decided_by : (string * string) list
  ; clearance : (string, string list) result
    (** the pre-target identity every later command needs ({!Ibit_pretarget.clear}), or
        why there is none. [matches] requires it exactly when a target may be asked for. *)
  ; freeze : Yojson.Safe.t option
    (** the freeze report, when the manifest is consistent *)
  ; judge : Yojson.Safe.t
  ; seconds : float
  }

val judge : ?reps:int -> ?domains:int -> source -> case -> outcome

(** One line for each case, for logs and the page. *)
val outcome_json : outcome -> Yojson.Safe.t
