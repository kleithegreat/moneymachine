/-!
# `F3_guard` enclosure soundness

Model of `subprojects/leveraged-etf/guard/f3_guard.ml` on `duet/w18-f3-input` (PR 18, 840e9e8;
`div` is unchanged since fa9ba6f).
Finite doubles are rationals, so every quantity here is a `Rat`.

`Expr` mirrors the constructors `exact`, `input`, `with_error`, `add`, `sub`, `neg`,
`mul` and `div`; each node carries the float `value` and `err` the OCaml code returned,
and `real` is the exact value over exact decimal inputs. `sum` is a left fold of `add`
from `exact 0.` and `mean` is `div (sum xs) (exact n)`, so both are `Expr` trees.

`Expr.Valid u eta` states, at every node, (1) the rounding model of `f3_guard.mli`,
`|fl(x op y) - (x op y)| <= u |fl(x op y)| + eta`, for the result `value`, and (2) that
the returned `err` is at least the exact propagation formula plus that rounding term.
`Expr.sound` proves that then `real` lies in `[value - err, value + err]`, and
`sign_positive_sound` / `sign_negative_sound` that `sign` can only return `Positive`
(`Negative`) when the exact value is positive (negative).

For `div`, `div_code_valid` proves (2) from (1): the `err` formula of fa9ba6f, which
multiplies the divisor's error by `|value| + eta`, evaluated in exact arithmetic,
dominates the exact-quotient formula, including when the quotient underflows.
`div_code_sound` is the resulting enclosure for one `div` node.

`sum_exact` (added in 840e9e8) takes a list, so it is stated apart from `Expr`:
`sum_exact_sound` proves that if each element encloses its exact value, and the two
`fsum` results (of the values and of the bounds) obey the rounding model, then the
bound `up (fsum errs + rounding value)` encloses the exact sum. That `fsum` is correctly
rounded is assumed, not proved; its overflow branch (NaN value, infinite bound) is a
non-finite float and not covered.

Not covered here: that the rounded arithmetic of `up` and of each bound formula
(including the rounded `|b.value| - b.err` divisor, which the `1 - 4 epsilon_float`
factor is meant to absorb) really produces an `err` meeting (2), non-finite floats, and
OCaml's own float semantics. `F3GuardFloat.lean` covers non-finite floats and the
rounded bound of `add`, `sub` and `sum_exact`.

History: at 238da67 `div` multiplied by `|value|` alone. `div_prior_formula_gap` keeps
the counterexample that led to the fix: `div (exact eta) (with_error 2. 1.875)` returned
`value = 0., err = 2 eta` (also run in OCaml), while an admissible exact quotient is
`eta / 0.125 = 8 eta`. `div_code_formula_sound_without_underflow` shows that the old
formula was only wrong when the quotient had an underflow error.
-/

namespace Fabric.Pods.F3Guard

/-- `x` lies within `e` of `v`. -/
def Encl (x v e : Rat) : Prop := v - e ≤ x ∧ x ≤ v + e

/-- `|a|` is `a` or `-a`. -/
theorem abs_split (a : Rat) : ∃ s, 0 ≤ s ∧ Rat.abs a = s ∧ (a = s ∨ a = -s) := by
  by_cases h : 0 ≤ a
  · exact ⟨a, h, Rat.abs_of_nonneg h, Or.inl rfl⟩
  · have h' : a ≤ 0 := by grind
    exact ⟨-a, by grind, Rat.abs_of_nonpos h', Or.inr (by grind)⟩

