import Fabric.Pods.F3Guard

/-!
# `F3_guard` with non-finite floats and a rounded bound computation

Model of `subprojects/leveraged-etf/guard/f3_guard.ml` on `duet/w18-f3-input` (PR 18, 840e9e8).
`F3Guard.lean` treats every double as a finite rational. This file covers the two
parts it leaves open.

Non-finite floats. `F` is a double: a finite rational, `+inf`, `-inf` or NaN, with
IEEE rules for `+`, `*`, `/`, `abs` and `<` (every comparison with NaN is false).
Rounding of a finite exact result is a parameter `rnd : Rat → F`, which may overflow
to an infinity, so these theorems hold for any rounding. They show that a NaN or
infinite operand bound, or a NaN or infinite result value, makes the node's bound
non-finite (`add`/`sub`, `mul`, `div`, `input`, `sum_exact`), that `sign` then returns
`Within_guard`, and that `sum_exact`'s overflow branch (`nan`, `infinity`) does too.
So a certified sign always comes with a finite value and bound, where `F3Guard.lean`
applies (`sign_fin`).

Rounded bound computation. `AddDown` and `MulDown` are the round-to-nearest facts
used, stated as named hypotheses about each float operation, not proved from the
IEEE bit format: a finite sum of two non-negative doubles is at least
`(x + y)(1 - u)` (no underflow error, since a subnormal sum of doubles is exact), and a
finite product is at least `xy(1 - u) - eta/2`. `FsumDown` is the same for the
correctly rounded `fsum` of the bounds (Shewchuk's algorithm), also assumed. Under
these, `add_code_valid` and `sub_code_valid` prove that the bound the code computes
in floats for `add` and `sub` meets `Valid`, and `sum_exact_code_sound` that the
float bound of `sum_exact` encloses the exact sum.

Not covered: the rounded bound computation of `input`, `mul` and `div` (for subnormal
values the code's bound can be below the `Valid` formula, which uses the looser
`u |v| + eta` rounding model, so these need a sharper model than `Valid`), leaves whose
value is non-finite (`exact`, `with_error`), signed zeros, and that `fsum` is
correctly rounded.
-/

namespace Fabric.Pods.F3GuardFloat

open Fabric.Pods.F3Guard

/-- A double. -/
inductive F where
  | fin (r : Rat)
  | pinf
  | ninf
  | nan
  deriving DecidableEq

namespace F

def isFinite : F → Bool
  | fin _ => true
  | _ => false

/-- IEEE `<`; false whenever either side is NaN. -/
def lt : F → F → Bool
  | fin a, fin b => decide (a < b)
  | fin _, pinf | ninf, fin _ | ninf, pinf => true
  | _, _ => false

def neg : F → F
  | fin a => fin (-a)
  | pinf => ninf
  | ninf => pinf
  | nan => nan

def abs : F → F
  | fin a => fin (Rat.abs a)
  | nan => nan
  | _ => pinf

/-- The infinity with the sign of `a`, or NaN for `0` (`0 * inf`). -/
def infBy (a : Rat) (pos : Bool) : F :=
  if a = 0 then nan else if (0 < a) = pos then pinf else ninf

def add (rnd : Rat → F) : F → F → F
  | fin a, fin b => rnd (a + b)
  | nan, _ | _, nan => nan
  | pinf, ninf | ninf, pinf => nan
  | pinf, _ | _, pinf => pinf
  | ninf, _ | _, ninf => ninf

def mul (rnd : Rat → F) : F → F → F
  | fin a, fin b => rnd (a * b)
  | nan, _ | _, nan => nan
  | fin a, pinf | pinf, fin a => infBy a true
  | fin a, ninf | ninf, fin a => infBy a false
  | pinf, pinf | ninf, ninf => pinf
  | pinf, ninf | ninf, pinf => ninf

def div (rnd : Rat → F) : F → F → F
  | fin a, fin b => if b = 0 then infBy a true else rnd (a / b)
  | nan, _ | _, nan => nan
  | fin _, pinf | fin _, ninf => fin 0
  | pinf, fin b => if 0 ≤ b then pinf else ninf
  | ninf, fin b => if 0 ≤ b then ninf else pinf
  | _, _ => nan

end F

open F

/-- `F3_guard.sign`. -/
def sign (value err : F) : Sign :=
  if F.lt err value && err.isFinite then .positive
  else if F.lt err value.neg && err.isFinite then .negative
  else .withinGuard

section Ops
variable (rnd : Rat → F) (u eta : Rat)

/-- `up x`: NaN becomes infinity, else `x * (1 + 8 epsilon_float) + eta`. -/
def up (x : F) : F :=
  if x = nan then pinf else add rnd (mul rnd x (fin (1 + 16 * u))) (fin eta)

/-- `rounding v = u * |v| + eta`. -/
def rounding (v : F) : F := add rnd (mul rnd (fin u) v.abs) (fin eta)

/-- The bound of `add` and `sub` (and of `sum_exact`, with `ea` the `fsum` of the
bounds and `eb = 0`). -/
def addErr (ea eb v : F) : F := up rnd u eta (add rnd (add rnd ea eb) (rounding rnd u eta v))

def mulErr (av ea bv eb v : F) : F :=
  up rnd u eta (add rnd (add rnd (add rnd (mul rnd av.abs eb) (mul rnd bv.abs ea))
    (mul rnd ea eb)) (rounding rnd u eta v))

/-- `prop` of `div` at fa9ba6f, with `d = |b.value| - b.err` and `k = 1 - 4 eps`. -/
def divErr (ea eb d v : F) : F :=
  up rnd u eta (add rnd
    (div rnd (add rnd ea (mul rnd (add rnd v.abs (fin eta)) eb))
      (mul rnd d (fin (1 - 8 * u))))
    (rounding rnd u eta v))

def inputErr (v : F) : F := up rnd u eta (mul rnd (fin u) v.abs)

end Ops

theorem add_nf_left {rnd : Rat → F} {x : F} (y : F) (hx : x.isFinite = false) :
    (add rnd x y).isFinite = false := by
  cases x <;> cases y <;> simp_all [add, isFinite]

theorem add_nf_right {rnd : Rat → F} (x : F) {y : F} (hy : y.isFinite = false) :
    (add rnd x y).isFinite = false := by
  cases x <;> cases y <;> simp_all [add, isFinite]

theorem infBy_nf (a : Rat) (p : Bool) : (infBy a p).isFinite = false := by
  unfold infBy; split
  · rfl
  · split <;> rfl

theorem mul_nf_left {rnd : Rat → F} {x : F} (y : F) (hx : x.isFinite = false) :
    (mul rnd x y).isFinite = false := by
  cases x <;> cases y <;> first | rfl | exact infBy_nf _ _ | simp [isFinite] at hx

theorem mul_nf_right {rnd : Rat → F} (x : F) {y : F} (hy : y.isFinite = false) :
    (mul rnd x y).isFinite = false := by
  cases x <;> cases y <;> first | rfl | exact infBy_nf _ _ | simp [isFinite] at hy

theorem div_nf_left {rnd : Rat → F} {x : F} (y : F) (hx : x.isFinite = false) :
    (div rnd x y).isFinite = false := by
  cases x <;> cases y <;>
    first | rfl | (simp only [div]; split <;> rfl) | simp [isFinite] at hx

theorem abs_nf {x : F} (hx : x.isFinite = false) : x.abs.isFinite = false := by
  cases x <;> simp_all [F.abs, isFinite]

theorem up_nf {rnd : Rat → F} {u eta : Rat} {x : F} (hx : x.isFinite = false) :
    (up rnd u eta x).isFinite = false := by
  unfold up; split
  · rfl
  · exact add_nf_left _ (mul_nf_left _ hx)

theorem rounding_nf {rnd : Rat → F} {u eta : Rat} {v : F} (hv : v.isFinite = false) :
    (rounding rnd u eta v).isFinite = false :=
  add_nf_left _ (mul_nf_right _ (abs_nf hv))

/-- `add`/`sub`/`sum_exact`: a non-finite value or operand bound gives a non-finite bound. -/
theorem addErr_nf {rnd : Rat → F} {u eta : Rat} {ea eb v : F}
    (h : v.isFinite = false ∨ ea.isFinite = false ∨ eb.isFinite = false) :
    (addErr rnd u eta ea eb v).isFinite = false := by
  apply up_nf
  rcases h with h | h | h
  · exact add_nf_right _ (rounding_nf h)
  · exact add_nf_left _ (add_nf_left _ h)
  · exact add_nf_left _ (add_nf_right _ h)

theorem mulErr_nf {rnd : Rat → F} {u eta : Rat} {av ea bv eb v : F}
    (h : v.isFinite = false ∨ av.isFinite = false ∨ ea.isFinite = false ∨
      bv.isFinite = false ∨ eb.isFinite = false) :
    (mulErr rnd u eta av ea bv eb v).isFinite = false := by
  apply up_nf
  rcases h with h | h | h | h | h
  · exact add_nf_right _ (rounding_nf h)
  · exact add_nf_left _ (add_nf_left _ (add_nf_left _ (mul_nf_left _ (abs_nf h))))
  · exact add_nf_left _ (add_nf_left _ (add_nf_right _ (mul_nf_right _ h)))
  · exact add_nf_left _ (add_nf_left _ (add_nf_right _ (mul_nf_left _ (abs_nf h))))
  · exact add_nf_left _ (add_nf_left _ (add_nf_left _ (mul_nf_right _ h)))

theorem divErr_nf {rnd : Rat → F} {u eta : Rat} {ea eb d v : F}
    (h : v.isFinite = false ∨ ea.isFinite = false ∨ eb.isFinite = false) :
    (divErr rnd u eta ea eb d v).isFinite = false := by
  apply up_nf
  rcases h with h | h | h
  · exact add_nf_right _ (rounding_nf h)
  · exact add_nf_left _ (div_nf_left _ (add_nf_left _ h))
  · exact add_nf_left _ (div_nf_left _ (add_nf_right _ (mul_nf_right _ h)))

theorem inputErr_nf {rnd : Rat → F} {u eta : Rat} {v : F} (h : v.isFinite = false) :
    (inputErr rnd u eta v).isFinite = false :=
  up_nf (mul_nf_right _ (abs_nf h))

/-- A non-finite bound never certifies a sign. -/
theorem sign_nf_err (v : F) {e : F} (he : e.isFinite = false) : sign v e = .withinGuard := by
  simp [sign, he]

/-- A NaN value never certifies a sign. -/
theorem sign_nan_value (e : F) : sign nan e = .withinGuard := by
  cases e <;> simp [sign, F.lt, F.neg]

/-- `sum_exact`'s overflow branch returns `{ value = nan; err = infinity }`. -/
theorem sum_exact_overflow : sign nan pinf = .withinGuard := sign_nan_value _

/-- On finite doubles `sign` is the rational `F3Guard.sign`. -/
theorem sign_fin (v e : Rat) : sign (fin v) (fin e) = F3Guard.sign v e := by
  simp only [sign, F3Guard.sign, F.lt, F.neg, isFinite, Bool.and_true, decide_eq_true_eq]

/-- A certified sign of an `add`/`sub` node: its value, both operand bounds and its own
bound are finite, so the rational theorems of `F3Guard.lean` apply. -/
theorem add_sign_certified {rnd : Rat → F} {u eta : Rat} {ea eb v : F}
    (hs : sign v (addErr rnd u eta ea eb v) ≠ .withinGuard) :
    v.isFinite ∧ ea.isFinite ∧ eb.isFinite ∧ (addErr rnd u eta ea eb v).isFinite := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · cases h : v.isFinite
    · exact absurd (sign_nf_err _ (addErr_nf (Or.inl h))) hs
    · rfl
  · cases h : ea.isFinite
    · exact absurd (sign_nf_err _ (addErr_nf (Or.inr (Or.inl h)))) hs
    · rfl
  · cases h : eb.isFinite
    · exact absurd (sign_nf_err _ (addErr_nf (Or.inr (Or.inr h)))) hs
    · rfl
  · cases h : (addErr rnd u eta ea eb v).isFinite
    · exact absurd (sign_nf_err _ h) hs
    · rfl

/-! ## Rounded bound computation (finite case) -/

/-- Round to nearest, finite non-negative sum of two doubles. -/
def AddDown (u x y z : Rat) : Prop := (x + y) * (1 - u) ≤ z

/-- Round to nearest, finite product (relative `u`, or absolute `eta/2` if subnormal). -/
def MulDown (u eta x y z : Rat) : Prop := x * y * (1 - u) - eta / 2 ≤ z

/-- The shared tail `up (t1 +. rounding value)`, with `t1` a rounded form of `X >= 0`
and `W = u |value|`: the float result covers `X + W + eta`. -/
theorem up_chain {u eta X W t1 m r s p out : Rat}
    (hu0 : 0 ≤ u) (hu : u ≤ 1 / 64) (heta : 0 ≤ eta) (hX : 0 ≤ X) (hW : 0 ≤ W)
    (ht1 : X * (1 - u) ≤ t1)
    (hm : W * (1 - u) - eta / 2 ≤ m)
    (hr : (m + eta) * (1 - u) ≤ r)
    (hs : (t1 + r) * (1 - u) ≤ s)
    (hp : s * (1 + 16 * u) * (1 - u) - eta / 2 ≤ p)
    (hout : (p + eta) * (1 - u) ≤ out) :
    X + W + eta ≤ out := by
  have hq : 0 ≤ 1 - u := by grind
  -- r ≥ (W(1-u) + eta/2)(1-u)
  have hr' : (W * (1 - u) + eta / 2) * (1 - u) ≤ r := by
    have := Rat.mul_le_mul_of_nonneg_right (c := 1 - u) (by grind : W * (1 - u) + eta / 2 ≤ m + eta) hq
    grind
  have hs' : (X * (1 - u) + (W * (1 - u) + eta / 2) * (1 - u)) * (1 - u) ≤ s := by
    have := Rat.mul_le_mul_of_nonneg_right (c := 1 - u)
      (by grind : X * (1 - u) + (W * (1 - u) + eta / 2) * (1 - u) ≤ t1 + r) hq
    grind
  -- lower polynomial for s
  have hS : (1 - 3 * u) * (X + W) + (1 - 2 * u) * (eta / 2) ≤ s := by
    have a0 := Rat.mul_nonneg hX hu0
    have a0w := Rat.mul_nonneg hW hu0
    have a0e := Rat.mul_nonneg heta hu0
    have a1 := Rat.mul_nonneg (Rat.mul_nonneg hX hu0) hu0
    have a2 := Rat.mul_nonneg (Rat.mul_nonneg hW hu0) hu0
    have a3 := Rat.mul_nonneg (Rat.mul_nonneg heta hu0) hu0
    have a4 := Rat.mul_nonneg (Rat.mul_nonneg (Rat.mul_nonneg hW hu0) hu0) hu0
    have a5 : W * u * u * u ≤ W * u * u := by
      have := Rat.mul_le_mul_of_nonneg_left (a := u) (b := 1) (by grind) a2
      grind
    grind
  have hc : 0 ≤ (1 + 16 * u) * (1 - u) := Rat.mul_nonneg (by grind) hq
  have hp' : ((1 - 3 * u) * (X + W) + (1 - 2 * u) * (eta / 2)) * ((1 + 16 * u) * (1 - u))
      - eta / 2 ≤ p := by
    have := Rat.mul_le_mul_of_nonneg_right (c := (1 + 16 * u) * (1 - u)) hS hc
    grind
  have hP : (1 + 10 * u) * (X + W) + 5 * u * eta ≤ p := by
    have b0 := Rat.mul_nonneg (by grind : 0 ≤ X + W) hu0
    have b0e := Rat.mul_nonneg heta hu0
    have b1 := Rat.mul_nonneg (Rat.mul_nonneg (by grind : 0 ≤ X + W) hu0) hu0
    have b2 := Rat.mul_nonneg (Rat.mul_nonneg (Rat.mul_nonneg (by grind : 0 ≤ X + W) hu0) hu0) hu0
    have b3 := Rat.mul_nonneg (Rat.mul_nonneg heta hu0) hu0
    have b4 := Rat.mul_nonneg (Rat.mul_nonneg (Rat.mul_nonneg heta hu0) hu0) hu0
    have b5 : (X + W) * u * u * 64 ≤ (X + W) * u := by
      have := Rat.mul_le_mul_of_nonneg_left (a := u * 64) (b := 1) (by grind)
        (Rat.mul_nonneg (by grind : 0 ≤ X + W) hu0)
      grind
    have b6 : eta * u * u * 64 ≤ eta * u := by
      have := Rat.mul_le_mul_of_nonneg_left (a := u * 64) (b := 1) (by grind)
        (Rat.mul_nonneg heta hu0)
      grind
    have b7 : (X + W) * u * u * u * 64 ≤ (X + W) * u * u := by
      have := Rat.mul_le_mul_of_nonneg_left (a := u * 64) (b := 1) (by grind) b1
      grind
    grind
  have := Rat.mul_le_mul_of_nonneg_right (c := 1 - u) (by grind : (1 + 10 * u) * (X + W) + 5 * u * eta + eta ≤ p + eta) hq
  have c1 := Rat.mul_nonneg (Rat.mul_nonneg (by grind : 0 ≤ X + W) hu0) hu0
  have c2 := Rat.mul_nonneg (Rat.mul_nonneg heta hu0) hu0
  have c3 : (X + W) * u * u * 64 ≤ (X + W) * u := by
    have := Rat.mul_le_mul_of_nonneg_left (a := u * 64) (b := 1) (by grind)
      (Rat.mul_nonneg (by grind : 0 ≤ X + W) hu0)
    grind
  have c4 : eta * u * u * 64 ≤ eta * u := by
    have := Rat.mul_le_mul_of_nonneg_left (a := u * 64) (b := 1) (by grind)
      (Rat.mul_nonneg heta hu0)
    grind
  grind

/-- The float bound of `add` (and `sub`, same formula):
`up ((a.err +. b.err) +. ((u *. |value|) +. eta))`, each operation rounded. -/
theorem add_code_err {u eta ea eb v t1 m r s p out : Rat}
    (hu0 : 0 ≤ u) (hu : u ≤ 1 / 64) (heta : 0 ≤ eta) (hea : 0 ≤ ea) (heb : 0 ≤ eb)
    (ht1 : AddDown u ea eb t1) (hm : MulDown u eta u (Rat.abs v) m)
    (hr : AddDown u m eta r) (hs : AddDown u t1 r s)
    (hp : MulDown u eta s (1 + 16 * u) p) (hout : AddDown u p eta out) :
    ea + eb + (u * Rat.abs v + eta) ≤ out := by
  have hv := Rat.abs_nonneg (x := v)
  have := up_chain (X := ea + eb) (W := u * Rat.abs v) hu0 hu heta (by grind)
    (Rat.mul_nonneg hu0 hv) ht1 hm hr hs hp hout
  grind

theorem add_code_valid {u eta v t1 m r s p out : Rat} {a b : Expr}
    (hu0 : 0 ≤ u) (hu : u ≤ 1 / 64) (heta : 0 ≤ eta)
    (ha : a.Valid u eta) (hb : b.Valid u eta) (hv : Rounded u eta (a.value + b.value) v)
    (ht1 : AddDown u a.err b.err t1) (hm : MulDown u eta u (Rat.abs v) m)
    (hr : AddDown u m eta r) (hs : AddDown u t1 r s)
    (hp : MulDown u eta s (1 + 16 * u) p) (hout : AddDown u p eta out) :
    (Expr.add a b v out).Valid u eta := by
  have hea : 0 ≤ a.err := by have := Expr.sound a ha; simp only [Encl] at this; grind
  have heb : 0 ≤ b.err := by have := Expr.sound b hb; simp only [Encl] at this; grind
  exact ⟨ha, hb, hv, add_code_err hu0 hu heta hea heb ht1 hm hr hs hp hout⟩

theorem sub_code_valid {u eta v t1 m r s p out : Rat} {a b : Expr}
    (hu0 : 0 ≤ u) (hu : u ≤ 1 / 64) (heta : 0 ≤ eta)
    (ha : a.Valid u eta) (hb : b.Valid u eta) (hv : Rounded u eta (a.value - b.value) v)
    (ht1 : AddDown u a.err b.err t1) (hm : MulDown u eta u (Rat.abs v) m)
    (hr : AddDown u m eta r) (hs : AddDown u t1 r s)
    (hp : MulDown u eta s (1 + 16 * u) p) (hout : AddDown u p eta out) :
    (Expr.sub a b v out).Valid u eta := by
  have hea : 0 ≤ a.err := by have := Expr.sound a ha; simp only [Encl] at this; grind
  have heb : 0 ≤ b.err := by have := Expr.sound b hb; simp only [Encl] at this; grind
  exact ⟨ha, hb, hv, add_code_err hu0 hu heta hea heb ht1 hm hr hs hp hout⟩

/-- Assumed: `fsum` of non-negative finite bounds is correctly rounded, so at least
`S (1 - u)` (exact when subnormal). -/
def FsumDown (u S f : Rat) : Prop := S * (1 - u) ≤ f

/-- `sum_exact` on finite rows, with its bound computed in floats as
`up (fsum errs +. ((u *. |value|) +. eta))`: the bound encloses the exact sum. -/
theorem sum_exact_code_sound {u eta v m r s p out : Rat} {f : Rat}
    (xs : List (Rat × Rat × Rat))
    (hu0 : 0 ≤ u) (hu : u ≤ 1 / 64) (heta : 0 ≤ eta)
    (hx : ∀ q ∈ xs, Encl q.1 q.2.1 q.2.2)
    (hv : Rounded u eta (lsum (xs.map (·.2.1))) v)
    (hf : FsumDown u (lsum (xs.map (·.2.2))) f) (hm : MulDown u eta u (Rat.abs v) m)
    (hr : AddDown u m eta r) (hs : AddDown u f r s)
    (hp : MulDown u eta s (1 + 16 * u) p) (hout : AddDown u p eta out) :
    Encl (lsum (xs.map (·.1))) v out := by
  have hS := encl_lsum xs hx
  have hS0 : 0 ≤ lsum (xs.map (·.2.2)) := by simp only [Encl] at hS; grind
  have hav := Rat.abs_nonneg (x := v)
  have hc := up_chain (X := lsum (xs.map (·.2.2))) (W := u * Rat.abs v) hu0 hu heta hS0
    (Rat.mul_nonneg hu0 hav) hf hm hr hs hp hout
  exact encl_trans hS hv (by grind)

end Fabric.Pods.F3GuardFloat
