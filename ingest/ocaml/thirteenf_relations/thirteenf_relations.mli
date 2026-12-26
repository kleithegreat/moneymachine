(** Dated family facts from 13F filings themselves, for {!Thirteenf_family}
    (audit/context/2026-12-15-astra-run3-nonkalshi.md, Rank 3, steps 1 and 3).

    {!Thirteenf_family} answers who was one family at an instant, from facts someone supplies. This module derives
    those facts from what each filing says about its filer and about other managers, each known from that filing's
    own availability and never earlier.

    {b It chooses no convention.} A 13F other-manager entry does not say "affiliate": the same field names a parent,
    a sister filer, or an unrelated subadviser. Which entries link is the caller's {!policy}, with no default.

    {b Relationships end.} A listing holds from the period end it was filed for. When the same filer's report for a
    later period leaves it out, the relationship ends at that later period end, known from that report. A quarter
    with no filing says nothing, so the listing stands.

    {b Late filings only add.} Whatever else is filed later (an amendment, a late report for an earlier period, a
    second filer claiming a number), the facts known by an instant give the same families at that instant. *)

(** {1 Other-manager rows} *)

type table =
  | Reports_for_filer
  (** cover page ([OTHERMANAGER]): a manager reporting for this filer, as a notice names it *)
  | Included_in_report
  (** summary page ([OTHERMANAGER2]): a manager whose holdings this report includes, numbered *)

type row =
  { line : int
  ; table : table
  ; accession : string
  ; seq : int option (** [Included_in_report] only: the number holdings cite *)
  ; cik : string option (** ten digits; [None] when blank or zero *)
  ; file_number : string option (** normalized: [028-01234] and [28-1234] are one *)
  ; crd : string option (** without leading zeros; [None] when blank or zero *)
  ; name : string
  }

exception Invalid_row of string

(** Reads [mm13fextract]'s [other_managers.tsv]. An unreadable row or header raises {!Invalid_row}: a row skipped
    here would silently lose a relationship. *)
val load_rows : Thirteenf.source -> row list

(** {1 Which relationships link} *)

type rule =
  | No_link
  | Any_listing (** one side's listing is enough *)
  | Mutual_listing
  (** both filers must list each other, in any of the three ways below, for overlapping periods. Links from
        when the second listing is known *)

type policy =
  { shared_crd : bool (** filers reporting one CRD number are one family *)
  ; notice_manager : rule (** a {!Reports_for_filer} entry *)
  ; included_manager : rule
    (** an {!Included_in_report} entry that no holding cites with defined or other discretion *)
  ; shared_discretion : rule
    (** an {!Included_in_report} entry that a holding cites with [DFND] or [OTR] discretion: a joint report or a
        subadviser, which the filing does not distinguish *)
  }

(** Stable codes, one per field, for reports and configuration. *)
val policy_codes : policy -> (string * string) list

(** The inverse, every field exactly once. *)
val policy_of_codes : (string * string) list -> (policy, string) result

type report =
  { facts : int
  ; crd_facts : int
  ; file_number_facts : int
  ; listings : (string * int) list
    (** rows by kind: notice, included, shared discretion *)
  ; links : (string * int) list (** link facts by kind, after the policy *)
  ; ended : int (** relationships and identifiers ended by a later filing *)
  ; unnamed_rows : int (** neither CIK, file number nor CRD: names never link *)
  ; self_rows : int (** a filer listing itself *)
  ; unmatched_accessions : int (** rows whose accession is not an accepted submission *)
  ; mutual_unresolved : int
    (** under [Mutual_listing], references by a number no filer in the input reports, so cannot be matched *)
  }

(** [facts policy submissions rows ~shared] with [shared accession] the sequence numbers that the filing's holdings
    cite with [DFND] or [OTR] discretion. Facts come back in a deterministic order with stable ids naming the
    accession they rest on. File numbers are always emitted, since they resolve references and never link. *)
val facts
  :  policy
  -> Thirteenf.submission list
  -> row list
  -> shared:(string -> int list)
  -> Thirteenf_family.fact list * report

(** {1 Near-identical portfolios (step 3)} *)

type measure =
  | Same_cusips
  (** the sets of CUSIPs held: index funds with nothing in common but an index also match *)
  | Same_cusips_and_shares
  (** the sets of (CUSIP, share count) pairs: copies of one portfolio *)

(** Two portfolios are near-identical when shared / union is at least [num / den] and each has at least
    [min_positions] members. The registration says "near-identical" and gives no number. *)
type near_identical =
  { measure : measure
  ; num : int
  ; den : int
  ; min_positions : int
  }

(** One filer's portfolio as reported by one filing: distinct CUSIPs with shares as filed. *)
type portfolio =
  { p_sub : Thirteenf.submission
  ; holdings : (string * string) list
  }

(** Link facts joining filers of near-identical portfolios {i of one report period}, known once both filings are.
    The caller passes only reports it may learn from (before the window). At most one fact per filer beyond the
    first of each group, so a group of [n] costs [n - 1] facts. A CIK twice in one period raises
    [Invalid_argument]. Uses prefix filtering, so widely held CUSIPs do not make it quadratic. *)
val near_identical_facts : near_identical -> portfolio list -> Thirteenf_family.fact list

(** {1 Output} *)

val report_to_json : report -> Yojson.Safe.t

(** {!Thirteenf_family.fact_columns} as TSV, header first: what [mm13ffamily --facts] reads. *)
val facts_to_tsv : Thirteenf_family.fact list -> string
