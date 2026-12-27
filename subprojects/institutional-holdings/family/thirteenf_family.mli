(** Point-in-time 13F manager families (Wave 20E; audit/context/2026-12-15-astra-run3-nonkalshi.md, Rank 3, step 1:
    "reconstruct manager families from CIK, CRD, other-manager and shared-discretion relationships").

    A family is a connected component of link facts between filer CIKs. Every fact carries two times:

    - [known]: when the fact became known, a {!Thirteenf.availability}. A query at decision time [t] applies a fact
      only when [known.hi <= t]. A fact whose interval contains [t] ([lo <= t < hi]) may or may not have been known:
      it is listed in [possibly_known] and not applied, exactly as {!Thirteenf.view_at} treats a filing.
    - [valid_from, valid_until): when the relationship held, in UTC seconds, half-open; [None] is open-ended. A query
      asks about one valid instant [v] (by default [t]).

    So a link disclosed late changes no family at a decision before its disclosure, a split ({!End} or
    [valid_until]) disclosed late leaves the family whole until it is known, and a retraction is never backdated.
    Facts known strictly after [t] are never read: adding valid ones changes no query at [t] ({!build} still
    validates every fact, so a malformed later fact refuses the whole input).

    {b Nothing is filled silently.} Names never link CIKs. A reference that resolves to no CIK, or a file-number
    reference that resolves to more than one, leaves the family {!Ambiguous} (a CRD reference links every holder of
    the CRD, which a shared CRD links anyway). Merger cycles, an absorbed CIK with two successors, a {!Separate}
    statement contradicted by links and two different ends of one fact are typed {!error}s; two names for one CIK
    from one instant are {!Conflicting_names}. A CIK with no applicable fact is a family of one, with empty evidence; the caller can see that.

    It decides no research question: which relationships to assert, from which source and from which valid time are
    the caller's conventions. Nothing here reads prices, holdings values or the network. *)

(** {1 Facts} *)

type scheme =
  | Crd (** FINRA CRD number: a shared CRD links its CIKs *)
  | File_number
  (** SEC 13F file number (028-...): identifies one manager, so a shared one is a collision, never a link *)

(** How a 13F other-manager entry names the other manager. *)
type reference =
  | Ref_cik of string
  | Ref_id of scheme * string

type relation =
  | Identifier of
      { cik : string
      ; scheme : scheme
      ; value : string
      }
  | Name of
      { cik : string
      ; name : string
      }
  (** the CIK's name from [valid_from]; replaced by a later [valid_from], never a link *)
  | Other_manager of
      { filer : string
      ; other : reference
      } (** the filer reported the other as an other included manager *)
  | Shared_discretion of
      { a : string
      ; b : string
      }
  | Merger of
      { absorbed : string
      ; successor : string
      } (** a link, and also a directed succession checked for cycles and conflicts *)
  | Separate of
      { a : string
      ; b : string
      }
  (** an explicit statement that [a] and [b] are not one family while valid: links joining them conflict *)
  | Retract of { target : string }
  (** the target fact was never true; applies from this fact's own [known] *)
  | End of
      { target : string
      ; at : int
      }
  (** the target relationship stopped holding at [at] (a split or a dissolved link); [at] must fall strictly
      inside the target's valid interval, and a {!Name} cannot be ended. Its own [valid_from] and [valid_until]
      are ignored *)

type fact =
  { id : string (** unique *)
  ; relation : relation
  ; valid_from : int
  ; valid_until : int option
  ; known : Thirteenf.availability
  ; source : string (** free provenance text; never interpreted *)
  }

(** Raised by {!build} for facts that cannot form a graph: a malformed CIK (not ten digits), a duplicate id, an
    empty valid interval, an inverted availability, a self-link, an empty identifier or name, a {!Retract} or {!End}
    whose target is missing or is itself a {!Retract} or {!End}, an {!End} of a {!Name}, an {!End} whose
    [at] is not strictly inside its target's valid interval. *)
exception Invalid_fact of string

type t

(** Validates and indexes facts. Raises {!Invalid_fact}, and {!Thirteenf.Fatal} when any time (known, valid or an
    end) reaches the protected forward window: from the earliest instant of {!Thirteenf.embargo_start} in any time
    zone, as [Thirteenf_pairs] does. Input order does not matter, also for refusals: facts are checked in one
    canonical order (by id), every protected-window time first, so the same facts raise the same error naming the
    same fact whatever their order. *)
val build : fact list -> t

(** {1 Queries} *)

type error =
  | Merger_cycle of string list (** CIKs on a directed succession cycle, sorted *)
  | Conflicting_successor of
      { absorbed : string
      ; successors : string list
      ; facts : string list
      }
  | Conflicting_separation of
      { separate : string (** the {!Separate} fact *)
      ; path : string list (** link facts joining its two CIKs, along a shortest path *)
      }
  | Conflicting_end of
      { target : string
      ; ends : string list
      } (** two applied ends of one fact disagree on [at] *)

type issue =
  | Unresolved_reference of
      { fact : string
      ; reference : reference
      } (** no CIK held that identifier at the valid instant *)
  | Ambiguous_reference of
      { fact : string
      ; reference : reference
      ; ciks : string list
      }
  | Identifier_collision of
      { scheme : scheme
      ; value : string
      ; ciks : string list
      ; facts : string list
      }
  (** a file number held by more than one CIK at once: references to it cannot be resolved *)

type assignment =
  { cik : string
  ; label : string
    (** the smallest member CIK: a label for comparing CIKs within one query, not an identity across times *)
  ; members : string list (** sorted, including [cik] *)
  ; evidence : string list
    (** link facts joining the members, sorted; empty for a family of one *)
  ; possibly_known : string list
    (** facts whose [known] interval contains [t], sorted, not applied: those naming a member, identifiers and
        references to identifiers a member holds, and retractions or ends of a possibly known or known target
        touching a member *)
  }

type family =
  | Assigned of assignment
  | Ambiguous of
      { partial : assignment
        (** the family from the links that resolved; possibly too small *)
      ; issues : issue list
      }
  | Invalid of error list

(** [family_at g ~known_at ?valid_at cik]: [cik]'s family from the facts known by [known_at] (UTC seconds) that held
    at [valid_at] (default [known_at]). Only errors and issues touching the family are reported. Raises
    {!Thirteenf.Fatal} for a time reaching the protected window. *)
val family_at : t -> known_at:int -> ?valid_at:int -> string -> family

type name =
  | Unnamed
  | Named of string
  | Conflicting_names of
      { names : string list
      ; facts : string list
      } (** two names from the same latest [valid_from] *)

(** The CIK's name from its latest applicable {!Name} fact. Never used to link. *)
val name_at : t -> known_at:int -> ?valid_at:int -> string -> name

(** {!family_at} for every CIK of a universe from one snapshot (one pass over the facts, not one per CIK), sorted
    by CIK. *)
val families_at
  :  t
  -> known_at:int
  -> ?valid_at:int
  -> string list
  -> (string * family) list

type label =
  | Label of string (** an {!Assigned} family's label *)
  | Unlabeled of family (** {!Ambiguous} or {!Invalid}: never given a label *)

(** [label_lookup g] answers "this CIK's family as known by [known_at]", the family as of that same instant
    ([valid_at = known_at]), for a caller that asks at every decision instant, as [Thirteenf_pairs.families]
    does at 1c3c65e. It reads only facts certainly known by [known_at], so a link documented later never changes
    an earlier answer, whatever order the instants are asked in. Adapting it to [Thirteenf_pairs.families] is one
    match: [Label l -> Family l], [Unlabeled _ -> Unlabeled]; it never answers [Conflicting]. A CIK's answer depends
    only on the facts that can ever reach it (through links, shared identifiers, references, separations,
    retractions or ends), and instants between consecutive times of those facts have the same answer, so it reads
    each such part of the graph once per epoch of that part asked, in any order, and keeps only the CIKs whose
    answer is not their own CIK as label. Raises
    [Invalid_argument] for a malformed CIK and {!Thirteenf.Fatal} for an instant in the protected window. *)
val label_lookup : t -> known_at:int -> string -> label

(** Every instant at which a {!label_lookup} answer can change from [Label] to [Unlabeled] or to another label,
    sorted: each fact's certain known time ([known.hi]), its valid bounds and an end's time. Between two
    consecutive instants (from one, inclusive, to the next, exclusive) every CIK's label is the same, because a
    family's members, issues and errors read the instant only through comparisons with these times. A fact's
    earliest possible known time ([known.lo]) is left out: it changes only what is listed as possibly known,
    which an [Unlabeled] answer carries but a label never depends on. For [Thirteenf_pairs.build]'s
    [?family_changes]. *)
val label_change_instants : t -> int list

(** Labels for [Thirteenf_pairs.build]'s [~families]: every CIK of [ciks] (ten digits, a filer universe the caller
    chooses) with an {!Assigned} family gets its label; every other one is returned with its family, never labeled.
    Both lists are sorted by CIK. *)
val labels_at
  :  t
  -> known_at:int
  -> ?valid_at:int
  -> string list
  -> (string * string) list * (string * family) list

(** {1 Duplicate portfolios} *)

(** Groups of filers whose portfolios are identical and that span more than one family (or include a filer with no
    {!Assigned} family). A diagnostic for review, never a link. *)
type duplicate =
  { exact : bool
    (** [true]: identical multisets of (CUSIP, shares) pairs; [false]: identical CUSIP sets only, shares differ *)
  ; ciks : string list (** sorted *)
  ; families : string list
    (** labels of the {!Assigned} families involved, sorted; an unassigned CIK appears as ["?" ^ cik] *)
  ; positions : int (** distinct CUSIPs *)
  }

(** [duplicate_portfolios ~family portfolios]: [portfolios] are [(cik, [(cusip, shares)])] for one report period
    as the caller viewed them (for example with {!Thirteenf.view_at}); [shares] are as filed and compared as text.
    Empty portfolios are skipped. A CIK listed twice raises [Invalid_argument]. Sorted by CIKs. *)
val duplicate_portfolios
  :  family:(string -> family)
  -> (string * (string * string) list) list
  -> duplicate list

(** {1 Input} *)

(** Fact TSV columns, in any order, all required: [FACT_ID], [KIND], [SUBJECT], [OBJECT], [VALID_FROM],
    [VALID_UNTIL] (blank: open), [KNOWN_BASIS] ([local_receipt], [edgar_acceptance] or [filing_date_proxy]),
    [KNOWN_LO], [KNOWN_HI] (equal for a point basis), [SOURCE]. Times are [YYYY-MM-DDTHH:MM:SSZ]. CIKs are up to
    ten digits, zero-padded as {!Thirteenf} does. *)
val fact_columns : string list

(** [KIND] values. [SUBJECT] is a CIK (the filer, the absorbed CIK, or [a]); [OBJECT] is the other CIK, the
    identifier, the name, or for [retract] and [end] the target fact id. For [end], [VALID_FROM] is its [at]. *)
val fact_kinds : string list

(** Reads a fact TSV. Any unreadable row or header raises {!Invalid_fact} with its line: rows are never skipped,
    since a dropped retraction or end would silently revive its target. Pass the result to {!build}. *)
val load_facts : Thirteenf.source -> fact list

(** [YYYY-MM-DDTHH:MM:SSZ] to UTC seconds. *)
val parse_utc : string -> int option

(** {1 Output} *)

val scheme_code : scheme -> string
val family_to_json : family -> Yojson.Safe.t
val duplicate_to_json : duplicate -> Yojson.Safe.t
