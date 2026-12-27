(** The assumed layout of the SEC's Form N-PORT data sets.

    {b Every name here is from recollection and awaits outside verification.} [mmnport schema ARCHIVE] compares it with
    a real archive by reading header lines only. Columns outside this list are never read: values, percentages, net
    assets, flows and returns among them. *)

type member =
  { name : string
  ; need : string list
  ; want : string list (** read when present *)
  ; required : bool
  }

let submission =
  { name = "SUBMISSION.TSV"
  ; need = [ "ACCESSION_NUMBER"; "FILING_DATE"; "SUB_TYPE"; "REPORT_DATE" ]
  ; want = [ "REPORT_ENDING_PERIOD"; "IS_LAST_FILING" ]
  ; required = true
  }
;;

let registrant =
  { name = "REGISTRANT.TSV"
  ; need = [ "ACCESSION_NUMBER"; "CIK"; "REGISTRANT_NAME" ]
  ; want = []
  ; required = true
  }
;;

let fund =
  { name = "FUND_REPORTED_INFO.TSV"
  ; need = [ "ACCESSION_NUMBER"; "SERIES_ID"; "SERIES_NAME" ]
  ; want = []
  ; required = true
  }
;;

let holding =
  { name = "FUND_REPORTED_HOLDING.TSV"
  ; need =
      [ "ACCESSION_NUMBER"
      ; "HOLDING_ID"
      ; "ISSUER_CUSIP"
      ; "BALANCE"
      ; "UNIT"
      ; "PAYOFF_PROFILE"
      ; "ASSET_CAT"
      ]
  ; want = [ "DERIVATIVE_CAT" ]
  ; required = true
  }
;;

let identifiers =
  { name = "IDENTIFIERS.TSV"
  ; need = [ "HOLDING_ID"; "IDENTIFIER_ISIN" ]
  ; want = []
  ; required = false
  }
;;

let members = [ submission; registrant; fund; holding; identifiers ]
