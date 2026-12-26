(* Size and power of the sensitivity diagnostics, and of the registered bound beside them,
   on worlds whose true effect is known (Wave 26F). Worlds are the Wave 23 red team's
   [Rt_null], plus losses to missing data. *)

module I = Ibit_infer
module N = Rt_null
module S = H1_sens

type loss =
  { rate : float (** share of events whose outcome is lost *)
  ; aimed : float
    (** share of the lost that are the most extreme outcomes; the rest are lost at random *)
  ; best : bool (** the extremes lost are the best outcomes, not the worst *)
  }

let none = { rate = 0.; aimed = 0.; best = false }

(* The planted [edge] is added before anything is lost, so losses fall on real extremes. *)
let draw st (w : N.world) ~edge loss =
  let ps = List.map (fun (p : I.pair) -> { p with d = p.d +. edge }) (N.pairs st w) in
  let n = List.length ps in
  let m = int_of_float (loss.rate *. float n) in
  let extreme =
    List.stable_sort
      (fun (a : I.pair) b -> if loss.best then compare b.d a.d else compare a.d b.d)
      ps
    |> List.filteri (fun i _ -> i < int_of_float ((float m *. loss.aimed) +. 0.5))
  in
  let left = List.filter (fun p -> not (List.memq p extreme)) ps in
  let random = Array.of_list left in
  for i = Array.length random - 1 downto 1 do
    let j = Random.State.int st (i + 1) in
    let t = random.(i) in
    random.(i) <- random.(j);
    random.(j) <- t
  done;
  let extra = Array.to_list (Array.sub random 0 (m - List.length extreme)) in
  let lost = extreme @ extra in
  let kept = List.filter (fun p -> not (List.memq p lost)) ps in
  kept, { S.obs = N.obs kept; missing = List.map (fun (p : I.pair) -> p.pday) lost }
;;

(* Percent of [sims] studies in which each test finds something, by name. *)
let rates ?(domains = 4) ~seed ~sims ~edge ~loss w tests =
  let work k =
    let hits = Array.make (List.length tests) 0 in
    let i = ref k in
    while !i < sims do
      let st = Random.State.make [| seed; !i; 2628 |] in
      let ps, study = draw st w ~edge loss in
      List.iteri (fun j (_, test) -> if test ps study then hits.(j) <- hits.(j) + 1) tests;
      i := !i + domains
    done;
    hits
  in
  let others = List.init (domains - 1) (fun k -> Domain.spawn (fun () -> work (k + 1))) in
  let first = work 0 in
  let all = first :: List.map Domain.join others in
  List.mapi
    (fun j (name, _) ->
       name, 100. *. float (List.fold_left (fun a h -> a + h.(j)) 0 all) /. float sims)
    tests
;;

let positive = Option.fold ~none:false ~some:(fun x -> x > 0.)
let ok f = Result.fold ~ok:f ~error:(fun _ -> false)
let bound _ (s : S.study) = ok (fun (r : S.registered) -> r.lcb > 0.) (S.registered s.obs)

let supported _ (s : S.study) =
  ok (fun m -> I.support_gate ~structural:false "x" m = I.Met) (I.mean_inference s.obs)
;;

let mean_below _ (s : S.study) =
  ok (fun (r : S.registered) -> r.mean <= 0.) (S.registered s.obs)
;;

let block k _ (s : S.study) =
  ok (fun (w : S.weeks) -> List.assoc k w.blocks > 0.) (S.weeks s.obs)
;;

let grouped _ (s : S.study) = ok (fun (w : S.weeks) -> positive w.grouped) (S.weeks s.obs)

(* The bound survives a stated week-to-week correlation. *)
let survives rho _ (s : S.study) =
  ok
    (fun (m : I.mean_inference) ->
       let t = I.t_quantile ~df:(m.weeks - 1) 0.975 in
       m.lcb95 > 0.
       && m.mean -. (t *. m.by_week.se *. sqrt (S.inflation ~weeks:m.weeks rho)) > 0.)
    (I.mean_inference s.obs)
;;

let least _ s = positive (S.imputed `Worst_seen s)
let mirrored _ s = positive (S.imputed `Mirrored s)

let johnson _ (s : S.study) =
  let _, _, above = S.johnson s.obs in
  above
;;

let regression ps _ =
  ok (fun (r : I.regression) -> r.reg_lcb95 > 0.) (I.structural_regression ps)
;;

let jackknife ps _ =
  ok (fun (l : S.leverage) -> positive l.jackknife) (S.leverage ~days:false ps)
;;

(* Outcomes with rare large losses: with chance [p] an event loses [size] bp more, and the
   mean is put back to [edge]. *)
let crash ~p ~size st ps =
  List.map
    (fun (x : I.pair) ->
       let hit = Random.State.float st 1. < p in
       { x with d = (x.d +. (p *. size) -. if hit then size else 0.) })
    ps
;;
