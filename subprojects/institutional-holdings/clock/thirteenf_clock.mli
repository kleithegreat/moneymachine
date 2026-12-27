(** Three clocks of a 13F filing, kept as three types (wiki/systems/thirteenf-clocks.md).

    - {!Acceptance}: the second EDGAR says it accepted the filing.
    - {!Dissemination}: when the public could first have it. No SEC file read here records it, so it is a pair of
      bounds, and a filing with no evidence has none.
    - {!Receipt}: when this project had the bytes. A download made for a study is a [Backfill], which says nothing
      about when the filing was in hand at the time.

    The types are abstract and share no operation. One becomes another only through {!Convert}, where every
    function is named for what it assumes. *)

(** {1 The clocks} *)

module Acceptance : sig
  type t

  (** [YYYYMMDDHHMMSS] or [YYYY-MM-DD HH:MM:SS], US Eastern. Refuses the hour that daylight time skips or
      repeats. *)
  val of_eastern : string -> (t, string) result

  (** [YYYY-MM-DDTHH:MM:SS[.fff]Z], read as UTC. *)
  val of_utc : string -> (t, string) result

  val utc : t -> int

  (** The Eastern date and seconds after midnight. *)
  val eastern : t -> string * int

  (** [YYYY-MM-DD HH:MM:SS], Eastern. *)
  val to_eastern : t -> string

  val equal : t -> t -> bool
end

module Receipt : sig
  type kind =
    | Live (** the recorder received it as it came out *)
    | Backfill (** fetched later for a study *)

  type t

  (** Requires the ISO UTC form with a final [Z] and no fraction. *)
  val of_utc : kind -> string -> (t, string) result

  val kind : t -> kind
  val utc : t -> int
end

module Dissemination : sig
  (** What a bound rests on. *)
  type basis =
    | Seen_in_listing (** present in, or absent from, a public listing we polled *)
    | Not_before_acceptance
    | Not_after_receipt
    | Assumed of string (** the name of a {!Convert.policy} *)

  type t

  val unknown : t

  (** [listed ~absent ~present]: a public listing lacked it at [absent] and had it at [present], UTC. An absence
      bounds nothing alone: the listing may not carry everything. Error when [absent >= present]. *)
  val listed : absent:int option -> present:int -> (t, string) result

  val not_before : t -> (int * basis) option
  val not_after : t -> (int * basis) option

  (** The tighter bound on each side. Error when they cross. *)
  val narrow : t -> t -> (t, string) result

  (** No assumed bound on either side. *)
  val observed_only : t -> bool
end

(** {1 Conversions} *)

module Convert : sig
  (** Public only at or after acceptance. *)
  val acceptance_bounds_dissemination_below : Acceptance.t -> Dissemination.t

  (** Public by the time anyone outside had it, live or backfilled. *)
  val receipt_bounds_dissemination_above : Receipt.t -> Dissemination.t

  (** A stated rule for when an accepted filing became public. Never inferred, never defaulted. *)
  type policy =
    { name : string
    ; cutoff : int (** seconds after Eastern midnight: accepted later is dated later *)
    ; release : int
      (** seconds after Eastern midnight on a filing date later than acceptance *)
    ; delay : int (** seconds allowed after acceptance or release *)
    }

  (** Error for an empty name, a time outside the day or a negative delay. *)
  val check_policy : policy -> (policy, string) result

  (** A filing dated the day it was accepted is public between acceptance and that plus [delay]. One dated later is
      public between [release] on its filing date and that plus [delay]. One accepted after [cutoff] and not dated
      later breaks the rule: Error. The bounds are marked {!Dissemination.Assumed}. *)
  val assume_dissemination
    :  policy
    -> filing_date:string
    -> Acceptance.t
    -> (Dissemination.t, string) result
end

(** {1 Evidence} *)

type source =
  | Sgml_header
  | Submissions_api
  | Form_index
  | Listing_poll
  | Own_receipt

val source_name : source -> string

type claim =
  | Accepted of Acceptance.t
  | Accepted_undecided of
      { as_utc : Acceptance.t option
      ; as_eastern : Acceptance.t option
      } (** an API time whose zone has not been settled: supports no acceptance alone *)
  | Listed_absent of int
  | Listed_present of int
  | Received of Receipt.t * string (** sha256 of the bytes, possibly empty *)

(** One statement of one file about one accession. A field the source does not carry is [None]. *)
type evidence =
  { accession : string
  ; source : source
  ; origin : string (** file and position, for the problem list *)
  ; ciks : string list (** ten digits; an accession can have several filers *)
  ; form : string option
  ; period : string option
  ; filing_date : string option
  ; claim : claim option
  }

