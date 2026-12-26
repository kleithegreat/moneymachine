type source =
  { name : string
  ; rows : (int * float) array array
  ; keys : int
  }

let numbering () =
  let t = Hashtbl.create 256 in
  let id k =
    match Hashtbl.find_opt t k with
    | Some i -> i
    | None ->
      let i = Hashtbl.length t in
      Hashtbl.add t k i;
      i
  in
  t, id
;;

let membership name lists =
  let t, id = numbering () in
  let rows =
    Array.mapi
      (fun i keys ->
         if List.length (List.sort_uniq compare keys) <> List.length keys
         then invalid_arg "Thirteenf_power.membership: repeated key";
         (* An event with no key gets one of its own. *)
         let keys = if keys = [] then [ `Own i ] else List.map (fun k -> `Key k) keys in
         let w = 1. /. sqrt (float_of_int (List.length keys)) in
         Array.of_list (List.map (fun k -> id k, w) keys))
      lists
  in
  { name; rows; keys = Hashtbl.length t }
;;

let partition name keys = membership name (Array.map (fun k -> [ k ]) keys)

let signed s side =
  { s with
    name = s.name ^ "_signed"
  ; rows = Array.mapi (fun i r -> Array.map (fun (k, w) -> k, w *. side.(i)) r) s.rows
  }
;;

let sums s x =
  let t = Array.make s.keys 0. in
  Array.iteri
    (fun i r -> Array.iter (fun (k, w) -> t.(k) <- t.(k) +. (w *. x.(i))) r)
    s.rows;
  t
;;

let squares = Array.fold_left (fun a v -> a +. (v *. v)) 0.

let mean_others s =
  let n = Array.length s.rows in
  (squares (sums s (Array.make n 1.)) /. float_of_int n) -. 1.
;;

type concentration =
  { clusters : int
  ; largest_share : float
  ; effective_clusters : float
  }

let shares s =
  let n = float_of_int (Array.length s.rows) in
  if Array.exists (fun r -> Array.length r <> 1 || snd r.(0) <> 1.) s.rows
  then invalid_arg "Thirteenf_power: not a partition";
  Array.map (fun c -> c /. n) (sums s (Array.make (Array.length s.rows) 1.))
;;

let concentration s =
  let p = shares s in
  { clusters = s.keys
  ; largest_share = Array.fold_left Float.max 0. p
  ; effective_clusters = 1. /. squares p
  }
;;

let planned weights n =
  let extra = List.fold_left (fun a (rho, s) -> a +. (rho *. mean_others s)) 0. weights in
  float_of_int n /. Float.max 1. (1. +. extra)
;;

let ceiling weights n =
  let n = float_of_int n in
  let bunch =
    List.fold_left (fun a (rho, s) -> a +. (rho *. (mean_others s +. 1.) /. n)) 0. weights
  in
  if bunch <= 0. then infinity else 1. /. bunch
;;

let run3_weights =
  [ "issuer", 0.18; "day", 0.01; "sector_day", 0.04; "week", 0.003; "batch", 0.05 ]
;;

let mean x = Array.fold_left ( +. ) 0. x /. float_of_int (Array.length x)

let residuals x =
  let m = mean x in
  Array.map (fun v -> v -. m) x
;;

let inflation s x =
  let e = residuals x in
  let own = squares e in
  if Array.length x = 0 || own = 0. then None else Some (squares (sums s e) /. own)
;;

let jackknife_inflation s x =
  let n = Array.length x in
  let own = if n = 0 then 0. else squares (residuals x) in
  if own = 0. || s.keys < 2
  then None
  else (
    let nf = float_of_int n in
    let total = Array.fold_left ( +. ) 0. x in
    let part = sums s x
    and size = Array.map (fun p -> p *. nf) (shares s) in
    let without = Array.mapi (fun g t -> (total -. t) /. (nf -. size.(g))) part in
    let g = float_of_int s.keys in
    let v = (g -. 1.) /. g *. squares (residuals without) in
    Some (v /. (own /. nf /. nf)))
;;

(* --- Fitted correlations -------------------------------------------------------------------------------- *)

type fit =
  { sources : source list
  ; use : bool array
    (** kernels that add something to those before them, the constant last *)
  ; factor : float array array (** the normal matrix over pairs, constant last *)
  ; others : float list
  ; events : int
  }