/-- `xy - ab = (x-a)(y-b) + a(y-b) + b(x-a)`; the bound `mul` propagates. -/
theorem encl_mul {x a ea y b eb : Rat} (hx : Encl x a ea) (hy : Encl y b eb) :
    Encl (x * y) (a * b) (Rat.abs a * eb + Rat.abs b * ea + ea * eb) := by
  obtain ⟨sa, hsa, hab, hsign_a⟩ := abs_split a
  obtain ⟨sb, hsb, hbb, hsign_b⟩ := abs_split b
  rw [hab, hbb]
  obtain ⟨hx1, hx2⟩ := hx
  obtain ⟨hy1, hy2⟩ := hy
  have h1 := Rat.mul_nonneg (a := ea - (x - a)) (b := eb + (y - b)) (by grind) (by grind)
  have h2 := Rat.mul_nonneg (a := ea + (x - a)) (b := eb - (y - b)) (by grind) (by grind)
  have h3 := Rat.mul_nonneg (a := ea - (x - a)) (b := eb - (y - b)) (by grind) (by grind)
  have h4 := Rat.mul_nonneg (a := ea + (x - a)) (b := eb + (y - b)) (by grind) (by grind)
  have h5 := Rat.mul_nonneg (a := sa) (b := eb - (y - b)) hsa (by grind)
  have h6 := Rat.mul_nonneg (a := sa) (b := eb + (y - b)) hsa (by grind)
  have h7 := Rat.mul_nonneg (a := sb) (b := ea - (x - a)) hsb (by grind)
  have h8 := Rat.mul_nonneg (a := sb) (b := ea + (x - a)) hsb (by grind)
  rcases hsign_a with rfl | rfl <;> rcases hsign_b with rfl | rfl <;> constructor <;> grind

/-- `|N/y| <= M/d` when `|N| <= M` and `|y| >= d > 0`. -/
theorem div_core {N M y d : Rat} (hN1 : -M ≤ N) (hN2 : N ≤ M) (hd : 0 < d)
    (hy : d ≤ y ∨ y ≤ -d) : -(M / d) ≤ N / y ∧ N / y ≤ M / d := by
  have hM : 0 ≤ M := by grind
  have hdne : d ≠ 0 := by grind
  have hyne : y ≠ 0 := by grind
  have hw : M / d * d = M := Rat.div_mul_cancel hdne
  have hz : N / y * y = N := Rat.div_mul_cancel hyne
  have hw0 : 0 ≤ M / d := by
    rw [Rat.div_def]
    exact Rat.mul_nonneg hM (Rat.le_of_lt (Rat.inv_pos.mpr hd))
  generalize M / d = w at *
  generalize N / y = z at *
  rcases hy with hy | hy
  · have hp : 0 < y := by grind
    have hwy := Rat.mul_le_mul_of_nonneg_left (a := d) (b := y) hy hw0
    constructor
    · by_cases h : z < -w
      · have := Rat.mul_lt_mul_of_pos_right (a := 0) (b := -w - z) (by grind) hp
        grind
      · grind
    · by_cases h : w < z
      · have := Rat.mul_lt_mul_of_pos_right (a := 0) (b := z - w) (by grind) hp
        grind
      · grind
  · have hp : 0 < -y := by grind
    have hwy := Rat.mul_le_mul_of_nonneg_left (a := d) (b := -y) (by grind) hw0
    constructor
    · by_cases h : z < -w
      · have := Rat.mul_lt_mul_of_pos_right (a := 0) (b := -w - z) (by grind) hp
        grind
      · grind
    · by_cases h : w < z
      · have := Rat.mul_lt_mul_of_pos_right (a := 0) (b := z - w) (by grind) hp
        grind
      · grind

/-- The exact-quotient bound `(ea + |a/b| eb) / (|b| - eb)`; the divisor never
encloses zero because `div` raises unless `|b| - eb > 0`. -/
theorem encl_div {x a ea y b eb : Rat} (hx : Encl x a ea) (hy : Encl y b eb)
    (hb : eb < Rat.abs b) :
    Encl (x / y) (a / b) ((ea + Rat.abs (a / b) * eb) / (Rat.abs b - eb)) := by
  obtain ⟨hx1, hx2⟩ := hx
  obtain ⟨hy1, hy2⟩ := hy
  obtain ⟨sb, hsb, hbb, hsign_b⟩ := abs_split b
  obtain ⟨sr, hsr, hrr, hsign_r⟩ := abs_split (a / b)
  rw [hbb] at hb ⊢
  rw [hrr]
  have hbne : b ≠ 0 := by grind
  have hrb : a / b * b = a := Rat.div_mul_cancel hbne
  have hyd : sb - eb ≤ y ∨ y ≤ -(sb - eb) := by grind
  have hyne : y ≠ 0 := by grind
  have hxy : x / y * y = x := Rat.div_mul_cancel hyne
  have h5 := Rat.mul_nonneg (a := sr) (b := eb - (y - b)) hsr (by grind)
  have h6 := Rat.mul_nonneg (a := sr) (b := eb + (y - b)) hsr (by grind)
  have hN : -(ea + sr * eb) ≤ x - a / b * y ∧ x - a / b * y ≤ ea + sr * eb := by
    generalize a / b = r at *
    rcases hsign_r with rfl | rfl <;> constructor <;> grind
  have hq := div_core hN.1 hN.2 (by grind : (0:Rat) < sb - eb) hyd
  have hid : (x - a / b * y) / y = x / y - a / b := by
    have := Rat.div_mul_cancel (a := x - a / b * y) hyne
    generalize (x - a / b * y) / y = q at *
    generalize x / y = z at *
    generalize a / b = r at *
    have hp : (q - (z - r)) * y = 0 := by grind
    rcases Rat.mul_eq_zero.mp hp with h | h <;> grind
  rw [hid] at hq
  constructor <;> grind

