/-!
# `Ibit_cost` arithmetic

Model of `subprojects/bitcoin-ibit/ibit_cost/ibit_cost.ml` on `duet/w18-ibit-cost` (PR 25, 8c328c3).
Prices are integer micro-dollars (`Int`) and every bp term is a `Rat`, matching the
OCaml `Q.t` values: `bp entry num = Q.make (20000 num) (bid + ask)`, so `bp` is in bp of
the entry midpoint. Additions are their `bp` fields; labels and the error cases are not
modelled (theorems assume a valid entry quote where they divide by its midpoint).

Proved: `touch` and `net` equal the registered formula
`10000 (exit bid - entry ask) / entry mid - 4.00 - 0.24 - additions`; `spread` is exactly
the entry half-spread plus the exit half-spread, so `net = gross_mid - spread - slippage
- regulatory - additional` subtracts the spread once and only once; the registered
example (99.99/100.01 then 100.11/100.13) gives 10 bp touch and 5.76 bp net.

Not covered: OCaml's 63-bit `int`. `20000 * num` wraps for price differences above about
$230M, which `price_of_string` (nine whole digits) accepts;
`no_overflow_below_ten_thousand_dollars` gives a safe range.
-/

namespace Fabric.Pods.IbitCost

structure Mark where
  bid : Int
  ask : Int
  deriving DecidableEq, Repr

def Mark.valid (m : Mark) : Prop := 0 < m.bid ∧ m.bid < m.ask

def mid2 (m : Mark) : Int := m.bid + m.ask

def mid (m : Mark) : Rat := ((m.bid + m.ask : Int) : Rat) / 2

/-- `Q.make (20000 num) (entry bid + entry ask)`: `num` micro-dollars in bp of entry mid. -/
def bp (entry : Mark) (num : Int) : Rat := ((20000 * num : Int) : Rat) / (mid2 entry : Rat)

def slippageBp : Rat := 4
def regulatoryBp : Rat := 24 / 100

structure Breakdown where
  grossMid : Rat
  touch : Rat
  spread : Rat
  slippage : Rat
  regulatory : Rat
  additional : Rat
  net : Rat

/-- `breakdown` from `ibit_cost.ml` (`Ok` branch). -/
def breakdown (slippage : Rat) (entry exit : Mark) (additions : List Rat) : Breakdown :=
  let grossMid := bp entry (mid2 exit - mid2 entry) / 2
  let touch := bp entry (exit.bid - entry.ask)
  let additional := additions.foldl (· + ·) 0
  let net := touch - slippage - regulatoryBp - additional
  { grossMid, touch, spread := grossMid - touch, slippage, regulatory := regulatoryBp,
    additional, net }

def roundTrip (entry exit : Mark) (additions : List Rat) : Breakdown :=
  breakdown slippageBp entry exit additions

def touchOnly (entry exit : Mark) (additions : List Rat) : Breakdown :=
  breakdown 0 entry exit additions

theorem mid2_pos {m : Mark} (h : m.valid) : (0 : Rat) < (mid2 m : Rat) := by
  have : 0 < mid2 m := by unfold mid2 Mark.valid at *; omega
  exact Rat.intCast_pos.mpr this

theorem touch_eq {entry exit : Mark} (h : entry.valid) (slip : Rat) (adds : List Rat) :
    (breakdown slip entry exit adds).touch =
      10000 * ((exit.bid - entry.ask : Int) : Rat) / mid entry := by
  have hp := mid2_pos h
  simp only [breakdown, bp, mid, mid2] at *
  generalize ((entry.bid + entry.ask : Int) : Rat) = M at *
  push_cast
  grind

theorem net_eq {entry exit : Mark} (h : entry.valid) (adds : List Rat) :
    (roundTrip entry exit adds).net =
      10000 * ((exit.bid - entry.ask : Int) : Rat) / mid entry - 4 - 24 / 100 -
        adds.foldl (· + ·) 0 := by
  have ht := touch_eq (exit := exit) h slippageBp adds
  simp only [roundTrip, breakdown, slippageBp, regulatoryBp] at *
  rw [ht]

