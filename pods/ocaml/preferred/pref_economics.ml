(* See pref_economics.mli. *)

let recovered ~half_life ~hold = 1. -. (2. ** (-.hold /. half_life))
let required_gap ~cost ~half_life ~hold = cost /. recovered ~half_life ~hold

type event =
  { issuer : string
  ; sector : string
  ; entry : int
  ; exit : int
  }

(* The mean over events, not over groups: a group of n is met n times. *)
let others key events =
  let sizes = Hashtbl.create 64 in
  List.iter
    (fun e ->
       let k = key e in
       Hashtbl.replace sizes k (1 + Option.value ~default:0 (Hashtbl.find_opt sizes k)))
    events;
  let squares = Hashtbl.fold (fun _ n acc -> acc + (n * n)) sizes 0 in
  (float_of_int squares /. float_of_int (List.length events)) -. 1.
;;

let n_eff_of_events ~shared_shock = function
  | [] -> 0.
  | events ->
    let k key = others key events in
    let day = k (fun e -> `Day e.entry) in
    float_of_int (List.length events)
    /. (1.
        +. (0.18 *. k (fun e -> `Issuer e.issuer))
        +. (0.01 *. day)
        +. (0.04 *. k (fun e -> `Sector_day (e.sector, e.entry)))
        (* Day 0 was a Thursday. *)
        +. (0.003 *. k (fun e -> `Week ((e.exit + 3) / 7)))
        +. if shared_shock then 0.05 *. day else 0.)
;;

type design =
  { issuers : float
  ; per_issuer : float
  ; blocks : float
  ; weeks : float
  ; sectors : float
  ; chance : float
  ; shared_shock : bool
  }

let memo ~issuers =
  { issuers
  ; per_issuer = 1092. /. issuers
  ; blocks = 20.
  ; weeks = 13.
  ; sectors = 11.
  ; chance = 1.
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
  let others size = Float.max 0. (size -. d.chance) in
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