theorem encl_add {x a ea y b eb : Rat} (hx : Encl x a ea) (hy : Encl y b eb) :
    Encl (x + y) (a + b) (ea + eb) := by
  obtain ⟨_, _⟩ := hx; obtain ⟨_, _⟩ := hy; constructor <;> grind

theorem encl_sub {x a ea y b eb : Rat} (hx : Encl x a ea) (hy : Encl y b eb) :
    Encl (x - y) (a - b) (ea + eb) := by
  obtain ⟨_, _⟩ := hx; obtain ⟨_, _⟩ := hy; constructor <;> grind

theorem encl_trans {x r e₁ v e₂ e : Rat} (h₁ : Encl x r e₁) (h₂ : Encl r v e₂)
    (he : e₁ + e₂ ≤ e) : Encl x v e := by
  obtain ⟨_, _⟩ := h₁; obtain ⟨_, _⟩ := h₂; constructor <;> grind

theorem Encl.refl0 (x : Rat) : Encl x x 0 := by constructor <;> grind

/-- The `f3_guard.mli` rounding model for a float result `v` of an exact operation. -/
def Rounded (u eta exact v : Rat) : Prop := Encl exact v (u * Rat.abs v + eta)

/-- A guarded computation as the OCaml constructors build it. -/
inductive Expr where
  | exact (v : Rat)
  | input (d v e : Rat)
  | withError (x v e : Rat)
  | add (a b : Expr) (v e : Rat)
  | sub (a b : Expr) (v e : Rat)
  | neg (a : Expr)
  | mul (a b : Expr) (v e : Rat)
  | div (a b : Expr) (v e : Rat)

namespace Expr

def value : Expr → Rat
  | exact v | input _ v _ | withError _ v _ => v
  | add _ _ v _ | sub _ _ v _ | mul _ _ v _ | div _ _ v _ => v
  | neg a => -a.value

def err : Expr → Rat
  | exact _ => 0
  | input _ _ e | withError _ _ e => e
  | add _ _ _ e | sub _ _ _ e | mul _ _ _ e | div _ _ _ e => e
  | neg a => a.err

def real : Expr → Rat
  | exact v => v
  | input d _ _ => d
  | withError x _ _ => x
  | add a b _ _ => a.real + b.real
  | sub a b _ _ => a.real - b.real
  | neg a => -a.real
  | mul a b _ _ => a.real * b.real
  | div a b _ _ => a.real / b.real

def Valid (u eta : Rat) : Expr → Prop
  | exact _ => True
  | input d v e => Rounded u eta d v ∧ u * Rat.abs v + eta ≤ e
  | withError x v e => Encl x v e
  | add a b v e => a.Valid u eta ∧ b.Valid u eta ∧ Rounded u eta (a.value + b.value) v ∧
      a.err + b.err + (u * Rat.abs v + eta) ≤ e
  | sub a b v e => a.Valid u eta ∧ b.Valid u eta ∧ Rounded u eta (a.value - b.value) v ∧
      a.err + b.err + (u * Rat.abs v + eta) ≤ e
  | neg a => a.Valid u eta
  | mul a b v e => a.Valid u eta ∧ b.Valid u eta ∧ Rounded u eta (a.value * b.value) v ∧
      Rat.abs a.value * b.err + Rat.abs b.value * a.err + a.err * b.err +
        (u * Rat.abs v + eta) ≤ e
  | div a b v e => a.Valid u eta ∧ b.Valid u eta ∧ b.err < Rat.abs b.value ∧
      Rounded u eta (a.value / b.value) v ∧
      (a.err + Rat.abs (a.value / b.value) * b.err) / (Rat.abs b.value - b.err) +
        (u * Rat.abs v + eta) ≤ e

