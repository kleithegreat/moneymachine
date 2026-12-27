type span =
  { least : float
  ; most : float
  ; why : string
  }

type t =
  { hypothesis : Fz_event.hypothesis
  ; title : string
  ; payer : string
  ; clock : Fz_event.clock
  ; clock_why : string
  ; sigma : span
  ; capture : span
  ; impact : span
  ; returned : span
  ; trade_in_hold : bool
  ; gate : string
  ; gate_check : Fz_event.t list -> string
  ; baseline : string
  ; max_events : float option
  }

let span least most why = { least; most; why }
let unit_impact = span 1. 1. "square-root form, Wave 24's favourable value"
let no_impact = span 1. 1. "not used: the payoff is not price impact"
let nothing_back = span 0. 0. "nothing is held on the part that is not filled"

(* Entry at 92% of NAV, shares sent back sold at 84% or at 96%. *)
let discount_moves =
  span
    (-870.)
    435.
    "entry at 92% of NAV, shares sent back sold at a 16% or a 4% discount: the two \
     endings of the desktop review, not a measured range"
;;

let at h m : Fz_event.clock = { earliest = (h * 60) + m; latest = (h * 60) + m }

(* The regular session. On a short day the true close is earlier, so this can call a late
   event uncertain and never an early one late. *)
let any_time : Fz_event.clock = { earliest = (9 * 60) + 30; latest = 16 * 60 }
let no_time = "its memo sets no time"
let half_to_all = span 0.5 1. "Wave 24: base case half, kill case all"
let issuers events = (Fz_depend.concentration Issuer events).groups

let at_least size (events : Fz_event.t list) =
  List.filter
    (fun (e : Fz_event.t) ->
       match e.size.high with
       | Some h -> h >= size
       | None -> true)
    events
;;

let get (h : Fz_event.hypothesis) =
  match h with
  | H24B ->
    { hypothesis = h
    ; title = "Preferred siblings of one issuer"
    ; payer = "holders who trade one series without looking at its sibling"
    ; clock = any_time
    ; clock_why = no_time
    ; sigma = span 30. 60. "24B assumes 70 bp over three days, about 40 a day"
    ; capture = no_impact
    ; impact = no_impact
    ; returned = nothing_back
    ; trade_in_hold = false
    ; gate = "at least 105 issuers with an executable listed series"
    ; gate_check =
        (fun e ->
          Printf.sprintf
            "%d issuers, %d with an executable row"
            (issuers e)
            (issuers
               (List.filter (fun (e : Fz_event.t) -> e.executable = Fz_event.Yes) e)))
    ; baseline = "reversion of the sibling price gap, with no issuer model"
    ; max_events = None
    }
  | H24C ->
    { hypothesis = h
    ; title = "Closed-end fund tender offers"
    ; payer = "the fund's remaining holders, through its board's decision"
    ; clock = any_time
    ; clock_why = no_time
    ; sigma = span 45. 90. "24C assumes 300 bp over 22 sessions, about 64 a day"
    ; capture = no_impact
    ; impact = no_impact
    ; returned = discount_moves
    ; trade_in_hold = false
    ; gate = "at least 200 listed-fund tender offers, 2016 to October 2026"
    ; gate_check = (fun e -> Printf.sprintf "%d offers" (List.length e))
    ; baseline = "discount times the offer's own size limit, with no proration model"
    ; max_events = None
    }
  | H24D ->
    { hypothesis = h
    ; title = "Dividend plans that buy in the open market"
    ; payer = "plan participants, whose agent buys whatever the price"
    ; clock = at 15 40
    ; clock_why = "24D, from Run 3"
    ; sigma = span 100. 150. "24D and Run 3 assume 100 to 150"
    ; capture = half_to_all
    ; impact = unit_impact
    ; returned = nothing_back
    ; trade_in_hold = true
    ; gate = "documented purchases reach a third of a normal day's volume"
    ; gate_check =
        (fun e ->
          Printf.sprintf
            "%d of %d events could reach it"
            (List.length (at_least (1. /. 3.) e))
            (List.length e))
    ; baseline = "yield times assumed participation over volume"
    ; max_events = None
    }
  | H24F ->
    { hypothesis = h
    ; title = "ETF creation and redemption pressure"
    ; payer = "ETF investors who move money in a hurry"
    ; clock = any_time
    ; clock_why = no_time
    ; sigma = span 150. 250. "24F assumes 200"
    ; capture = half_to_all
    ; impact = unit_impact
    ; returned = nothing_back
    ; trade_in_hold = false
    ; gate = "at least 100 issuers with 8% held by one family's narrow funds"
    ; gate_check =
        (fun e ->
          Printf.sprintf
            "%d issuers in this file. Ownership itself is counted by the 27C tool"
            (issuers e))
    ; baseline = "three-day reversal on the stock's own return and volume"
    ; max_events = None
    }
  | H24H ->
    { hypothesis = h
    ; title = "Forced rebalancing by rules-based ETFs"
    ; payer = "holders of funds that must trade on a fixed date"
    ; clock = any_time
    ; clock_why = no_time
    ; sigma = span 150. 250. "24H assumes 200"
    ; capture = half_to_all
    ; impact = unit_impact
    ; returned = nothing_back
    ; trade_in_hold = true
    ; gate = "100 effective observations at 22% of a normal day's volume"
    ; gate_check =
        (fun e ->
          let large = at_least 0.22 e in
          let set = Fz_depend.create Fz_depend.planning Together in
          List.iter
            (fun e -> Fz_depend.add set e ~s:1.)
            (List.filter Fz_event.dated large);
          Printf.sprintf
            "%d events could reach 22%%, worth %.0f effective observations at planning \
             weights"
            (List.length large)
            (Fz_depend.n_eff set))
    ; baseline = "cap-rule trade times fund assets over volume"
    ; max_events = None
    }
