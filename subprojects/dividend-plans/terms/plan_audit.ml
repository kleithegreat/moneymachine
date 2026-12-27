type candidate =
  { issuer : string
  ; stratum : string
  ; doc_id : string
  }

type pick =
  { doc : candidate
  ; rank : int
  ; reserve : bool
  }

let hash seed parts =
  Digestif.SHA256.(to_hex (digest_string (String.concat "\x00" (seed :: parts))))
;;

let sample ~seed ~quota candidates =
  List.concat_map
    (fun (stratum, n) ->
       let mine = List.filter (fun c -> c.stratum = stratum) candidates in
       let issuers = List.sort_uniq compare (List.map (fun c -> c.issuer) mine) in
       let ordered =
         List.sort compare (List.map (fun i -> hash seed [ "issuer"; i ], i) issuers)
       in
       List.filteri (fun k _ -> k < 2 * n) ordered
       |> List.mapi (fun k (_, i) ->
         let docs =
           List.filter (fun c -> c.issuer = i) mine
           |> List.map (fun c -> hash seed [ "document"; i; c.doc_id ], c)
           |> List.sort compare
         in
         { doc = snd (List.hd docs); rank = k + 1; reserve = k >= n }))
    quota
;;

let agreement pairs =
  let n = float_of_int (List.length pairs) in
  let same = float_of_int (List.length (List.filter (fun (a, b) -> a = b) pairs)) in
  let po = same /. n in
  let values = List.sort_uniq compare (List.concat_map (fun (a, b) -> [ a; b ]) pairs) in
  let count f v = float_of_int (List.length (List.filter (fun p -> f p = v) pairs)) in
  let pe =
    List.fold_left (fun s v -> s +. (count fst v *. count snd v /. (n *. n))) 0. values
  in
  po, if pe >= 1. then None else Some ((po -. pe) /. (1. -. pe))
;;

(* P(X <= k) for X ~ Binomial(n, p), summed in logs. *)
let binomial_cdf k n p =
  if p <= 0.
  then 1.
  else if p >= 1.
  then if k >= n then 1. else 0.
  else (
    let lp = log p
    and lq = log1p (-.p) in
    let choose = ref 0.
    and total = ref 0. in
    for i = 0 to k do
      if i > 0 then choose := !choose +. log (float_of_int (n - i + 1) /. float_of_int i);
      total
      := !total +. exp (!choose +. (float_of_int i *. lp) +. (float_of_int (n - i) *. lq))
    done;
    min 1. !total)
;;

let interval ~k ~n ~alpha =
  let bisect f =
    let lo = ref 0.
    and hi = ref 1. in
    for _ = 1 to 60 do
      let m = (!lo +. !hi) /. 2. in
      if f m then lo := m else hi := m
    done;
    !lo
  in
  let half = alpha /. 2. in
  let low =
    if k = 0 then 0. else bisect (fun p -> 1. -. binomial_cdf (k - 1) n p < half)
  in
  let high = if k = n then 1. else bisect (fun p -> binomial_cdf k n p > half) in
  low, high
;;

type call =
  | Kill
  | Pass
  | Unsettled

let call ~favourable ~unfavourable ~n ~cut =
  let reaches k = float_of_int k >= cut *. float_of_int n in
  if n = 0
  then Unsettled
  else if not (reaches favourable)
  then Kill
  else if reaches unfavourable
  then Pass
  else Unsettled
;;

type disclosure =
  { shares : float
  ; dividends : int
  ; buy_side : int option
  ; outstanding : float
  }

type size =
  | Large
  | Small
  | Unknown_size

let size ~cut ~turnover:(slow, fast) = function
  | None -> Unknown_size
  | Some { shares; dividends; buy_side; outstanding } ->
    let days turnover payments =
      shares /. float_of_int payments /. outstanding /. turnover
    in
    (match buy_side with
     | Some 0 -> Unknown_size
     | _ when shares = 0. && buy_side = None -> Unknown_size
     | _ ->
       (* The average over the payments is reached by at least one of them. *)
       let most = Option.value buy_side ~default:dividends
       and fewest = Option.value buy_side ~default:1 in
       if days fast most >= cut
       then Large
       else if days slow fewest < cut
       then Small
       else Unknown_size)
;;

type contrast =
  | Switches
  | May_switch
  | Doesn't_switch

let contrast ~source ~below ~above =
  match source, below, above with
  | "switch", "market", "issue" | "switch", "issue", "market" -> Switches
  | "switch", _, _ -> May_switch
  | s, _, _ when Plan_extract.is_abstention s -> May_switch
  | _ -> Doesn't_switch
;;

let switching funds =
  let count f = List.length (List.filter f funds) in
  ( count (fun (c, s) -> c = Switches && s = Large)
  , count (fun (c, s) -> c <> Doesn't_switch && s <> Small) )
;;
