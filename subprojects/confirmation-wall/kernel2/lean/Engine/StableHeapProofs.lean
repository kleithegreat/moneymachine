import Engine.StableHeap

namespace Engine.Machine.StableHeap

variable {α : Type} (time : α → Int)

private def le (a b : Entry α) := ¬ before time b a

private theorem trans {t : α → Int} {a b c : Entry α} (ab : le t a b) (bc : le t b c) : le t a c := by
  unfold le before at *
  omega

private theorem weak {t : α → Int} {a b : Entry α} (ab : before t a b) : le t a b := by
  unfold le before at *
  omega

private def child (p i : Nat) := 2*p + 1 ≤ i ∧ i ≤ 2*p + 2

private def Ordered (a : Array (Entry α)) : Prop :=
  ∀ p i (hp : p < a.size) (hi : i < a.size), child p i → le time a[p] a[i]

/-- At the moving hole the parent is still below both grandchildren. -/
private def Bridge (a : Array (Entry α)) (k : Nat) : Prop :=
  ∀ p i (hp : p < a.size) (hi : i < a.size), child p k → child k i → le time a[p] a[i]

private theorem up_ok (a : Array (Entry α)) (k : Nat)
    (ord : ∀ p i (hp : p < a.size) (hi : i < a.size), child p i → i ≠ k → le time a[p] a[i])
    (bridge : Bridge time a k) :
    Ordered time (up time a k) ∧ (up time a k).toList.Perm a.toList := by
  rw [up]
  split
  · rename_i h
    let j := (k - 1) / 2
    have hj : j < a.size := by unfold j; omega
    have hjk : child j k := by unfold j child; omega
    dsimp only
    split
    · rename_i lt
      have small : le time a[k] a[j] := weak lt
      refine And.imp_right (fun perm => perm.trans (Array.perm_iff_toList_perm.mp (Array.swap_perm h.2 hj)))
        (up_ok (a.swap k j) j ?_ ?_)
      · intro p i hp hi edge ne
        simp only [Array.size_swap] at hp hi
        rw [Array.getElem_swap, Array.getElem_swap]
        by_cases ik : i = k
        · have pj : p = j := by unfold child at *; omega
          simpa only [pj, ik, ite_eq_left, ite_eq_right (show j ≠ k by omega)] using small
        · rw [ite_eq_right ik, ite_eq_right ne]
          split
          · subst p; exact bridge j i hj hi hjk edge
          · split
            · subst p; exact trans small (ord j i hj hi edge ik)
            · exact ord p i hp hi edge ik
      · intro p i hp hi ep ei
        simp only [Array.size_swap] at hp hi
        have pk : p ≠ k := by unfold child at *; omega
        have pj : p ≠ j := by unfold child at *; omega
        rw [Array.getElem_swap, Array.getElem_swap, ite_eq_right pk, ite_eq_right pj]
        split
        · exact ord p j hp hj ep (by omega)
        · rename_i ne
          rw [ite_eq_right (show i ≠ j by unfold child at *; omega)]
          exact trans (ord p j hp hj ep (by omega)) (ord j i hj hi ei ne)
    · rename_i ge
      refine ⟨?_, .refl _⟩
      intro p i hp hi edge
      by_cases ik : i = k
      · have pj : p = j := by unfold child at *; omega
        subst i; subst p; exact ge
      exact ord p i hp hi edge ik
  · refine ⟨?_, .refl _⟩
    intro p i hp hi edge
    exact ord p i hp hi edge (by unfold child at *; omega)
termination_by k
decreasing_by omega

private theorem smaller_ok (a : Array (Entry α)) (k : Nat) (h : 2*k+1 < a.size) :
    let j := smaller time a (2*k+1) h
    child k j.val ∧ ∀ i (hi : i < a.size), child k i → le time a[j.val] a[i] := by
  unfold smaller
  dsimp only
  split
  · split
    all_goals
      refine ⟨by simp [child], ?_⟩
      intro i hi edge
      have : i = 2*k+1 ∨ i = 2*k+1+1 := by unfold child at edge; omega
      rcases this with rfl | rfl <;> first | exact weak (by assumption) | assumption | simp [le, before]
  · refine ⟨by simp [child], ?_⟩
    intro i hi edge
    have : i = 2*k+1 := by unfold child at edge; omega
    subst i; simp [le, before]

