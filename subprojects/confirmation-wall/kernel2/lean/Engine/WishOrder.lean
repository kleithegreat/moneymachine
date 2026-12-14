import Engine.LogSteps

namespace Engine.Machine

open Engine.Orders (Wish)

def slotBefore (a b : Nat × Nat) : Prop := a.1 < b.1 ∨ a.1 = b.1 ∧ a.2 < b.2

/-- A18: a stable partition suffices because all wishes in one tick arrive
together and the evaluator emits the batch in coin/slot order. -/
theorem orderWishes_sorted (l : List Wish) (t : Int) (ht : ∀ w ∈ l, w.arrives = t)
    (keys : (l.map (fun w => (w.coin, w.slot))).Pairwise slotBefore) :
    (orderWishes l).Pairwise (fun a b => wishLe a b = true) := by
  rw [List.pairwise_map] at keys
  have same (a b : Wish) (ha : a ∈ l) (hb : b ∈ l) (key : slotBefore (a.coin, a.slot) (b.coin, b.slot))
      (eq : a.reduceOnly = b.reduceOnly) : wishLe a b = true := by
    simp [wishLe, wishRank, ht a ha, ht b hb, eq]
    simp only [slotBefore] at key
    omega
  simp only [orderWishes, List.partition_eq_filter_filter, List.pairwise_append, List.pairwise_filter]
  refine ⟨keys.imp_of_mem ?_, keys.imp_of_mem ?_, ?_⟩
  · intro a b ha hb key h1 h2
    exact same a b ha hb key (h1.trans h2.symm)
  · intro a b ha hb key h1 h2
    exact same a b ha hb key (by simpa using h1.trans h2.symm)
  · intro a ha b hb
    obtain ⟨ha, ra⟩ := List.mem_filter.mp ha
    obtain ⟨hb, rb⟩ := List.mem_filter.mp hb
    simp at rb
    simp [wishLe, wishRank, ht a ha, ht b hb, ra, rb]

end Engine.Machine
