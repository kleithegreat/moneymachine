import Engine.Machine

namespace Engine.Laws

def step5Header : String :=
  r#"{"horizon":{"start":1775174400000,"end":1775174402001},"venue":{"fill":"pessimistic","lambda":0,"delta":0,"stale":60000,"cap":"10000","minimum":"0"},"cash":"10000","coins":[{"name":"A","sz_decimals":2,"figures":5,"decimals":4,"tiers":[{"from":"0","max_leverage":10}]}],"fees":[{"from":1775174400000,"tier":"base","maker":"0","taker":"0"}],"sources":{"listings":{"lag":0},"funding":{"encoding":"string","lag":0,"late":1000},"quotes":{"encoding":"string"},"trades":{"encoding":"string"},"observations":[]},"aliases":{"coins":{},"sources":{}}}"#

def step5Program : String :=
  r#"{"version":2,"tick":1,"decide_every":1,"leverage":1,"sources":[],"params":[],"let":[],"slots":[{"name":"entry","side":"buy","when":{"op":"gt","args":[{"exact":"1","unit":"1"},{"exact":"0","unit":"1"}]},"price":{"exact":"100.0019","unit":"usd/coin"},"size":{"exact":"1.239","unit":"coin"},"tif":"gtc","reduce_only":false},{"name":"exit","side":"sell","when":{"op":"gt","args":[{"input":"pos"},{"exact":"0","unit":"coin"}]},"price":{"exact":"110","unit":"usd/coin"},"size":"close","tif":"gtc","reduce_only":true}],"probes":[]}"#

def step5Events : List Engine.Machine.Event :=
  [{coin := 0, time := 1775174400000, known := 1775174400000,
    payload := .quote [{price := .placed 99 0, size := .placed 10 0}]
                      [{price := .placed 101 0, size := .placed 10 0}]},
   {coin := 0, time := 1775174400001, known := 1775174400001,
    payload := .quote [{price := .placed 99 0, size := .placed 10 0}]
                      [{price := .placed 100 0, size := .placed 123 2}]},
   {coin := 0, time := 1775174401001, known := 1775174401001,
    payload := .quote [{price := .placed 109 0, size := .placed 10 0}]
                      [{price := .placed 111 0, size := .placed 10 0}]},
   {coin := 0, time := 1775174401500, known := 1775174401500,
    payload := .trade 1 (.placed 111 0) (.placed 2 0) false}]

/-- Offers, not A7 matching: both the entry and the cycle-ending close are
given explicitly between the corresponding fed event and its tick. -/
def step5Moves : List Engine.Machine.Move :=
  match step5Events with
  | [q₀, q₁, q₂, trade] =>
    [.event q₀, .event q₁, .offer 0 0 [(123, 100)] .taker,
     .event q₂, .event trade, .offer 0 1 [(200, 110)] .maker]
  | _ => []

open Engine.Orders Engine.Machine

private def step5Run : Option Run :=
  (start step5Program step5Header).toOption.bind fun initial =>
    orderRun Engine.Lang.bitsOps initial step5Moves

private def placement (r : Run) : Bool :=
  r.placed.any (fun p => decide (p.order.coin = 0 ∧ p.order.slot = 0 ∧ p.order.side = .buy ∧
    p.value.price = 1000019 / 10000 ∧ p.value.target = some (1239 / 1000) ∧
    p.order.price = 100 ∧ p.order.target = some (123 / 100)))

private def replacement (r : Run) : Bool :=
  decide ((r.wishes.filter (fun w => decide (w.coin = 0 ∧ w.slot = 0 ∧ w.cycle = 1))).map (·.sent) =
    [1775174400000, 1775174401000]) &&
  decide ((r.placed.filter (fun p => decide (p.order.slot = 0 ∧ p.order.cycle = 1))).length = 1) &&
  r.fills.any (fun f => decide (f.order.slot = 0 ∧ f.units = 123 / 100))

private def cycleEnd (r : Run) : Bool :=
  r.fills.any (fun f => decide (f.units = 123 / 100 ∧ f.before.position 0 = 0)) &&
  r.steps.any (fun s => decide (s.time = 1775174401500 ∧ s.trigger = .fill 0 (-123 / 100) ∧
    s.before.position 0 = 123 / 100 ∧ s.ended = [0] ∧ s.before.cycle 0 = 1 ∧ s.after.position 0 = 0 ∧
    s.after.orders = [] ∧ s.after.cycle 0 = 2))

def x1WitnessCheck := step5Run.any placement
def r1WitnessCheck := step5Run.any replacement
def s1WitnessCheck := step5Run.any cycleEnd