theorem touchOnly_net_eq {entry exit : Mark} (h : entry.valid) (adds : List Rat) :
    (touchOnly entry exit adds).net =
      10000 * ((exit.bid - entry.ask : Int) : Rat) / mid entry - 24 / 100 -
        adds.foldl (· + ·) 0 := by
  have ht := touch_eq (exit := exit) h 0 adds
  simp only [touchOnly, breakdown, regulatoryBp] at *
  rw [ht]; grind

theorem spread_eq_half_spreads {entry exit : Mark} (h : entry.valid) (slip : Rat)
    (adds : List Rat) :
    (breakdown slip entry exit adds).spread =
      10000 * (((entry.ask - entry.bid : Int) : Rat) / 2 +
        ((exit.ask - exit.bid : Int) : Rat) / 2) / mid entry := by
  have hp := mid2_pos h
  simp only [breakdown, bp, mid, mid2] at *
  generalize ((entry.bid + entry.ask : Int) : Rat) = M at *
  push_cast
  grind

theorem net_decomposition (slip : Rat) (entry exit : Mark) (adds : List Rat) :
    let b := breakdown slip entry exit adds
    b.grossMid - b.spread = b.touch ∧
    b.net = b.grossMid - b.spread - b.slippage - b.regulatory - b.additional := by
  simp only [breakdown]; constructor <;> grind

def additionsNonneg (adds : List Rat) : Prop := ∀ a ∈ adds, 0 ≤ a

theorem foldl_add_nonneg : ∀ (adds : List Rat) (acc : Rat), 0 ≤ acc →
    additionsNonneg adds → 0 ≤ adds.foldl (· + ·) acc
  | [], _, h, _ => h
  | a :: tl, acc, h, ha => by
      simp only [List.foldl_cons]
      apply foldl_add_nonneg tl
      · have := ha a (by simp); grind
      · intro x hx; exact ha x (by simp [hx])

theorem net_le_touch_minus_frozen (entry exit : Mark) (adds : List Rat)
    (ha : additionsNonneg adds) :
    (roundTrip entry exit adds).net ≤ (roundTrip entry exit adds).touch - 424 / 100 := by
  have := foldl_add_nonneg adds 0 (by decide) ha
  simp only [roundTrip, breakdown, slippageBp, regulatoryBp]
  grind

def registeredEntry : Mark := ⟨99_990_000, 100_010_000⟩
def registeredExit : Mark := ⟨100_110_000, 100_130_000⟩

theorem registered_example :
    (roundTrip registeredEntry registeredExit []).touch = 10 ∧
    (roundTrip registeredEntry registeredExit []).net = 576 / 100 ∧
    (roundTrip registeredEntry registeredExit []).spread = 2 := by
  refine ⟨?_, ?_, ?_⟩ <;> decide +kernel

/-- OCaml's `max_int` on 64-bit platforms. -/
def ocamlMaxInt : Int := 2 ^ 62 - 1

theorem no_overflow_below_ten_thousand_dollars {entry exit : Mark}
    (he : entry.valid) (hx : exit.valid)
    (hea : entry.ask ≤ 10_000_000_000) (hxa : exit.ask ≤ 10_000_000_000) :
    -ocamlMaxInt ≤ 20000 * (exit.bid - entry.ask) ∧ 20000 * (exit.bid - entry.ask) ≤ ocamlMaxInt ∧
    -ocamlMaxInt ≤ 20000 * (mid2 exit - mid2 entry) ∧
      20000 * (mid2 exit - mid2 entry) ≤ ocamlMaxInt ∧
    0 < mid2 entry ∧ mid2 entry ≤ ocamlMaxInt := by
  unfold Mark.valid mid2 ocamlMaxInt at *
  omega

end Fabric.Pods.IbitCost
