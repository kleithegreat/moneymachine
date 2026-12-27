/-!
# `Ibit_admit` block cap

Model of the admission pass in `subprojects/bitcoin-ibit/ibit_admit/ibit_admit.ml` on
PR 24 (head 239122b). `step` transcribes its `step` closure: a `Down`
confirmation, an ET day outside the universe, a time outside both blocks, a latest exit
`decision + 5 s + 12 min` not strictly before the close, or an already filled
`(session, block)` is refused; otherwise the confirmation is taken for that slot.
`admitted` is the `admitted` field of the report (the fold reversed).

The calendar (`et_day`, `block_of`, `session_close_ms`, DST) is a parameter, so every
theorem holds for any calendar functions; whether those functions are right is not
covered. Nor are input validation (sortedness, embargo: the OCaml returns `Error` first),
`offset_ms`, refusal bookkeeping or the overlap diagnostic.

Proved: at most one admission per `(session, block)`; every admission is a buy on a
universe session, inside a block, ending strictly before the close; at most
`2 * |universe|` admissions, so at most 274 for the registered 137 sessions; and the
pass is causal: admissions from a prefix of the confirmations are a prefix of the
admissions from the whole input, unchanged by any later records.
-/

namespace Fabric.Pods.IbitAdmission

inductive Sign where
  | up
  | down
  deriving DecidableEq, Repr

inductive Block where
  | am
  | pm
  deriving DecidableEq, Repr

structure Confirmation where
  cid : Int
  decisionMs : Int
  sign : Sign
  deriving DecidableEq, Repr

structure Admission where
  conf : Confirmation
  session : Int
  block : Block
  deriving DecidableEq, Repr

/-- `Hl_flow_shock.et_day`, `Ibit_admit.block_of`, `Ibit_admit.session_close_ms`. -/
structure Calendar where
  etDay : Int → Int
  blockOf : Int → Option Block
  closeMs : Int → Int

def horizonLatencyMs : Int := 5_000
def horizonMs : Int := 720_000

def fitsBeforeClose (closeMs d : Int) : Bool := decide (d + horizonLatencyMs + horizonMs < closeMs)

def step (cal : Calendar) (u : List Int) (adm : List Admission) (c : Confirmation) :
    List Admission :=
  let d := cal.etDay c.decisionMs
  match c.sign with
  | .down => adm
  | .up =>
    if d ∈ u then
      match cal.blockOf c.decisionMs with
      | none => adm
      | some b =>
        if !fitsBeforeClose (cal.closeMs d) c.decisionMs then adm
        else if adm.any (fun a => a.session == d && a.block == b) then adm
        else ⟨c, d, b⟩ :: adm
    else adm

def admitted (cal : Calendar) (u : List Int) (cs : List Confirmation) : List Admission :=
  (cs.foldl (step cal u) []).reverse

def key (a : Admission) : Int × Block := (a.session, a.block)

/-- What every admission satisfies, checked when it was made. -/
def Sound (cal : Calendar) (u : List Int) (cs : List Confirmation) (a : Admission) : Prop :=
  a.conf ∈ cs ∧ a.conf.sign = .up ∧ a.session = cal.etDay a.conf.decisionMs ∧
  a.session ∈ u ∧ cal.blockOf a.conf.decisionMs = some a.block ∧
  a.conf.decisionMs + horizonLatencyMs + horizonMs < cal.closeMs a.session

theorem step_cases (cal : Calendar) (u : List Int) (adm : List Admission) (c : Confirmation) :
    step cal u adm c = adm ∨
    (∃ b, c.sign = .up ∧ cal.etDay c.decisionMs ∈ u ∧ cal.blockOf c.decisionMs = some b ∧
      c.decisionMs + horizonLatencyMs + horizonMs < cal.closeMs (cal.etDay c.decisionMs) ∧
      (cal.etDay c.decisionMs, b) ∉ adm.map key ∧
      step cal u adm c = ⟨c, cal.etDay c.decisionMs, b⟩ :: adm) := by
  unfold step
  cases hs : c.sign
  · simp only
    split
    · split
      · exact Or.inl rfl
      · rename_i b hb
        split
        · exact Or.inl rfl
        · split
          · exact Or.inl rfl
          · rename_i hfit hany
            refine Or.inr ⟨b, by simp, by assumption, hb, ?_, ?_, rfl⟩
            · simp [fitsBeforeClose] at hfit; omega
            · simp only [List.any_eq_true, Bool.and_eq_true, beq_iff_eq, not_exists,
                not_and] at hany
              simp only [List.mem_map, key, Prod.mk.injEq, not_exists, not_and]
              intro a _ h1 h2; exact hany a (by assumption) h1 h2
    · exact Or.inl rfl
  · exact Or.inl rfl

theorem fold_inv (cal : Calendar) (u : List Int) (S : List Confirmation) :
    ∀ (cs : List Confirmation) (acc : List Admission), (∀ c ∈ cs, c ∈ S) →
      (acc.map key).Nodup → (∀ a ∈ acc, Sound cal u S a) →
      ((cs.foldl (step cal u) acc).map key).Nodup ∧
      (∀ a ∈ cs.foldl (step cal u) acc, Sound cal u S a) ∧
      ∃ L, cs.foldl (step cal u) acc = L ++ acc
  | [], acc, _, hn, hs => ⟨hn, hs, [], rfl⟩
  | c :: cs, acc, hS, hn, hs => by
      simp only [List.foldl_cons]
      have hS' : ∀ c' ∈ cs, c' ∈ S := fun c' h => hS c' (List.mem_cons_of_mem _ h)
      rcases step_cases cal u acc c with h | ⟨b, hup, hu, hb, hfit, hnew, h⟩
      · rw [h]; exact fold_inv cal u S cs acc hS' hn hs
      · rw [h]
        have hn' : ((⟨c, cal.etDay c.decisionMs, b⟩ :: acc : List Admission).map key).Nodup := by
          simp only [List.map_cons, List.nodup_cons]
          exact ⟨hnew, hn⟩
        have hs' : ∀ a ∈ (⟨c, cal.etDay c.decisionMs, b⟩ :: acc : List Admission),
            Sound cal u S a := by
          intro a ha
          rcases List.mem_cons.mp ha with rfl | ha
          · exact ⟨hS c List.mem_cons_self, hup, rfl, hu, hb, hfit⟩
          · exact hs a ha
        obtain ⟨h1, h2, L, hL⟩ := fold_inv cal u S cs _ hS' hn' hs'
        exact ⟨h1, h2, L ++ [⟨c, cal.etDay c.decisionMs, b⟩], by rw [hL]; simp⟩