;;

let header = "hypothesis\tname\tlow\thigh\tsource"
let refuse fmt = Printf.ksprintf (fun s -> raise (Fz_event.Refused s)) fmt

let number ~at s =
  if s <> "" && String.for_all (fun c -> (c >= '0' && c <= '9') || c = '.') s
  then (
    match float_of_string_opt s with
    | Some x when Float.is_finite x && x > 0. -> x
    | Some _ | None -> refuse "%s: %s is not a positive decimal" at s)
  else refuse "%s: %s is not a positive decimal" at s
;;

(* What returned shares earn can be a loss. *)
let signed ~at s =
  let n = String.length s in
  if String.equal s "0"
  then 0.
  else if n > 1 && s.[0] = '-'
  then -.number ~at (String.sub s 1 (n - 1))
  else number ~at s
;;

let override ~file text base =
  match String.split_on_char '\n' text with
  | first :: rest when String.equal first header ->
    let changes =
      List.concat
        (List.mapi
           (fun i line ->
              let at = Printf.sprintf "%s line %d" file (i + 2) in
              match String.split_on_char '\t' line with
              | [ "" ] when i = List.length rest - 1 -> []
              | [ h; name; low; high; why ] when String.trim why <> "" ->
                let number = if String.equal name "returned_bp" then signed else number in
                let least = number ~at low
                and most = number ~at high in
                if least > most then refuse "%s: low is above high" at;
                (match Fz_event.hypothesis_of_name h with
                 | None -> refuse "%s: unknown hypothesis" at
                 | Some h ->
                   let s = { least; most; why } in
                   ( h
                   , fun p ->
                       match name with
                       | "sigma_bp_day" -> { p with sigma = s }
                       | "capture" when most <= 1. -> { p with capture = s }
                       | "impact_y" -> { p with impact = s }
                       | "returned_bp" -> { p with returned = s }
                       | "max_events" when least = most ->
                         { p with max_events = Some most }
                       | _ -> refuse "%s: bad assumption %s" at name )
                   :: [])
              | _ -> refuse "%s: expected five filled columns" at)
           rest)
    in
    (* Run every change once so that a bad row is refused even if its
       hypothesis is never reported. *)
    List.iter (fun (h, f) -> ignore (f (base h) : t)) changes;
    fun h -> List.fold_left (fun p (h', f) -> if h' = h then f p else p) (base h) changes
  | _ -> refuse "%s: the header row is not the agreed one" file
;;
