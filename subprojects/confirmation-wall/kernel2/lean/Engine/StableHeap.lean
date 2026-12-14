namespace Engine.Machine

/-- `next` counts all insertions, including events already consumed by the view. -/
structure StableHeap (α : Type) where
  next : Nat := 0
  data : Array (Nat × α) := #[]
  deriving DecidableEq, Repr

namespace StableHeap

variable {α : Type} (time : α → Int)

abbrev Entry (α : Type) := Nat × α

def before (x y : Entry α) : Prop :=
  time x.2 < time y.2 ∨ (time x.2 = time y.2 ∧ x.1 < y.1)

instance (x y : Entry α) : Decidable (before time x y) := by unfold before; infer_instance

def up (a : Array (Entry α)) (i : Nat) : Array (Entry α) :=
  if h : 0 < i ∧ i < a.size then
    let p := (i - 1) / 2
    if before time a[i] a[p] then up (a.swap i p) p else a
  else a
termination_by i
decreasing_by omega

def push (q : StableHeap α) (x : α) : StableHeap α :=
  -- Read the index first: looking at the old array after `push` forces a copy.
  let i := q.data.size
  ⟨q.next + 1, up time (q.data.push (q.next, x)) i⟩

def smaller (a : Array (Entry α)) (l : Nat) (h : l < a.size) : Fin a.size :=
  if hr : l + 1 < a.size then
    if before time a[l+1] a[l] then ⟨l+1, hr⟩ else ⟨l, h⟩
  else ⟨l, h⟩

def down : Nat → Array (Entry α) → Nat → Array (Entry α)
  | 0, a, _ => a
  | n + 1, a, i =>
    if h : 2*i + 1 < a.size then
      let j := smaller time a (2*i + 1) h
      if before time a[j.val] a[i] then down n (a.swap i j.val) j.val else a
    else a

def pop (a : Array (Entry α)) (h : 0 < a.size) : Array (Entry α) :=
  down time a.size (a.swap 0 (a.size - 1)).pop 0

def drainLoop (bound : Int) : Nat → Array (Entry α) → List α → List α × Array (Entry α)
  | 0, a, acc => (acc.reverse, a)
  | n + 1, a, acc =>
    if h : 0 < a.size then
      let x := a[0].2
      if time x ≤ bound then drainLoop bound n (pop time a h) (x :: acc)
      else (acc.reverse, a)
    else (acc.reverse, a)

def drain (q : StableHeap α) (bound : Int) : List α × StableHeap α :=
  let r := drainLoop time bound q.data.size q.data []
  (r.1, ⟨q.next, r.2⟩)

end StableHeap
end Engine.Machine