theorem sound {u eta : Rat} : ∀ t : Expr, t.Valid u eta → Encl t.real t.value t.err
  | exact v, _ => by simp only [real, value, err, Encl]; constructor <;> grind
  | input d v e, ⟨hr, he⟩ => encl_trans (Encl.refl0 d) hr (by simp only [err]; grind)
  | withError _ _ _, h => h
  | add a b v e, ⟨ha, hb, hr, he⟩ => encl_trans (encl_add (sound a ha) (sound b hb)) hr he
  | sub a b v e, ⟨ha, hb, hr, he⟩ => encl_trans (encl_sub (sound a ha) (sound b hb)) hr he
  | neg a, ha => by
      obtain ⟨_, _⟩ := sound a ha
      simp only [real, value, err, Encl]; constructor <;> grind
  | mul a b v e, ⟨ha, hb, hr, he⟩ => encl_trans (encl_mul (sound a ha) (sound b hb)) hr he
  | div a b v e, ⟨ha, hb, hd, hr, he⟩ =>
      encl_trans (encl_div (sound a ha) (sound b hb) hd) hr he

end Expr

inductive Sign where
  | positive
  | withinGuard
  | negative
  deriving DecidableEq, Repr

/-- `F3_guard.sign` on finite floats. -/
def sign (value err : Rat) : Sign :=
  if err < value then .positive else if err < -value then .negative else .withinGuard

/-- `sign = Positive` certifies a positive exact value. `greater a b` is this on `sub`. -/
theorem sign_positive_sound {u eta : Rat} {t : Expr} (ht : t.Valid u eta)
    (hs : sign t.value t.err = .positive) : 0 < t.real := by
  obtain ⟨h1, _⟩ := Expr.sound t ht
  unfold sign at hs
  split at hs
  · grind
  · split at hs <;> cases hs

theorem sign_negative_sound {u eta : Rat} {t : Expr} (ht : t.Valid u eta)
    (hs : sign t.value t.err = .negative) : t.real < 0 := by
  obtain ⟨_, h2⟩ := Expr.sound t ht
  unfold sign at hs
  split at hs
  · cases hs
  · split at hs
    · grind
    · cases hs

/-- `up` in exact arithmetic: `x (1 + 8 epsilon_float) + eta`, `epsilon_float = 2u`. -/
def upExact (u eta z : Rat) : Rat := z * (1 + 16 * u) + eta

/-- The `err` that `F3_guard.div` computes at fa9ba6f, in exact arithmetic (rounding of
the bound computation itself ignored). -/
def codeDivErr (u eta ea eb bv v : Rat) : Rat :=
  upExact u eta ((ea + (Rat.abs v + eta) * eb) / ((Rat.abs bv - eb) * (1 - 8 * u)) +
    (u * Rat.abs v + eta))

/-- The `err` that `F3_guard.div` computed at 238da67, before the fix. -/
def priorDivErr (u eta ea eb bv v : Rat) : Rat :=
  upExact u eta ((ea + Rat.abs v * eb) / ((Rat.abs bv - eb) * (1 - 8 * u)) +
    (u * Rat.abs v + eta))

/-- `u = epsilon_float / 2`. -/
def unitRoundoff : Rat := 1 / 2 ^ 53
/-- `eta = Float.succ 0.`. -/
def minSubnormal : Rat := 1 / 2 ^ 1074

