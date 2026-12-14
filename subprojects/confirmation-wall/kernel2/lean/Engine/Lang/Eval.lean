import Engine.Lang.Num
import Engine.Lang.Syntax
import Engine.Orders.Value

/-!
# The evaluator (reference/SEMANTICS.md §1, §4 to §6; KERNEL.md A17)

One tick evaluates every node, in index order, for every coin. A float or bool node's value is a number, or `none`
when it is undefined; booleans are `N.truth`. An exact node's value is a rational beside it, in a second array, and
`none` when it is undefined. The two arrays are written in one pass because the crossings and the comparisons of
exact numbers read across them. Windows count ticks.
-/

namespace Engine.Lang

variable {α : Type}

/-- A tick as the evaluator takes it: the coins in view, the declared sources' values by coin, the time, and the
view's exact inputs by coin, built-in input name and, for a slot's input, the slot's index. -/
structure Tick (α : Type) where
  inView : Nat → Bool
  input : Nat → String → Option α
  time : Int
  exactInput : Nat → String → Option Nat → Option Rat := fun _ _ _ => none

/-- Slots grow on first use. Popping either end only changes indices. -/
structure Ring (β : Type) where
  cap : Nat
  data : Array β := #[]
  head : Nat := 0
  len : Nat := 0
  deriving DecidableEq, Repr

def Ring.pop {β} (r : Ring β) : Ring β :=
  { r with head := (r.head + 1) % r.cap, len := r.len - 1 }

def Ring.push {β} (r : Ring β) (x : β) : Ring β :=
  let i := (r.head + r.len) % r.cap
  { r with len := r.len + 1, data := if i == r.data.size then r.data.push x else r.data.set! i x }

def Ring.trim {β} (r : Ring β) (drop : β → Bool) : Nat → Nat
  | 0 => 0
  | k + 1 =>
    if r.data[(r.head + k) % r.cap]?.any drop then r.trim drop k else k + 1

inductive Agg (α : Type) where
  | empty
  | bad (k : Nat)
  | good (k : Nat) (sum mean m2 : α)
  deriving DecidableEq, Repr

def Agg.len : Agg α → Nat
  | .empty => 0
  | .good k .. | .bad k => k

variable (N : NumOps α)

def Agg.ofOpt : Option α → Agg α
  | none => .bad 1
  | some x => .good 1 x x N.zero

/-- A17: operands are chronological; neither the rounding order nor the empty identity is interchangeable. -/
def Agg.combine : Agg α → Agg α → Agg α
  | .empty, b => b
  | a, .empty => a
  | .good i s a x, .good j t b y =>
    let k := i + j
    let d := N.sub b a
    let w := N.div (N.ofNat j) (N.ofNat k)
    let mean := if N.finite d then N.add a (N.mul d w)
      else N.add (N.mul (N.div (N.ofNat i) (N.ofNat k)) a) (N.mul w b)
    .good k (N.add s t) mean (N.add (N.add x y) (N.mul (N.mul d d) (N.mul (N.ofNat i) w)))
  | a, b => .bad (a.len + b.len)

/-- Unboxed words for binary64; arbitrary number systems need not have a bit encoding. -/
inductive Words (α : Type) where
  | boxed (xs : Array α)
  | bits (xs : ByteArray)
  deriving DecidableEq

instance [Repr α] : Repr (Words α) where
  reprPrec w p := match w with
    | .boxed a => reprPrec a p
    | .bits a => reprPrec a.data p

def Words.new (capacity : Nat) : Words α :=
  if N.packable.isSome then .bits (.emptyWithCapacity (8 * capacity)) else .boxed #[]

def Words.push : Words α → α → Words α
  | .boxed a, x => .boxed (a.push x)
  | .bits a, x =>
    let b := N.toBits x
    .bits ((((((((a.push b.toUInt8).push (b >>> 8).toUInt8).push (b >>> 16).toUInt8).push
      (b >>> 24).toUInt8).push (b >>> 32).toUInt8).push (b >>> 40).toUInt8).push
      (b >>> 48).toUInt8).push (b >>> 56).toUInt8)

def Words.read : Words α → Nat → α
  | .boxed a, i => a[i]?.getD N.zero
  | .bits a, i =>
    let byte := fun j => (a.get! (8 * i + j)).toUInt64
    N.ofBits (byte 0 ||| byte 1 <<< 8 ||| byte 2 <<< 16 ||| byte 3 <<< 24 |||
      byte 4 <<< 32 ||| byte 5 <<< 40 ||| byte 6 <<< 48 ||| byte 7 <<< 56)