private theorem down_ok (n : Nat) (a : Array (Entry α)) (k : Nat) (fuel : a.size ≤ n + k + 1)
    (ord : ∀ p i (hp : p < a.size) (hi : i < a.size), child p i → p ≠ k → le time a[p] a[i])
    (bridge : Bridge time a k) :
    Ordered time (down time n a k) ∧ (down time n a k).toList.Perm a.toList := by
  induction n generalizing a k with
  | zero =>
    refine ⟨?_, .refl _⟩
    intro p i hp hi edge
    exact ord p i hp hi edge (by simp [down] at hi; unfold child at *; omega)
  | succ n ih =>
    rw [down]
    split
    · rename_i h
      let j := (smaller time a (2*k+1) h).val
      have hj : j < a.size := (smaller time a (2*k+1) h).isLt
      have hk : k < a.size := by omega
      have ekj : child k j := (smaller_ok time a k h).1
      have minChild := (smaller_ok time a k h).2
      have kj : k < j := by unfold child at ekj; omega
      dsimp only
      split
      · rename_i lt
        have small : le time a[j] a[k] := weak lt
        refine And.imp_right (fun perm => perm.trans (Array.perm_iff_toList_perm.mp (Array.swap_perm hk hj)))
          (ih (a.swap k j) j (by simp; omega) ?_ ?_)
        · intro p i hp hi edge ne
          simp only [Array.size_swap] at hp hi
          rw [Array.getElem_swap, Array.getElem_swap]
          by_cases pk : p = k
          · subst p
            rw [ite_eq_left rfl, ite_eq_right (show i ≠ k by unfold child at *; omega)]
            split
            · exact small
            · exact minChild i hi edge
          · rw [ite_eq_right pk, ite_eq_right ne]
            split
            · subst i; exact bridge p j hp hj edge ekj
            · rw [ite_eq_right (show i ≠ j by unfold child at *; omega)]
              exact ord p i hp hi edge pk
        · intro p i hp hi ep ei
          simp only [Array.size_swap] at hp hi
          have pk : p = k := by unfold child at *; omega
          subst p
          rw [Array.getElem_swap, Array.getElem_swap, ite_eq_left rfl,
            ite_eq_right (show i ≠ k by unfold child at *; omega), ite_eq_right (show i ≠ j by unfold child at *; omega)]
          exact ord j i hj hi ei (by omega)
      · rename_i ge
        refine ⟨?_, .refl _⟩
        intro p i hp hi edge
        by_cases pk : p = k
        · subst p; exact trans (show le time a[k] a[j] from ge) (minChild i hi edge)
        exact ord p i hp hi edge pk
    · refine ⟨?_, .refl _⟩
      intro p i hp hi edge
      exact ord p i hp hi edge (by unfold child at *; omega)

private theorem root (a : Array (Entry α)) (ord : Ordered time a) (h : 0 < a.size)
    (i : Nat) (hi : i < a.size) : le time a[0] a[i] := by
  by_cases iz : i = 0
  · subst i; simp [le, before]
  exact trans (root a ord h ((i - 1) / 2) (by omega)) (ord _ i (by omega) hi (by unfold child; omega))
termination_by i
decreasing_by omega

private theorem pop_ok (a : Array (Entry α)) (ord : Ordered time a) (h : 0 < a.size) :
    Ordered time (pop time a h) ∧ (a[0] :: (pop time a h).toList).Perm a.toList := by
  let last := a.size - 1
  have hl : last < a.size := by unfold last; omega
  let b := a.swap 0 last
  have bs : b.size = a.size := Array.size_swap ..
  have ps : b.pop.size = last := by simp [bs, last]
  have e : b.pop.push a[0] = b := by
    apply Array.ext
    · simp [ps, bs, last]; omega
    intro i hi hi'
    rw [Array.getElem_push]
    split
    · simp
    · have : i = last := by simp only [Array.size_push, ps] at *; omega
      subst i; simp [b]
  have perm : (a[0] :: b.pop.toList).Perm a.toList := by
    have hb := Array.perm_iff_toList_perm.mp (Array.swap_perm h hl)
    have he := congrArg Array.toList e
    rw [Array.toList_push] at he
    exact (List.perm_append_singleton ..).symm.trans (he.symm ▸ (show b.toList.Perm a.toList from hb))
  have hd : Ordered time (pop time a h) ∧ (pop time a h).toList.Perm b.pop.toList := by
    apply down_ok
    · simp; omega
    · intro p i hp hi edge ne
      have pl : p < last := by rwa [← ps]
      have il : i < last := by rwa [← ps]
      have ip : p < i := by unfold child at edge; omega
      rw [Array.getElem_pop, Array.getElem_pop, Array.getElem_swap, Array.getElem_swap]
      simp only [ite_eq_right ne, ite_eq_right (show i ≠ 0 by omega), ite_eq_right (show p ≠ a.size - 1 by omega),
        ite_eq_right (show i ≠ a.size - 1 by omega)]
      exact ord p i (by omega) (by omega) edge
    · intro p i hp hi edge
      unfold child at edge; omega
  exact ⟨hd.1, (hd.2.cons _).trans perm⟩

