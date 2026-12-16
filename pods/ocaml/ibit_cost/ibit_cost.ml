type price = int

(* Every price is at most this, so [20_000 * difference] in [breakdown] stays in range;
   see the .mli and the Lean theorem it names. *)
let max_micros = 10_000_000_000

type price_error =
  | Not_decimal of string
  | Too_precise of string
  | Not_positive of string
  | Too_large of string

let price_error_name = function
  | Not_decimal s -> "not_decimal " ^ s
  | Too_precise s -> "too_precise " ^ s
  | Not_positive s -> "not_positive " ^ s
  | Too_large s -> "too_large " ^ s
;;

let is_digit c = c >= '0' && c <= '9'
let all_digits s = String.for_all is_digit s

let price_of_string s =
  let whole, frac =
    match String.index_opt s '.' with
    | None -> s, ""
    | Some i -> String.sub s 0 i, String.sub s (i + 1) (String.length s - i - 1)
  in
  if whole = "" || (not (all_digits whole)) || not (all_digits frac)
  then Error (Not_decimal s)
  else if String.length frac > 6
  then Error (Too_precise s)
  else if String.length whole > 9 (* keeps int_of_string and the scaling exact *)
  then Error (Too_large s)
  else (
    let frac6 = frac ^ String.make (6 - String.length frac) '0' in
    let v = (int_of_string whole * 1_000_000) + int_of_string frac6 in
    if v <= 0
    then Error (Not_positive s)
    else if v > max_micros
    then Error (Too_large s)
    else Ok v)
;;

let micros p = p

type mark =
  { bid : price
  ; ask : price
  }

type addition =
  { label : string
  ; bp : Q.t
  }

let slippage_bp = Q.of_int 4
let regulatory_bp = Q.of_ints 24 100

type breakdown =
  { gross_mid : Q.t
  ; touch : Q.t
  ; spread : Q.t
  ; slippage : Q.t
  ; regulatory : Q.t
  ; additional : Q.t
  ; net : Q.t
  }

type cost_error =
  | Bad_entry_quote
  | Bad_exit_quote
  | Negative_addition of string

let cost_error_name = function
  | Bad_entry_quote -> "bad_entry_quote"
  | Bad_exit_quote -> "bad_exit_quote"
  | Negative_addition l -> "negative_addition " ^ l
;;

let valid m = m.bid > 0 && m.ask > m.bid

(* Midpoints are (bid + ask) / 2; keeping them doubled keeps every term an integer ratio. *)
let breakdown ~slippage ~entry ~exit ~additions =
  if not (valid entry)
  then Error Bad_entry_quote
  else if not (valid exit)
  then Error Bad_exit_quote
  else (
    match List.find_opt (fun a -> Q.lt a.bp Q.zero) additions with
    | Some a -> Error (Negative_addition a.label)
    | None ->
      let mid2 m = m.bid + m.ask in
      let bp num = Q.make (Z.of_int (20_000 * num)) (Z.of_int (mid2 entry)) in
      let gross_mid = Q.div (bp (mid2 exit - mid2 entry)) (Q.of_int 2) in
      let touch = bp (exit.bid - entry.ask) in
      let additional = List.fold_left (fun acc a -> Q.add acc a.bp) Q.zero additions in
      let net = Q.sub (Q.sub (Q.sub touch slippage) regulatory_bp) additional in
      Ok
        { gross_mid
        ; touch
        ; spread = Q.sub gross_mid touch
        ; slippage
        ; regulatory = regulatory_bp
        ; additional
        ; net
        })
;;

let round_trip ~entry ~exit ~additions =
  breakdown ~slippage:slippage_bp ~entry ~exit ~additions
;;

let touch_only ~entry ~exit ~additions =
  breakdown ~slippage:Q.zero ~entry ~exit ~additions
;;

let to_decimal ~digits q =
  let scale = Z.pow (Z.of_int 10) digits in
  let n = Z.mul (Q.num q) scale
  and d = Q.den q in
  let neg = Z.sign n < 0 in
  let n = Z.abs n in
  (* round half away from zero *)
  let r = Z.div (Z.add (Z.mul n (Z.of_int 2)) d) (Z.mul d (Z.of_int 2)) in
  let s = Z.to_string r in
  let s =
    if String.length s <= digits
    then String.make (digits + 1 - String.length s) '0' ^ s
    else s
  in
  let k = String.length s - digits in
  let body = if digits = 0 then s else String.sub s 0 k ^ "." ^ String.sub s k digits in
  if neg && Z.sign r <> 0 then "-" ^ body else body
;;
