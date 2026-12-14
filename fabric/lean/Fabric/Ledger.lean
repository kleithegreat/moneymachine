/-!
# Forecast ledger rules

A model of the writer in `fabric/transition/ledger.ml` (design: `wiki/systems/ledger.md`).
`Fabric.LedgerReplay` runs OCaml traces through these same definitions, so the
theorems below are about the functions the replay check compares against.

Modelled: the forecast and resolution tables as lists in `seq` order, the legacy cutoff,
the clock checks, the resolution window, unique identifiers and the hash chain.
Not modelled: input formats (probabilities, NUL, evidence digests, timestamp text),
which `ledger.ml` rejects before taking the write lock, and SQLite itself.

Times are microseconds since the Unix epoch. The hash is a parameter
`H : Forecast β → D → D` (row content and previous hash to entry hash), standing for
SHA-256 of the canonical payload; collision resistance enters only as an explicit
hypothesis of `chain_head_injective`.
-/

namespace Fabric.Ledger

set_option linter.unusedSectionVars false

/-- One forecast as hashed. `content` folds every other hashed column
(pod, entity, target, probability, crowd baseline, citations). -/
structure Forecast (β : Type) where
  id : String
  submittedAt : Int
  horizonEnd : Int
  content : β
  deriving DecidableEq, Repr

/-- One row of `forecasts`. -/
structure Row (β D : Type) where
  fc : Forecast β
  prevHash : D
  entryHash : D
  deriving DecidableEq, Repr

/-- One row of `resolutions`. -/
structure Resolution where
  id : String
  resolvedAt : Int
  outcome : Int
  deriving DecidableEq, Repr

/-- Both tables in `seq` order. Rows at positions below `legacy` (`seq ≤ legacy_seq`)
predate `ledger_origin` and are untrusted. -/
structure State (β D : Type) where
  legacy : Nat
  forecasts : List (Row β D)
  resolutions : List Resolution

/-- Rejections the model decides, named after `Ledger.error`. `duplicate` is the
`UNIQUE` constraint (`Constraint`). -/
inductive Err where
  | badOutcome
  | unknownForecast
  | legacyForecast
  | clockBackwards
  | horizonNotAfterSubmission
  | resolutionWindow
  | duplicate
  deriving DecidableEq, Repr

/-- A write request; `now` is the clock reading taken under the write lock. -/
inductive Op (β : Type) where
  | submit (now : Int) (id : String) (horizon : Int) (content : β)
  | resolve (now : Int) (id : String) (outcome : Int)
  deriving Repr

def Op.time {β : Type} : Op β → Int
  | .submit now .. => now
  | .resolve now .. => now

section Chain

variable {β D : Type} [DecidableEq D] (H : Forecast β → D → D)

/-- Hash of the newest row, or `p` for an empty table (`prev_hash` of the next row). -/
def headFrom (p : D) (rows : List (Row β D)) : D :=
  rows.foldl (fun _ r => r.entryHash) p

/-- One step of `verify_chain`'s fold. -/
def link : Option D → Row β D → Option D
  | none, _ => none
  | some prev, r => if r.prevHash = prev ∧ r.entryHash = H r.fc prev then some r.entryHash else none

/-- `verify_chain`: fold from the genesis hash in `seq` order. -/
def verify (g : D) (rows : List (Row β D)) : Bool :=
  (rows.foldl (link H) (some g)).isSome

/-- Every row links to its predecessor and carries the hash of its own content. -/
def Chain : D → List (Row β D) → Prop
  | _, [] => True
  | p, r :: rs => r.prevHash = p ∧ r.entryHash = H r.fc p ∧ Chain r.entryHash rs

theorem foldl_link_none (rows : List (Row β D)) : rows.foldl (link H) none = none := by
  induction rows with
  | nil => rfl
  | cons r rs ih => simpa [List.foldl, link] using ih