/- The list below is proof-only. Strict order of the tagged permutation
   uniquely determines the delivery stream, even when timestamps tie. -/
private structure Represents (q : StableHeap α) (xs : List (Entry α)) : Prop where
  ordered : Ordered time q.data
  perm : q.data.toList.Perm xs
  sorted : xs.Pairwise (before time)
  fresh : ∀ x ∈ xs, x.1 < q.next

def Valid (q : StableHeap α) : Prop := ∃ xs, Represents time q xs

private noncomputable def entries (q : StableHeap α) : List (Entry α) := by
  classical
  exact if h : Valid time q then h.choose else []

noncomputable def view (q : StableHeap α) : List α := (entries time q).map Prod.snd

variable {time} {q : StableHeap α}

private theorem model (h : Valid time q) : Represents time q (entries time q) := by
  unfold entries
  rw [dite_eq_left h]; exact h.choose_spec

private theorem represents_view {xs : List (Entry α)} (h : Represents time q xs) :
    Valid time q ∧ view time q = xs.map Prod.snd := by
  have v : Valid time q := ⟨_, h⟩
  have m := model v
  have e : entries time q = xs :=
    List.Perm.eq_of_pairwise (by intros; unfold before at *; omega) m.sorted h.sorted (m.perm.symm.trans h.perm)
  exact ⟨v, by rw [view, e]⟩

theorem valid_empty (time : α → Int) : Valid time {} :=
  ⟨[], ⟨by intro p i hp; simp at hp, .refl _, .nil, by simp⟩⟩

theorem Valid.sorted (h : Valid time q) : (view time q).Pairwise (fun a b => time a ≤ time b) := by
  rw [view, List.pairwise_map]
  exact (model h).sorted.imp (by intro a b hab; unfold before at hab; omega)

def insert (time : α → Int) (x : α) : List α → List α
  | [] => [x]
  | y :: ys => if time x < time y then x :: y :: ys else y :: insert time x ys

private theorem insert_model (x : α) (seq : Nat) (xs : List (Entry α))
    (s : xs.Pairwise (before time)) (f : ∀ y ∈ xs, y.1 < seq) :
    ∃ ys, ((seq, x) :: xs).Perm ys ∧ ys.Pairwise (before time) ∧
      ys.map Prod.snd = insert time x (xs.map Prod.snd) := by
  induction xs with
  | nil => exact ⟨[(seq, x)], .refl _, by simp, rfl⟩
  | cons y xs ih =>
    rw [List.pairwise_cons] at s
    by_cases lt : time x < time y.2
    · refine ⟨(seq, x) :: y :: xs, .refl _, .cons ?_ (.cons s.1 s.2), by simp [insert, lt]⟩
      intro z hz
      rcases List.mem_cons.mp hz with rfl | hz
      · exact .inl lt
      have := s.1 z hz
      exact .inl (show time x < time z.2 by unfold before at this; omega)
    · obtain ⟨ys, perm, ord, e⟩ := ih s.2 (fun z hz => f z (.tail _ hz))
      refine ⟨y :: ys, (List.Perm.swap ..).trans (perm.cons y), .cons ?_ ord, by simp [insert, lt, e]⟩
      intro z hz
      rcases List.mem_cons.mp (perm.symm.subset hz) with rfl | hz
      · have := f y (.head _)
        simp only [before]; omega
      exact s.1 z hz

