(* See pref_economics.mli. *)

let recovered ~half_life ~hold = 1. -. (2. ** (-.hold /. half_life))
let required_gap ~cost ~half_life ~hold = cost /. recovered ~half_life ~hold

type design =
  { issuers : float
  ; per_issuer : float
  ; blocks : float
  ; weeks : float
  ; sectors : float
  ; shared_shock : bool
  }

let memo ~issuers =
  { issuers
  ; per_issuer = 1092. /. issuers
  ; blocks = 20.
  ; weeks = 13.
  ; sectors = 11.
  ; shared_shock = false
  }
;;

(* Weight on the other events sharing each key, for keys whose groups grow with N. *)
let per_event d =
  (0.01 /. d.blocks)
  +. (0.04 /. (d.blocks *. d.sectors))
  +. (0.003 /. d.weeks)
  +. if d.shared_shock then 0.05 /. d.blocks else 0.
;;

let n_eff d =
  let n = d.issuers *. d.per_issuer in
  let others size = Float.max 0. (size -. 1.) in
  n
  /. (1.
      +. (0.18 *. others d.per_issuer)
      +. (0.01 *. others (n /. d.blocks))
      +. (0.04 *. others (n /. (d.blocks *. d.sectors)))
      +. (0.003 *. others (n /. d.weeks))
      +. if d.shared_shock then 0.05 *. others (n /. d.blocks) else 0.)
;;

let n_eff_limit d = 1. /. per_event d

let issuers_needed d ~target =
  if n_eff_limit d <= target
  then None
  else (
    (* [n_eff] increases with issuers, so bisect. *)
    let enough g = n_eff { d with issuers = float_of_int g } >= target in
    let rec up hi = if enough hi then hi else up (2 * hi) in
    let rec cut lo hi =
      if hi - lo <= 1
      then hi
      else (
        let mid = (lo + hi) / 2 in
        if enough mid then cut lo mid else cut mid hi)
    in
    Some (cut 0 (up 1)))
;;

let mde ~sigma ~n_eff = 3.41 *. sigma /. sqrt n_eff