theorem verify_from_iff (p : D) (rows : List (Row β D)) :
    (rows.foldl (link H) (some p)).isSome = true ↔ Chain H p rows := by
  induction rows generalizing p with
  | nil => simp [Chain]
  | cons r rs ih =>
    by_cases h : r.prevHash = p ∧ r.entryHash = H r.fc p
    · simp only [List.foldl, link, h, and_self, ↓reduceIte, Chain]
      rw [ih]
      simp
    · simp only [List.foldl, link, h, ↓reduceIte, foldl_link_none, Chain, Option.isSome_none]
      constructor
      · intro hf; cases hf
      · intro hc; exact absurd ⟨hc.1, hc.2.1⟩ h

/-- The executable check is exactly the chain property. -/
theorem verify_iff (g : D) (rows : List (Row β D)) : verify H g rows = true ↔ Chain H g rows :=
  verify_from_iff H g rows

theorem headFrom_append (p : D) (xs ys : List (Row β D)) :
    headFrom (headFrom p xs) ys = headFrom p (xs ++ ys) := by
  simp [headFrom, List.foldl_append]

theorem headFrom_concat (p : D) (xs : List (Row β D)) (r : Row β D) :
    headFrom p (xs ++ [r]) = r.entryHash := by
  simp [headFrom, List.foldl_append]

theorem chain_append (p : D) (xs ys : List (Row β D)) :
    Chain H p (xs ++ ys) ↔ Chain H p xs ∧ Chain H (headFrom p xs) ys := by
  induction xs generalizing p with
  | nil => simp [Chain, headFrom]
  | cons r rs ih =>
    simp only [List.cons_append, Chain, ih]
    have : headFrom p (r :: rs) = headFrom r.entryHash rs := by simp [headFrom, List.foldl]
    rw [this]
    constructor
    · rintro ⟨h1, h2, h3, h4⟩; exact ⟨⟨h1, h2, h3⟩, h4⟩
    · rintro ⟨⟨h1, h2, h3⟩, h4⟩; exact ⟨h1, h2, h3, h4⟩

/-- Verification is prefix-closed: a valid chain stays valid when later rows are cut. -/
theorem verify_prefix (g : D) (xs ys : List (Row β D)) :
    verify H g (xs ++ ys) = true → verify H g xs = true := by
  rw [verify_iff, verify_iff, chain_append]
  exact fun h => h.1

/-- Appending the row the writer builds keeps the chain valid. -/
theorem chain_snoc (g : D) (rows : List (Row β D)) (fc : Forecast β) :
    Chain H g rows →
      Chain H g (rows ++ [⟨fc, headFrom g rows, H fc (headFrom g rows)⟩]) := by
  intro h
  rw [chain_append]
  exact ⟨h, rfl, rfl, trivial⟩

private theorem eq_nil_or_snoc (l : List α) : l = [] ∨ ∃ xs x, l = xs ++ [x] := by
  induction l with
  | nil => exact Or.inl rfl
  | cons a t ih =>
    right
    rcases ih with h | ⟨xs, x, h⟩
    · exact ⟨[], a, by simp [h]⟩
    · exact ⟨a :: xs, x, by simp [h]⟩

