type standing =
  | Open
  | Departure

type choice =
  { key : string
  ; reference : string
  ; others : (string * standing * string) list
  ; record : string
  }

let choice key reference record others = { key; reference; others; record }

let choices =
  [ choice
      "archives"
      "all"
      "which archives each window read"
      [ ( "window_pair"
        , Open
        , "only filings dated in the two archives of the window: from the first day of \
           the prior quarter's last month to the end of the second month after the \
           quarter" )
      ]
  ; choice
      "original_form"
      "submission_type"
      "\"Original HR\"; the driver was given SUBMISSION columns only"
      [ "and_cover", Open, "also drop a 13F-HR whose cover page says it is an amendment"
      ; ( "and_cover_report"
        , Open
        , "that, and the cover page must call it a holdings or combination report; added \
           after reading mm13freconcile, which requires it" )
      ; "cover_flag", Open, "a 13F-HR or 13F-HR/A whose cover page does not say amendment"
      ]
  ; choice
      "early_filing"
      "dropped"
      "a report dated on or before its own quarter end"
      [ "carried", Open, "its votes are in the cumulative breadth before day 1"
      ; "reselected", Open, "an original must be dated after its quarter end"
      ]
  ; choice
      "original_pick"
      "earliest"
      "\"earliest filing date then accession\""
      [ "latest", Departure, "the last original of the CIK and period" ]
  ; choice
      "prior_order"
      "earlier_day"
      "\"prior must have filed earlier\", with day resolution"
      [ "day_then_accession", Open, "a same-day prior counts when its accession is lower"
      ; "any", Departure, "no order between the two reports is required"
      ]
  ; choice
      "words"
      "exact"
      "`SH` and sole discretion, letter case unstated"
      [ "fold_case", Open, "SH and SOLE in any letter case" ]
  ; choice
      "other_manager"
      "blank"
      "\"no other manager\""
      [ "zero_is_blank", Open, "0 in the other-manager field means none" ]
  ; choice
      "cusip"
      "as_written"
      "sum by CUSIP, normalisation unstated"
      [ "upper", Open, "letters raised before matching"
      ; ( "upper_pad9"
        , Open
        , "letters raised, short codes padded with zeros on the left to 9" )
      ; ( "well_formed"
        , Departure
        , "letters raised, and rows whose code is not nine letters or digits dropped: \
           what mm13freconcile does, added after reading it" )
      ]
  ; choice
      "title"
      "exact"
      "`COM` \"means a title substring\", letter case unstated"
      [ "fold_case", Open, "com in any letter case" ]
  ; choice
      "title_step"
      "rows"
      "whether `COM` is applied before the row counts and the median"
      [ ( "votes"
        , Open
        , "all qualifying rows make the counts and the median; only votes are restricted"
        )
      ]
  ; choice
      "count_unit"
      "rows"
      "\"20–300 qualifying rows\""
      [ "cusips", Departure, "distinct CUSIPs are counted" ]
  ; choice
      "zero_rows"
      "not_counted"
      "\"Require positive shares\", then \"20–300 qualifying rows\""
      [ ( "counted"
        , Departure
        , "a row of no shares holds nothing but counts toward the row limits: what \
           mm13freconcile does, added after comparing with it" )
      ]
  ; choice
      "repeated_rows"
      "summed"
      "\"sum by CUSIP\""
      [ "once", Departure, "a row identical in every column read counts once" ]
  ; choice
      "presence"
      "qualifying"
      "what an entry or exit is absent from"
      [ ( "any_row"
        , Open
        , "a CUSIP on any row of the other report, qualifying or not, is no entry or exit"
        )
      ]
  ; choice
      "median"
      "mean"
      "median of an even count"
      [ "lower", Open, "the lower of the two middle ratios"
      ; "upper", Open, "the upper of the two middle ratios"
      ]
  ; choice
      "arithmetic"
      "exact"
      "how the ratio meets 0.9 and 1.1 times the median"
      [ "float_product", Open, "doubles: ratio against 1.1 *. median"
      ; "float_quotient", Open, "doubles: ratio /. median against 1.1"
      ; "float_shares", Open, "doubles: shares against 1.1 *. median *. prior shares"
      ]
  ; choice
      "cuts"
      "strict"
      "\"strict inequalities\""
      [ "inclusive", Departure, "a ratio on the cut votes" ]
  ; choice
      "day_one"
      "after_quarter_end"
      "which date is day 1"
      [ ( "second_day_after"
        , Open
        , "the first day after the quarter end is day 0, so days 1-42 run one date later"
        )
      ]
  ; choice
      "crossing"
      "end_of_day"
      "\"first daily cumulative\" breadth"
      [ "within_day", Departure, "reports of one day are added one at a time by accession"
      ]
  ; choice
      "outcome"
      "next_seven"
      "\"the next seven calendar days\""
      [ ( "with_crossing_day"
        , Departure
        , "seven days starting on the crossing day, counting its other votes again" )
      ; "to_day_42", Departure, "the next seven days, cut at day 42"
      ]
  ]
;;

module M = Map.Make (String)

type t = string M.t

let reference = List.fold_left (fun m c -> M.add c.key c.reference m) M.empty choices

let find key =
  match List.find_opt (fun c -> c.key = key) choices with
  | Some c -> c
  | None -> invalid_arg ("unknown option " ^ key)
;;

let set key value t =
  let c = find key in
  if value = c.reference || List.exists (fun (v, _, _) -> v = value) c.others
  then M.add key value t
  else invalid_arg (Printf.sprintf "option %s has no value %s" key value)
;;

let is key value t =
  (* A misspelt test would silently mean "never", so it is checked against the list. *)
  ignore (set key value t);
  M.find key t = value
;;

let to_string t = String.concat "," (List.map (fun (k, v) -> k ^ "=" ^ v) (M.bindings t))

let changes_from base =
  List.concat_map
    (fun c ->
       List.filter_map
         (fun (v, standing) ->
            if M.find c.key base = v
            then None
            else Some (c.key, v, standing, set c.key v base))
         ((c.reference, None) :: List.map (fun (v, s, _) -> v, Some s) c.others))
    choices
;;

type convention =
  { name : string
  ; com_only : bool
  ; continuing_only : bool
  }

let conventions =
  [ { name = "all"; com_only = false; continuing_only = false }
  ; { name = "com"; com_only = true; continuing_only = false }
  ; { name = "continuing"; com_only = false; continuing_only = true }
  ; { name = "both"; com_only = true; continuing_only = true }
  ]
;;
