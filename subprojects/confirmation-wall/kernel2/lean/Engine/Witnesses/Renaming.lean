import Engine.Witnesses.Programs

namespace Engine.Laws

open Engine.Lang Engine.Machine in
/-- N1's witness: `vol` renamed `vol2` over the step 4 program and header, as a proposition about them. -/
def n1Witness (p : Program) (cfg : Config) : Prop :=
  let ρ : String → String := fun s => if s = "vol" then "vol2" else s
  (∀ s ∈ ["vol"], ∀ s' ∈ ["vol"], ρ s = ρ s' → s = s') ∧
    (∀ s ∈ ["vol"], validName (ρ s) = true ∧ ρ s ∉ inputNames) ∧
    (∀ d ∈ p.declared, d.1 ∈ ["vol"]) ∧ (∀ s ∈ p.sourceNames, s ∈ ["vol"]) ∧
    (∀ o ∈ cfg.observations, o.name ∈ ["vol"]) ∧
    p.rename ρ ≠ p ∧ (match bind (p.rename ρ) (cfg.rename ρ) with | .ok _ => true | .error _ => false) = true

open Engine.Lang Engine.Machine in
instance (p : Program) (cfg : Config) : Decidable (n1Witness p cfg) := by
  unfold n1Witness
  infer_instance

open Engine.Lang Engine.Machine in
set_option maxHeartbeats 4000000 in
theorem n1_witness_holds :
    (match parse step4Vol, parseHeader step4Header with
      | .ok p, .ok cfg => decide (n1Witness p cfg)
      | _, _ => false) = true := by
  rw [parse_step4Vol_eq]
  decide +kernel

end Engine.Laws
