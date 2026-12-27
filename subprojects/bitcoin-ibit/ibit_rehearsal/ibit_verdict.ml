type tier =
  | Machinery
  | Support
  | Economics
  | Falsifier
  | Inference

let tier_name = function
  | Machinery -> "machinery"
  | Support -> "support"
  | Economics -> "economics"
  | Falsifier -> "falsifier"
  | Inference -> "inference"
;;

type outcome =
  | Pass
  | Fail
  | Unmeasurable

let outcome_name = function
  | Pass -> "pass"
  | Fail -> "fail"
  | Unmeasurable -> "unmeasurable"
;;

type finding =
  { tier : tier
  ; name : string
  ; outcome : outcome
  ; detail : string
  }

let required = function
  | Machinery ->
    [ "source_stage"
    ; "rights"
    ; "freeze"
    ; "target_clock"
    ; "coverage"
    ; "open_exits"
    ; "clock_pool"
    ]
  | Support ->
    [ "source_support"
    ; "support_net_s"
    ; "support_s_minus_b0"
    ; "support_s_minus_b1"
    ; "support_s_minus_r"
    ; "design_rank"
    ]
  | Economics ->
    [ "gross_mid"
    ; "net_s"
    ; "policy_vs_b0"
    ; "policy_vs_b1"
    ; "s_minus_b0"
    ; "s_minus_b1"
    ; "s_minus_r"
    ; "beta"
    ; "opportunity_net"
    ]
  | Falsifier ->
    [ "latency_half_second"
    ; "concentration_net_s"
    ; "concentration_s_minus_r"
    ; "slow_quality_s_minus_r"
    ; "wrong_sign_point"
    ; "structural_median"
    ]
  | Inference ->
    [ "lcb_net_s"
    ; "lcb_s_minus_b0"
    ; "lcb_s_minus_b1"
    ; "lcb_s_minus_r"
    ; "lcb_beta"
    ; "p_clock"
    ; "p_structural"
    ; "wrong_sign_lcb"
    ]
;;

type evidence =
  { machinery : finding list Lazy.t
  ; support : finding list Lazy.t
  ; economics : finding list Lazy.t
  ; falsifiers : finding list Lazy.t
  ; inference : finding list Lazy.t
  }

type verdict =
  | Hold of finding list
  | Archive_kill of finding list
  | Inconclusive_hold of finding list
  | Archive_pass

let verdict_name = function
  | Hold _ -> "HOLD"
  | Archive_kill _ -> "ARCHIVE KILL"
  | Inconclusive_hold _ -> "INCONCLUSIVE HOLD"
  | Archive_pass -> "ARCHIVE PASS (independent review only)"
;;

type decision =
  { verdict : verdict
  ; judged : finding list
  ; not_judged : tier list
  }

(* A finding filed under the wrong tier, or a required name missing or repeated, is a
   machinery defect in whoever assembled the evidence: it becomes an Unmeasurable
   machinery finding, so it can only ever HOLD. *)
let shape tier fs =
  let defect name detail = { tier = Machinery; name; outcome = Unmeasurable; detail } in
  let misfiled =
    List.filter_map
      (fun f ->
         if f.tier = tier
         then None
         else
           Some
             (defect
                ("misfiled " ^ f.name)
                (Printf.sprintf
                   "%s finding given as %s"
                   (tier_name f.tier)
                   (tier_name tier))))
      fs
  in
  let count name = List.length (List.filter (fun f -> f.name = name) fs) in
  let names =
    List.filter_map
      (fun name ->
         match count name with
         | 1 -> None
         | 0 ->
           Some (defect ("missing " ^ name) (tier_name tier ^ " finding not reported"))
         | n -> Some (defect ("repeated " ^ name) (Printf.sprintf "reported %d times" n)))
      (required tier)
  in
  let extra =
    List.filter_map
      (fun f ->
         if List.mem f.name (required tier)
         then None
         else Some (defect ("unexpected " ^ f.name) "not a required name for its tier"))
      fs
  in
  fs @ misfiled @ names @ extra
;;

let decide ev =
  let tiers =
    [ Machinery, ev.machinery
    ; Support, ev.support
    ; Economics, ev.economics
    ; Falsifier, ev.falsifiers
    ; Inference, ev.inference
    ]
  in
  (* Force one tier at a time and stop at the first that decides. *)
  let rec go judged = function
    | [] -> { verdict = Archive_pass; judged; not_judged = [] }
    | (tier, fs) :: rest ->
      let fs = shape tier (Lazy.force fs) in
      let judged = judged @ fs in
      let unmeasurable = List.filter (fun f -> f.outcome = Unmeasurable) fs in
      let failed = List.filter (fun f -> f.outcome = Fail) fs in
      let stop verdict = { verdict; judged; not_judged = List.map fst rest } in
      if unmeasurable <> []
      then (
        (* Machinery first: anything unmeasurable holds, and in the first two tiers so does
           any failure. *)
        match tier with
        | Machinery | Support -> stop (Hold (unmeasurable @ failed))
        | Economics | Falsifier | Inference -> stop (Hold unmeasurable))
      else if failed = []
      then go judged rest
      else (
        match tier with
        | Machinery | Support -> stop (Hold failed)
        | Economics -> stop (Archive_kill failed)
        | Falsifier -> stop (Archive_kill failed)
        | Inference -> stop (Inconclusive_hold failed))
  in
  go [] tiers
;;
