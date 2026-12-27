(** The two issuers' daily holdings files as typed rows, and their translation
    to {!F3_pit} records under explicit conventions.

    Row fields are the columns the Hours 0-6 reconciliation documents
    (audit/context/2026-12-15-f3-hours0-6-reconciliation.md, sections 1 and 4).
    The byte layout of either current file is not documented in this
    repository (no Direxion payload was read and the 2026 GraniteShares file is
    a fifth of the 2025 size), so there is no file parser here.

    Two Direxion questions are open and stay open: whether a swap row's
    [MarketValue] is notional or fair value, and whether [TradeDate] is the
    close the holdings reflect or the next session. {!conventions} makes each
    either [Unresolved], which translates to values {!F3_pit} and {!F3_input}
    refuse, or a labelled assumption for synthetic work. No default exists.

    Rows this module does not recognize are errors, never skipped. *)

type date = F3_input.date
type instant = F3_input.instant

(** One row of the GraniteShares file. *)
type gs_row =
  { asset_group : string (** ["SW"] swap, ["CU"] cash, as in the 2025 file *)
  ; identifier : string (** Ticker/Cusip: the underlying on a swap row *)
  ; shares_par : float (** referenced shares on a swap row *)
  ; market_notional : float (** "Market/Notional Value", USD, signed *)
  }

type gs_file =
  { gs_ticker : string
  ; position_date : date (** the next session in the 2025 file *)
  ; file_date : date (** the close, from the file name *)
  ; gs_shares_outstanding : float
  ; gs_nav : float (** per share *)
  ; gs_rows : gs_row list
  }

(** One row of the Direxion file. *)
type dx_row =
  { stock_ticker : string (** sometimes blank on swap rows (Run 4) *)
  ; description : string
  ; shares : float
  ; row_price : float
  ; market_value : float
  }

(** A Direxion file, with NAV from the product page (the file itself carries
    shares outstanding only). *)
type dx_file =
  { dx_ticker : string
  ; trade_date : date
  ; dx_shares_outstanding : float
  ; dx_nav : float
  ; dx_rows : dx_row list
  }

type file =
  | Gs of gs_file
  | Dx of dx_file

(** How a Direxion swap row states exposure. Both assumptions yield the
    fund's signed current notional, the quantity Direxion's N-PORT
    [notionalAmt] holds, and are passed on as that field. *)
type dx_exposure =
  | Exposure_unresolved
  | Assume_market_value_is_notional
  | Assume_shares_times_price (** [Shares] is the signed referenced count *)

type dx_dating =
  | Dating_unresolved
  | Assume_trade_date_is_close
  | Assume_trade_date_is_next_session

type conventions =
  { exposure : dx_exposure
  ; dating : dx_dating
  }

(** Every open question left open: nothing Direxion passes the checks. *)
val unresolved : conventions

(** ["direxion_exposure=... direxion_dating=..."], for every report that rests
    on an assumption. *)
val conventions_to_string : conventions -> string

(** One published version of one file, stamped when we received it. [None]
    means the receipt is unknown. A withdrawn file is [Withdrawn] with the
    fund and close it withdraws. *)
type version =
  { id : string
  ; received : instant option
  ; content : content
  }

and content =
  | Published of file
  | Withdrawn of
      { ticker : string
      ; close : date
      }

type calendar =
  { next_session : date -> date
  ; previous_session : date -> date
  }

(** Translate versions to holdings and AUM records with the version's own id.
    AUM is shares outstanding times NAV per share. [Error] lists every
    unrecognized row or unknown ticker as [id \t problem]. *)
val records
  :  conventions
  -> calendar
  -> version list
  -> (F3_pit.holdings_record list * F3_pit.aum_record list, string list) result

(** NAV per share, for the flow proxy; [None] for a withdrawal. *)
val nav_of : version -> float option

(** The first-capture question for one Direxion file: the exposure ratio each
    reading implies, beside the target leverage. A fund managed to target
    shows about its leverage under the right reading. Reported, not judged. *)
type dx_evidence =
  { target : float
  ; from_market_value : float
  ; from_shares_times_price : float
  }

val dx_evidence : dx_file -> (dx_evidence, string) result

(** {2 The same swap in each issuer's N-PORT encoding}

    Reconciliation section 3: GraniteShares reports [valUSD] = inception
    notional + unrealized with [notionalAmt] left at inception; Direxion
    reports [notionalAmt] = signed current notional and [valUSD] = unrealized. *)

type swap =
  { inception_notional : float (** signed *)
  ; unrealized : float
  }

val nport_line : F3_reset.issuer -> swap -> F3_reset.swap_line