-- Evaluate start and orderRun once. Three concurrent reductions of this
-- same stream would exceed the desktop's memory.
private theorem splitChecks (run : Option Run)
    (h : run.any (fun r => placement r && replacement r && cycleEnd r) = true) :
    run.any placement = true ∧ run.any replacement = true ∧ run.any cycleEnd = true := by
  cases run <;> simp [Option.any, and_assoc] at *
  exact h

set_option maxHeartbeats 4000000 in
private theorem orderChecks :
    x1WitnessCheck = true ∧ r1WitnessCheck = true ∧ s1WitnessCheck = true := by
  exact splitChecks step5Run (by decide +kernel)

theorem x1WitnessCheck_true : x1WitnessCheck = true := orderChecks.1
theorem r1WitnessCheck_true : r1WitnessCheck = true := orderChecks.2.1
theorem s1WitnessCheck_true : s1WitnessCheck = true := orderChecks.2.2

private theorem fromCheck {test : Run → Bool} (h : step5Run.any test = true) :
    ∃ initial run, start step5Program step5Header = .ok initial ∧
      orderRun Engine.Lang.bitsOps initial step5Moves = some run ∧ test run = true := by
  have ok (x : Except String State) (s : State) : x.toOption = some s → x = .ok s := by
    cases x <;> simp [Except.toOption]
  obtain ⟨run, hr, ht⟩ := (Option.any_eq_true _ _).mp h
  unfold step5Run at hr
  obtain ⟨initial, hs, he⟩ := Option.bind_eq_some_iff.mp hr
  exact ⟨initial, run, ok _ _ hs, he, ht⟩

theorem x1_witness :
    ∃ (initial : State) (run : Run) (p : Placement),
      start step5Program step5Header = .ok initial ∧
      orderRun Engine.Lang.bitsOps initial step5Moves = some run ∧
      p ∈ run.placed ∧ p.order.coin = 0 ∧ p.order.slot = 0 ∧ p.order.side = .buy ∧
      p.value.price = 1000019 / 10000 ∧ p.value.target = some (1239 / 1000) ∧
      p.order.price = 100 ∧ p.order.target = some (123 / 100) := by
  obtain ⟨initial, run, hs, hr, h⟩ := fromCheck x1WitnessCheck_true
  simp only [placement, List.any_eq_true, decide_eq_true_eq] at h
  obtain ⟨p, hp, facts⟩ := h
  exact ⟨initial, run, p, hs, hr, hp, facts⟩

theorem r1_witness :
    ∃ (initial : State) (run : Run), start step5Program step5Header = .ok initial ∧
      orderRun Engine.Lang.bitsOps initial step5Moves = some run ∧
      (run.wishes.filter (fun w => decide (w.coin = 0 ∧ w.slot = 0 ∧ w.cycle = 1))).map (·.sent) =
        [1775174400000, 1775174401000] ∧
      (run.placed.filter (fun p => decide (p.order.slot = 0 ∧ p.order.cycle = 1))).length = 1 ∧
      ∃ f ∈ run.fills, f.order.slot = 0 ∧ f.units = 123 / 100 := by
  obtain ⟨initial, run, hs, hr, h⟩ := fromCheck r1WitnessCheck_true
  simp only [replacement, Bool.and_eq_true, decide_eq_true_eq, List.any_eq_true] at h
  exact ⟨initial, run, hs, hr, h.1.1, h.1.2, h.2⟩

theorem s1_witness :
    ∃ (initial : State) (run : Run) (s : CycleStep),
      start step5Program step5Header = .ok initial ∧
      orderRun Engine.Lang.bitsOps initial step5Moves = some run ∧
      (∃ f ∈ run.fills, f.units = 123 / 100 ∧ f.before.position 0 = 0) ∧
      s ∈ run.steps ∧ s.time = 1775174401500 ∧ s.trigger = .fill 0 (-123 / 100) ∧
      s.before.position 0 = 123 / 100 ∧ s.ended = [0] ∧ s.before.cycle 0 = 1 ∧
       s.after.position 0 = 0 ∧ s.after.orders = [] ∧ s.after.cycle 0 = 2 := by
  obtain ⟨initial, run, hs, hr, h⟩ := fromCheck s1WitnessCheck_true
  simp only [cycleEnd, Bool.and_eq_true, List.any_eq_true, decide_eq_true_eq] at h
  obtain ⟨fill, s, hmem, facts⟩ := h
  exact ⟨initial, run, s, hs, hr, fill, hmem, facts⟩

end Engine.Laws