theorem push_view (h : Valid time q) (x : α) :
    Valid time (push time q x) ∧ view time (push time q x) = insert time x (view time q) := by
  have m := model h
  obtain ⟨ys, perm, ord, e⟩ := insert_model x q.next _ m.sorted m.fresh
  have hu : Ordered time (push time q x).data ∧
      (push time q x).data.toList.Perm (q.data.push (q.next, x)).toList := by
    apply up_ok
    · intro p i hp hi edge ne
      simp only [Array.size_push] at hp hi
      have ip : p < i := by unfold child at edge; omega
      rw [Array.getElem_push_lt (by omega), Array.getElem_push_lt (by omega)]
      exact m.ordered p i (by omega) (by omega) edge
    · intro p i hp hi _ edge
      simp only [Array.size_push] at hi
      unfold child at edge; omega
  change _ ∧ _ = insert time x ((entries time q).map Prod.snd)
  rw [← e]
  apply represents_view
  refine ⟨hu.1, hu.2.trans ?_, ord, ?_⟩
  · rw [Array.toList_push]
    exact (List.perm_append_singleton ..).trans ((m.perm.cons _).trans perm)
  · intro z hz
    change z.1 < q.next + 1
    rcases List.mem_cons.mp (perm.symm.subset hz) with rfl | hz
    · exact Nat.lt_succ_self _
    exact Nat.lt_succ_of_lt (m.fresh z hz)

private theorem drain_model (bound : Int) (n : Nat) (xs : List (Entry α)) (acc : List α)
    (m : Represents time q xs) (fuel : xs.length ≤ n) :
    let r := drainLoop time bound n q.data acc
    r.1 = acc.reverse ++ (xs.filter (fun x => decide (time x.2 ≤ bound))).map Prod.snd ∧
      Represents time ⟨q.next, r.2⟩ (xs.filter (fun x => !decide (time x.2 ≤ bound))) := by
  induction n generalizing q xs acc with
  | zero =>
    have : xs = [] := by simpa using fuel
    subst xs; simp [drainLoop]; exact m
  | succ n ih =>
    have len := m.perm.length_eq
    rw [Array.length_toList] at len
    cases xs with
    | nil =>
      have h : ¬0 < q.data.size := by simp [len]
      simp [drainLoop, h]; exact m
    | cons x xs =>
      have h : 0 < q.data.size := by simp [len]
      have first := (List.pairwise_cons.mp m.sorted).1
      have hx : q.data[0] = x := by
        have mem : q.data[0] ∈ x :: xs := m.perm.subset (by simp)
        rcases List.mem_cons.mp mem with e | mem
        · exact e
        have mx := m.perm.symm.subset (List.mem_cons_self ..)
        obtain ⟨i, hi, he⟩ := Array.mem_iff_getElem.mp (show x ∈ q.data by simpa using mx)
        have ge := root time q.data m.ordered h i hi
        rw [he] at ge
        exact absurd (first _ mem) ge
      rw [drainLoop, dite_eq_left h]
      dsimp only
      rw [hx]
      by_cases due : time x.2 ≤ bound
      · obtain ⟨ord, perm⟩ := pop_ok time q.data m.ordered h
        rw [hx] at perm
        have next : Represents time ⟨q.next, pop time q.data h⟩ xs :=
          ⟨ord, (List.perm_cons x).mp (perm.trans m.perm), (List.pairwise_cons.mp m.sorted).2,
            fun y hy => m.fresh y (.tail _ hy)⟩
        simpa [due, List.filter_cons, List.append_assoc] using
          ih xs (x.2 :: acc) next (by simpa using fuel)
      · have all : ∀ y ∈ x :: xs, ¬time y.2 ≤ bound := by
          intro y hy
          rcases List.mem_cons.mp hy with rfl | hy
          · exact due
          have := first y hy
          unfold before at this; omega
        rw [ite_eq_right due, List.filter_eq_nil_iff.mpr (by simpa using all),
          List.filter_eq_self.mpr (by simpa using all)]
        exact ⟨by simp, m⟩

theorem drain_view (h : Valid time q) (t : Int) :
    (drain time q t).1 = (view time q).filter (fun x => decide (time x ≤ t)) ∧
    Valid time (drain time q t).2 ∧
    view time (drain time q t).2 = (view time q).filter (fun x => !decide (time x ≤ t)) := by
  have m := model h
  have r := drain_model t q.data.size _ [] m (by simp [← m.perm.length_eq])
  simpa [drain, view, List.filter_map, Function.comp_def] using And.intro r.1 (represents_view r.2)

end Engine.Machine.StableHeap