/-- Inputs valid under the model and a rounding-model result `0` (IEEE ties-to-even
gives exactly this for `eta / 2`), yet the 238da67 bound misses the exact quotient. -/
theorem div_prior_formula_gap :
    let u := unitRoundoff
    let eta := minSubnormal
    let a := Expr.exact eta
    let b := Expr.withError (1 / 8) 2 (15 / 8)
    let e := priorDivErr u eta a.err b.err b.value 0
    a.Valid u eta ∧ b.Valid u eta ∧ b.err < Rat.abs b.value ∧
    Rounded u eta (a.value / b.value) 0 ∧
    ¬ Encl (Expr.div a b 0 e).real (Expr.div a b 0 e).value (Expr.div a b 0 e).err := by
  refine ⟨trivial, ?_, ?_, ?_, ?_⟩
  · simp only [Expr.Valid, Encl]; constructor <;> decide +kernel
  · simp only [Expr.err, Expr.value]; decide +kernel
  · simp only [Rounded, Encl, Expr.value]; constructor <;> decide +kernel
  · simp only [Expr.real, Expr.value, Expr.err, Encl, priorDivErr, upExact]
    decide +kernel

/-- The fa9ba6f bound on the same inputs does enclose that quotient. -/
theorem div_code_formula_closes_gap :
    let u := unitRoundoff
    let eta := minSubnormal
    let a := Expr.exact eta
    let b := Expr.withError (1 / 8) 2 (15 / 8)
    let e := codeDivErr u eta a.err b.err b.value 0
    Encl (Expr.div a b 0 e).real (Expr.div a b 0 e).value (Expr.div a b 0 e).err := by
  simp only [Expr.real, Expr.value, Expr.err, Encl, codeDivErr, upExact]
  constructor <;> decide +kernel

theorem div_le_div_of_cross {L R d k : Rat} (hd : 0 < d) (hk : 0 < k)
    (h : L * k ≤ R) : L / d ≤ R / (d * k) := by
  have hdk : 0 < d * k := by
    have := Rat.mul_lt_mul_of_pos_right (a := 0) (b := d) hd hk; grind
  have hX := Rat.div_mul_cancel (a := L) (b := d) (by grind)
  have hY := Rat.div_mul_cancel (a := R) (b := d * k) (by grind)
  generalize L / d = X at *
  generalize R / (d * k) = Y at *
  by_cases hXY : Y < X
  · have h1 := Rat.mul_lt_mul_of_pos_right (a := 0) (b := X - Y) (by grind) hdk
    have h2 : X * d * k = L * k := by grind
    grind
  · grind

/-- Without the `eta` term (no underflow in the quotient) and `u <= 1/16`, the code's
formula with `|value|` dominates the exact-quotient formula that `Valid` asks for. -/
theorem div_code_formula_sound_without_underflow {u ea eb av bv v : Rat}
    (hu0 : 0 ≤ u) (hu : u ≤ 1 / 16) (hea : 0 ≤ ea) (heb : 0 ≤ eb)
    (hd : eb < Rat.abs bv) (hr : Encl (av / bv) v (u * Rat.abs v)) :
    (ea + Rat.abs (av / bv) * eb) / (Rat.abs bv - eb) ≤
      (ea + Rat.abs v * eb) / ((Rat.abs bv - eb) * (1 - 8 * u)) := by
  obtain ⟨sr, hsr, hrr, hsign_r⟩ := abs_split (av / bv)
  obtain ⟨sv, hsv, hvv, hsign_v⟩ := abs_split v
  rw [hrr, hvv]
  rw [hvv] at hr
  obtain ⟨hr1, hr2⟩ := hr
  generalize av / bv = r at *
  have hsr_le : sr ≤ sv * (1 + u) := by
    rcases hsign_r with rfl | rfl <;> rcases hsign_v with rfl | rfl <;>
      have := Rat.mul_nonneg hu0 hsv <;> grind
  have h1 := Rat.mul_le_mul_of_nonneg_left hsr_le heb
  have h2 := Rat.mul_nonneg (Rat.mul_nonneg hu0 hsv) heb
  have h3 := Rat.mul_nonneg (Rat.mul_nonneg hu0 hu0) (Rat.mul_nonneg hsv heb)
  have h4 := Rat.mul_nonneg hu0 hea
  have h5 := Rat.mul_nonneg (Rat.mul_nonneg hu0 hu0) hea
  have h7 := Rat.mul_nonneg hsv heb
  apply div_le_div_of_cross (by grind) (by grind)
  have h8 := Rat.mul_le_mul_of_nonneg_left h1 (c := 1 - 8 * u) (by grind)
  grind