/-- Tamper evidence. If the hash is injective on (content, previous hash) and never
returns the genesis value, two valid chains with the same head hash are equal: changing,
inserting, deleting or reordering any row changes the head or breaks verification. -/
theorem chain_head_injective (g : D)
    (hinj : ∀ f f' p p', H f p = H f' p' → f = f' ∧ p = p')
    (hg : ∀ f p, H f p ≠ g) :
    ∀ (n : Nat) (xs ys : List (Row β D)), xs.length + ys.length ≤ n →
      Chain H g xs → Chain H g ys → headFrom g xs = headFrom g ys → xs = ys := by
  intro n
  induction n with
  | zero =>
    intro xs ys hlen _ _ _
    have hx : xs = [] := List.eq_nil_of_length_eq_zero (by omega)
    have hy : ys = [] := List.eq_nil_of_length_eq_zero (by omega)
    simp [hx, hy]
  | succ n ih =>
    intro xs ys hlen hcx hcy hhead
    rcases eq_nil_or_snoc xs with rfl | ⟨xs', a, rfl⟩ <;>
      rcases eq_nil_or_snoc ys with rfl | ⟨ys', b, rfl⟩
    · rfl
    · rw [chain_append] at hcy
      obtain ⟨_, _, hb, _⟩ := hcy
      rw [headFrom_concat] at hhead
      exact absurd (hhead.trans hb).symm (hg _ _)
    · rw [chain_append] at hcx
      obtain ⟨_, _, ha, _⟩ := hcx
      rw [headFrom_concat] at hhead
      exact absurd (hhead.symm.trans ha).symm (hg _ _)
    · rw [chain_append] at hcx hcy
      obtain ⟨hx', hap, hah, _⟩ := hcx
      obtain ⟨hy', hbp, hbh, _⟩ := hcy
      rw [headFrom_concat, headFrom_concat] at hhead
      obtain ⟨hfc, hprev⟩ := hinj _ _ _ _ (hah.symm.trans (hhead.trans hbh))
      have hlen' : xs'.length + ys'.length ≤ n := by simp at hlen; omega
      have hxs : xs' = ys' := ih xs' ys' hlen' hx' hy' hprev
      subst hxs
      have hab : a = b := by
        cases a; cases b
        simp only at hfc hap hbp hhead
        simp [hfc, hhead, hap, hbp]
      rw [hab]

end Chain

section Writer

variable {β D : Type} [DecidableEq D] (H : Forecast β → D → D) (g : D)

/-- Rows written under `ledger_origin` (`seq > legacy_seq`). -/
def trusted (s : State β D) : List (Row β D) := s.forecasts.drop s.legacy

def ids (rows : List (Row β D)) : List String := rows.map (·.fc.id)