structure Swag (α : Type) where
  front : Words α
  frontLen : Nat
  frontGoodLen : Nat
  back : Words α
  valid : ByteArray
  backAgg : Agg α
  deriving DecidableEq

instance [Repr α] : Repr (Swag α) where
  reprPrec q := reprPrec (q.front, q.frontLen, q.frontGoodLen, q.back, q.valid.data, q.backAgg)

def Swag.new : Swag α := ⟨Words.new N 0, 0, 0, Words.new N 0, .empty, .empty⟩

/-- Only store fields needed by the eventual query: `std` needs mean and m2, others one word.
After the first missing value all longer suffixes are bad, represented by length alone. -/
def Swag.flip (kind : Window) (back : Words α) (valid : ByteArray) :
    Nat → Agg α → Words α → Words α × Nat
  | _, .bad k, front => (front, k - 1)
  | _, .empty, front => (front, 0)
  | i, acc@(.good k s m v), front =>
    let front := match kind with
      | .sum => Words.push N front s
      | .mean => Words.push N front m
      | _ => Words.push N (Words.push N front m) v
    match i with
    | 0 => (front, k)
    | j + 1 =>
      if valid[i]! == 0 then (front, k)
      else flip kind back valid j (Agg.combine N (.ofOpt N (some (Words.read N back i))) acc) front

def Swag.push (kind : Window) (n : Nat) (q : Swag α) (x : Option α) : Swag α :=
  let one := Agg.ofOpt N x
  let k := q.backAgg.len
  if q.frontLen == 0 && k == n then
    -- The incoming tick is the virtual last slot; never allocate n+1 or combine index zero.
    let (front, good) := flip N kind q.back q.valid (k - 1) one
      (Words.new N (if kind == .std then 2 * n else n))
    ⟨front, n, good, Words.new N n, .emptyWithCapacity n, .empty⟩
  else
    { q with frontLen := if q.frontLen + k ≥ n then q.frontLen - 1 else q.frontLen,
             back := Words.push N q.back (x.getD N.zero), valid := q.valid.push (if x.isSome then 1 else 0),
             backAgg := Agg.combine N q.backAgg one }

def Swag.query (kind : Window) (n : Nat) (q : Swag α) : Option α :=
  let k := q.frontLen
  if k + q.backAgg.len < n then none else
  let a := if k == 0 then Agg.empty else if k > q.frontGoodLen then .bad k else
    let get := Words.read N q.front
    match kind with
    | .sum => .good k (get (k - 1)) N.zero N.zero
    | .mean => .good k N.zero (get (k - 1)) N.zero
    | _ => .good k N.zero (get (2 * k - 2)) (get (2 * k - 1))
  match Agg.combine N a q.backAgg with
  | .good _ s m v => N.keep (match kind with
    | .sum => s
    | .mean => m
    | _ => N.sqrt (N.div v (N.ofNat n)))
  | _ => none

inductive Win (α : Type) where
  | lag (buf : Ring (Option α))
  | sums (kind : Window) (n : Nat) (q : Swag α)
  | extreme (isMax : Bool) (seq lastNone : Nat) (dq : Ring (Nat × α))
  | ema (n : Nat) (alpha s : α) (seen : Nat)
  deriving DecidableEq, Repr

/-- What a node remembers for a coin. -/
inductive NS (α : Type) where
  | stateless
  | win (w : Win α)
  | since (last : Option Nat)
  deriving DecidableEq, Repr

instance : Inhabited (NS α) := ⟨.stateless⟩

def Win.new : Window → Nat → Win α
  | .lag, n => .lag { cap := n + 1 }
  | .minOver, n => .extreme false 0 0 { cap := n }
  | .maxOver, n => .extreme true 0 0 { cap := n }
  | .ema, n => .ema n (N.div (N.ofNat 2) (N.add (N.ofNat n) N.one)) N.zero 0
  | w, n => .sums w n (Swag.new N)

/-- Σ as the left fold from −0.0 (SEMANTICS.md §1). -/
def total (xs : List α) : α := xs.foldl N.add (N.neg N.zero)