(** The filing as the 13F data set has it: the population of the join. *)
type filing =
  { f_accession : string
  ; f_cik : string
  ; f_form : string
  ; f_period : string
  ; f_filing_date : string
  ; f_amendment_no : string
  ; f_amendment_type : string
  }

(** Digits with or without dashes, to [NNNNNNNNNN-NN-NNNNNN]. The first ten digits are whoever submitted it, often
    an agent, so an accession is never matched to a filer by its prefix. *)
val normal_accession : string -> string option

(** {1 One filing's clocks} *)

type acceptance =
  | Known of Acceptance.t * source list
  | Conflicting of (Acceptance.t * source list) list
  (** sources disagree; none is preferred *)
  | Missing

(** The problems that compare something with an acceptance also hold against an API time of unsettled zone when they
    hold in both readings. When only one reading contradicts, nothing is said: the zone may be the other. *)
type problem =
  | Acceptance_conflict
  | Acceptance_missing
  | Acceptance_zone_undecided (** the only time is an API time of unsettled zone *)
  | Acceptance_after_filing_date
  | Acceptance_long_before_filing_date
  (** before Eastern midnight seven dates earlier, where {!Thirteenf} stops believing it *)
  | Dated_later (** information: the filing date is after the acceptance date *)
  | Cik_mismatch
  | Form_mismatch
  | Period_mismatch
  | Filing_date_mismatch
  | Api_time_disagrees
  (** the acceptance is settled by another source, and an API time of unsettled zone matches it in neither reading *)
  | Received_before_acceptance
  | Received_before_filing_window
  (** live or backfilled, before Eastern midnight seven dates before the filing date *)
  | Listed_before_acceptance
  | Listed_before_filing_window
  | Listing_behind_receipt
  (** information: we had the bytes while the listing still lacked them, so that absence bounds nothing *)
  | Bytes_differ (** two receipts of one accession hold different bytes *)
  | Assumption_contradicted
  (** the filing breaks the policy, or the policy's bounds miss the observed ones *)

val problem_code : problem -> string

(** True for a problem that makes every clock of the filing unusable. False for [Dated_later],
    [Listing_behind_receipt], [Acceptance_missing] and [Acceptance_zone_undecided], and for
    [Assumption_contradicted], which removes the assumed bounds only. *)
val disqualifies : problem -> bool

type clocks =
  { filing : filing
  ; acceptance : acceptance
  ; dissemination : Dissemination.t (** observed bounds only *)
  ; assumed : Dissemination.t option
    (** the same narrowed by the policy, when one was given *)
  ; live_receipt : Receipt.t option (** the first *)
  ; backfill : Receipt.t option (** the first *)
  ; problems : problem list
  }

type joined =
  { clocks : clocks list (** in accession order, one per filing *)
  ; orphans : int
    (** accessions with evidence and no 13F filing: normal for a listing, never joined *)
  ; zone : zone_audit
  }

(** For each API time whose accession also has a header time: which reading of the API's [Z] matches. *)
and zone_audit =
  { compared : int
  ; utc_matches : int
  ; eastern_matches : int
  ; neither : int
  }

(** Raises [Invalid_argument] when two filings share an accession. *)
val join : ?policy:Convert.policy -> filing list -> evidence list -> joined

(** {1 What was known when} *)

(** The clock a question is asked on. There is no default. *)
type basis =
  | On_live_receipt
  | On_observed_dissemination
  | On_assumed_dissemination
  | On_acceptance_as_if_public (** early by however long release took *)

val basis_name : basis -> string

type verdict =
  | Known_by (** certainly by then *)
  | Maybe_by
  | Not_by (** certainly not yet *)
  | No_evidence

(** Whether the filing was known on this clock at a UTC second. A filing with a disqualifying problem gives
    [No_evidence]. *)
val known_at : basis -> int -> clocks -> verdict

(** {1 Histories} *)

type original =
  | No_original
  | Original of string
  | Unordered_originals of string list
  (** several, and the clock cannot say which came first *)

type history =
  { h_cik : string
  ; h_period : string
  ; h_filings : clocks list
    (** by accession; amendments keep their own clocks and never the original's *)
  }

val histories : joined -> history list

(** The original that came first on this clock, among those of the history. An original with no evidence leaves
    them unordered. *)
val first_original : basis -> history -> original

type as_of =
  { original : original
  ; amendments : string list (** known amendments, in the clock's order *)
  ; maybe : string list
    (** filings that may or may not have been known, or have no evidence *)
  ; order_uncertain : bool
    (** two known amendments whose order the clock cannot settle, one that may precede the original, or numbers
        that run backwards *)
  }

(** What a reader at that second had. Only filings {!Known_by} are used. *)
val as_of : basis -> int -> history -> as_of
