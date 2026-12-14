import Ref.Sim
import Ref.MachineV2

/-!
B4's version-2 simulation: stage 6's loop (`Ref/Sim.lean`, untouched) with `V2.tickV2` in place of
`MState.tick`. The SWAG queues (`V2.Side`) are threaded beside `SState`, so `Ctx.stepV2` is
`Ctx.step`'s text but for its signature, `let mut side`, item 8 (the ticks) and the return; the
replay harness's tests check that difference textually (`reference/replay/test`), and that a program with
no `sum`/`mean`/`std` gives byte-identical outputs under `run` and `run-v2`.
-/

namespace Ref
open Std V2

variable {α : Type} [Inhabited α] (N : NumOps α)

/-- `Ctx.start` with the v2 machine. -/
def Ctx.startV2 (c : Ctx α) : Except Abort (SState α × Side α) := do
  if !c.bound then throw .inputUnavailable
  let (mach0, side) := initV2 N c.p c.coins
  let s ← c.deliver { c.state0 N with machine := mach0 } (c.pol.wStart + c.pol.delta)
  let (mach, side) := tickV2 N c.p s.machine side (c.mask c.pol.wStart) c.pol.wStart
  return ({ s with machine := mach }, side)

/-- One 4h step from b (SEMANTICS.md §7, items 1 to 9), with the v2 tick: `Ctx.step`'s text
but for the signature, `side` and item 8. -/
def Ctx.stepV2 (c : Ctx α) (s : SState α) (side : Side α) (b : Int) : Except Abort (SState α × Side α) := do
  let p := c.p
  let m := c.m
  let v := c.v
  let pol := c.pol
  let stop := c.stop
  let ix := c.ix
  let coins := c.coins
  let mask := c.mask
  let deliver := c.deliver
  let execute := c.execute N
  let closeout := c.closeout N
  let mut s := s
  let mut side := side
  -- 1. funding
  for k in [1:5] do
    let h := b + k * HOUR
    for x in s.book.pos.filter (c.listed ·.1 h) do
      let coin := x.1
      match ix.rateAt[(coin, h)]?, latestOf ix m.bars h x with
      | some rate, some (_, bar) =>
        let price := bar.o
        let (book, paid) := s.book.settle N coin price rate
        s := { s with book, trace := s.trace.push (.funding h coin rate price paid) }
      | _, _ => throw .settlementMissing
  -- 2. marks
  let held := s.book.pos
  let latest : List (Nat × BarRow α) := held.filterMap (latestOf ix m.bars b)
  for (c, bar) in latest do
    s := { s with marks := s.marks.set! c bar.c }
  -- 3. margin
  let adverse (c : Nat) (q : α) : α := match assoc? latest c with
    | some bar => if N.lt N.zero q then bar.l else bar.h
    | none => s.marks[c]!
  let eqAdverse := N.add s.book.cash (total N (held.map fun (c, q) => N.mul q (adverse c q)))
  let maintenance := total N (held.map fun (c, q) =>
    N.div (N.mul (N.abs q) (adverse c q)) (N.mul (N.ofNat 2) v.minTierLeverage[c]!))
  if !held.isEmpty && N.lt eqAdverse maintenance then
    for (c, q) in held do
      s ← execute s (closeout c (N.neg q) (adverse c q) .liquidation (b + BAR) (assoc? latest c).get!.openTime)
  -- 4. delisting
  for (c, q) in s.book.pos do
    if b + BAR ≥ m.intervals[c]!.2 then
      s ← execute s (closeout c (N.neg q) s.marks[c]! .delisting (b + BAR) (assoc? latest c).get!.openTime)
  -- 5. bankruptcy
  s ← c.bankrupt N s b adverse latest
  -- 6. accounting
  let e1 := s.book.equity N s.marks
  let e2 := s.book.reconciled N s.marks
  if !accountingOk N e1 e2 then throw .accounting
  let costs := N.add s.book.fees s.book.slippage
  let (r, g) := if N.lt N.zero s.prevEquity then
      (if N.lt N.zero e1 then N.sub (N.div e1 s.prevEquity) N.one else N.neg N.one, N.div (N.sub (N.add (N.sub e1 s.prevEquity) costs) s.prevCosts) s.prevEquity)
    else (N.zero, N.zero)
  if !N.le (N.neg N.one) r then throw .bound
  s := { s with trace := s.trace.push (.equity (b + BAR) e1 e2), returns := s.returns.push r, gross := s.gross.push g,
                equity := s.equity.push e1, prevEquity := e1, prevCosts := costs }
  -- 7. fills
  let due := (s.orders.filter (·.1 == b + BAR)).map (·.2)
  s := { s with orders := s.orders.filter (·.1 != b + BAR) }
  if b + 3 * BAR ≤ stop then
    for o in due do
      match ix.barAt[(o.coin, b + BAR)]? with
      | some i =>
        let bar := m.bars[i]!
        if bar.trades ≥ 1 && N.lt N.zero e1 then
          let price := fillPrice N v o.coin o.qty bar.o
          let f : Fill α := {
            why := .fill
            coin := o.coin
            qty := o.qty
            inputsKnown := o.inputsKnown
            decisionPrice := o.price
            decided := o.decided
            submitted := o.decided
            filled := b + BAR
            sourceOpen := b + BAR
            reference := bar.o
            price := price
            fee := N.mul (N.mul (N.abs o.qty) price) v.takerFee }
          s ← execute s f
        else s := { s with trace := s.trace.push (.unfilled (b + BAR) o.coin o.qty) }
      | none => s := { s with trace := s.trace.push (.unfilled (b + BAR) o.coin o.qty) }
  -- 8. ticks
  for k in [1:5] do
    let h := b + k * HOUR
    s ← deliver s (h + pol.delta)
    let (mach, side') := tickV2 N p s.machine side (mask h) h
    s := { s with machine := mach }
    side := side'
  -- 9. decision
  let bigB := b + BAR
  let td := bigB + pol.delta
  let mut weights : List (Nat × α) := []
  for c in [0:coins] do
    let (start, stop') := m.intervals[c]!
    if !(start ≤ bigB && bigB + 2 * BAR ≤ stop') then continue
    let fresh := (s.machine.funding[c]!.map (·.event == bigB)).getD false && (s.machine.bar[c]!.map (·.event == bigB)).getD false
    if !fresh then
      s := { s with trace := s.trace.push (.hold td c "stale") }
      continue
    match s.machine.vals[p.weight]![c]! with
    | some w => weights := weights ++ [(c, w)]
    | none => s := { s with trace := s.trace.push (.hold td c "undefined") }
  let largest := weights.foldl (fun a (_, w) => N.max a (N.abs w)) N.zero
  let relative := total N (weights.map fun (_, w) => N.div (N.abs w) largest)
  let scaled (w : α) : α := if N.lt (maxGross N) (N.mul relative largest) then N.mul (N.div w largest) (N.div (maxGross N) relative) else w
  let gross := total N (weights.map fun (_, w) => N.abs (scaled w))
  if !(N.le gross (N.mul (maxGross N) (N.add N.one (N.ofBits 0x3D719799812DEA11)))) then throw .portfolio
  for (c, w) in weights do
    let w := scaled w
    let price := s.machine.bar[c]!.get!.c
    let held := (assoc? s.book.pos c).getD N.zero
    let dec := v.szDecimals[c]!
    let mut qty := if N.isZero w then N.neg held else truncate N (N.sub (N.div (N.mul w e1) price) held) dec
    if N.lt (maxOrderNotional N) (N.mul (N.abs qty) price) then
      qty := N.mul (N.signum qty) (truncate N (N.div (maxOrderNotional N) price) dec)
    if !N.isZero qty && (N.le v.minNotional (N.mul (N.abs qty) price) || N.isZero w) then
      s := { s with trace := s.trace.push (.decision td c w qty),
                    orders := s.orders ++ [(bigB + BAR, ⟨c, qty, price, s.machine.maxKnown, td⟩)] }
  return (s, side)

/-- `Ctx.steps` with the v2 machine. -/
def Ctx.stepsV2 (c : Ctx α) (k : Nat) : Except Abort (SState α × Side α) := do
  let mut (s, side) ← c.startV2 N
  for b in c.bounds.take k do
    (s, side) ← c.stepV2 N s side b
  return (s, side)

/-- `run` with the v2 machine: B4's version-2 reference run. -/
def runV2 (p : Program) (m : Market α) (v : Venue α) (pol : Policy) (stop : Int) : Except Abort (Run α) := do
  let c := Ctx.make p m v pol stop
  let (s, _) ← c.stepsV2 N c.bounds.length
  return { trace := s.trace, returns := s.returns, grossReturns := s.gross, equity := s.equity }

end Ref