/-- One push: the window's new state and its output (SEMANTICS.md §6). -/
def Win.push : Win α → Option α → Win α × Option α
  | .lag buf, x =>
    let b := (if buf.len == buf.cap then buf.pop else buf).push x
    (.lag b, if b.len == b.cap then b.data[b.head]! else none)
  | .sums kind n q, x =>
    let q := Swag.push N kind n q x
    (.sums kind n q, Swag.query N kind n q)
  | .extreme isMax seq lastNone dq, x =>
    let seq := seq + 1
    let expired := seq - dq.cap
    let dq := if dq.len > 0 && dq.data[dq.head]?.any (·.1 ≤ expired) then dq.pop else dq
    let (lastNone, dq) := match x with
      | none => (seq, dq)
      | some v =>
        -- Non-strict dominance gives equal values (including opposite zeros) to the newest tick.
        let dominated := fun (e : Nat × α) => if isMax then N.le e.2 v else N.le v e.2
        (lastNone, { dq with len := dq.trim dominated dq.len }.push (seq, v))
    let out := if seq < dq.cap || lastNone > expired then none else dq.data[dq.head]?.map (·.2)
    (.extreme isMax seq lastNone dq, out)
  | .ema n alpha s seen, x =>
    match x with
    | none => (.ema n alpha s seen, none)
    | some v =>
      let s := if seen == 0 then v else N.add (N.mul alpha v) (N.mul (N.sub N.one alpha) s)
      let seen := seen + 1
      (.ema n alpha s seen, if seen ≥ n then some s else none)

/-- The pointwise value of a float or bool operator from its arguments' values (§5); the exact comparisons and
`float` read the exact values `argE`. -/
def evalOp (o : Op) (arg : Nat → Option α) (argE : Nat → Option Rat) : Option α :=
  let b (x : Bool) : Option α := some (N.truth x)
  match o with
  | .add => do return N.add (← arg 0) (← arg 1)
  | .sub => do return N.sub (← arg 0) (← arg 1)
  | .mul => do return N.mul (← arg 0) (← arg 1)
  | .div => do let d ← arg 1; if N.isZero d then none else return N.div (← arg 0) d
  | .min => do return N.min (← arg 0) (← arg 1)
  | .max => do return N.max (← arg 0) (← arg 1)
  | .neg => do return N.neg (← arg 0)
  | .abs => do return N.abs (← arg 0)
  | .sign => do return N.sign (← arg 0)
  | .log => do let x ← arg 0; if N.lt N.zero x then return N.log x else none
  | .exp => do return N.exp (← arg 0)
  | .sqrt => do let x ← arg 0; if N.le N.zero x then return N.sqrt x else none
  | .clip => do return N.clip (← arg 0) (← arg 1) (← arg 2)
  | .gt => do let x ← arg 0; let y ← arg 1; b (N.lt y x)
  | .ge => do let x ← arg 0; let y ← arg 1; b (N.le y x)
  | .lt => do let x ← arg 0; let y ← arg 1; b (N.lt x y)
  | .le => do let x ← arg 0; let y ← arg 1; b (N.le x y)
  | .and => do let x ← arg 0; let y ← arg 1; b (!N.isZero x && !N.isZero y)
  | .or => do let x ← arg 0; let y ← arg 1; b (!N.isZero x || !N.isZero y)
  | .not => do let x ← arg 0; b (N.isZero x)
  | .ite => do let x ← arg 0; if !N.isZero x then arg 1 else arg 2
  | .convert f _ => do return N.mul (← arg 0) (N.ofBits f)
  | .window .. => arg 0
  | .egt => do let x ← argE 0; let y ← argE 1; b (decide (y < x))
  | .ege => do let x ← argE 0; let y ← argE 1; b (decide (y ≤ x))
  | .elt => do let x ← argE 0; let y ← argE 1; b (decide (x < y))
  | .ele => do let x ← argE 0; let y ← argE 1; b (decide (x ≤ y))
  | .toFloat => do return N.ofExact (← argE 0)
  | _ => none

/-- The pointwise value of an exact operator: the rational operation, undefined on a zero divisor; `exact` is the
rational its float argument is. -/
def evalExactOp (o : Op) (arg : Nat → Option α) (argE : Nat → Option Rat) : Option Rat :=
  match o with
  | .eadd => do return (← argE 0) + (← argE 1)
  | .esub => do return (← argE 0) - (← argE 1)
  | .emul => do return (← argE 0) * (← argE 1)
  | .ediv => do let d ← argE 1; if d = 0 then none else return (← argE 0) / d
  | .emin => do return min (← argE 0) (← argE 1)
  | .emax => do return max (← argE 0) (← argE 1)
  | .eneg => do return -(← argE 0)
  | .toExact => do N.toExact (← arg 0)
  | _ => none

