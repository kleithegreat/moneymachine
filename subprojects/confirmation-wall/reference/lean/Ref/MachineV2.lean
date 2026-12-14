import Ref.Machine
import Ref.SwagV2

/-!
B4's version-2 machine: stage 6's tick (`Ref/Machine.lean`, untouched) with `sum`, `mean` and `std`
windows answered by `Ref.SwagV2` (`KERNEL.md` A17) instead of stage 6's `Win.sums`.

How it reuses the frozen tick instead of copying it: a SWAG node's stage-6 window slot is left empty
(`initV2`), so stage 6's `tickNode` stores the window's pointwise value (its argument, already
`finite`) at that node and pushes nothing. `post` then pushes that value into the node's SWAG queue
for every listed coin and stores the queue's output through `keep`, which is SEMANTICS.md §4's
"pushed, the window's output replaces v, then finite()". Nodes are evaluated in index order and only
later nodes read node `i`, so replacing the value right after `tickNode i` is the same as replacing
it inside. An unlisted coin's value is already `Undef` and its queue is not pushed, as in §4.

`tickV2_eq_tick` proves that a program with no `sum`/`mean`/`std` window ticks exactly as stage 6:
the v2 reference differs from stage 6 + MPFR only where A17 says it must (brief §5a test 1, part 1).
-/

namespace Ref
namespace V2
open SwagV2

/-- The SWAG kind of a node: `sum`, `mean` or `std` windows; `none` for every other node. -/
def swagKind : Node → Option Window
  | .op (.window .sum _) _ => some .sum
  | .op (.window .mean _) _ => some .mean
  | .op (.window .std _) _ => some .std
  | _ => none

/-- A window node's length in ticks. -/
def windowHours : Node → Nat
  | .op (.window _ h) _ => h
  | _ => 0

/-- Per node, per coin: the SWAG queue of a `sum`/`mean`/`std` node, `none` elsewhere. -/
abbrev Side (α : Type) := Array (Array (Option (Swag α)))

/-- Whether a program has any `sum`/`mean`/`std` window. -/
def Program.hasSwag (p : Program) : Bool := p.nodes.any fun n => (swagKind n).isSome

variable {α : Type} (N : NumOps α)

def sideInit (p : Program) (coins : Nat) : Side α :=
  p.nodes.map fun n =>
    if (swagKind n).isSome then Array.replicate coins (some (Swag.new (windowHours n)))
    else Array.replicate coins none

/-- Stage 6's initial machine with every SWAG node's stage-6 window removed, and the SWAG queues. -/
def initV2 (p : Program) (coins : Nat) : MState α × Side α :=
  let m := MState.init N p coins
  ({ m with wins := m.wins.mapIdx fun i w =>
      if (swagKind p.nodes[i]!).isSome then Array.replicate coins none else w },
   sideInit p coins)

/-- After stage 6's step of node `i`: a SWAG node's value pushed into its queue and replaced by the
queue's output, for every listed coin. The identity on every other node. -/
def post (p : Program) (listed : Array Bool) (i : Nat) (ms : MState α × Side α) : MState α × Side α :=
  match swagKind p.nodes[i]! with
  | none => ms
  | some kind => Id.run do
    let mut (m, side) := ms
    for c in [0:listed.size] do
      if listed[c]! then
        match side[i]![c]! with
        | some q =>
          let (q, y) := q.step N kind m.vals[i]![c]!
          m := { m with vals := m.vals.modify i fun row => row.set! c (y.bind N.keep) }
          side := side.modify i fun row => row.set! c (some q)
        | none => pure ()
    return (m, side)

/-- `post` after one step of stage 6's loop, keeping the loop's `yield`/`done`. -/
def liftStep (p : Program) (listed : Array Bool) (i : Nat) (side : Side α) :
    ForInStep (MState α) → ForInStep (MState α × Side α)
  | .yield m => .yield (post N p listed i (m, side))
  | .done m => .done (post N p listed i (m, side))

/-- One v2 tick: stage 6's `tickNode` for every node in index order, each followed by `post`. -/
def tickV2 (p : Program) (m : MState α) (side : Side α) (listed : Array Bool) (hour : Int) :
    MState α × Side α :=
  forIn (m := Id) [0:p.nodes.size] ({ m with hour := hour }, side) fun i ms =>
    pure (liftStep N p listed i ms.2 (Id.run (ms.1.tickNode N p listed hour i)))

/-! ### Without SWAG windows, the v2 machine is stage 6's -/

theorem post_none (p : Program) (listed : Array Bool) (i : Nat) (ms : MState α × Side α)
    (h : swagKind p.nodes[i]! = none) : post N p listed i ms = ms := by
  unfold post; rw [h]

/-- Threading a second component that the step never changes leaves the loop's first component
the original loop's. -/
theorem forIn_pair {σ τ : Type} (l : List Nat) (f : Nat → σ → Id (ForInStep σ))
    (lift : Nat → τ → ForInStep σ → ForInStep (σ × τ))
    (hy : ∀ i ∈ l, ∀ t x, lift i t (.yield x) = .yield (x, t))
    (hd : ∀ i ∈ l, ∀ t x, lift i t (.done x) = .done (x, t)) (a : σ) (t : τ) :
    forIn (m := Id) l (a, t) (fun i ms => pure (lift i ms.2 (Id.run (f i ms.1)))) =
      (Id.run (forIn (m := Id) l a f), t) := by
  induction l generalizing a with
  | nil => rfl
  | cons i l ih =>
    have hl : ∀ j ∈ l, ∀ t x, lift j t (.yield x) = .yield (x, t) :=
      fun j hj => hy j (List.mem_cons_of_mem _ hj)
    have hl' : ∀ j ∈ l, ∀ t x, lift j t (.done x) = .done (x, t) :=
      fun j hj => hd j (List.mem_cons_of_mem _ hj)
    simp only [List.forIn_cons]
    cases hf : Id.run (f i a) with
    | yield m' =>
      have e : f i a = pure (.yield m') := hf
      rw [e]
      simp only [hy i (List.mem_cons_self ..), pure_bind]
      exact ih hl hl' m'
    | done m' =>
      have e : f i a = pure (.done m') := hf
      rw [e]
      simp only [hd i (List.mem_cons_self ..), pure_bind]
      rfl

theorem tickV2_eq_tick (p : Program) (m : MState α) (side : Side α) (listed : Array Bool) (hour : Int)
    (h : ∀ i : Nat, swagKind p.nodes[i]! = none) :
    tickV2 N p m side listed hour = (m.tick N p listed hour, side) := by
  unfold tickV2 MState.tick
  simp only [Std.Legacy.Range.forIn_eq_forIn_range']
  exact forIn_pair _ (MState.tickNode N p listed hour) (liftStep N p listed)
    (fun i _ t x => by simp only [liftStep, post_none N p listed i _ (h i)])
    (fun i _ t x => by simp only [liftStep, post_none N p listed i _ (h i)]) _ side

theorem initV2_eq_init (p : Program) (coins : Nat) (h : ∀ i : Nat, swagKind p.nodes[i]! = none) :
    (initV2 N p coins).1 = MState.init N p coins := by
  unfold initV2
  simp only [h, Option.isSome_none, Bool.false_eq_true, ↓reduceIte]
  have hw : Array.mapIdx (fun _ w => w) (MState.init N p coins).wins = (MState.init N p coins).wins := by
    ext <;> simp
  rw [hw]

end V2
end Ref
