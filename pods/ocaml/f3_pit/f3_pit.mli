(** Point-in-time adapters for the F3 decision inputs.

    [F3_input.check] validates one row per fund and one ADV per underlying, but
    it does not choose them. This module chooses them from synthetic archives
    of versioned records (holdings files, AUM, daily dollar volume), each
    stamped with the instant it became known, and returns only what was
    knowable at the decision:

    - A record is visible iff its receipt is known and at or before
      [decision.at]. Records known later never affect the result, not even its
      gaps or issues (future-mutation invariance, tested).
    - Holdings and AUM must reflect the decision's prior close. ADV is the mean
      of daily dollar volume over a caller-supplied session window that must
      end at the prior close.
    - Among visible versions of one subject and close, the latest receipt
      wins; a retraction at that receipt withdraws the value. Distinct
      versions with the same receipt are a conflict, never a choice.
    - Nothing is filled. A missing, stale, retracted, conflicting, untimed or
      unverified-dated input is a {!gap}, and no row is built for it.

    Not decided here (see f3_input.mli notes): the ADV window length, Direxion
    [TradeDate] semantics and Direxion daily [MarketValue] semantics. Records
    pass the swap fields through unchanged, so [F3_input.check] still rejects
    ambiguous fields.

    Synthetic fixtures only; this module reads no files and no market data.
    Sources: audit/context/2026-12-15-astra-run1-phase2-f3.md section 3.1 and
    audit/context/2026-12-15-f3-hours0-6-reconciliation.md rows 2, 3 and 5. *)

type date = F3_input.date =
  { year : int
  ; month : int
  ; day : int
  }

type instant = F3_input.instant

(** [F3_input.decision_at_1525_et]: the 15:25 America/New_York decision for
    [session] (US DST rule since 2007), refused for invalid or misordered
    dates, sessions before 2007 and spans meeting the protected window.
    {!select} and {!check} accept only a decision equal to what this builds. *)
val decision_at_1525_et
  :  session:date
  -> prior_close:date
  -> (F3_input.decision, string) result

(** What close a record reflects. [Unverified] keeps a raw date whose
    convention is unknown (Direxion [TradeDate] may mean D or D+1): it may
    describe the close [claimed] or the session before it, so it is never
    selected and it blocks every target it could describe. *)
type dating =
  | As_of of date
  | Unverified of
      { claimed : date
      ; note : string
      }

type 'a body =
  | Value of 'a
  | Retraction (** withdraws the subject's value for this close *)

(** One version of one subject. [subject] is a ticker (holdings, AUM) or an
    underlying (volume). [known]: when it became available to us; [None]
    means unknown and is never imputed. [id] is provenance only. *)
type 'a record =
  { id : string
  ; subject : string
  ; dating : dating
  ; known : instant option
  ; body : 'a body
  }

(** A holdings snapshot as the issuer reports it. Identity fields are passed to
    [F3_input.check], which compares them with the frozen roster; swap amounts
    keep their source field. *)
type holdings =
  { issuer : F3_input.issuer
  ; underlying : string
  ; lev : float
  ; direct_equity : float
  ; swaps : F3_input.swap_amount list
  ; effective : date (** session the holdings apply to *)
  }

type holdings_record = holdings record

(** Prior-close net assets A_i0 in USD, subject = ticker. A separate source
    from holdings (for example Direxion NAV with CSV shares outstanding). *)
type aum_record = float record

(** Dollar volume of one session, subject = underlying, dated by that
    session. *)
type volume_record = float record

type subject =
  | Holdings of string
  | Aum of string
  | Volume of
      { underlying : string
      ; session : date
      }

type gap =
  | Missing of subject (** no visible version for the target close *)
  | Stale_only of
      { subject : subject
      ; latest_as_of : date
      } (** holdings or AUM: only earlier closes are visible *)
  | Retracted of
      { subject : subject
      ; known : instant
      }
  | Conflicting_versions of
      { subject : subject
      ; known : instant
      ; ids : string list
      }
  | Untimed of
      { subject : subject
      ; ids : string list
      } (** a version with unknown receipt could be the latest *)
  | Unverified_dating of
      { subject : subject
      ; ids : string list
      ; notes : string list
      }

type issue =
  | Invalid_decision of string (** nothing is selected *)
  | Invalid_window of string (** no ADV is built *)
  | Invalid_record_date of
      { id : string
      ; date : date
      }
  | Unknown_ticker of
      { id : string
      ; ticker : string
      }
  | Unknown_underlying of
      { id : string
      ; underlying : string
      }
  | Dated_after_prior_close of
      { id : string
      ; date : date
      } (** a visible record claims a close not yet available *)
  | Invalid_volume of
      { id : string
      ; underlying : string
      ; session : date
      ; value : float
      } (** a selected volume is negative or not finite *)

(** Where a selected input came from: one entry per selected subject, with the
    versions at the winning receipt (identical duplicates collapse). A fund
    row's [received] is the later of its holdings and AUM receipts; an ADV's
    is the latest volume receipt in its window. *)
type provenance =
  { p_subject : subject
  ; p_ids : string list
  ; p_known : instant
  }

type selection =
  { funds : F3_input.fund_input list
    (** roster order, only funds with holdings and AUM selected *)
  ; advs : F3_input.adv_input list (** roster underlying order, only complete windows *)
  ; adv_guarded : (string * F3_guard.t) list
    (** each ADV as {!F3_guard.mean} of its daily volumes read as decimal
        inputs; [.value] equals the [adv] passed on bit for bit. {!check}
        passes [.err] to [F3_input.check] as that underlying's ADV error. *)
  ; provenance : provenance list
  ; gaps : gap list (** sorted by {!gap_to_tsv} *)
  ; issues : issue list (** sorted by {!issue_to_tsv} *)
  }

(** Select the knowable inputs. A decision that {!decision_at_1525_et} would
    refuse, or whose [at] is not 15:25 ET on its session, selects nothing and
    is reported as [Invalid_decision]. The result does not depend on input
    order or on any record whose receipt is after [decision.at]. [adv_window] is
    the full list of sessions averaged, strictly increasing and ending at
    [decision.prior_close]; its length is the caller's convention. *)
val select
  :  F3_input.decision
  -> adv_window:date list
  -> holdings:holdings_record list
  -> aum:aum_record list
  -> volume:volume_record list
  -> selection

type failure =
  { gaps : gap list
  ; issues : issue list
  ; check_issues : F3_input.issue list (** [F3_input.check] on the selection *)
  }

(** {!select}, then [F3_input.check] on the rows it built, with each ADV's
    mean bound from [adv_guarded] as its [adv_errors] entry, so a near-tie
    caused by averaging is not read as strict. [Ok] only when there are no
    gaps, no issues and no check issues. *)
val check
  :  F3_input.decision
  -> adv_window:date list
  -> holdings:holdings_record list
  -> aum:aum_record list
  -> volume:volume_record list
  -> (F3_input.checked * selection, failure) result

val subject_to_string : subject -> string

(** [code \t subject \t detail], one line. *)
val gap_to_tsv : gap -> string

val issue_to_tsv : issue -> string