/-- The pointwise value of a float or bool node at a coin. -/
def evalNode (t : Tick α) (c : Nat) (n : Node) (arg : Nat → Option α) (argE : Nat → Option Rat) : Option α :=
  match n with
  | .builtin _ | .slotIn .. | .exactConst .. => none
  | .source name _ => t.input c name
  | .const bits _ => some (N.ofBits bits)
  | .op o _ => evalOp N o arg argE

/-- The pointwise value of an exact node at a coin: a built-in input is the view's. -/
def evalExactNode (t : Tick α) (c : Nat) (n : Node) (arg : Nat → Option α) (argE : Nat → Option Rat) :
    Option Rat :=
  match n with
  | .builtin name => t.exactInput c name none
  | .slotIn name slot => t.exactInput c name (some slot)
  | .exactConst q _ => some q
  | .op o _ => evalExactOp N o arg argE
  | .source .. | .const .. => none

def rank (xs : List α) (v : α) : α :=
  if xs.length == 1 then N.div N.one (N.ofNat 2) else
  let below := (xs.filter fun x => N.lt x v).length
  let equal := (xs.filter fun x => N.eq x v).length
  N.div (N.add (N.ofNat below) (N.div (N.sub (N.ofNat equal) N.one) (N.ofNat 2))) (N.sub (N.ofNat xs.length) N.one)

/-- The row of a node's `k`th argument, in the rows of the nodes before it. -/
def argRow {β : Type} (vs : Array (Array (Option β))) (args : List Nat) (k : Nat) : Array (Option β) :=
  match args[k]? with
  | some a => vs[a]!
  | none => #[]

/-- The pointwise value of a float or bool node at a coin, from its arguments' float rows `R` and exact rows `E`. -/
def pointVal (t : Tick α) (n : Node) (R : Nat → Array (Option α)) (E : Nat → Array (Option Rat)) (c : Nat) :
    Option α :=
  if t.inView c then evalNode N t c n (fun k => (R k)[c]!) (fun k => (E k)[c]!) else none

/-- The pointwise value of an exact node at a coin. -/
def pointExact (t : Tick α) (n : Node) (R : Nat → Array (Option α)) (E : Nat → Array (Option Rat)) (c : Nat) :
    Option Rat :=
  if t.inView c then evalExactNode N t c n (fun k => (R k)[c]!) (fun k => (E k)[c]!) else none

/-- Clear the old cell before pushing, so the window arrays have one owner. -/
def windowCells (inView : Nat → Bool) (value : Nat → Option α) :
    Nat → Nat → Array (NS α) → Array (Option α) → Array (NS α) → Array (Option α) × Array (NS α)
  | 0, _, _, vals, states => (vals, states)
  | left + 1, c, old, vals, states =>
    let s := old[c]!
    let old := old.setIfInBounds c .stateless
    let v := value c
    let (s, out) := match s with
      | .win w => if inView c then (let r := Win.push N w v; (NS.win r.1, r.2)) else (s, none)
      | _ => (s, v)
    windowCells inView value left (c + 1) old (vals.push out) (states.push s)

