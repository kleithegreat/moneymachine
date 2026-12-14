import Engine.Witnesses.Inputs
import Engine.Lang.Rewrite

namespace Engine.Laws

open Engine.Lang in
/-- The checked program of `step4Vol`. -/
def step4VolProgram : Program :=
  { tick := 1, decideEvery := 1, leverage := .all 1, sources := [("vol", Dim.one)],
    nodes := #[.source "vol" Dim.one], types := #[.num Dim.one], probeNodes := #[0] }

open Engine.Lang in
set_option maxHeartbeats 4000000 in
theorem parse_step4Vol_is :
    (match parse step4Vol with | .ok p => decide (p = step4VolProgram) | .error _ => false) = true := by
  decide +kernel

open Engine.Lang in
theorem parse_step4Vol_eq : parse step4Vol = .ok step4VolProgram := by
  have := parse_step4Vol_is
  cases hp : parse step4Vol with
  | error _ => rw [hp] at this; simp at this
  | ok p => rw [hp] at this; simp at this; rw [this]

open Engine.Lang in
theorem step4Vol_reads {α : Type} (N : NumOps α) (x : α) (hx : N.finite x = true) :
    (Mach.run N step4VolProgram 1
      [⟨fun _ => true, fun _ s => if s = "vol" then some x else none, 0, fun _ _ _ => none⟩]).vals[0]![0]! = some x := by
  simp [Mach.run, Mach.step, build, nodeStep, nodeFull, finalize, nodeCore, pointVal, evalNode, step4VolProgram,
    Mach.init, NumOps.keep, hx]

open Engine.Lang in
/-- The checked program of `step4NegNeg`. -/
def step4NegNegProgram : Program :=
  { tick := 1, decideEvery := 1, leverage := .all 1, sources := [("vol", Dim.one)],
    nodes := #[.source "vol" Dim.one, .op .neg [0], .op .neg [1]],
    types := #[.num Dim.one, .num Dim.one, .num Dim.one], probeNodes := #[2] }

open Engine.Lang in
set_option maxHeartbeats 4000000 in
theorem parse_step4NegNeg_is :
    (match parse step4NegNeg with | .ok p => decide (p = step4NegNegProgram) | .error _ => false) = true := by
  decide +kernel

open Engine.Lang in
theorem parse_step4NegNeg_eq : parse step4NegNeg = .ok step4NegNegProgram := by
  have := parse_step4NegNeg_is
  cases hp : parse step4NegNeg with
  | error _ => rw [hp] at this; simp at this
  | ok p => rw [hp] at this; simp at this; rw [this]

open Engine.Lang in
theorem step4NegNeg_reads {α : Type} (N : NumOps α) (hL : N.Lawful) (x : α) (hx : N.finite x = true) :
    (Mach.run N step4NegNegProgram 1
      [⟨fun _ => true, fun _ s => if s = "vol" then some x else none, 0, fun _ _ _ => none⟩]).vals[2]![0]! = some x := by
  simp [Mach.run, Mach.step, build, nodeStep, nodeFull, finalize, nodeCore, pointVal, evalNode, evalOp,
    step4NegNegProgram, Mach.init, Node.args, argRow, NumOps.keep, hx, hL.finite_neg x hx, hL.neg_neg x hx]

open Engine.Lang in
theorem step4NegNeg_reads' {α : Type} (N : NumOps α) (x : α) (hx : N.finite x = true) :
    (Mach.run N ((step4NegNegProgram).redirect 2 0) 1
      [⟨fun _ => true, fun _ s => if s = "vol" then some x else none, 0, fun _ _ _ => none⟩]).vals[0]![0]! = some x := by
  simp [Mach.run, Mach.step, build, nodeStep, nodeFull, finalize, nodeCore, pointVal, evalNode, evalOp,
    step4NegNegProgram, Program.redirect, Mach.init, Node.args, argRow, NumOps.keep, hx]

end Engine.Laws