(* Sum over pairs i <> j of K_a(i,j) K_b(i,j), by walking each event's neighbours. *)
let cross sources =
  let sources = Array.of_list sources in
  let m = Array.length sources in
  let n = Array.length sources.(0).rows in
  let holders =
    Array.map
      (fun s ->
         let t = Array.make s.keys [] in
         Array.iteri
           (fun i r -> Array.iter (fun (k, w) -> t.(k) <- (i, w) :: t.(k)) r)
           s.rows;
         t)
      sources
  in
  let a = Array.make_matrix (m + 1) (m + 1) 0. in
  a.(m).(m) <- float_of_int (n * (n - 1));
  let row = Array.make_matrix m n 0. in
  for i = 0 to n - 1 do
    Array.iteri
      (fun g s ->
         Array.fill row.(g) 0 n 0.;
         Array.iter
           (fun (k, w) ->
              List.iter
                (fun (j, w') -> row.(g).(j) <- row.(g).(j) +. (w *. w'))
                holders.(g).(k))
           s.rows.(i);
         row.(g).(i) <- 0.)
      sources;
    for g = 0 to m - 1 do
      for h = g to m - 1 do
        let t = ref 0. in
        for j = 0 to n - 1 do
          t := !t +. (row.(g).(j) *. row.(h).(j))
        done;
        a.(g).(h) <- a.(g).(h) +. !t;
        if h <> g then a.(h).(g) <- a.(h).(g) +. !t
      done;
      let t = Array.fold_left ( +. ) 0. row.(g) in
      a.(g).(m) <- a.(g).(m) +. t;
      a.(m).(g) <- a.(m).(g) +. t
    done
  done;
  a
;;

(* Solves a x = b over the rows in [use], by elimination with a relative pivot test; [None] when singular. *)
let solve a b use =
  let ix = Array.to_list (Array.mapi (fun i u -> i, u) use) in
  let ix =
    Array.of_list (List.filter_map (fun (i, u) -> if u then Some i else None) ix)
  in
  let m = Array.length ix in
  let w =
    Array.init m (fun i ->
      Array.init (m + 1) (fun j -> if j = m then b.(ix.(i)) else a.(ix.(i)).(ix.(j))))
  in
  let ok = ref true in
  for c = 0 to m - 1 do
    let scale = a.(ix.(c)).(ix.(c)) in
    if !ok && w.(c).(c) > 1e-9 *. scale && scale > 0.
    then
      for r = 0 to m - 1 do
        if r <> c
        then (
          let f = w.(r).(c) /. w.(c).(c) in
          for j = c to m do
            w.(r).(j) <- w.(r).(j) -. (f *. w.(c).(j))
          done)
      done
    else ok := false
  done;
  if not !ok
  then None
  else (
    let x = Array.make (Array.length use) 0. in
    Array.iteri (fun i g -> x.(g) <- w.(i).(m) /. w.(i).(i)) ix;
    Some x)
;;

let prepare = function
  | [] -> invalid_arg "Thirteenf_power.prepare: no source"
  | sources ->
    let a = cross sources in
    let m = List.length sources in
    let use = Array.make (m + 1) false in
    use.(m) <- true;
    for g = 0 to m - 1 do
      use.(g) <- true;
      if solve a (Array.make (m + 1) 0.) use = None then use.(g) <- false
    done;
    { sources
    ; use
    ; factor = a
    ; others = List.map mean_others sources
    ; events = Array.length (List.hd sources).rows
    }
;;

let fitted_correlations f x =
  let e = residuals x in
  let own = squares e in
  let m = List.length f.sources in
  if own = 0.
  then List.map (fun _ -> None) f.sources
  else (
    let v = own /. float_of_int f.events in
    let b = Array.make (m + 1) (-.own /. v) in
    List.iteri
      (fun g s ->
         (* Squared exposures sum to one, so the pairs i = j add up to [own]. *)
         b.(g) <- (squares (sums s e) -. own) /. v)
      f.sources;
    match solve f.factor b f.use with
    | None -> List.map (fun _ -> None) f.sources
    | Some r -> List.mapi (fun g _ -> if f.use.(g) then Some r.(g) else None) f.sources)
;;

(* [adjust source rho] is what a fitted correlation counts as. A source without its own fit adds nothing. *)
let with_fit adjust f x =
  let fits = fitted_correlations f x in
  if List.for_all Option.is_none fits
  then None
  else (
    let extra =
      List.fold_left2
        (fun a (k, s) r -> a +. (k *. adjust s (Option.value r ~default:0.)))
        0.
        (List.combine f.others f.sources)
        fits
    in
    Some (float_of_int f.events /. Float.max 1. (1. +. extra)))
;;

let fitted = with_fit (fun _ rho -> rho)

let fitted_or_planned weights =
  with_fit (fun s rho ->
    match List.find_opt (fun (_, t) -> t.name = s.name) weights with
    | Some (assumed, _) -> Float.max assumed rho
    | None -> Float.max 0. rho)
;;

(* --- Distributions -------------------------------------------------------------------------------------- *)

let rec log_gamma x =
  if x < 0.5
  then log (Float.pi /. sin (Float.pi *. x)) -. log_gamma (1. -. x)
  else (
    let c =
      [| 676.5203681218851
       ; -1259.1392167224028
       ; 771.32342877765313
       ; -176.61502916214059
       ; 12.507343278686905
       ; -0.13857109526572012
       ; 9.9843695780195716e-6
       ; 1.5056327351493116e-7
      |]
    in
    let x = x -. 1. in
    let a = ref 0.99999999999980993 in
    Array.iteri (fun i v -> a := !a +. (v /. (x +. float_of_int i +. 1.))) c;
    let t = x +. 7.5 in
    (0.5 *. log (2. *. Float.pi)) +. ((x +. 0.5) *. log t) -. t +. log !a)
;;

(* Regularised incomplete beta by Lentz's continued fraction. *)
let rec beta_cdf a b x =
  if x <= 0.
  then 0.
  else if x >= 1.
  then 1.
  else if x > (a +. 1.) /. (a +. b +. 2.)
  then 1. -. beta_cdf b a (1. -. x)
  else (
    let tiny = 1e-300 in
    let safe v = if Float.abs v < tiny then tiny else v in
    let front =
      exp
        (log_gamma (a +. b)
         -. log_gamma a
         -. log_gamma b
         +. (a *. log x)
         +. (b *. log1p (-.x)))
      /. a
    in
    let d = ref (1. /. safe (1. -. ((a +. b) *. x /. (a +. 1.)))) in
    let c = ref 1. in
    let h = ref !d in
    (try
       for m = 1 to 400 do
         let m = float_of_int m in
         let step v =
           d := 1. /. safe (1. +. (v *. !d));
           c := safe (1. +. (v /. !c));
           h := !h *. !d *. !c;
           !d *. !c
         in
         ignore
           (step (m *. (b -. m) *. x /. ((a +. (2. *. m) -. 1.) *. (a +. (2. *. m)))));
         let last =
           step
             (-.(a +. m)
              *. (a +. b +. m)
              *. x
              /. ((a +. (2. *. m)) *. (a +. (2. *. m) +. 1.)))
         in
         if Float.abs (last -. 1.) < 1e-14 then raise Exit
       done
     with
     | Exit -> ());
    front *. !h)
;;

let student_cdf ~df t =
  let tail = 0.5 *. beta_cdf (df /. 2.) 0.5 (df /. (df +. (t *. t))) in
  if t >= 0. then 1. -. tail else tail
;;

(* Lower incomplete gamma by its series, enough for the small degrees of freedom met here. *)
let chi2_cdf ~df x =
  if x <= 0.
  then 0.
  else (
    let a = df /. 2.
    and x = x /. 2. in
    let term = ref (1. /. a) in
    let sum = ref !term in
    let k = ref 1 in
    while !term > 1e-16 *. !sum && !k < 10_000 do
      term := !term *. x /. (a +. float_of_int !k);
      sum := !sum +. !term;
      incr k
    done;
    Float.min 1. (!sum *. exp ((a *. log x) -. x -. log_gamma a)))
;;

let bisect f lo hi target =
  let lo = ref lo
  and hi = ref hi in
  for _ = 1 to 100 do
    let m = (!lo +. !hi) /. 2. in
    if f m < target then lo := m else hi := m
  done;
  (!lo +. !hi) /. 2.
;;

let chi2_quantile ~df p = bisect (chi2_cdf ~df) 0. (df +. 60. +. (12. *. sqrt df)) p

let normal_cdf z =
  let half = chi2_cdf ~df:1. (z *. z) /. 2. in
  if z >= 0. then 0.5 +. half else 0.5 -. half
;;

let normal_quantile p = bisect normal_cdf (-8.) 8. p

let lower_bound ~df ~n ~inflation =
  float_of_int n /. Float.max 1. (inflation *. df /. chi2_quantile ~df 0.05)
;;

(* --- Tests ---------------------------------------------------------------------------------------------- *)

let z ~n_eff x =
  let sd = sqrt (squares (residuals x) /. float_of_int (Array.length x)) in
  mean x *. sqrt n_eff /. sd
;;

let jackknife_p s x =
  Option.map
    (fun d ->
       let t = z ~n_eff:(float_of_int (Array.length x) /. d) x in
       let df = Float.max 1. ((concentration s).effective_clusters -. 1.) in
       1. -. student_cdf ~df t)
    (jackknife_inflation s x)
;;

let sign_flip_p rng ~flips s x =
  let part = sums s x in
  let seen = Array.fold_left ( +. ) 0. part in
  let reach = ref 1 in
  for _ = 2 to flips do
    let t = ref 0. in
    Array.iter (fun v -> t := if Random.State.bool rng then !t +. v else !t -. v) part;
    (* a tie counts against the finding *)
    if !t >= seen -. (1e-9 *. Float.abs seen) then incr reach
  done;
  float_of_int !reach /. float_of_int flips
;;
