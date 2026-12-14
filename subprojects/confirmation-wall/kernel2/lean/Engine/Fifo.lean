namespace Engine.Machine

/- A queue's split is not observable, even by state equality. The clock can drain
   in stages without requiring the two runs to turn the rear at the same time. -/
private structure Parts (α : Type) where
  front : List α
  rear : List α

variable {α : Type}

private def Parts.items (q : Parts α) : List α :=
  match q.rear with
  | [] => q.front
  | x :: xs => q.front ++ (x :: xs).reverse

private theorem Parts.eq (q : Parts α) : q.items = q.front ++ q.rear.reverse := by
  cases q with | mk f r => cases r <;> simp [items]

def Fifo (α : Type) := Quot (fun a b : Parts α => a.items = b.items)

namespace Fifo

def ofList (xs : List α) : Fifo α := Quot.mk _ ⟨xs, []⟩
def items (q : Fifo α) : List α := Quot.lift Parts.items (fun _ _ h => h) q

@[simp] theorem items_ofList (xs : List α) : (ofList xs).items = xs := rfl

@[simp] theorem ofList_items (q : Fifo α) : ofList q.items = q := by
  induction q using Quot.ind with
  | _ x => exact Quot.sound (show (Parts.mk x.items []).items = x.items from rfl)

instance [DecidableEq α] : DecidableEq (Fifo α) := fun a b =>
  decidable_of_iff (a.items = b.items) ⟨fun h => by rw [← ofList_items a, h, ofList_items], congrArg items⟩

instance [Repr α] : Repr (Fifo α) where
  reprPrec q := reprPrec q.items

private def enqueue (xs : List α) (q : Parts α) : Parts α :=
  ⟨q.front, xs.reverseAux q.rear⟩

private theorem enqueue_eq (xs : List α) (q : Parts α) :
    (enqueue xs q).items = q.items ++ xs := by
  simp [Parts.eq, enqueue, List.reverseAux_eq]

def append (q : Fifo α) (xs : List α) : Fifo α :=
  Quot.lift (fun a => Quot.mk _ (enqueue xs a)) (by
    intro a b h
    apply Quot.sound
    change (enqueue xs a).items = (enqueue xs b).items
    rw [enqueue_eq, enqueue_eq, show a.items = b.items from h]) q

@[simp] theorem items_append (q : Fifo α) (xs : List α) :
    (q.append xs).items = q.items ++ xs := by
  induction q using Quot.ind with | _ x => exact enqueue_eq xs x

private def splitAt (p : α → Bool) (q : Parts α) : List α × Fifo α :=
  let due := q.front.takeWhile p
  let rest := q.front.dropWhile p
  if rest.isEmpty then
    let rear := q.rear.reverse
    (due ++ rear.takeWhile p, ofList (rear.dropWhile p))
  else (due, Quot.mk _ (Parts.mk rest q.rear))

private theorem split_eq (p : α → Bool) (q : Parts α) :
    splitAt p q = (q.items.takeWhile p, ofList (q.items.dropWhile p)) := by
  rw [Parts.eq, List.takeWhile_append, List.dropWhile_append]
  have he := List.takeWhile_append_dropWhile (p := p) (l := q.front)
  have hl := congrArg List.length he
  rw [List.length_append] at hl
  unfold splitAt
  by_cases h : q.front.dropWhile p = []
  · simp [h] at he
    simp [h, he]
  · have hn : (q.front.takeWhile p).length ≠ q.front.length := by
      have := List.length_pos_iff.2 h
      omega
    simp only [List.isEmpty_iff, h, hn, ↓reduceIte]
    refine Prod.ext rfl ?_
    apply Quot.sound
    exact Parts.eq (Parts.mk (q.front.dropWhile p) q.rear)

def span (q : Fifo α) (p : α → Bool) : List α × Fifo α :=
  Quot.lift (splitAt p) (by
    intro a b h
    rw [split_eq, split_eq, show a.items = b.items from h]) q

theorem span_eq (q : Fifo α) (p : α → Bool) :
    q.span p = (q.items.takeWhile p, ofList (q.items.dropWhile p)) := by
  induction q using Quot.ind with | _ x => exact split_eq p x

end Fifo
end Engine.Machine