/-- One node's raw row of a tick, before the finiteness filter, and its memory, from its arguments' rows. -/
def nodeCore (t : Tick α) (n : Node) (count coins : Nat) (argRows : Nat → Array (Option α))
    (argExact : Nat → Array (Option Rat)) (ns : Array (NS α)) : Array (Option α) × Array (NS α) :=
  let coinList := List.range coins
  match n with
  | .op .ticksSince _ =>
    let cells := coinList.map fun c =>
      let cond := (argRows 0)[c]!
      let last := match ns[c]! with | .since l => l | _ => none
      let fire := t.inView c && (match cond with | some v => !N.isZero v | none => false)
      let last' := if fire then some count else last
      let v := if t.inView c then last'.bind fun l => some (N.ofInt ((count : Int) - l)) else none
      (v, NS.since last')
    ((cells.map (·.1)).toArray, (cells.map (·.2)).toArray)
  | .op o@(.xsMean) _ | .op o@(.xsDemean) _ | .op o@(.xsRank) _ =>
    let xs := coinList.filterMap fun c => if t.inView c then ((argRows 0)[c]!).map (c, ·) else none
    let values := xs.map (·.2)
    let mean := N.div (total N values) (N.ofNat xs.length)
    let out := coinList.map fun c => match xs.find? (·.1 == c) with
      | none => none
      | some (_, v) => match o with
        | .xsMean => some mean
        | .xsDemean => some (N.sub v mean)
        | _ => some (rank N values v)
    ((if xs.isEmpty then coinList.map fun _ => none else out).toArray, ns)
  | .op (.window _ _) _ =>
    windowCells N t.inView (fun c => pointVal N t n argRows argExact c) coins 0 ns #[] #[]
  | _ => ((coinList.map fun c => pointVal N t n argRows argExact c).toArray, ns)

/-- Every stored value passes the finiteness filter, and no coin out of view has one (SEMANTICS.md §1, §4). -/
def finalize (t : Tick α) (coins : Nat) (raw : Array (Option α)) : Array (Option α) :=
  ((List.range coins).map fun c => if t.inView c then (raw[c]!).bind N.keep else none).toArray

/-- One node's row of a tick: its stored values and its memory. -/
def nodeFull (t : Tick α) (n : Node) (count coins : Nat) (argRows : Nat → Array (Option α))
    (argExact : Nat → Array (Option Rat)) (ns : Array (NS α)) : Array (Option α) × Array (NS α) :=
  let r := nodeCore N t n count coins argRows argExact ns
  (finalize N t coins r.1, r.2)

/-- An exact node's row of a tick: no filter beyond the coin being in view. -/
def exactRow (t : Tick α) (n : Node) (coins : Nat) (argRows : Nat → Array (Option α))
    (argExact : Nat → Array (Option Rat)) : Array (Option Rat) :=
  ((List.range coins).map fun c => pointExact N t n argRows argExact c).toArray

def Node.args : Node → List Nat
  | .op _ args => args
  | _ => []

/-- One node's rows of a tick, float then exact, and its memory; `vs` and `es` hold the rows of the nodes before it. -/
def nodeStep (t : Tick α) (n : Node) (count coins : Nat) (vs : Array (Array (Option α)))
    (es : Array (Array (Option Rat))) (ns : Array (NS α)) :
    (Array (Option α) × Array (NS α)) × Array (Option Rat) :=
  (nodeFull N t n count coins (argRow vs n.args) (argRow es n.args) ns,
   exactRow N t n coins (argRow vs n.args) (argRow es n.args))

/-- The evaluator's state: the ticks run, the coins, every node's float or bool value and exact value at the last
tick and every node's memory. -/
structure Mach (α : Type) where
  count : Nat
  coins : Nat
  vals : Array (Array (Option α))
  exacts : Array (Array (Option Rat))
  ns : Array (Array (NS α))
  deriving DecidableEq, Repr

def Mach.init (p : Program) (coins : Nat) : Mach α :=
  { count := 0, coins := coins,
    vals := p.nodes.map fun _ => Array.replicate coins none,
    exacts := p.nodes.map fun _ => Array.replicate coins none,
    ns := p.nodes.map fun n => Array.replicate coins
      (match n with
       | .op (.window w k) _ => NS.win (Win.new N w k)
       | .op .ticksSince _ => NS.since none
       | _ => NS.stateless) }

/-- The machine after the first `k` nodes' rows of a tick: those rows, and the clock as it was. -/
def build (p : Program) (t : Tick α) (m : Mach α) : Nat → Mach α
  | 0 => { m with vals := #[], exacts := #[], ns := #[] }
  | k + 1 =>
    let b := build p t m k
    let r := nodeStep N t p.nodes[k]! m.count m.coins b.vals b.exacts m.ns[k]!
    { b with vals := b.vals.push r.1.1, exacts := b.exacts.push r.2, ns := b.ns.push r.1.2 }

/-- The executable loop consumes each memory row before evaluating it. -/
def buildLoop (p : Program) (t : Tick α) (count coins : Nat) :
    Nat → Nat → Array (Array (NS α)) → Mach α → Mach α
  | 0, _, _, b => b
  | left + 1, k, old, b =>
    let row := old[k]!
    let old := old.setIfInBounds k #[]
    let r := nodeStep N t p.nodes[k]! count coins b.vals b.exacts row
    buildLoop p t count coins left (k + 1) old
      { b with vals := b.vals.push r.1.1, exacts := b.exacts.push r.2, ns := b.ns.push r.1.2 }

def buildLinear (p : Program) (t : Tick α) (m : Mach α) (n : Nat) : Mach α :=
  buildLoop N p t m.count m.coins n 0 m.ns ⟨m.count, m.coins, #[], #[], #[]⟩

/-- Keep the prefix equations for the row proofs. The compiler uses the proved equal tail loop. -/
@[csimp] theorem build_eq_linear : @build = @buildLinear := by
  funext α N p t m n
  have loop : ∀ left k old, (∀ i, k ≤ i → old[i]! = m.ns[i]!) →
      buildLoop N p t m.count m.coins left k old (build N p t m k) = build N p t m (k + left) := by
    intro left
    induction left with
    | zero => intros; rfl
    | succ left ih =>
      intro k old h
      rw [buildLoop, h k (Nat.le_refl k), show k + (left + 1) = k + 1 + left by omega]
      apply ih (k + 1) (old.setIfInBounds k #[])
      intro i hi
      rw [← h i (by omega)]
      simp only [Array.getElem!_eq_getD, Array.getD_eq_getD_getElem?,
        Array.getElem?_setIfInBounds_ne (show k ≠ i by omega)]
  simpa only [Nat.zero_add, buildLinear, build] using (loop n 0 m.ns (by intros; rfl)).symm

def Mach.step (p : Program) (t : Tick α) (m : Mach α) : Mach α :=
  { build N p t m p.nodes.size with count := m.count + 1 }

def Mach.run (p : Program) (coins : Nat) (ts : List (Tick α)) : Mach α :=
  ts.foldl (fun m t => Mach.step N p t m) (Mach.init N p coins)

/-! ### What the slots wish -/

/-- A slot's `when` at a coin in a stepped machine: the bool its node holds, undefined when the node is. -/
def Mach.whenAt (m : Mach α) (c : Nat) (s : Slot) : Option Bool :=
  (m.vals[s.when]![c]!).map fun x => !N.isZero x

/-- A slot's price and target at a coin in a stepped machine, undefined when either is. A notional, a target whose
node is typed in `types` as money, is divided by the slot's unrounded price, and a price of zero leaves it undefined
(A6). -/
def Mach.slotValue (types : Array Ty) (m : Mach α) (c : Nat) (s : Slot) : Option Engine.Orders.Value :=
  match m.exacts[s.price]![c]! with
  | none => none
  | some price =>
    match s.size with
    | .close => some ⟨price, none⟩
    | .target n =>
      match m.exacts[n]![c]! with
      | none => none
      | some x =>
        if types[n]! == .exact moneyUnit then
          if price = 0 then none else some ⟨price, some (x / price)⟩
        else some ⟨price, some x⟩

def Node.isToExact : Node → Bool
  | .op .toExact _ => true
  | _ => false

/-- One tick's slots: the machine takes the tick, and every slot of every coin in view wishes, in coin then slot order.
A slot is inactive when its `when` is false or undefined, or its price or target is undefined. The `when` values
of every coin and slot, and the exact value of every `exact(·)` node at every coin, are returned beside the wishes:
they, with the tick's exact inputs, are all the wishes read. -/
def slotEvalAt (p : Program) (coins : Nat) (t : Tick α) (m' : Mach α) : Engine.Orders.SlotEval :=
  let slotIds := List.range p.slots.size
  let crossings := (List.range p.nodes.size).filter fun j => (p.nodes[j]!).isToExact
  { wishes := (List.range coins).flatMap fun c =>
      if t.inView c then
        slotIds.map fun i =>
          (c, i, if m'.whenAt N c p.slots[i]! = some true then m'.slotValue p.types c p.slots[i]! else none)
      else []
    whenValues := (List.range coins).flatMap fun c => slotIds.map fun i => (c, i, m'.whenAt N c p.slots[i]!)
    exactValues := crossings.flatMap fun j => (List.range coins).map fun c => (c, j, m'.exacts[j]![c]!) }

/-- `slotEvalAt` after the machine takes the tick. -/
def slotEval (p : Program) (coins : Nat) (t : Tick α) (m : Mach α) : Engine.Orders.SlotEval :=
  slotEvalAt N p coins t (Mach.step N p t m)

end Engine.Lang
