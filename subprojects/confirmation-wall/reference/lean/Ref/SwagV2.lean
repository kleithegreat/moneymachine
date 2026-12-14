import Ref.Num
import Ref.Syntax
import Ref.Machine

/-!
B4's version-2 `sum`, `mean` and `std` windows: the two-stack sliding-window monoid queue (SWAG)
combining chronological blocks with Chan's parallel variance formula, written from
`wiki/systems/KERNEL.md` A17 alone (independence rule: `audit/program/briefs/3-kernel-v2.md` §5a
test 1). Parametric over `NumOps α`; every arithmetic operation, its operands' order and the
`front`/`back` flip schedule are A17's to the bit, since binary64 addition is not associative and the
split phase is observable (A17, "honest limits").

Stage 6's `Win.sums` (`Ref/Machine.lean`, SEMANTICS.md §6) is left untouched; `WinV2` routes `sum`,
`mean` and `std` here and every other window to stage 6's `Win`.
-/

namespace Ref
namespace SwagV2

/-- A block of `k` consecutive ticks: `empty` (`k = 0`), `bad k` (`k ≥ 1`, at least one `none`), or
`good k s mu m2` (`k ≥ 1`, all defined: sum, mean, and sum of squared deviations from the mean). -/
inductive Agg (α : Type) where
  | empty
  | bad (k : Nat)
  | good (k : Nat) (s mu m2 : α)
  deriving Inhabited, Repr

variable {α : Type} (N : NumOps α)

/-- The number of ticks a block covers. -/
def Agg.size : Agg α → Nat
  | .empty => 0
  | .bad k => k
  | .good k .. => k

/-- One tick as a block. -/
def ofOpt : Option α → Agg α
  | none => .bad 1
  | some v => .good 1 v v N.zero

/-- Chronological combination, older `a` on the left. `empty` is returned as the other side unchanged
(so a `-0.0` sum or mean survives); a `bad` side makes the result `bad`; two `good` blocks combine by
Chan's formula, with A17's operand order. -/
def combine : Agg α → Agg α → Agg α
  | .empty, b => b
  | a, .empty => a
  | .bad ka, b => .bad (ka + b.size)
  | a, .bad kb => .bad (a.size + kb)
  | .good ka sa ma qa, .good kb sb mb qb =>
    let k := ka + kb
    let s := N.add sa sb
    let d := N.sub mb ma
    let w := N.div (N.ofNat kb) (N.ofNat k)
    let mu := if N.finite d then N.add ma (N.mul d w)
      else N.add (N.mul (N.div (N.ofNat ka) (N.ofNat k)) ma) (N.mul w mb)
    let m2 := N.add (N.add qa qb) (N.mul (N.mul d d) (N.mul (N.ofNat ka) w))
    .good k s mu m2

/-- The window's queue. `front` is a stack (head = top) of suffix aggregates, one per tick it holds;
`back` holds the newest ticks' raw values in arrival order and `backAgg` their left-to-right
combination. Invariant: `front.length + back.size ≤ n` after every `push` (for `n ≥ 1`). -/
structure Swag (α : Type) where
  n : Nat
  front : List (Agg α)
  back : Array (Option α)
  backAgg : Agg α
  deriving Inhabited