/-- `N / d >= 0` for `N >= 0 < d`. -/
theorem div_nonneg' {N d : Rat} (hN : 0 ≤ N) (hd : 0 < d) : 0 ≤ N / d := by
  rw [Rat.div_def]
  exact Rat.mul_nonneg hN (Rat.le_of_lt (Rat.inv_pos.mpr hd))

/-- If `|a/b| <= w (1 + u)` and `u <= 1/16`, the formula with `w` in place of `|a/b|`,
divided by `1 - 8u`, dominates the exact-quotient formula. -/
theorem div_formula_dominated {u ea eb av bv w : Rat}
    (hu0 : 0 ≤ u) (hu : u ≤ 1 / 16) (hea : 0 ≤ ea) (heb : 0 ≤ eb) (hw : 0 ≤ w)
    (hd : eb < Rat.abs bv) (hr : Rat.abs (av / bv) ≤ w * (1 + u)) :
    (ea + Rat.abs (av / bv) * eb) / (Rat.abs bv - eb) ≤
      (ea + w * eb) / ((Rat.abs bv - eb) * (1 - 8 * u)) := by
  have h1 := Rat.mul_le_mul_of_nonneg_left hr heb
  have h2 := Rat.mul_nonneg (Rat.mul_nonneg hu0 hw) heb
  have h3 := Rat.mul_nonneg (Rat.mul_nonneg hu0 hu0) (Rat.mul_nonneg hw heb)
  have h4 := Rat.mul_nonneg hu0 hea
  have h7 := Rat.mul_nonneg hw heb
  apply div_le_div_of_cross (by grind) (by grind)
  have h8 := Rat.mul_le_mul_of_nonneg_left h1 (c := 1 - 8 * u) (by grind)
  grind

/-- Under the rounding model, `|a/b| <= (|value| + eta)(1 + u)`, so the fa9ba6f formula
dominates the exact-quotient formula, with or without underflow. -/
theorem div_code_formula_sound {u eta ea eb av bv v : Rat}
    (hu0 : 0 ≤ u) (hu : u ≤ 1 / 16) (heta : 0 ≤ eta) (hea : 0 ≤ ea) (heb : 0 ≤ eb)
    (hd : eb < Rat.abs bv) (hr : Rounded u eta (av / bv) v) :
    (ea + Rat.abs (av / bv) * eb) / (Rat.abs bv - eb) ≤
      (ea + (Rat.abs v + eta) * eb) / ((Rat.abs bv - eb) * (1 - 8 * u)) := by
  have hv := Rat.abs_nonneg (x := v)
  apply div_formula_dominated hu0 hu hea heb (by grind) hd
  obtain ⟨sr, hsr, hrr, hsign_r⟩ := abs_split (av / bv)
  obtain ⟨sv, hsv, hvv, hsign_v⟩ := abs_split v
  rw [hrr, hvv]
  simp only [Rounded, Encl] at hr
  rw [hvv] at hr
  obtain ⟨hr1, hr2⟩ := hr
  generalize av / bv = r at *
  have := Rat.mul_nonneg hu0 heta
  rcases hsign_r with rfl | rfl <;> rcases hsign_v with rfl | rfl <;>
    have := Rat.mul_nonneg hu0 hsv <;> grind