/-- Resolutions of trusted forecasts, in `seq` order (the clock query's join). -/
def trustedRes (s : State β D) : List Resolution :=
  s.resolutions.filter (fun r => decide (r.id ∈ ids (trusted s)))

/-- `write_time`: the newest trusted submission and the newest trusted resolution must not
be later than the clock reading. Only the last row of each is read. -/
def clockOk (s : State β D) (now : Int) : Bool :=
  ((trusted s).getLast?.map (·.fc.submittedAt)).all (· ≤ now) &&
    ((trustedRes s).getLast?.map (·.resolvedAt)).all (· ≤ now)

/-- `submit_forecast` after input validation: clock, horizon, then the `UNIQUE` insert. -/
def submit (s : State β D) (now : Int) (id : String) (horizon : Int) (content : β) :
    Except Err (State β D) :=
  if !clockOk s now then .error .clockBackwards
  else if horizon ≤ now then .error .horizonNotAfterSubmission
  else if id ∈ ids s.forecasts then .error .duplicate
  else
    let fc : Forecast β := ⟨id, now, horizon, content⟩
    let prev := headFrom g s.forecasts
    .ok { s with forecasts := s.forecasts ++ [⟨fc, prev, H fc prev⟩] }

/-- `resolve_forecast`: outcome, lookup, legacy cutoff, clock, window, then the
`UNIQUE` insert. -/
def resolve (s : State β D) (now : Int) (id : String) (outcome : Int) :
    Except Err (State β D) :=
  if outcome ≠ 0 ∧ outcome ≠ 1 then .error .badOutcome
  else if id ∈ ids (s.forecasts.take s.legacy) then .error .legacyForecast
  else match (trusted s).find? (fun r => decide (r.fc.id = id)) with
    | none => .error .unknownForecast
    | some f =>
      if !clockOk s now then .error .clockBackwards
      else if !decide (f.fc.submittedAt < f.fc.horizonEnd ∧ f.fc.horizonEnd ≤ now) then
        .error .resolutionWindow
      else if id ∈ s.resolutions.map (·.id) then .error .duplicate
      else .ok { s with resolutions := s.resolutions ++ [⟨id, now, outcome⟩] }

def step (s : State β D) : Op β → Except Err (State β D)
  | .submit now id horizon content => submit H g s now id horizon content
  | .resolve now id outcome => resolve s now id outcome

/-- A run: each write commits or rolls back whole (one `BEGIN IMMEDIATE` transaction).
Returns the final state and the clock readings of committed writes, in order. -/
def run : State β D → List (Op β) → State β D × List Int
  | s, [] => (s, [])
  | s, op :: ops =>
    match step H g s op with
    | .error _ => run s ops
    | .ok s' =>
      let r := run s' ops
      (r.1, op.time :: r.2)

/-! ## Append-only -/

theorem submit_append {s s' : State β D} {now id horizon content}
    (h : submit H g s now id horizon content = .ok s') :
    s'.legacy = s.legacy ∧ s'.resolutions = s.resolutions ∧
      s'.forecasts = s.forecasts ++
        [⟨⟨id, now, horizon, content⟩, headFrom g s.forecasts,
          H ⟨id, now, horizon, content⟩ (headFrom g s.forecasts)⟩] := by
  unfold submit at h
  split at h; · cases h
  split at h; · cases h
  split at h; · cases h
  cases h
  exact ⟨rfl, rfl, rfl⟩

theorem resolve_append {s s' : State β D} {now id outcome}
    (h : resolve s now id outcome = .ok s') :
    s'.legacy = s.legacy ∧ s'.forecasts = s.forecasts ∧
      s'.resolutions = s.resolutions ++ [⟨id, now, outcome⟩] := by
  unfold resolve at h
  split at h; · cases h
  split at h; · cases h
  split at h; · cases h
  split at h; · cases h
  split at h; · cases h
  split at h; · cases h
  cases h
  exact ⟨rfl, rfl, rfl⟩

/-- Every committed write only appends: rows already present are unchanged. -/
theorem step_append {s s' : State β D} {op : Op β} (h : step H g s op = .ok s') :
    s'.legacy = s.legacy ∧ s.forecasts <+: s'.forecasts ∧ s.resolutions <+: s'.resolutions := by
  cases op with
  | submit now id horizon content =>
    obtain ⟨h1, h2, h3⟩ := submit_append H g h
    exact ⟨h1, ⟨_, h3.symm⟩, h2 ▸ List.prefix_refl _⟩
  | resolve now id outcome =>
    obtain ⟨h1, h2, h3⟩ := resolve_append h
    exact ⟨h1, h2 ▸ List.prefix_refl _, ⟨_, h3.symm⟩⟩

theorem run_append (s : State β D) (ops : List (Op β)) :
    (run H g s ops).1.legacy = s.legacy ∧ s.forecasts <+: (run H g s ops).1.forecasts ∧
      s.resolutions <+: (run H g s ops).1.resolutions := by
  induction ops generalizing s with
  | nil => exact ⟨rfl, List.prefix_refl _, List.prefix_refl _⟩
  | cons op ops ih =>
    simp only [run]
    split
    · exact ih s
    · rename_i s' hs
      obtain ⟨l1, f1, r1⟩ := step_append H g hs
      obtain ⟨l2, f2, r2⟩ := ih s'
      exact ⟨l2.trans l1, f1.trans f2, r1.trans r2⟩

/-! ## Hash chain -/

theorem step_chain {s s' : State β D} {op : Op β} (h : step H g s op = .ok s') :
    Chain H g s.forecasts → Chain H g s'.forecasts := by
  cases op with
  | submit now id horizon content =>
    obtain ⟨_, _, h3⟩ := submit_append H g h
    rw [h3]
    exact chain_snoc H g _ _
  | resolve now id outcome =>
    obtain ⟨_, h2, _⟩ := resolve_append h
    rw [h2]; exact fun hc => hc

/-- A ledger that verifies keeps verifying under any sequence of writes. -/
theorem run_verify (s : State β D) (ops : List (Op β)) :
    verify H g s.forecasts = true → verify H g (run H g s ops).1.forecasts = true := by
  rw [verify_iff, verify_iff]
  induction ops generalizing s with
  | nil => exact id
  | cons op ops ih =>
    intro hc
    simp only [run]
    split
    · exact ih s hc
    · rename_i s' hs
      exact ih s' (step_chain H g hs hc)


/-! ## Clock and resolution rules

The ledger stores no interleaving of the two tables, so the cross-table clock rule is
stated over runs: committed writes carry non-decreasing clock readings (`run_times`). -/

/-- Clock readings stored in trusted rows of both tables. -/
def writeTimes (s : State β D) : List Int :=
  (trusted s).map (·.fc.submittedAt) ++ (trustedRes s).map (·.resolvedAt)

/-- Invariants of every ledger the writer produces. A legacy database satisfies them at
its first open when identifiers are unique and every resolution names a forecast
(`good_init`); `ledger-audit` reports ordering anomalies in legacy rows separately. -/
structure Good (s : State β D) : Prop where
  legacy_le : s.legacy ≤ s.forecasts.length
  ids_nodup : (ids s.forecasts).Nodup
  res_ids_nodup : (s.resolutions.map (·.id)).Nodup
  res_known : ∀ x ∈ s.resolutions, x.id ∈ ids s.forecasts
  sub_sorted : (trusted s).Pairwise (fun a b => a.fc.submittedAt ≤ b.fc.submittedAt)
  res_sorted : (trustedRes s).Pairwise (fun a b => a.resolvedAt ≤ b.resolvedAt)
  horizon : ∀ r ∈ trusted s, r.fc.submittedAt < r.fc.horizonEnd
  window : ∀ x ∈ trustedRes s, ∃ r ∈ trusted s, r.fc.id = x.id ∧ r.fc.horizonEnd ≤ x.resolvedAt

theorem good_init (legacy : List (Row β D)) (res : List Resolution)
    (h1 : (ids legacy).Nodup) (h2 : (res.map (·.id)).Nodup)
    (h3 : ∀ x ∈ res, x.id ∈ ids legacy) :
    Good (⟨legacy.length, legacy, res⟩ : State β D) := by
  have ht : trusted (⟨legacy.length, legacy, res⟩ : State β D) = [] := by simp [trusted]
  have hr : trustedRes (⟨legacy.length, legacy, res⟩ : State β D) = [] := by
    simp [trustedRes, ht, ids]
  exact ⟨Nat.le_refl _, h1, h2, h3, by simp [ht], by simp [hr], by simp [ht], by simp [hr]⟩

private theorem all_le_iff_sorted {α : Type} (k : α → Int) (l : List α) (now : Int)
    (hs : l.Pairwise (fun a b => k a ≤ k b)) :
    (l.getLast?.map k).all (· ≤ now) = true ↔ ∀ a ∈ l, k a ≤ now := by
  rcases eq_nil_or_snoc l with rfl | ⟨xs, x, rfl⟩
  · simp
  · rw [List.pairwise_append] at hs
    simp only [List.getLast?_append, List.getLast?_singleton, Option.some_or, Option.map_some,
      Option.all_some, decide_eq_true_eq, List.mem_append, List.mem_singleton]
    constructor
    · intro hx a ha
      rcases ha with ha | rfl
      · exact Int.le_trans (hs.2.2 a ha x (List.mem_singleton_self x)) hx
      · exact hx
    · intro h; exact h x (Or.inr rfl)

/-- Reading only the newest row of each table (as `write_time` does) is the same as
checking every trusted clock reading. -/
theorem clockOk_iff {s : State β D} (hs : Good s) (now : Int) :
    clockOk s now = true ↔ ∀ t ∈ writeTimes s, t ≤ now := by
  unfold clockOk writeTimes
  rw [Bool.and_eq_true, all_le_iff_sorted _ _ _ hs.sub_sorted,
    all_le_iff_sorted _ _ _ hs.res_sorted]
  simp only [List.mem_append, List.mem_map]
  constructor
  · rintro ⟨h1, h2⟩ t (⟨a, ha, rfl⟩ | ⟨a, ha, rfl⟩)
    · exact h1 a ha
    · exact h2 a ha
  · intro h
    exact ⟨fun a ha => h _ (Or.inl ⟨a, ha, rfl⟩), fun a ha => h _ (Or.inr ⟨a, ha, rfl⟩)⟩

theorem submit_ok {s s' : State β D} {now id horizon content}
    (h : submit H g s now id horizon content = .ok s') :
    clockOk s now = true ∧ now < horizon ∧ id ∉ ids s.forecasts ∧
      s' = { s with forecasts := s.forecasts ++
        [⟨⟨id, now, horizon, content⟩, headFrom g s.forecasts,
          H ⟨id, now, horizon, content⟩ (headFrom g s.forecasts)⟩] } := by
  unfold submit at h
  split at h
  · cases h
  · rename_i hc
    split at h
    · cases h
    · rename_i hh
      split at h
      · cases h
      · rename_i hd
        cases h
        exact ⟨by simpa using hc, by omega, hd, rfl⟩

theorem resolve_ok {s s' : State β D} {now id outcome}
    (h : resolve s now id outcome = .ok s') :
    (outcome = 0 ∨ outcome = 1) ∧
      (∃ f ∈ trusted s, f.fc.id = id ∧ f.fc.submittedAt < f.fc.horizonEnd ∧
        f.fc.horizonEnd ≤ now) ∧
      clockOk s now = true ∧ id ∉ s.resolutions.map (·.id) ∧
      s' = { s with resolutions := s.resolutions ++ [⟨id, now, outcome⟩] } := by
  unfold resolve at h
  split at h
  · cases h
  · rename_i ho
    split at h
    · cases h
    · split at h
      · cases h
      · rename_i f hf
        split at h
        · cases h
        · rename_i hc
          split at h
          · cases h
          · rename_i hw
            split at h
            · cases h
            · rename_i hd
              cases h
              refine ⟨by omega, ⟨f, List.mem_of_find?_eq_some hf, ?_, ?_⟩, by simpa using hc, hd, rfl⟩
              · simpa using List.find?_some hf
              · simpa using hw

private theorem trusted_snoc {s : State β D} (hs : Good s) (r : Row β D) :
    trusted { s with forecasts := s.forecasts ++ [r] } = trusted s ++ [r] := by
  simp [trusted, List.drop_append_of_le_length hs.legacy_le]

/-- A fresh identifier names no stored resolution, so a submission leaves the trusted
resolutions unchanged. -/
private theorem trustedRes_snoc {s : State β D} (hs : Good s) {id : String}
    (hd : id ∉ ids s.forecasts) (fc : Forecast β) (p e : D) (hfc : fc.id = id := by rfl) :
    trustedRes { s with forecasts := s.forecasts ++ [⟨fc, p, e⟩] } = trustedRes s := by
  unfold trustedRes
  rw [trusted_snoc hs]
  apply List.filter_congr
  intro x hx
  have hk := hs.res_known x hx
  have hne : x.id ≠ fc.id := fun e => hd (hfc ▸ e ▸ hk)
  simp [ids, hne]

theorem submit_good {s s' : State β D} {now id horizon content} (hs : Good s)
    (h : submit H g s now id horizon content = .ok s') : Good s' := by
  obtain ⟨hc, hh, hd, rfl⟩ := submit_ok H g h
  have hall := (clockOk_iff hs now).1 hc
  have ht := trusted_snoc hs ⟨⟨id, now, horizon, content⟩, headFrom g s.forecasts,
    H ⟨id, now, horizon, content⟩ (headFrom g s.forecasts)⟩
  have hres := trustedRes_snoc hs hd ⟨id, now, horizon, content⟩ (headFrom g s.forecasts)
    (H ⟨id, now, horizon, content⟩ (headFrom g s.forecasts))
  refine ⟨?_, ?_, hs.res_ids_nodup, ?_, ?_, ?_, ?_, ?_⟩
  · simp only [List.length_append]; have := hs.legacy_le; omega
  · simp only [ids, List.map_append, List.map_cons, List.map_nil]
    rw [List.nodup_append]
    exact ⟨hs.ids_nodup, List.nodup_cons.2 ⟨List.not_mem_nil, List.nodup_nil⟩,
      fun a ha b hb => by
        simp at hb; subst hb; intro e; subst e; exact hd ha⟩
  · intro x hx
    have := hs.res_known x hx
    simp only [ids, List.map_append, List.mem_append] at this ⊢
    exact Or.inl this
  · rw [ht, List.pairwise_append]
    refine ⟨hs.sub_sorted, List.pairwise_singleton _ _, ?_⟩
    intro a ha b hb
    simp at hb; subst hb
    exact hall _ (by simp [writeTimes]; exact Or.inl ⟨a, ha, rfl⟩)
  · rw [hres]; exact hs.res_sorted
  · rw [ht]; intro r hr
    simp only [List.mem_append, List.mem_singleton] at hr
    rcases hr with hr | rfl
    · exact hs.horizon r hr
    · exact hh
  · rw [hres, ht]; intro x hx
    obtain ⟨r, hr, e⟩ := hs.window x hx
    exact ⟨r, List.mem_append_left _ hr, e⟩

theorem resolve_good {s s' : State β D} {now id outcome} (hs : Good s)
    (h : resolve s now id outcome = .ok s') : Good s' := by
  obtain ⟨_, ⟨f, hf, hfid, hlt, hle⟩, hc, hd, rfl⟩ := resolve_ok h
  have hall := (clockOk_iff hs now).1 hc
  have ht : trusted { s with resolutions := s.resolutions ++ [⟨id, now, outcome⟩] } =
      trusted s := rfl
  have hid : id ∈ ids (trusted s) := by simp only [ids, List.mem_map]; exact ⟨f, hf, hfid⟩
  have hres : trustedRes { s with resolutions := s.resolutions ++ [⟨id, now, outcome⟩] } =
      trustedRes s ++ [⟨id, now, outcome⟩] := by
    simp [trustedRes, ht, List.filter_append, hid]
  refine ⟨hs.legacy_le, hs.ids_nodup, ?_, ?_, hs.sub_sorted, ?_, hs.horizon, ?_⟩
  · simp only [List.map_append, List.map_cons, List.map_nil]
    rw [List.nodup_append]
    exact ⟨hs.res_ids_nodup, List.nodup_cons.2 ⟨List.not_mem_nil, List.nodup_nil⟩,
      fun a ha b hb => by
        simp at hb; subst hb; intro e; subst e; exact hd ha⟩
  · intro x hx
    simp only [List.mem_append, List.mem_singleton] at hx
    rcases hx with hx | rfl
    · exact hs.res_known x hx
    · simp only [ids, List.mem_map]
      exact ⟨f, List.mem_of_mem_drop hf, hfid⟩
  · rw [hres, List.pairwise_append]
    refine ⟨hs.res_sorted, List.pairwise_singleton _ _, ?_⟩
    intro a ha b hb
    simp at hb; subst hb
    exact hall _ (by simp [writeTimes]; exact Or.inr ⟨a, ha, rfl⟩)
  · rw [hres, ht]; intro x hx
    simp only [List.mem_append, List.mem_singleton] at hx
    rcases hx with hx | rfl
    · exact hs.window x hx
    · exact ⟨f, hf, hfid, hle⟩

theorem step_good {s s' : State β D} {op : Op β} (hs : Good s)
    (h : step H g s op = .ok s') : Good s' := by
  cases op with
  | submit => exact submit_good H g hs h
  | resolve => exact resolve_good hs h

/-- A committed write is not earlier than any trusted clock reading already stored, and
adds exactly its own reading. -/
theorem step_time {s s' : State β D} {op : Op β} (hs : Good s)
    (h : step H g s op = .ok s') :
    (∀ t ∈ writeTimes s, t ≤ op.time) ∧ (∀ t, t ∈ writeTimes s' ↔ t ∈ writeTimes s ∨ t = op.time) := by
  cases op with
  | submit now id horizon content =>
    obtain ⟨hc, _, _, rfl⟩ := submit_ok H g h
    refine ⟨(clockOk_iff hs now).1 hc, fun t => ?_⟩
    have hres := trustedRes_snoc hs (submit_ok H g h).2.2.1 ⟨id, now, horizon, content⟩
      (headFrom g s.forecasts) (H ⟨id, now, horizon, content⟩ (headFrom g s.forecasts))
    simp only [writeTimes, hres, trusted_snoc hs, Op.time, List.map_append, List.mem_append,
      List.map_cons, List.map_nil, List.mem_singleton]
    constructor
    · rintro ((h1 | h1) | h1)
      · exact Or.inl (Or.inl h1)
      · exact Or.inr h1
      · exact Or.inl (Or.inr h1)
    · rintro ((h1 | h1) | h1)
      · exact Or.inl (Or.inl h1)
      · exact Or.inr h1
      · exact Or.inl (Or.inr h1)
  | resolve now id outcome =>
    obtain ⟨_, ⟨f, hf, hfid, _, _⟩, hc, _, rfl⟩ := resolve_ok h
    refine ⟨(clockOk_iff hs now).1 hc, fun t => ?_⟩
    have hid : id ∈ ids (trusted s) := by simp only [ids, List.mem_map]; exact ⟨f, hf, hfid⟩
    have ht : trusted { s with resolutions := s.resolutions ++ [⟨id, now, outcome⟩] } =
        trusted s := rfl
    have hres : trustedRes { s with resolutions := s.resolutions ++ [⟨id, now, outcome⟩] } =
        trustedRes s ++ [⟨id, now, outcome⟩] := by
      simp [trustedRes, ht, List.filter_append, hid]
    simp only [writeTimes, hres, ht, Op.time, List.map_append, List.mem_append,
      List.map_cons, List.map_nil, List.mem_singleton]
    constructor
    · rintro (h1 | h1 | h1)
      · exact Or.inl (Or.inl h1)
      · exact Or.inl (Or.inr h1)
      · exact Or.inr h1
    · rintro ((h1 | h1) | h1)
      · exact Or.inl h1
      · exact Or.inr (Or.inl h1)
      · exact Or.inr (Or.inr h1)

/-- Committed writes carry non-decreasing clock readings, none earlier than a trusted
reading stored before the run, and every invariant of `Good` holds at the end. -/
theorem run_times (s : State β D) (ops : List (Op β)) (hs : Good s) :
    (run H g s ops).2.Pairwise (· ≤ ·) ∧
      (∀ t ∈ writeTimes s, ∀ u ∈ (run H g s ops).2, t ≤ u) ∧ Good (run H g s ops).1 := by
  induction ops generalizing s with
  | nil => exact ⟨List.Pairwise.nil, by simp [run], hs⟩
  | cons op ops ih =>
    simp only [run]
    split
    · exact ih s hs
    · rename_i s' hst
      have hs' := step_good H g hs hst
      obtain ⟨hle, hmem⟩ := step_time H g hs hst
      obtain ⟨p, ge, gd⟩ := ih s' hs'
      refine ⟨List.Pairwise.cons (fun u hu => ge _ ((hmem _).2 (Or.inr rfl)) u hu) p, ?_, gd⟩
      intro t ht u hu
      rcases List.mem_cons.1 hu with rfl | hu
      · exact hle t ht
      · exact ge t ((hmem t).2 (Or.inl ht)) u hu

end Writer

/-! ## Symbolic hashes

The replay check (`Fabric.LedgerReplay`) instantiates `H` with the free term algebra
below. It satisfies both hypotheses of `chain_head_injective`, and the replay checks that
the writer's SHA-256 digests are a bijective renaming of these terms on every trace. -/

inductive Sym (β : Type) where
  | genesis
  | node (fc : Forecast β) (prev : Sym β)
  /-- A digest the writer did not produce in this trace (a tampered field). -/
  | foreign (hex : String)
  deriving DecidableEq, Repr

theorem sym_chain_head_injective {β : Type} [DecidableEq β] (xs ys : List (Row β (Sym β)))
    (hx : Chain Sym.node .genesis xs) (hy : Chain Sym.node .genesis ys)
    (hh : headFrom .genesis xs = headFrom .genesis ys) : xs = ys :=
  chain_head_injective Sym.node .genesis
    (fun _ _ _ _ h => by cases h; exact ⟨rfl, rfl⟩) (fun _ _ h => by cases h)
    _ xs ys (Nat.le_refl _) hx hy hh

end Fabric.Ledger