def Swag.new (n : Nat) : Swag α := { n, front := [], back := #[], backAgg := .empty }

/-- The ticks the queue holds. -/
def Swag.len (q : Swag α) : Nat := q.front.length + q.back.size

/-- A17's flip of a `back` whose oldest entry (index 0) is evicted: walking from the newest index down
to index 1, `acc := combine (ofOpt back[i]) acc` is pushed after each step, so the result's head is
the aggregate of `back[1 .. size - 1]` and its last element that of `back[size - 1]` alone. Index 0
is never combined. -/
def flip (back : Array (Option α)) : List (Agg α) :=
  ((back.toList.drop 1).foldr
    (fun x (acc, front) => let acc := combine N (ofOpt N x) acc; (acc, acc :: front))
    ((.empty : Agg α), ([] : List (Agg α)))).2

/-- Push one tick. Before the push the queue holds at most `n` ticks, so at most one is evicted:
by flipping `back` when `front` is empty (A17), else by popping `front`'s top. -/
def Swag.push (q : Swag α) (x : Option α) : Swag α :=
  let back := q.back.push x
  let backAgg := combine N q.backAgg (ofOpt N x)
  if q.front.length + back.size > q.n then
    match q.front with
    | [] => { q with front := flip N back, back := #[], backAgg := .empty }
    | _ :: rest => { q with front := rest, back, backAgg }
  else { q with back, backAgg }

/-- The whole window's block: `front`'s top (or `empty`) combined with `backAgg`. -/
def Swag.agg (q : Swag α) : Agg α :=
  combine N (q.front.head?.getD .empty) q.backAgg

/-- `(s, mu, m2)` when the window holds `n` ticks, all defined; `none` otherwise. -/
def Swag.moments (q : Swag α) : Option (α × α × α) :=
  if q.len < q.n then none else
  match q.agg N with
  | .good _ s mu m2 => some (s, mu, m2)
  | _ => none

/-- A17's query. `std` divides `m2` by the window length `n`. Other window kinds are not SWAG
windows and give `none`. -/
def Swag.query (kind : Window) (q : Swag α) : Option α :=
  match q.moments N with
  | none => none
  | some (s, mu, m2) => match kind with
    | .sum => N.keep s
    | .mean => N.keep mu
    | .std => N.keep (N.sqrt (N.div m2 (N.ofNat q.n)))
    | _ => none

/-- Push, then query: one tick of a `kind` window. -/
def Swag.step (kind : Window) (q : Swag α) (x : Option α) : Swag α × Option α :=
  let q := q.push N x
  (q, q.query N kind)

/-- Every tick's output of a fresh `kind` window of length `n` over `xs`. -/
def pushSeries (kind : Window) (n : Nat) (xs : List (Option α)) : List (Option α) :=
  (xs.foldl (fun (q, out) x => let (q, y) := q.step N kind x; (q, y :: out))
    (Swag.new n, ([] : List (Option α)))).2.reverse

/-- A version-2 window: `sum`, `mean` and `std` by SWAG + Chan, the rest stage 6's `Win` unchanged. -/
inductive WinV2 (α : Type) where
  | stage6 (w : Win α)
  | swag (kind : Window) (q : Swag α)
  deriving Inhabited

def WinV2.new : Window → Nat → WinV2 α
  | .sum, n => .swag .sum (Swag.new n)
  | .mean, n => .swag .mean (Swag.new n)
  | .std, n => .swag .std (Swag.new n)
  | w, n => .stage6 (Win.new N w n)

/-- One push, as stage 6's `Win.push`: the new state and the output (the machine applies `N.keep`
to every output again, which changes no SWAG output). -/
def WinV2.push : WinV2 α → Val α → WinV2 α × Val α
  | .stage6 w, x => let (w, y) := w.push N x; (.stage6 w, y)
  | .swag kind q, x => let (q, y) := q.step N kind x; (.swag kind q, y)

/-! ### Queue invariants -/

theorem flip_length (back : Array (Option α)) : (flip N back).length = back.size - 1 := by
  unfold flip
  have h : ∀ (xs : List (Option α)),
      (xs.foldr (fun x (acc, front) => let acc := combine N (ofOpt N x) acc; (acc, acc :: front))
        ((.empty : Agg α), ([] : List (Agg α)))).2.length = xs.length := by
    intro xs
    induction xs with
    | nil => rfl
    | cons x xs ih => simp only [List.foldr_cons, List.length_cons]; rw [← ih]
  rw [h, List.length_drop, Array.length_toList]

/-- One push adds a tick, or, when that would exceed `n`, evicts exactly one. -/
theorem push_len_eq (q : Swag α) (x : Option α) :
    (q.push N x).len = if q.len + 1 > q.n then q.len else q.len + 1 := by
  unfold Swag.push Swag.len
  dsimp only
  simp only [Array.size_push]
  by_cases h : q.front.length + (q.back.size + 1) > q.n
  · have h' : q.front.length + q.back.size + 1 > q.n := by omega
    simp only [h, h', ↓reduceIte]
    split
    · next heq => simp [heq, flip_length]
    · next rest heq => simp [heq]; omega
  · have h' : ¬(q.front.length + q.back.size + 1 > q.n) := by omega
    simp only [h, h', ↓reduceIte, Array.size_push]; omega

theorem push_n (q : Swag α) (x : Option α) : (q.push N x).n = q.n := by
  unfold Swag.push
  dsimp only
  split
  · split <;> rfl
  · rfl

/-- The queue never holds more than `n` ticks. -/
theorem push_len_le (q : Swag α) (x : Option α) (h : q.len ≤ q.n) : (q.push N x).len ≤ q.n := by
  rw [push_len_eq]; split <;> omega

/-- While at most `n` ticks are held, a push leaves `min (len + 1) n`: the window fills, then stays
full, so A17's "whenever" loop runs at most once. -/
theorem push_len (q : Swag α) (x : Option α) (h : q.len ≤ q.n) :
    (q.push N x).len = min (q.len + 1) q.n := by
  rw [push_len_eq]; split <;> omega

end SwagV2
end Ref
