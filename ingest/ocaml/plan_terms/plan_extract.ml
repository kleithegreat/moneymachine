module T = Plan_text

type field =
  { name : string
  ; value : string
  ; why : string
  ; evidence : T.span list
  }

let names =
  [ "doc_class"
  ; "source"
  ; "below_nav"
  ; "at_nav"
  ; "above_nav"
  ; "switch_line_pct"
  ; "remainder"
  ; "effective_date"
  ; "applies_to"
  ; "discount_pct"
  ; "window_days"
  ; "agent_discretion"
  ; "enrollment"
  ; "participation_pct"
  ; "notice_days"
  ; "other_terms"
  ]
;;

let default = function
  | "doc_class" | "source" | "below_nav" | "at_nav" | "above_nav" -> None
  | "switch_line_pct" -> Some "100"
  | _ -> Some "not_stated"
;;

let is_abstention v =
  v = "unclear" || (String.length v >= 7 && String.sub v 0 7 = "abstain")
;;

(* --- Matching, always on a lower-case slice of the text ------------------------------------------- *)

let re s = Re.compile (Re.Perl.re ~opts:[ `Dotall ] s)

(* Ranges are relative to the start of the slice. *)
let find r ?(pos = 0) s =
  if pos > String.length s
  then None
  else (
    match Re.exec_opt ~pos r s with
    | None -> None
    | Some g -> Some (Re.Group.offset g 0, g))
;;

let has r s = Re.execp r s

let all r s =
  let rec go pos acc =
    match find r ~pos s with
    | None -> List.rev acc
    | Some ((a, b), g) -> go (max b (a + 1)) (((a, b), g) :: acc)
  in
  go 0 []
;;

let group g i =
  match Re.Group.get_opt g i with
  | Some s when s <> "" -> Some s
  | _ -> None
;;

let cut s a b = String.sub s a (b - a)

(* --- Vocabulary ------------------------------------------------------------------------------------ *)

let issuer =
  "(?:us|the \
   (?:company|fund|trust|corporation|issuer|bank|partnership)|(?:company|fund|trust|corporation))"
;;

let market_re =
  re
    "open[- ]markets?|secondary market|market \
     purchases?|(?:purchas\\w+|bought|buy|buys|buying|acquir\\w+) (?:shares |stock \
     |common stock |them |such shares )?(?:in|on|through|over) (?:the )?(?:market\\b|new \
     york stock exchange|nyse\\b|nasdaq|(?:any |a |one or more )?(?:national |securities \
     |stock )*exchanges?)|on (?:the )?(?:new york stock exchange|nyse|nasdaq\\w*)(?: \
     \\w+){0,3}? or elsewhere|already[- ]outstanding|(?:purchas\\w+|bought|acquir\\w+) \
     from (?:other|existing|third)[- ]?\\w* \
     ?(?:holders|shareholders|stockholders|parties)"
;;

let issue_re =
  re
    ("newly[- ]issued|newly[- ]created|new(?:ly)? (?:common |original \
      )?(?:shares|stock)|original[- ]issue|(?:authorized|authorised)(?: but|,| and)? \
      (?:previously )?unissued|unissued (?:common )?(?:shares|stock)|treasury \
      (?:shares|stock)|(?:held|shares) in (?:its |our |the )?(?:\\w+'s \
      )?treasury|(?:shares?|stock) (?:to be )?(?:issued|sold) (?:directly )?(?:by|from) "
     ^ issuer
     ^ "|issu(?:e|es|ing) (?:additional |new |such |the )*(?:common \
        )?(?:shares|stock)|issuance of (?:additional |new |the )*(?:common \
        )?(?:shares|stock)|directly (?:by|from) "
     ^ issuer
     ^ "|(?:purchas\\w+|bought|acquir\\w+|obtain\\w*) (?:directly )?from "
     ^ issuer
     ^ "\\b")
;;

type source =
  | Market
  | Issue

let source_name = function
  | Market -> "market"
  | Issue -> "issue"
;;

let other = function
  | Market -> Issue
  | Issue -> Market
;;

(* "not", "rather than" and the like in front of a source, with nothing between that starts over. *)
let negator_re =
  re
    "\\b(?:not|never|no longer|rather than|instead of|other \
     than|neither|nor|without|cease[sd]?|ceasing|stop(?:s|ped)?|in lieu of|no (?:\\w+ \
     ){0,2}(?:shares|stock|purchases))\\b"
;;

let not_a_negation =
  re "^not (?:later|more|less|only|exceed|earlier|sooner|limited|yet|necessarily)"
;;

let restart_re = re ",|;|\\bbut\\b|\\band (?:will|shall|instead)\\b"

let negated s a =
  let from = max 0 (a - 70) in
  let before = cut s from a in
  List.exists
    (fun ((_, e), g) ->
       let i = fst (Re.Group.offset g 0) in
       (not (has not_a_negation (cut before i (String.length before))))
       && not (has restart_re (cut before e (String.length before))))
    (all negator_re before)
;;

(* Sources named in a slice and not denied there. *)
let sources s =
  let get src r =
    List.filter_map
      (fun ((a, b), _) -> if negated s a then None else Some (src, a, b))
      (all r s)
  in
  get Market market_re @ get Issue issue_re
;;

let denied s =
  let get src r =
    List.filter_map (fun ((a, _), _) -> if negated s a then Some src else None) (all r s)
  in
  List.sort_uniq compare (get Market market_re @ get Issue issue_re)
;;

let distinct l = List.sort_uniq compare (List.map (fun (s, _, _) -> s) l)

(* --- What a sentence is about ------------------------------------------------------------------------ *)

let plan_re =
  re
    "reinvest|plan agent|plan administrator|plan participant|participant|\\bthe \
     plan\\b|under the plan|\\bdrip\\b|enroll"
;;

let names_plan =
  re "(?:dividend|distribution)s?\\b.{0,40}reinvest|reinvest\\w*.{0,30}\\bplan|\\bdrip\\b"
;;

let dividend_re = re "dividend|distribution|reinvest|all shares|both|whether"

let optional_re =
  re
    "optional (?:cash|purchase|investment|payment)|(?:voluntary|additional|supplemental) \
     (?:cash|purchase|investment|payment|contribution)|cash \
     (?:purchase|investment|payment|contribution)s?\\b|initial (?:cash \
     )?(?:purchase|investment)|automatic monthly"
;;

let buyback_re =
  re
    "(?:share|stock|common stock|unit)s? (?:repurchase|buy-?back)|repurchase \
     (?:program|plan|agreement|of (?:up|its|our|shares)|up \
     to|its|our|shares)|buy-?back|tender offer|accelerated share|rule 10b-18|board \
     (?:has )?authorized the (?:purchase|repurchase)"
;;

let offering_re =
  re
    "initial public offering|underwrit|at-the-market|rights offering|follow-on|private \
     placement|employee stock|equity incentive|stock option|restricted \
     stock|registration statement"
;;

let sale_re =
  re
    "\\bsell\\b|\\bsale of\\b|\\bsales? (?:order|request|proceeds)|shares (?:to be \
     )?sold for|\\bsold\\b|\\bselling\\b"
;;

let buy_re = re "purchas|reinvest|\\bbuy|bought|acqui|\\bissue"

let fee_re =
  re
    "(?:commission|\\bfees?\\b|charges?\\b|expenses?\\b|service \
     cost|\\bcosts?\\b)[^;]{0,90}(?:open[- ]market|market purchase|newly[- \
     ]issued|purchase)|(?:open[- ]market|market purchases?|newly[- \
     ]issued)[^;]{0,60}(?:commission|\\bfees?\\b|charges?\\b)|in connection with (?:the \
     |any |its |such )?(?:reinvestment|open[- ]market|market)"
;;

let fee_subject =
  re
    "^(?:\\W*)(?:there (?:is|are|will be) no|no |each participant|participants?|you|the \
     plan agent's|any |all |a pro rata|brokerage|the (?:fund|company|trust|corporation) \
     (?:will )?pays?|we (?:will )?pay)"
;;

let operative_re =
  re
    "(?:shares|stock|dividends?|distributions?|purchases|reinvest\\w*|proceeds|funds)[^;]{0,90}(?:will|shall|are|is|must|may|to) \
     (?:\\w+ \
     ){0,4}(?:purchased|bought|acquired|made|issued|invested|used|reinvested|obtained|applied|supplied|satisfied|sourced|come|consist|be)|(?:agent|administrator|bank|broker|computershare|trustee|\\bit)\\b[^;]{0,60}(?:will|shall|must|to|may)? \
     ?(?:\\w+ \
     ){0,3}(?:buys?|purchases?|acquires?|invests?|reinvests?|applies|apply|uses?)\\b|(?:company|fund|trust|corporation|we)\\b[^;]{0,40}(?:will|shall|issues?|intends?|expects?)|purchased \
     in|bought in|issued (?:by|to)|made in"
;;

let price_subject =
  re
    "^\\W*(?:the |your )?(?:\\w+ ){0,3}(?:purchase |reinvestment |average |per[- ]share \
     )*(?:price|cost basis|number of shares)\\b|^\\W*(?:for|in determining|to \
     determine|with respect to) [^,]{0,60}(?:price|basis)"
;;

let past_re =
  re
    "\\bformerly\\b|\\bhistorically\\b|in the past\\b|\\buntil (?:recently|then|that \
     (?:date|time)|(?:january|february|march|april|may|june|july|august|september|october|november|december)\\b|\\d{4}|the \
     (?:amendment|change))|\\b(?:prior to|before) (?:that (?:date|time|change)|then|this \
     (?:amendment|change)|the (?:amendment|change|effective \
     date|restatement)|(?:january|february|march|april|may|june|july|august|september|october|november|december)\\b|\\d{4})|(?:had|were|was) \
     (?:previously|formerly|historically)|\\bpreviously,|^\\W*previously\\b|(?:shares|dividends) \
     (?:had been|used to be)|\\bprior (?:plan|version)\\b|under the \
     (?:old|prior|former|superseded) (?:plan|terms)"
;;

let hypothetical_re =
  re
    "\\b(?:if|when|whenever|where|to the extent|in the \
     event)\\b[^,;]{0,60}(?:shares|stock|purchases|dividends|reinvestment)[^,;]{0,60}(?:are|is|were|be|been|made)\\b"
;;

let choice_re =
  re
    "\\beither\\b|\\bor\\b|(?:at|in) (?:our|its|the [\\w ]{0,30}?(?:'s)?) ?(?:sole \
     |absolute |full \
     )*(?:option|election|discretion)|\\bdiscretion\\b|\\belects?\\b|\\bchoos\\w+|combination|as \
     (?:we|the \\w+|determined|directed|it) (?:may \
     )?(?:direct|elect|determine|decide|choose)s?"
;;

let chooser_re =
  re
    "(?:at|in) (?:our|its|the [\\w ]{0,30}?(?:'s)?) ?(?:sole |absolute |full \
     )*(?:option|election|discretion)|\\bdiscretion\\b|\\belects?\\b|\\bchoos\\w+|as \\\n\
    \     (?:we|the \\w+|determined|directed|it) (?:may \
     )?(?:direct|elect|determine|decide|choose)s?"
;;

let may_re =
  re
    "\\bmay\\b|\\bcould\\b|reserves? the right|at (?:our|its|the \\w+'s) \
     (?:option|election|discretion)|has the (?:right|option|ability)|\\bcan\\b|\\bpermit"
;;

let current_re =
  re
    "\\bcurrently\\b|at present\\b|\\bpresently\\b|as of the date (?:of|hereof)|at \
     (?:this|the present) time|until further notice|\\bfor \
     now\\b|\\binitially\\b|(?:has|have) \
     (?:elected|determined|chosen|instructed|directed|decided)|\\bto \
     date\\b|(?:we|company|fund|corporation|trust) (?:now \
     )?(?:expects?|intends?|anticipates?|plans?) (?:to|that)"
;;

let change_right_re =
  re
    "(?:may|right to|right,|permitted to|can|entitled \
     to)[^;]{0,60}(?:change|alter|switch|modify|revise)[^;]{0,50}(?:source|manner in \
     which (?:shares|the shares)|determination|election|method (?:of|by which) (?:\\w+ \
     ){0,3}(?:purchas|acquir|obtain|suppl))|(?:source|determination)[^;]{0,60}may (?:be \
     changed|change)"
;;

let override_re =
  re
    "reserves? the right|notwithstanding|\\beven (?:if|when|though|where)\\b|regardless \
     of|\\bmay \
     (?:nevertheless|nonetheless|elect|also|instead|choose|direct|determine|at)\\b|(?:in|at) \
     (?:our|its|the \\w+'s) (?:sole |absolute \
     )*(?:discretion|option|election)|(?:retains?|has) the (?:right|discretion|option)"
;;

let fallback_re =
  re
    "un-?invested|unable to \
     (?:invest|complete|purchase|acquire|buy|find|make)|(?:has|have) not (?:been \
     )?(?:fully )?(?:completed|invested|purchased|acquired|spent)|(?:before|prior \
     to)[^;]{0,60}(?:complet|conclu|finish)|remaining \
     (?:dividend|distribution|amount|portion|funds|cash|balance|proceeds|unspent)|\\bremainder\\b|\\bunfilled\\b|\\bunspent\\b|insufficient \
     (?:shares|volume|supply|liquidity|trading)|cannot (?:be \
     )?(?:complete|purchase|acquire|invest|buy|fill|spen)|(?:is|are) not \
     (?:able|sufficient|available|completed|invested)|\\bshortfall\\b|(?:not|fails? \
     to|does not|do not) (?:complete|fully invest|spend)|any \
     (?:amount|money|cash|portion|part|balance)[^,;]{0,40}(?:not|left|still)|left over"
;;

let universal_re =
  re
    "\\ball (?:of the \
     )?(?:shares|purchases|reinvest\\w+|dividends|distributions)|\\bonly\\b|exclusively|\\bsolely\\b|\\balways\\b|in \
     all cases|\\bevery\\b|\\bin no event\\b|\\bnever\\b|under no circumstances|entirely"
;;

(* --- Segments ---------------------------------------------------------------------------------------- *)

type topic =
  | Reinvestment
  | Optional
  | Sale
  | Elsewhere

type segment =
  { at : T.span
  ; s : string (** lower case, replaced wording blanked *)
  ; whole : string (** the sentence it belongs to, likewise *)
  ; topic : topic
  }

(* An amendment quotes the wording it removes. Blank that wording and keep every offset. *)
let struck_re =
  re
    "(?:delet|strik|struck|remov)\\w*\\b.*?\\b(?:replac|insert|substitut)\\w*(?: \
     (?:it|them|in (?:its|their) place|in lieu thereof|the \
     following|therefor|with|by|the words?|the phrase))*"
;;

let replaced_re =
  re "\\breplac(?:e|es|ed|ing) (?:the (?:words?|phrase|term)s? )?\".*?\" (?:with|by)"
;;

let changed_from_re =
  re
    "\\b(?:changed?|changing|switch(?:ed|es|ing)?|moved?|moving) \
     .{0,60}?\\bfrom\\b.*?\\bto\\b"
;;

let blank_struck s =
  let b = Bytes.of_string s in
  List.iter
    (fun r ->
       List.iter
         (fun ((a, e), _) -> Bytes.fill b a (e - a) ' ')
         (all r (Bytes.to_string b)))
    [ struck_re; replaced_re; changed_from_re ];
  Bytes.to_string b
;;

let split_re =
  re
    ";|,? (?:while|whereas)\\b|, (?:but|although)\\b|, and (?:any \
     )?(?:optional|shares|purchases|dividends|cash|those)\\b"
;;

let topic_of s =
  let dividend = has dividend_re s in
  if has buyback_re s || has offering_re s
  then Some Elsewhere
  else if has optional_re s && not dividend
  then Some Optional
  else if has sale_re s && not (has buy_re s)
  then Some Sale
  else if dividend
  then Some Reinvestment
  else None
;;

(* Sentences of paragraphs about a plan, and up to two paragraphs after one, split into segments.
   A segment with no topic of its own takes its sentence's, then its paragraph's, then its heading's. *)
let segments (t : T.t) =
  let n = Array.length t.sentences in
  let last = Array.fold_left (fun m (s : T.sentence) -> max m s.para) 0 t.sentences in
  let about = Array.make (last + 1) false in
  Array.iter
    (fun (s : T.sentence) ->
       if has plan_re (cut t.low s.at.start s.at.stop) then about.(s.para) <- true)
    t.sentences;
  let near p = about.(p) || (p >= 1 && about.(p - 1)) || (p >= 2 && about.(p - 2)) in
  let out = ref [] in
  let heading = ref None in
  let i = ref 0 in
  while !i < n do
    let para = t.sentences.(!i).para in
    let j = ref !i in
    while !j < n && t.sentences.(!j).para = para do
      incr j
    done;
    let first = t.sentences.(!i) in
    let low (s : T.sentence) = cut t.low s.at.start s.at.stop in
    if first.heading then heading := topic_of (low first);
    if near para
    then (
      let para_topic = ref !heading in
      for k = !i to !j - 1 do
        let sent = t.sentences.(k) in
        let whole = blank_struck (low sent) in
        let sentence_topic = topic_of whole in
        let inherited =
          match sentence_topic, !para_topic with
          | Some x, _ -> Some x
          | None, x -> x
        in
        let cuts = List.map (fun ((a, _), _) -> a) (all split_re whole) in
        let bounds = (0 :: cuts) @ [ String.length whole ] in
        let rec go = function
          | a :: (b :: _ as rest) ->
            let s = cut whole a b in
            let topic =
              match topic_of s with
              | Some x -> x
              | None -> Option.value inherited ~default:Reinvestment
            in
            if String.trim s <> ""
            then
              out
              := { at = { T.start = sent.at.start + a; stop = sent.at.start + b }
                 ; s
                 ; whole
                 ; topic
                 }
                 :: !out;
            go rest
          | _ -> ()
        in
        go bounds;
        if k = !i || sentence_topic <> None
        then (
          match sentence_topic with
          | Some x when not sent.heading -> para_topic := Some x
          | _ -> ())
      done);
    i := !j
  done;
  List.rev !out
;;

(* --- Price against NAV --------------------------------------------------------------------------------- *)

let price_re =
  re
    "market (?:price|value|quotation)|closing (?:sales? )?(?:market )?price|trading \
     price|share price|sales? price|(?:shares|stock|units) (?:\\w+ \
     )?(?:are|is|were|was|be)?(?: then| currently)? \
     ?(?:trade|trades|trading|traded|quoted|selling)|price (?:of|for|per) (?:the |a |our \
     |its |each )?(?:\\w+ )?(?:share|stock|unit)"
;;

let nav_re = re "net asset value|\\bnavs?\\b"

type order =
  | Up
  | Down

(* Comparators, longest reading first. The flag says whether equality is included. *)
let comparators =
  List.map
    (fun (s, o, eq) -> re s, o, eq)
    [ ( "(?:equal to or|equals or is|is equal to or|at or) (?:greater|higher|more) \
         than|(?:greater|higher|more) than or equal to|(?:equals?|meets?) or exceeds?|at \
         or above|(?:not|no|never) (?:less|lower) than|not below|at least"
      , Up
      , true )
    ; ( "(?:equal to or|equals or is|is equal to or|at or) (?:less|lower) \
         than|(?:less|lower) than or equal to|at or below|(?:not|no|never) \
         (?:greater|higher|more) than|(?:does|do|did) not exceed|not above"
      , Down
      , true )
    ; ( "(?:greater|higher|more) than|exceed(?:s|ed|ing)?|\\babove\\b|in excess of"
      , Up
      , false )
    ; "(?:less|lower) than|\\bbelow\\b", Down, false
    ]
;;

(* These name the side of the price themselves, whichever word comes first. *)
let relative =
  List.map
    (fun (s, o, eq) -> re s, o, eq)
    [ ( "at (?:net asset value|nav) or (?:at )?a premium|at a premium or at (?:net asset \
         value|nav)"
      , Up
      , true )
    ; ( "at (?:net asset value|nav) or (?:at )?a discount|at a discount or at (?:net \
         asset value|nav)"
      , Down
      , true )
    ; ( "at a (?:\\w+ )?premium|market premium|premium to (?:net asset value|nav|its \
         net|their net)|\\bpremium\\b"
      , Up
      , false )
    ; ( "at a (?:\\w+ )?discount|market discount|discount (?:to|from) (?:the |its |their \
         )?(?:then[- ]current |per share )?(?:net asset value|nav)"
      , Down
      , false )
    ]
;;

let equality_re =
  re
    "(?:is |are |was )?(?:equal to|equals|the same as) (?:the |its |such )?(?:then[- \
     ]current |current )?(?:net asset value|nav|market)|trad\\w+ at (?:net asset \
     value|nav)\\b"
;;

let line_re =
  re
    "(\\d{2,3}(?:\\.\\d+)?) ?(?:%|percent)\\)? of (?:the |its |such |our |that \
     )?(?:\\w+'s )?(?:then[- ]current |current |most recent(?:ly \\w+)? |per share \
     |estimated |applicable )*(?:net asset value|nav)"
;;

let price_line_re =
  re
    "(\\d{2,3}(?:\\.\\d+)?) ?(?:%|percent)\\)? of (?:the |its |such |that )?(?:then[- \
     ]current |current |average |closing )*(?:market|closing|trading) (?:price|value)"
;;

type test =
  { below : bool
  ; at_ : bool
  ; above : bool
  ; line : string option (** percentage of NAV *)
  ; odd_line : bool (** a percentage of the price instead *)
  ; ends : int (** end of the comparison in the slice *)
  }

let first_match l s =
  List.filter_map
    (fun (r, o, eq) -> Option.map (fun ((a, b), _) -> a, b, o, eq) (find r s))
    l
  |> List.sort (fun (a, b, _, _) (a', b', _, _) -> compare (a, -b) (a', -b'))
  |> function
  | [] -> None
  | x :: _ -> Some x
;;

let sides o eq =
  match o with
  | Up -> false, eq, true
  | Down -> true, eq, false
;;

(* The comparison stated at the start of a condition, if it is one of price against NAV. *)
let nav_test s =
  let pos r = Option.map (fun ((a, b), _) -> a, b) (find r s) in
  let make (below, at_, above) ends =
    let near = cut s 0 (min (String.length s) (ends + 60)) in
    let line = Option.bind (find line_re near) (fun (_, g) -> group g 1) in
    { below; at_; above; line; odd_line = has price_line_re near; ends }
  in
  let relative_first = first_match relative s in
  let compared =
    match first_match comparators s, pos price_re, pos nav_re with
    | Some (a, b, o, eq), Some (p, pe), Some (n, ne) ->
      let first = min p n
      and second_end = if p < n then ne else pe in
      (* Subject before the comparator, object after it and close to it. *)
      if first < a && max p n >= a && max p n - b <= 110
      then (
        let o =
          if p < n
          then o
          else (
            match o with
            | Up -> Down
            | Down -> Up)
        in
        Some (a, make (sides o eq) (max b second_end)))
      else None
    | _ -> None
  in
  let equal =
    match find equality_re s with
    | Some ((a, b), _) when pos nav_re <> None && pos price_re <> None ->
      Some (a, make (false, true, false) b)
    | _ -> None
  in
  let rel =
    match relative_first with
    | Some (a, b, o, eq)
      when has nav_re s || has (re "market (?:premium|discount)|trad\\w+ at a") s ->
      Some (a, make (sides o eq) b)
    | _ -> None
  in
  (* "at a premium" next to a comparison is the same fact; the earliest wins. *)
  match compared, rel, equal with
  | Some (_, t), _, _ -> Some t
  | None, Some (_, t), _ -> Some t
  | None, None, Some (_, t) -> Some t
  | None, None, None -> None
;;

let condition_re =
  re
    "\\b(?:if|when|whenever|where|so long as|as long as|provided that|during (?:any |a \
     )?(?:period|time)s? \\w*|at (?:any |a )?times? (?:when|that)|on any \\w+ (?:date \
     )?(?:when|that|on which)|to the extent(?: that)?|in the event(?: that)?|in the case \
     of|in case of|unless|while|otherwise|in (?:all|any) other \
     (?:cases?|circumstances)|should|for any \\w+ (?:date )?on which)\\b"
;;

let otherwise_re = re "^(?:otherwise|in (?:all|any) other)"
let unless_re = re "^unless"

type rule =
  { below_ : bool
  ; at__ : bool
  ; above_ : bool
  ; src : source option (** [None]: the text leaves it open *)
  ; seg : segment
  ; pct : string option
  ; odd : bool
  }

let complement t = { t with below = not t.below; at_ = not t.at_; above = not t.above }

(* The conditional rules of one sentence. [prior] is the last test read, for "Otherwise". *)
let nav_rules prior (seg : segment) =
  let s = seg.s in
  let starts = List.map (fun ((a, _), _) -> a) (all condition_re s) in
  match starts with
  | [] -> []
  | first :: _ ->
    let ends = List.tl starts @ [ String.length s ] in
    let lead = distinct (sources (cut s 0 first)) in
    let postposed = lead <> [] in
    let before = ref lead in
    List.concat_map
      (fun (a, b) ->
         let piece = cut s a b in
         let test =
           if has otherwise_re piece
           then Option.map (fun t -> complement { t with ends = 0 }) !prior
           else
             Option.map
               (fun t ->
                  prior := Some t;
                  if has unless_re piece then complement t else t)
               (nav_test piece)
         in
         match test with
         | None ->
           if postposed && distinct (sources piece) <> []
           then before := distinct (sources piece);
           []
         | Some t ->
           let after =
             distinct
               (sources
                  (cut piece (min t.ends (String.length piece)) (String.length piece)))
           in
           let used =
             if postposed && not (has otherwise_re piece) then !before else after
           in
           if postposed then before := after;
           (match used with
            | [] -> []
            | l ->
              [ { below_ = t.below
                ; at__ = t.at_
                ; above_ = t.above
                ; src =
                    (match l with
                     | [ x ] -> Some x
                     | _ -> None)
                ; seg
                ; pct = t.line
                ; odd = t.odd_line
                }
              ]))
      (List.combine starts ends)
;;

(* --- Statements about the source ------------------------------------------------------------------------- *)

type statement =
  | Rule of rule
  | Assert of source
  | Current of source
  | May of source
  | Choice of bool (** whether the text says that someone chooses *)
  | Change_right
  | Override of source * test option
  | Denied of source
  | Unread of source list
  | Mention of source list

type evidence =
  { st : statement
  ; seg_ : segment
  }

let is_fallback seg =
  has fallback_re seg.s
  || (has (re "^[^,]{0,120}\\bif\\b") seg.whole && has fallback_re seg.whole)
;;

let read_statements segs =
  let prior = ref None in
  let seen_rule = ref false in
  List.concat_map
    (fun seg ->
       if seg.topic <> Reinvestment
       then []
       else (
         let named = sources seg.s in
         let kinds = distinct named in
         let keep st = [ { st; seg_ = seg } ] in
         let change = if has change_right_re seg.s then keep Change_right else [] in
         let gone = List.map (fun x -> { st = Denied x; seg_ = seg }) (denied seg.s) in
         let nav =
           if
             (is_fallback seg && !seen_rule)
             || (has fallback_re seg.s
                 && has (re "un-?invested|unable|before|remain") seg.s)
           then []
           else nav_rules prior seg
         in
         let overriding = has override_re seg.s && kinds <> [] in
         let body =
           if kinds = []
           then []
           else if has past_re seg.s
           then []
           else if
             overriding
             && (!seen_rule
                 || has
                      (re "\\beven (?:if|when|though|where)|notwithstanding|regardless")
                      seg.s)
           then
             List.map (fun x -> { st = Override (x, nav_test seg.s); seg_ = seg }) kinds
           else if nav <> []
           then (
             seen_rule := true;
             List.map (fun r -> { st = Rule r; seg_ = seg }) nav)
           else if has fallback_re seg.s
           then []
           else if has price_subject seg.s
           then keep (Mention kinds)
           else if
             has fee_re seg.s && (has fee_subject seg.s || not (has operative_re seg.s))
           then keep (Mention kinds)
           else (
             match kinds with
             | [ x ] ->
               let conditional =
                 match find condition_re seg.s with
                 | Some ((a, _), _) ->
                   (* A condition other than NAV that the source depends on. *)
                   has hypothetical_re seg.s
                   || (List.exists (fun (_, p, _) -> p > a) named
                       && a < 3
                       && not
                            (has
                               (re
                                  "^\\W*(?:when|whenever|if) (?:a|the|your|any) (?:cash \
                                   )?(?:dividend|distribution)")
                               seg.s))
                 | None -> false
               in
               if conditional
               then keep (Mention [ x ])
               else if has current_re seg.s
               then keep (Current x)
               else if has may_re seg.s
               then keep (May x)
               else if has operative_re seg.s
               then keep (Assert x)
               else keep (Unread [ x ])
             | _ ->
               if has hypothetical_re seg.s && not (has may_re seg.s)
               then keep (Mention kinds)
               else if has choice_re seg.s || has may_re seg.s
               then keep (Choice (has chooser_re seg.s))
               else keep (Unread kinds))
         in
         change @ gone @ body))
    segs
;;

(* --- Deciding the source ----------------------------------------------------------------------------------- *)

let field name value why evidence = { name; value; why; evidence }

type side =
  | Is of source
  | Open
  | Clash
  | Unsaid

let side_name = function
  | Is x -> source_name x
  | Open | Unsaid | Clash -> "open"
;;

let decide_source stmts =
  let pick f =
    List.filter_map (fun e -> Option.map (fun x -> x, e.seg_.at) (f e.st)) stmts
  in
  let rules =
    pick (function
      | Rule r -> Some r
      | _ -> None)
  in
  let asserts =
    pick (function
      | Assert x -> Some x
      | _ -> None)
  in
  let currents =
    pick (function
      | Current x -> Some x
      | _ -> None)
  in
  let mays =
    pick (function
      | May x -> Some x
      | _ -> None)
  in
  let choices =
    pick (function
      | Choice by -> Some by
      | _ -> None)
  in
  let rights =
    pick (function
      | Change_right -> Some ()
      | _ -> None)
  in
  let overrides =
    pick (function
      | Override (x, t) -> Some (x, t)
      | _ -> None)
  in
  let denials =
    pick (function
      | Denied x -> Some x
      | _ -> None)
  in
  let unread =
    pick (function
      | Unread l -> Some l
      | _ -> None)
  in
  let mentions =
    pick (function
      | Mention l -> Some l
      | _ -> None)
  in
  let spans l = List.map snd l in
  let kinds l = List.sort_uniq compare (List.map fst l) in
  let one name value why ev = [ field name value why ev ] in
  let guard value src why ev =
    (* An unread sentence that names the other source stops a plain answer. *)
    match List.filter (fun (l, _) -> List.mem (other src) l) unread with
    | [] -> one "source" value why ev
    | bad ->
      one
        "source"
        "abstain_unclear"
        "a sentence naming the other source was not understood"
        (ev @ spans bad)
  in
  if rules <> []
  then (
    let side get =
      let l = List.filter (fun (r, _) -> get r) rules in
      match List.sort_uniq compare (List.map (fun (r, _) -> r.src) l) with
      | [] -> Unsaid
      | [ Some x ] -> Is x
      | [ None ] -> Open
      | _ -> Clash
    in
    let below = side (fun r -> r.below_)
    and at_ = side (fun r -> r.at__)
    and above = side (fun r -> r.above_) in
    let fill s =
      (* A general rule with one exception covers the sides the exception leaves out. *)
      match s, kinds asserts with
      | Unsaid, [ x ] -> Is x
      | _ -> s
    in
    let below, at_, above = fill below, fill at_, fill above in
    let overridden get s =
      match s with
      | Is x
        when List.exists
               (fun ((y, t), _) ->
                  y <> x
                  &&
                  match t with
                  | None -> true
                  | Some t -> get t)
               overrides -> Open
      | _ -> s
    in
    let below = overridden (fun t -> t.below) below
    and at_ = overridden (fun t -> t.at_ || t.below) at_
    and above = overridden (fun t -> t.above) above in
    let ev = spans rules @ spans overrides in
    let odd = List.exists (fun (r, _) -> r.odd) rules in
    let lines =
      List.sort_uniq
        compare
        (List.map (fun (r, _) -> Option.value r.pct ~default:"100") rules)
    in
    let universal =
      List.filter
        (fun (x, at) ->
           ignore at;
           List.exists (fun s -> s = Is (other x)) [ below; above ])
        (pick (fun st ->
           match st with
           | Assert x -> Some x
           | _ -> None))
    in
    let universal =
      List.filter
        (fun (_, at) ->
           List.exists (fun e -> e.seg_.at = at && has universal_re e.seg_.s) stmts)
        universal
    in
    if below = Clash || above = Clash || at_ = Clash
    then one "source" "abstain_conflict" "two rules give one side different sources" ev
    else if universal <> []
    then
      one
        "source"
        "abstain_conflict"
        "a blanket statement contradicts the switching rule"
        (ev @ spans universal)
    else if odd || List.length lines > 1
    then one "source" "abstain_unclear" "the switching line could not be read" ev
    else if List.exists fst choices
    then
      one
        "source"
        "abstain_choice"
        "a free choice of source stands beside the switching rule"
        (ev @ spans choices)
    else (
      match below, above with
      | Is x, Is y when x = y ->
        one "source" (source_name x) "both sides of the rule name one source" ev
      | (Is _ | Open | Unsaid), (Is _ | Open | Unsaid)
        when match below, above with
             | Is _, _ | _, Is _ -> true
             | _ -> false ->
        let where get =
          List.filter_map (fun (r, at) -> if get r then Some at else None) rules
        in
        let or_all l = if l = [] then ev else l in
        [ field "source" "switch" "the source depends on price against NAV" ev
        ; field "below_nav" (side_name below) "" (or_all (where (fun r -> r.below_)))
        ; field "at_nav" (side_name at_) "" (or_all (where (fun r -> r.at__)))
        ; field "above_nav" (side_name above) "" (or_all (where (fun r -> r.above_)))
        ]
        @
          (match lines with
          | [ "100" ] -> []
          | [ x ] -> [ field "switch_line_pct" x "percentage of NAV" ev ]
          | _ -> [])
      | _ -> one "source" "abstain_unclear" "neither side of the rule is settled" ev))
  else (
    let stated = asserts @ currents in
    let free = choices <> [] in
    match kinds currents, kinds asserts, kinds mays with
    | [ x ], a, m when free || rights <> [] || List.exists (fun y -> y <> x) m ->
      if List.exists (fun y -> y <> x) a
      then
        one
          "source"
          "abstain_conflict"
          "the source in use now and a plain statement disagree"
          (spans currents @ spans asserts)
      else
        guard
          (source_name x ^ "_for_now")
          x
          "a choice, and the one in use now"
          (spans currents @ spans choices @ spans rights @ spans mays)
    | _ when free ->
      one
        "source"
        "abstain_choice"
        "the choice is left open"
        (spans choices @ spans stated)
    | _, [ x ], m when rights <> [] || List.exists (fun y -> y <> x) m ->
      guard
        (source_name x ^ "_for_now")
        x
        "one source stated, with a right to use the other"
        (spans asserts @ spans rights @ spans mays @ spans overrides)
    | _ ->
      (match kinds stated with
       | [ x ] ->
         if List.exists (fun (y, _) -> y = x) denials
         then
           one
             "source"
             "abstain_conflict"
             "one sentence states the source and another denies it"
             (spans stated @ spans denials)
         else if overrides <> [] && List.exists (fun ((y, _), _) -> y <> x) overrides
         then
           guard
             (source_name x ^ "_for_now")
             x
             "one source stated, with a right to use the other"
             (spans stated @ spans overrides)
         else guard (source_name x) x "stated without condition" (spans stated)
       | [ _; _ ] ->
         one "source" "abstain_conflict" "two plain statements disagree" (spans stated)
       | _ ->
         let loose =
           spans mays
           @ spans rights
           @ spans unread
           @ spans mentions
           @ spans denials
           @ spans overrides
         in
         if loose = []
         then
           one
             "source"
             "abstain_silent"
             "no sentence names a source for reinvested dividends"
             []
         else (
           match kinds mays with
           | [ _; _ ] -> one "source" "abstain_choice" "both sources are allowed" loose
           | _ ->
             one "source" "abstain_unclear" "sources are named but never settled" loose)))
;;

(* --- Dates ---------------------------------------------------------------------------------------------------- *)

let months =
  [ "january"
  ; "february"
  ; "march"
  ; "april"
  ; "may"
  ; "june"
  ; "july"
  ; "august"
  ; "september"
  ; "october"
  ; "november"
  ; "december"
  ]
;;

let date_src =
  "(?:(january|february|march|april|may|june|july|august|september|october|november|december) \
   (\\d{1,2})(?:st|nd|rd|th)?,? \
   (\\d{4})|(\\d{1,2})/(\\d{1,2})/(\\d{4})|(\\d{4})-(\\d{2})-(\\d{2}))"
;;

let read_date g k =
  let i j = Option.map int_of_string (group g (k + j)) in
  let of_name n =
    let rec go i = function
      | [] -> None
      | m :: r -> if m = n then Some i else go (i + 1) r
    in
    go 1 months
  in
  let ymd =
    match group g k, i 1, i 2, i 3, i 4, i 5, i 6, i 7, i 8 with
    | Some m, Some d, Some y, _, _, _, _, _, _ ->
      Option.map (fun m -> y, m, d) (of_name m)
    | _, _, _, Some m, Some d, Some y, _, _, _ -> Some (y, m, d)
    | _, _, _, _, _, _, Some y, Some m, Some d -> Some (y, m, d)
    | _ -> None
  in
  Option.bind ymd (fun (y, m, d) -> Plan_date.make y m d)
;;

let effective_res =
  List.map
    re
    [ "\\beffective\\b[^;]{0,110}?" ^ date_src
    ; "(?:takes?|took|taking|go(?:es)? into|went into|has|had|have) effect[^;]{0,60}?"
      ^ date_src
    ; "\\bin (?:effect|force) (?:as of|since|from|on|beginning)[^;]{0,20}?" ^ date_src
    ; "(?:beginning|commencing|starting|begins?|starts?) (?:on|with|from)?[^;]{0,110}?"
      ^ date_src
    ; date_src ^ "[ ,]*\\(?(?:the |this )?\"?(?:amendment |restatement )?effective date"
    ; "(?:apply|applies|applicable) (?:only )?to [^;]{0,90}?" ^ date_src
    ; "(?:from and after|on and after|as of) " ^ date_src
    ; "(?:dividends?|distributions?)[^;]{0,60}(?:on or after|after|from) " ^ date_src
    ]
;;

let not_effective_re =
  re
    "registration statement|\\boriginally\\b|\\binitially\\b|first adopted|was \
     adopted|(?:was|were) established|repurchase|offering|expires?\\b|for tax|fiscal \
     (?:year|quarter)|\\bprice[ds]?\\b|outstanding (?:shares|as of)|net asset value \
     (?:was|of)|dated|\\bfiled\\b|appointed|successor|transfer agent|internal \
     revenue|tax act"
;;

let event_re =
  re
    "effective (?:upon|following|subject to|only (?:if|when|upon)|when|on the \
     (?:closing|completion|date (?:of|on which))|as of the \
     (?:closing|completion))|(?:upon|subject to) \
     (?:shareholder|stockholder|board|regulatory|the \
     (?:closing|completion|approval|receipt))[^;]{0,60}effect"
;;

let mechanics_re = re "\\bplan\\b|reinvest|amend|dividend|distribution|terms"

let effective (t : T.t) segs =
  let found =
    List.concat_map
      (fun (seg : segment) ->
         let s = seg.s in
         if
           has not_effective_re s
           || has past_re (Re.replace_string (re date_src) ~by:"" s)
           || (seg.topic = Elsewhere || seg.topic = Optional)
           || not (has mechanics_re seg.whole)
         then []
         else
           List.concat_map
             (fun r ->
                List.filter_map
                  (fun ((a, b), g) ->
                     match read_date g 1 with
                     | None -> None
                     | Some d ->
                       let phrase = cut s a b in
                       let strict =
                         has (re "\\bafter\\b") phrase
                         && not
                              (has
                                 (re "on or after|on and after|from and after|and after")
                                 phrase)
                       in
                       let d = if strict then Plan_date.add d 1 else d in
                       let around = cut s a (min (String.length s) b) in
                       let basis =
                         if has (re "record date|holders of record|of record") around
                         then Some "record"
                         else if has (re "\\bdeclared\\b|declaration") around
                         then Some "declared"
                         else if has (re "payable|\\bpaid\\b|payment|pay date") around
                         then Some "payment"
                         else None
                       in
                       Some (d, basis, seg.at))
                  (all r s))
             effective_res)
      segs
  in
  ignore t;
  let dates = List.sort_uniq compare (List.map (fun (d, _, _) -> d) found) in
  let at = List.sort_uniq compare (List.map (fun (_, _, a) -> a) found) in
  match dates with
  | [ d ] ->
    let basis =
      match List.sort_uniq compare (List.filter_map (fun (_, b, _) -> b) found) with
      | [] -> []
      | [ b ] -> [ field "applies_to" b "the start is tied to this date" at ]
      | _ -> [ field "applies_to" "unclear" "the start is tied to two dates" at ]
    in
    field "effective_date" (Plan_date.to_string d) "stated start of these terms" at
    :: basis
  | _ :: _ -> [ field "effective_date" "unclear" "more than one start date" at ]
  | [] ->
    (match
       List.filter
         (fun (seg : segment) -> has event_re seg.s && not (has not_effective_re seg.s))
         segs
     with
     | [] -> []
     | l ->
       [ field
           "effective_date"
           "unclear"
           "the start depends on an event"
           (List.map (fun (s : segment) -> s.at) l)
       ])
;;

(* --- Other terms -------------------------------------------------------------------------------------------------- *)

let number_words =
  [ "one", 1
  ; "two", 2
  ; "three", 3
  ; "four", 4
  ; "five", 5
  ; "six", 6
  ; "seven", 7
  ; "eight", 8
  ; "nine", 9
  ; "ten", 10
  ; "twelve", 12
  ; "fourteen", 14
  ; "fifteen", 15
  ; "twenty", 20
  ; "twenty-one", 21
  ; "thirty", 30
  ; "forty-five", 45
  ; "sixty", 60
  ; "ninety", 90
  ]
;;

let num =
  "(\\d+|twenty-one|forty-five|one|two|three|four|five|six|seven|eight|nine|ten|twelve|fourteen|fifteen|twenty|thirty|sixty|ninety)(?: \
   ?\\(\\d+\\))?"
;;

let to_int s =
  match int_of_string_opt s with
  | Some n -> Some n
  | None -> List.assoc_opt s number_words
;;

(* One value, or [unclear] when statements disagree. *)
let settle name found =
  match List.sort_uniq compare (List.map fst found) with
  | [] -> []
  | [ v ] -> [ field name v "stated" (List.map snd found) ]
  | _ -> [ field name "unclear" "statements disagree" (List.map snd found) ]
;;

let pct = "(\\d{1,3}(?:\\.\\d+)?) ?(?:%|percent)\\)?"

let trim_pct s =
  match float_of_string_opt s with
  | Some f -> Printf.sprintf "%g" f
  | None -> s
;;

let discount_range_re =
  re
    ("discount[^;]{0,60}(?:from|between|of|range\\w*) (?:from )?(\\d{1,2}(?:\\.\\d+)?) \
      ?(?:%|percent)?\\)? (?:to|and|-) "
     ^ pct
     ^ "|(\\d{1,2}(?:\\.\\d+)?) ?(?:%|percent)?(?: to | ?- ?| and )"
     ^ pct
     ^ " (?:\\w+ )?discount")
;;

let discount_up_re =
  re
    ("discount[^;]{0,40}up to (?:[a-z]+ \\()?"
     ^ pct
     ^ "|up to (?:a |an )?(?:[a-z]+ \\()?"
     ^ pct
     ^ " (?:\\w+ )?discount")
;;

let discount_fixed_re =
  re
    ("discount (?:of|equal to|rate of|will be|is) (?:[a-z]+ (?:percent )?\\()?"
     ^ pct
     ^ "|"
     ^ pct
     ^ " (?:\\w+ )?discount")
;;

let of_price_re =
  re
    (pct
     ^ " of (?:the |such |that \
        )?(?:(?:then|then-current|current|average|applicable|closing|fair|daily|volume-weighted|per \
        share|prevailing) )*(?:market (?:price|value)|price|closing price|average)")
;;

let no_discount_re =
  re
    "\\bno (?:\\w+ )?discount|without (?:any |a )?discount|not (?:be )?(?:\\w+ \
     ){0,3}(?:at|receive|offer\\w*|entitled to) (?:a |any )?discount|discount (?:is|will \
     be) not|does not (?:currently )?offer (?:a |any )?discount"
;;

let nav_discount_re =
  re
    "market discount|(?:trad\\w+|sell\\w*) at a discount|discount (?:to|from) (?:the \
     |its |their )?(?:\\w+ )?(?:net asset|nav)"
;;

let discount segs =
  let found = ref []
  and zeros = ref [] in
  List.iter
    (fun (seg : segment) ->
       let s = seg.s in
       if seg.topic = Reinvestment && not (has past_re s)
       then (
         let add v = found := (v, seg.at) :: !found in
         let g2 g a b =
           match group g a, group g b with
           | Some x, Some y -> Some (trim_pct x ^ "-" ^ trim_pct y)
           | _ -> None
         in
         let first g l = List.find_map (group g) l in
         match find discount_range_re s with
         | Some (_, g) ->
           (match g2 g 1 2, g2 g 3 4 with
            | Some v, _ | None, Some v -> add v
            | None, None -> ())
         | None ->
           (match find discount_up_re s with
            | Some (_, g) ->
              Option.iter (fun x -> add ("0-" ^ trim_pct x)) (first g [ 1; 2 ])
            | None ->
              (match find of_price_re s with
               | Some (_, g)
                 when not
                        (has price_line_re s
                         && nav_test s <> None
                         && not (has (re "greater of|higher of") s)) ->
                 (match Option.bind (group g 1) float_of_string_opt with
                  | Some x when x >= 80. && x < 100. ->
                    let d = Printf.sprintf "%g" (100. -. x) in
                    add
                      (if
                         has
                           (re "greater of|higher of|not less than|no less than|at least")
                           s
                       then "0-" ^ d
                       else d)
                  | _ -> ())
               | _ ->
                 if has no_discount_re s
                 then zeros := ("0", seg.at) :: !zeros
                 else if not (has nav_discount_re s)
                 then (
                   match find discount_fixed_re s with
                   | Some (_, g) ->
                     Option.iter (fun x -> add (trim_pct x)) (first g [ 1; 2 ])
                   | None -> ())))))
    segs;
  settle "discount_pct" (if !found <> [] then List.rev !found else List.rev !zeros)
;;

let pay_date =
  "(?:dividend |distribution |the |such |each |applicable |related |cash |relevant \
   )*(?:payment date|payable date|pay date|date of payment|payment of|dividend is \
   paid|dividend payment|distribution payment|dividend|distribution)"
;;

let days = "(calendar |business |trading )?days?"

let before_re =
  re (num ^ " " ^ days ^ " (?:before|prior to|preceding|in advance of) " ^ pay_date)
;;

let within_re =
  re
    ("(?:within|no later than|not later than|up to|not more than|no more than|for|during \
      the|until|or|over|exceed) (?:a period of )?(?:the )?(?:first )?"
     ^ num
     ^ "[- ]"
     ^ days
     ^ "(?: period)? (?:after|following|of|from|beginning on) "
     ^ pay_date)
;;

let within_start_re =
  re
    ("(?:within|during the|over (?:a |the )?) ?(?:period of )?(?:first )?"
     ^ num
     ^ "[- ]"
     ^ days
     ^ "(?: period)? (?:after|following|of|from|beginning on) "
     ^ pay_date)
;;

let start_re =
  re
    ("(?:beginning|commenc\\w+|starting|begin|start)(?: \\w+){0,3}? (?:on|with|as \
      of|from) "
     ^ pay_date
     ^ "|(?:purchas\\w+|buy|bought|acquir\\w+|invest\\w*|made)[^;]{0,60}\\bon (?:or \
        (?:\\w+ ){0,5}after )?(?:the |each |such )(?:dividend |distribution )?(?:payment \
        date|payable date|pay date)")
;;

let on_only_re =
  re
    "(?:on|only on) (?:the |each |such )(?:dividend |distribution )?(?:payment \
     date|payable date|pay date)"
;;

let window segs =
  let starts = ref []
  and ends = ref [] in
  let at = ref [] in
  let seen_on = ref [] in
  List.iter
    (fun (seg : segment) ->
       let s = seg.s in
       if
         seg.topic = Reinvestment
         && (not (has past_re s))
         && has (re "purchas|\\bbuy|bought|invest|acquir") s
         && not (has (re "notice|enroll|withdraw|elect|record date|notif") s)
       then (
         let hit = ref false in
         let days_of g i =
           match Option.bind (group g i) to_int with
           | None -> None
           | Some n ->
             let b =
               match group g (i + 1) with
               | Some ("business " | "trading ") -> true
               | _ -> false
             in
             Some (n, b)
         in
         List.iter
           (fun (_, g) ->
              Option.iter
                (fun (n, b) ->
                   starts := (-n, b) :: !starts;
                   hit := true)
                (days_of g 1))
           (all before_re s);
         List.iter
           (fun (_, g) ->
              Option.iter
                (fun (n, b) ->
                   ends := (n, b) :: !ends;
                   hit := true)
                (days_of g 1))
           (all within_re s);
         if has within_start_re s || has start_re s
         then (
           starts := (0, false) :: !starts;
           if !ends <> [] then hit := true);
         if has on_only_re s && has market_re s then seen_on := seg.at :: !seen_on;
         if !hit then at := seg.at :: !at))
    segs;
  let uniq l = List.sort_uniq compare l in
  (* An explicit day before the payment date beats a start on it. *)
  let s =
    match List.filter (fun (n, _) -> n < 0) (uniq !starts) with
    | [] -> uniq !starts
    | l -> l
  in
  match s, uniq !ends with
  | [], [] | [ (0, _) ], [] -> if !seen_on <> [] && !starts <> [] then [] else []
  | s, e when List.length s > 1 || List.length e > 1 ->
    [ field "window_days" "unclear" "more than one window" (List.rev !at) ]
  | s, e ->
    let txt = function
      | [] -> "?"
      | (n, b) :: _ -> string_of_int n ^ if b && n <> 0 then "b" else ""
    in
    [ field
        "window_days"
        (txt s ^ ".." ^ txt e)
        "days from the payment date"
        (List.rev !at)
    ]
;;

let discretion_re =
  re
    "(?:\\bagents?\\b|administrator|broker|dealer|\\bbank\\b|trustee)[^;]{0,200}(?:sole \
     |full |absolute |complete |own )*(?:discretion|sole judgment)|(?:discretion|sole \
     judgment) of (?:the |an |its )?(?:\\w+ \
     )?(?:\\bagents?\\b|administrator|broker|dealer|bank|trustee)"
;;

let discretion_about =
  re "\\btim(?:e|es|ing)\\b|\\bwhen\\b|\\bprices?\\b|manner|purchas|\\bbuy|market"
;;

let no_discretion_re =
  re
    "\\bno (?:\\w+ )?discretion|without (?:any |the exercise of )?(?:\\w+ \
     )?discretion|not (?:have|exercise|be given) (?:any )?(?:\\w+ \
     )?discretion|(?:has|have) no (?:authority|power|right) to \
     (?:decide|choose|determine|select)[^;]{0,60}(?:tim|price|when)"
;;

let decides_re =
  re
    "(?:\\bagents?\\b|administrator|broker|dealer|\\bbank\\b|trustee)[^;]{0,60}(?:will \
     |may |shall |alone \
     )*(?:determines?|decides?|selects?|chooses?)[^;]{0,60}(?:\\btim(?:e|es|ing)\\b|\\bwhen\\b|\\bprices?\\b)"
;;

let agent_discretion segs =
  let l =
    List.filter_map
      (fun (seg : segment) ->
         let s = seg.s in
         if seg.topic = Reinvestment && not (has past_re s)
         then
           if has no_discretion_re s && has discretion_about s
           then Some ("no", seg.at)
           else if
             (has discretion_re s
              && has discretion_about s
              && not (has (re "amend|terminat") s))
             || has decides_re s
           then Some ("yes", seg.at)
           else None
         else None)
      segs
  in
  settle "agent_discretion" l
;;

let automatic_re =
  re
    "automatically (?:be |become |been )?(?:\\w+ )?(?:enroll|reinvest|participa|a \
     participant|includ|deemed)|(?:enroll\\w*|participa\\w*) (?:is |are |will be \
     )?automatic|\\bunless (?:a |the |you |such |that |any |they \
     )?[^;]{0,80}(?:elect|opt|notif|request|instruct|direct|advis)[^;]{0,80}(?:cash|\\bout\\b|not \
     to|otherwise|contrary)|\\bopts? out\\b|opt-?out|deemed to have (?:elected|enrolled)"
;;

let opt_in_re =
  re
    "(?:must|may|can|need to|have to|has to) (?:\\w+ )?(?:enroll|join|elect to \
     (?:participate|enroll|have|reinvest))|to \
     (?:enroll|participate|join)\\b[^;]{0,60}(?:complet|submit|return|sign|must|deliver)|complet\\w+ \
     (?:and (?:sign|return)\\w+ )?(?:an? |the \
     )?(?:enrol?lment|authorization)|(?:participation|enrollment) (?:in the plan )?is \
     (?:entirely |completely |strictly )?(?:voluntary|optional)|who \
     (?:elect|choose|wish|enroll|have enrolled|have elected)\\w* to \
     (?:participate|enroll|join|reinvest)|not (?:be )?automatic|only \
     (?:holders|shareholders|stockholders) who (?:enroll|elect|sign)"
;;

let enrollment segs =
  let get r v =
    List.filter_map
      (fun (seg : segment) ->
         if seg.topic = Reinvestment && has r seg.s && not (has past_re seg.s)
         then Some (v, seg.at)
         else None)
      segs
  in
  let auto = get automatic_re "automatic" in
  let auto =
    List.filter
      (fun (_, at) ->
         not
           (List.exists
              (fun (s : segment) -> s.at = at && has (re "not (?:be )?automatic") s.s)
              segs))
      auto
  in
  match auto with
  | [] -> settle "enrollment" (get opt_in_re "opt_in")
  | l -> settle "enrollment" l
;;

let participation_re =
  re
    ("(?:approximately |about |roughly )?"
     ^ pct
     ^ " of (?:the |our |its |all |total )*(?:\\w+'s )?(?:(?:issued and )?outstanding \
        |common |registered |record |beneficial |total |eligible \
        )*(shares|stock|holders|shareholders|stockholders|unitholders|units|accounts)[^;]{0,120}(?:participat|enrol|in \
        the plan)")
;;

let participation_rev_re =
  re
    ("(?:participants?|participating|enrolled|enrollment|participation)[^;]{0,120}?"
     ^ pct
     ^ " of (?:the |our |its |all |total )*(?:\\w+'s )?(?:(?:issued and )?outstanding \
        |common |registered |record |beneficial |total |eligible \
        )*(shares|stock|holders|shareholders|stockholders|unitholders|units|accounts)")
;;

let participation segs =
  settle
    "participation_pct"
    (List.filter_map
       (fun (seg : segment) ->
          if has past_re seg.s || seg.topic = Elsewhere
          then None
          else (
            let m =
              match find participation_re seg.s with
              | Some x -> Some x
              | None -> find participation_rev_re seg.s
            in
            match m with
            | None -> None
            | Some (_, g) ->
              (match group g 1, group g 2 with
               | Some p, Some b ->
                 let base =
                   match b with
                   | "shares" | "stock" | "units" -> "shares"
                   | _ -> "holders"
                 in
                 Some (trim_pct p ^ " " ^ base, seg.at)
               | _ -> None)))
       segs)
;;

let notice_res =
  [ re
      ("(?:at least |not less than |no less than |upon |on |with )?"
       ^ num
       ^ "[- ](?:calendar |business )?days?'? (?:prior |advance |written |of )*(?:\\w+ \
          )?notice")
  ; re
      ("notice[^;]{0,120}?(?:at least |not less than |no less than )?"
       ^ num
       ^ " (?:calendar |business )?days (?:before|prior|in advance)")
  ]
;;

let plan_change_re =
  re
    "\\b(?:amend|terminat|modif|suspend|discontinu|chang)\\w*[^;]{0,80}\\b(?:the |this \
     )?plan\\b|\\bplan\\b[^;]{0,80}\\b(?:amend|terminat|modif|suspend|discontinu|chang)"
;;

let by_participant_re =
  re
    "(?:participants?|you|shareholders?|stockholders?|holders?)(?: \\w+){0,2} \
     (?:may|can|must|wish\\w*) (?:\\w+ )?(?:terminat|withdraw|discontinu)|your \
     participation|(?:his|her|their|its|such) (?:participation|account)|withdraw"
;;

let notice segs =
  settle
    "notice_days"
    (List.filter_map
       (fun (seg : segment) ->
          let s = seg.s in
          if
            has plan_change_re seg.whole
            && (not (has by_participant_re s))
            && not (has past_re s)
          then
            List.find_map
              (fun r ->
                 Option.bind (find r s) (fun (_, g) -> Option.bind (group g 1) to_int))
              notice_res
            |> Option.map (fun n -> string_of_int n, seg.at)
          else None)
       segs)
;;

let other_terms_re =
  re
    "other \
     (?:terms|provisions|sections|features|aspects)[^;]{0,80}(?:unchanged|remain|continue|not \
     (?:changed|affected))|except as (?:\\w+ )?(?:amended|modified|changed|set \
     forth|provided|described)[^;]{0,120}(?:full force|unchanged|remain|in \
     effect)|remains? (?:unchanged|(?:in )?(?:full )?(?:force|effect))|no other \
     (?:change|term|provision)s?"
;;

let other_terms segs =
  settle
    "other_terms"
    (List.filter_map
       (fun (seg : segment) ->
          if has other_terms_re seg.s && has (re "plan|terms|provisions|change") seg.whole
          then Some ("unchanged", seg.at)
          else None)
       segs)
;;

let remainder segs =
  settle
    "remainder"
    (List.filter_map
       (fun (seg : segment) ->
          let s = seg.s in
          if seg.topic <> Reinvestment || (not (has fallback_re s)) || has past_re s
          then None
          else (
            let used = distinct (sources s) in
            if List.mem Issue used
            then Some ("issue", seg.at)
            else if
              has
                (re
                   "(?:paid|pay|distribut\\w+|return\\w*|remit\\w*|refund\\w*|sent)[^;]{0,60}(?:cash|participant|check)|in \
                    cash")
                s
            then Some ("cash", seg.at)
            else if
              has
                (re
                   "carr(?:y|ied)|(?:held|hold|retain\\w*|kept)[^;]{0,60}(?:next|until|following)|next \
                    (?:purchase|investment|dividend|reinvestment)")
                s
            then Some ("carry", seg.at)
            else None))
       segs)
;;

(* --- What kind of document ------------------------------------------------------------------------------------------ *)

let termination_re =
  re
    "\\b(?:plan|dividend reinvestment|reinvestment of dividends|reinvestment \
     program)\\b[^;]{0,60}(?:has been|have been|is being|is hereby|was|were|will \
     be|is|are) (?:\\w+ \
     )?(?:terminated|suspended|discontinued|ended|cancel?led)|(?:has|have|had|hereby|elected \
     to|voted to|decided to|determined to|resolved to|will) (?:\\w+ \
     )?(?:terminate[sd]?|suspend(?:s|ed)?|discontinue[sd]?|end(?:s|ed)?) (?:\\w+ \
     ){0,3}?(?:\\bplan\\b|dividend reinvestment|reinvestment|\\bdrip\\b)"
;;

let conditional_re =
  re
    "\\bmay\\b|right to|reserves?|\\bif\\b|\\bupon\\b|any \
     time|\\bunless\\b|participation|your account|\\bwhen\\b|\\bcan\\b|in the event"
;;

let amendment_re =
  re
    "\\b(?:this|first|second|third|fourth|fifth) amendment\\b|amendment (?:no\\.? ?\\d+ \
     )?(?:to|of) (?:the |our |its )?(?:\\w+ ){0,6}(?:plan|reinvest)|(?:is|are|be) hereby \
     (?:\\w+ )?(?:amended|deleted|replaced|modified)|hereby amends?|(?:has|have) (?:been \
     )?amended (?:the |our |its |certain )?(?:\\w+ \
     ){0,6}(?:plan|reinvest|terms)|(?:amended|changed|modified|revised) (?:to|as \
     follows|so that|by)|plan (?:has been|was|is) (?:amended|changed|modified)|will \
     (?:change|amend) (?:the |its |how )"
;;

let restated_re =
  re
    "amended and restated|restat|complete text of the plan|terms and conditions of \
     (?:the|participation)"
;;

let mechanic_re =
  re
    "automatically|enroll|participants? (?:will|may|must|in|who)|plan \
     (?:agent|administrator)|credited|each \
     participant|(?:purchas|acquir|issu|invest)\\w*[^;]{0,60}(?:participants?|under the \
     plan|for the \
     plan)|reinvest\\w*[^;]{0,60}(?:shares|stock)|shares[^;]{0,60}reinvest|withdraw|optional \
     cash|record of (?:your|each)"
;;

let mention_only_re =
  re
    "(?:see|refer to|described in|copy of|is available|contact|incorporated by \
     reference|set forth in)[^;]{0,120}(?:plan|prospectus|website|report)"
;;

let classify (t : T.t) segs stmts =
  let get r = List.filter (fun (s : segment) -> has r s.s) segs in
  let plan =
    List.exists (fun (s : segment) -> has names_plan s.s) segs || has names_plan t.low
  in
  let ended =
    List.filter
      (fun (s : segment) ->
         has termination_re s.s
         && (not (has conditional_re s.s))
         && (not (has buyback_re s.s))
         && not (has past_re s.s))
      segs
  in
  let at l = List.map (fun (s : segment) -> s.at) l in
  let states =
    List.exists
      (fun e ->
         match e.st with
         | Rule _ | Assert _ | Current _ | Choice _ -> true
         | _ -> false)
      stmts
  in
  let named =
    List.exists
      (fun e ->
         match e.st with
         | May _ | Mention _ | Unread _ | Denied _ -> true
         | _ -> false)
      stmts
  in
  let mechanics =
    List.filter
      (fun (s : segment) ->
         s.topic <> Elsewhere && has mechanic_re s.s && not (has mention_only_re s.s))
      segs
  in
  let amended =
    List.filter
      (fun (s : segment) -> not (has (re "\\bmay\\b|right to|reserves?") s.s))
      (get amendment_re)
  in
  if not plan
  then field "doc_class" "other" "no dividend reinvestment plan is named" []
  else if ended <> [] && not states
  then field "doc_class" "termination" "reinvestment is ended" (at ended)
  else if amended <> [] && get restated_re = [] && List.length mechanics <= 8
  then field "doc_class" "amendment" "some terms are changed" (at amended)
  else if states || named || List.length mechanics >= 2
  then
    field
      "doc_class"
      "plan"
      "terms are stated"
      (match mechanics with
       | [] -> List.map (fun e -> e.seg_.at) stmts
       | s :: _ -> [ s.at ])
  else
    field "doc_class" "other" "a plan is mentioned but no terms are stated" (at mechanics)
;;

let run (t : T.t) =
  let segs = segments t in
  let stmts = read_statements segs in
  let cls = classify t segs stmts in
  let found =
    match cls.value with
    | "other" -> []
    | c ->
      let src = decide_source stmts in
      let src =
        if c = "termination"
        then [ field "source" "abstain_silent" "reinvestment has ended" [] ]
        else src
      in
      src
      @ remainder segs
      @ effective t segs
      @ discount segs
      @ window segs
      @ agent_discretion segs
      @ enrollment segs
      @ participation segs
      @ notice segs
      @ other_terms segs
  in
  { cls with evidence = List.sort_uniq compare cls.evidence }
  :: List.filter_map
       (fun name ->
          match List.find_opt (fun f -> f.name = name) found with
          | Some f -> Some { f with evidence = List.sort_uniq compare f.evidence }
          | None ->
            if name = "doc_class" || cls.value = "other"
            then None
            else Option.map (fun v -> field name v "default" []) (default name))
       names
;;