/-- A `div` node built by fa9ba6f satisfies `Valid` whenever its operands do, the
divisor is bounded away from zero (otherwise `div` raises) and the quotient obeys the
rounding model. -/
theorem div_code_valid {u eta v : Rat} {a b : Expr}
    (hu0 : 0 ≤ u) (hu : u ≤ 1 / 16) (heta : 0 ≤ eta)
    (ha : a.Valid u eta) (hb : b.Valid u eta) (hd : b.err < Rat.abs b.value)
    (hr : Rounded u eta (a.value / b.value) v) :
    (Expr.div a b v (codeDivErr u eta a.err b.err b.value v)).Valid u eta := by
  have hea : 0 ≤ a.err := by have := Expr.sound a ha; simp only [Encl] at this; grind
  have heb : 0 ≤ b.err := by have := Expr.sound b hb; simp only [Encl] at this; grind
  refine ⟨ha, hb, hd, hr, ?_⟩
  have hF := div_code_formula_sound hu0 hu heta hea heb hd hr
  have hv := Rat.abs_nonneg (x := v)
  have hE0 : 0 ≤ (a.err + Rat.abs (a.value / b.value) * b.err) /
      (Rat.abs b.value - b.err) :=
    div_nonneg' (by have := Rat.abs_nonneg (x := a.value / b.value)
                    have := Rat.mul_nonneg this heb; grind) (by grind)
  simp only [codeDivErr, upExact]
  generalize (a.err + (Rat.abs v + eta) * b.err) /
    ((Rat.abs b.value - b.err) * (1 - 8 * u)) = F at *
  generalize (a.err + Rat.abs (a.value / b.value) * b.err) /
    (Rat.abs b.value - b.err) = E at *
  have := Rat.mul_nonneg hu0 hv
  have := Rat.mul_nonneg (by grind : 0 ≤ F + (u * Rat.abs v + eta)) hu0
  grind

/-- The enclosure for one fa9ba6f `div` node. -/
theorem div_code_sound {u eta v : Rat} {a b : Expr}
    (hu0 : 0 ≤ u) (hu : u ≤ 1 / 16) (heta : 0 ≤ eta)
    (ha : a.Valid u eta) (hb : b.Valid u eta) (hd : b.err < Rat.abs b.value)
    (hr : Rounded u eta (a.value / b.value) v) :
    Encl (a.real / b.real) v (codeDivErr u eta a.err b.err b.value v) :=
  Expr.sound (Expr.div a b v _) (div_code_valid hu0 hu heta ha hb hd hr)

/-- Sum of a list of rationals. -/
def lsum : List Rat → Rat
  | [] => 0
  | x :: xs => x + lsum xs

/-- Element-wise enclosures add up, like a chain of `encl_add`. -/
theorem encl_lsum : ∀ xs : List (Rat × Rat × Rat), (∀ p ∈ xs, Encl p.1 p.2.1 p.2.2) →
    Encl (lsum (xs.map (·.1))) (lsum (xs.map (·.2.1))) (lsum (xs.map (·.2.2)))
  | [], _ => by simp only [List.map, lsum, Encl]; constructor <;> grind
  | p :: ps, h => by
      simp only [List.map, lsum]
      exact encl_add (h p (by simp)) (encl_lsum ps (fun q hq => h q (by simp [hq])))

/-- `sum_exact` at 840e9e8 on finite inputs: elements are `(real, value, err)`, `v` is
the `fsum` of the values and `f` the `fsum` of the bounds, each within the rounding
model. Then `up (f + rounding v)`, in exact arithmetic, encloses the exact sum. -/
theorem sum_exact_sound {u eta v f : Rat} (xs : List (Rat × Rat × Rat))
    (hu0 : 0 ≤ u) (heta : 0 ≤ eta) (hf0 : 0 ≤ f)
    (hx : ∀ p ∈ xs, Encl p.1 p.2.1 p.2.2)
    (hv : Rounded u eta (lsum (xs.map (·.2.1))) v)
    (hf : Rounded u eta (lsum (xs.map (·.2.2))) f) :
    Encl (lsum (xs.map (·.1))) v (upExact u eta (f + (u * Rat.abs v + eta))) := by
  apply encl_trans (encl_lsum xs hx) hv
  simp only [Rounded, Encl] at hf
  rw [Rat.abs_of_nonneg hf0] at hf
  generalize lsum (xs.map (·.2.2)) = E at *
  obtain ⟨_, hf2⟩ := hf
  have hav := Rat.abs_nonneg (x := v)
  have h1 := Rat.mul_nonneg hu0 hav
  have h2 := Rat.mul_nonneg hu0 hf0
  simp only [upExact]
  clear hx hv
  have hr0 : 0 ≤ u * Rat.abs v + eta := by grind
  generalize u * Rat.abs v + eta = r at *
  have h3 := Rat.mul_nonneg hr0 hu0
  have hexp : (f + r) * (1 + 16 * u) = f + r + 16 * (u * f) + 16 * (r * u) := by grind
  rw [hexp]
  grind

end Fabric.Pods.F3Guard