theorem keys_nodup (cal : Calendar) (u : List Int) (cs : List Confirmation) :
    ((admitted cal u cs).map key).Nodup := by
  have := (fold_inv cal u cs cs [] (fun _ h => h) List.nodup_nil (by simp)).1
  unfold admitted
  rw [List.map_reverse]
  unfold List.Nodup at *
  rw [List.pairwise_reverse]
  exact this.imp (fun h h' => h h'.symm)

theorem admitted_sound (cal : Calendar) (u : List Int) (cs : List Confirmation) :
    ∀ a ∈ admitted cal u cs, Sound cal u cs a := by
  have := (fold_inv cal u cs cs [] (fun _ h => h) List.nodup_nil (by simp)).2.1
  intro a ha
  exact this a (List.mem_reverse.mp ha)

def slots (u : List Int) : List (Int × Block) := u.flatMap (fun d => [(d, .am), (d, .pm)])

theorem slots_length (u : List Int) : (slots u).length = 2 * u.length := by
  induction u with
  | nil => rfl
  | cons d u ih => simp [slots] at *; omega

theorem length_le_two_per_session (cal : Calendar) (u : List Int) (cs : List Confirmation) :
    (admitted cal u cs).length ≤ 2 * u.length := by
  have hsub : (admitted cal u cs).map key ⊆ slots u := by
    intro k hk
    obtain ⟨a, ha, rfl⟩ := List.mem_map.mp hk
    have hu := (admitted_sound cal u cs a ha).2.2.2.1
    simp only [slots, List.mem_flatMap]
    refine ⟨a.session, hu, ?_⟩
    cases hb : a.block <;> simp [key, hb]
  have := List.Nodup.length_le_of_subset (keys_nodup cal u cs) hsub
  rw [List.length_map, slots_length] at this
  exact this

theorem registered_cap (cal : Calendar) (u : List Int) (cs : List Confirmation)
    (h : u.length = 137) : (admitted cal u cs).length ≤ 274 := by
  have := length_le_two_per_session cal u cs; omega

theorem inj_of_nodup_map {α β : Type} (f : α → β) :
    ∀ {l : List α}, (l.map f).Nodup → ∀ {a b : α}, a ∈ l → b ∈ l → f a = f b → a = b
  | [], _, _, _, ha, _, _ => absurd ha List.not_mem_nil
  | x :: l, hn, a, b, ha, hb, hab => by
      simp only [List.map_cons, List.nodup_cons, List.mem_map, not_exists, not_and] at hn
      rcases List.mem_cons.mp ha with rfl | ha' <;> rcases List.mem_cons.mp hb with rfl | hb'
      · rfl
      · exact absurd hab.symm (hn.1 b hb')
      · exact absurd hab (hn.1 a ha')
      · exact inj_of_nodup_map f hn.2 ha' hb' hab

theorem at_most_one_per_block (cal : Calendar) (u : List Int) (cs : List Confirmation)
    (a₁ a₂ : Admission) (h₁ : a₁ ∈ admitted cal u cs) (h₂ : a₂ ∈ admitted cal u cs)
    (hs : a₁.session = a₂.session) (hb : a₁.block = a₂.block) : a₁ = a₂ := by
  exact inj_of_nodup_map key (keys_nodup cal u cs) h₁ h₂ (by simp [key, hs, hb])

theorem causal_prefix (cal : Calendar) (u : List Int) (xs ys : List Confirmation) :
    admitted cal u xs <+: admitted cal u (xs ++ ys) := by
  obtain ⟨hn, hs, _⟩ := fold_inv cal u (xs ++ ys) xs []
    (fun c h => List.mem_append_left ys h) List.nodup_nil (by simp)
  obtain ⟨_, _, L, hL⟩ := fold_inv cal u (xs ++ ys) ys (xs.foldl (step cal u) [])
    (fun c h => List.mem_append_right xs h) hn hs
  unfold admitted
  rw [List.foldl_append, hL, List.reverse_append]
  exact List.prefix_append _ _

/-- A toy calendar: day `t / 1000`, AM below `500` within the day, close far away. -/
def toyCalendar : Calendar where
  etDay t := t / 1000
  blockOf t := if t % 1000 < 500 then some .am else some .pm
  closeMs d := d * 1000 + 10_000_000

/-- Three AM buys, one sell and one PM buy on a universe day, one buy off-universe:
the first AM buy and the PM buy are taken, nothing replaces them. -/
theorem toy_example :
    (admitted toyCalendar [7] [⟨1, 7_100, .up⟩, ⟨2, 7_200, .up⟩, ⟨3, 7_300, .down⟩,
      ⟨4, 7_400, .up⟩, ⟨5, 7_600, .up⟩, ⟨6, 8_100, .up⟩]).map (·.conf.cid) = [1, 5] := by
  decide +kernel

end Fabric.Pods.IbitAdmission
