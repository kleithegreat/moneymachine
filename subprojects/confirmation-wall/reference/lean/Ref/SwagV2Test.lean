import Ref.Float
import Ref.SwagV2

/-!
Checks of `Ref.SwagV2` (B4's version-2 `sum`, `mean`, `std`) against `audit/program/briefs/3-kernel-v2.md`
§5a test 2, built by `lake build` (so by `checks.lean-proofs`) and printed by `refmm swag-v2-check`:

- **Exact queue mechanics, kernel-checked.** Over exact rationals (`ratOps`) Chan's formula has no
  rounding, so a SWAG window must equal an independent two-pass oracle over the last `n` values. Fixed
  cases covering eviction, `none` entering and leaving, `n = 1` and flips, and the `front`/`back` flip
  schedule, are proved by `decide +kernel` (kernel evaluation, not compiled code).
- **The same on random sequences**, at build time by `#guard` (compiled evaluation) and in the CLI.
- **The brief's binary64 vectors, to the bit**, on `floatOps`, by `#guard` and in the CLI. `Float` is
  opaque to the kernel, so these are evaluated, not proved.
- **Diagnostic, not a gate:** binary64 SWAG against the exact oracle rounded once, on random small
  dyadics with power-of-two `n` (the brief's "bit-identical where binary64 is exact" oracle). Counts of
  disagreements are printed by the CLI only; see `floatOracleReport`. `sum` always agrees, but `mean`
  and `std` do not: a flip combines blocks whose sizes are not powers of two, so `w = k_b / k` (e.g.
  `2/3`) is rounded. For example `n = 4` over `[0, 3, 4, 1]` one tick after a flip gives a mean of
  `1.9999999999999998`, not `2`. This follows from A17 as written, so it is not a defect of this module;
  the brief's binary64 oracle can only pass for `sum` or with a weaker condition.
-/

namespace Ref
namespace SwagV2Test
open SwagV2

/-! ### Exact rationals -/

/-- The largest `r` with `r * r ≤ n`, by bisection on `[lo, hi)` (structural on fuel; 128 steps cover
every `n < 2 ^ 128`). -/
def natSqrt (n : Nat) : Nat := go 128 0 (n + 1)
where
  go : Nat → Nat → Nat → Nat
    | 0, lo, _ => lo
    | fuel + 1, lo, hi =>
      if hi ≤ lo + 1 then lo else
      let mid := (lo + hi) / 2
      if mid * mid ≤ n then go fuel mid hi else go fuel lo mid

/-- The exact square root of a rational square; a non-square (or negative) argument is returned
unchanged, a marker the oracle comparisons never rely on (see `ratOracle`). -/
def ratSqrt (q : Rat) : Rat :=
  if q.num < 0 then q else
  let a := natSqrt q.num.toNat
  let b := natSqrt q.den
  if a * a == q.num.toNat && b * b == q.den then (a : Rat) / (b : Rat) else q

/-- Exact rational arithmetic. SWAG + Chan uses only `add`, `sub`, `mul`, `div`, `sqrt`, `ofNat`,
`finite` and `zero` (and `keep`, from `finite`); the transcendental and conversion fields are not used
by any window here and are placeholders. -/
def ratOps : NumOps Rat where
  add := (· + ·)
  sub := (· - ·)
  mul := (· * ·)
  div := (· / ·)
  neg := (- ·)
  abs := fun q => if q < 0 then -q else q
  log := id
  exp := id
  sqrt := ratSqrt
  trunc := fun q => ((q.num.tdiv q.den : Int) : Rat)
  signBit := fun q => decide (q < 0)
  lt := fun a b => decide (a < b)
  le := fun a b => decide (a ≤ b)
  eq := (· == ·)
  isZero := (· == 0)
  finite := fun _ => true
  zero := 0
  one := 1
  ofNat := fun n => (n : Rat)
  ofInt := fun i => (i : Rat)
  ofBits := fun _ => 0

/-- Independent two-pass oracle (no queue, no Chan): at tick `t` the window is `xs[t + 1 - n .. t]`;
`none` until `n` ticks have arrived or while any is `none`; else Σ, Σ/n, and `√(Σ (x - mean)² / n)`. -/
def ratOracle (kind : Window) (n : Nat) (xs : List (Option Rat)) : List (Option Rat) :=
  (List.range xs.length).map fun t =>
    if t + 1 < n then none else
    let win := (xs.take (t + 1)).drop (t + 1 - n)
    let vs := win.filterMap id
    if vs.length < n then none else
    let sum := vs.foldl (· + ·) 0
    let mean := sum / (n : Rat)
    let var := (vs.map fun v => (v - mean) * (v - mean)).foldl (· + ·) 0 / (n : Rat)
    match kind with
    | .sum => some sum
    | .mean => some mean
    | _ => some (ratSqrt var)

/-- SWAG and the oracle agree on every tick, for `sum`, `mean` and `std`. -/
def ratAgree (n : Nat) (xs : List (Option Rat)) : Bool :=
  [Window.sum, .mean, .std].all fun k => pushSeries ratOps k n xs == ratOracle k n xs

/-- A rational from a numerator and a power-of-two exponent: `p / 2 ^ e`. -/
def dy (p : Int) (e : Nat) : Option Rat := some ((p : Rat) / ((2 ^ e : Nat) : Rat))

/-- Fixed exact cases: `n = 1` (including `none` and recovery), `none` entering and leaving at every
phase of the flip cycle, dyadics, exact squares, and windows long enough for several flips. -/
def fixedCases : List (Nat × List (Option Rat)) :=
  [ (1, [some 3, none, some (-2), some 5, none, none, some 0])
  , (2, [some 1, some 2, none, some 4, some 6, some 8, none, none, some 3, some 5, some 7, some 7])
  , (2, [some 1, some 3, some 1, some 3, some 1, some 3])  -- std = 1 throughout
  , (3, [some 1, some 5, some 9, none, some 2, some 2, some 2, some 7, some (-4), some 0, some 1])
  , (4, [dy 1 1, dy (-3) 2, some 5, some 0, none, some 1, some 1, some 1, some 1, dy 7 3, some (-6),
         some 2, some 2, none, some 9, some 9, some 9, some 9, some 9, some 4])
  , (4, [some 2, some 4, some 4, some 4, some 5, some 5, some 7, some 9, some 2, some 4, some 4, some 4])
  , (8, (List.range 30).map fun i => if i % 11 == 7 then none else some ((i * 7 % 13 : Nat) - (6 : Int)))
  , (16, (List.range 40).map fun i => if i == 20 then none else dy ((i * 5 % 17 : Nat) - (8 : Int)) (i % 3)) ]

theorem fixed_cases_agree : fixedCases.all (fun (n, xs) => ratAgree n xs) = true := by decide +kernel

/-- A17's flip schedule at `n = 4`: `(front.length, back.size)` after each of ten pushes. The first
flip happens on the fifth push (the `back` of five moves its newest four to `front`), then `front`
drains one per push while `back` refills, and the cycle repeats with period `n`. -/
def shape (n : Nat) (xs : List (Option Rat)) : List (Nat × Nat) :=
  (xs.foldl (fun (q, acc) x => let q := q.push ratOps x; (q, (q.front.length, q.back.size) :: acc))
    ((Swag.new n : Swag Rat), [])).2.reverse

theorem flip_schedule_4 :
    shape 4 ((List.range 10).map fun (i : Nat) => some (i : Rat)) =
      [(0, 1), (0, 2), (0, 3), (0, 4), (4, 0), (3, 1), (2, 2), (1, 3), (0, 4), (4, 0)] := by decide

/-- `n = 1` flips on every push after the first, and the evicted index 0 is never combined: a `none`
one tick back does not poison the window. -/
theorem n1_drops_evicted :
    pushSeries ratOps .sum 1 [none, some 2, none, some (-3)] = [none, some 2, none, some (-3)] := by
  decide

/-! ### Random exact sequences (evaluated) -/

/-- A 64-bit LCG (Knuth's MMIX constants), pure and deterministic. -/
def lcg (s : UInt64) : UInt64 := s * 6364136223846793005 + 1442695040888963407

/-- `len` small dyadics `p / 2^e` (`|p| ≤ 8`, `e ≤ 2`), about one in twelve `none`, from seed `s`. -/
def randomSeq (s : UInt64) (len : Nat) : List (Option (Int × Nat)) :=
  ((List.range len).foldl (fun (s, acc) _ =>
    let s := lcg s
    let r := (s >>> 33).toNat
    let x := if r % 12 == 0 then none else some (((r / 12) % 17 : Nat) - (8 : Int), (r / 204) % 3)
    (s, x :: acc)) (s, [])).2.reverse

def toRat : Option (Int × Nat) → Option Rat
  | none => none
  | some (p, e) => dy p e

def windowLengths : List Nat := [1, 2, 4, 8, 16]

/-- `trials` random sequences per window length, each `3n + 7` long: how many disagree with the oracle. -/
def ratRandomFailures (trials : Nat) : Nat :=
  windowLengths.foldl (fun bad n =>
    (List.range trials).foldl (fun bad i =>
      let xs := (randomSeq (UInt64.ofNat (1000 * n + i)) (3 * n + 7)).map toRat
      if ratAgree n xs then bad else bad + 1) bad) 0

#guard ratRandomFailures 40 == 0

/-! ### The brief's binary64 vectors (evaluated) -/

def f (b : UInt64) : Option Float := some (Float.ofBits b)

def e20 : UInt64 := 0x4415AF1D78B58C40
def e200 : UInt64 := 0x6974E718D7D7625A
def e308 : UInt64 := 0x7FE1CCF385EBC8A0
def e9 : UInt64 := 0x41CDCD6500000000
def one : UInt64 := 0x3FF0000000000000
def negZero : UInt64 := 0x8000000000000000

/-- The input constants above are the binary64 nearest to their decimal names. -/
def constantsOk : Bool :=
  (1e20 : Float).toBits == e20 && (1e200 : Float).toBits == e200 && (1e308 : Float).toBits == e308 &&
  (1e9 : Float).toBits == e9 && (1.0 : Float).toBits == one && (-0.0 : Float).toBits == negZero

/-- One expected output: `kind` over window length `n` on `xs`, at each of `ticks`, is `want`
(`none` = undefined, else the 64-bit word). -/
structure Vec where
  name : String
  kind : Window
  n : Nat
  xs : List (Option Float)
  ticks : List Nat
  want : Option UInt64

/-- The ticks of `v` whose output differs from `v.want`, with what was produced. -/
def Vec.misses (v : Vec) : List (Nat × Option (Option UInt64)) :=
  let out := pushSeries floatOps v.kind v.n v.xs
  v.ticks.filterMap fun t =>
    let got := (out[t]?).map (·.map Float.toBits)
    if got == some v.want then none else some (t, got)

def ones (k : Nat) : List (Option Float) := List.replicate k (f one)
def alternating (k : Nat) : List (Option Float) :=
  (List.range k).map fun i => some (if i % 2 == 0 then Float.ofBits e9 else Float.ofBits e9 + 1.0)
def zeros (k : Nat) : List (Option Float) := List.replicate k (some 0.0)
def splitPhase (lead : Nat) : List (Option Float) :=
  zeros lead ++ [f one, f e20, some (-Float.ofBits e20)]

/-- §5a test 2's 64-bit vectors. "Phase 0" of the alternating window is its first full window
(tick 99: 1e9 first, nothing yet flipped); the pollution vectors are checked at tick 100 and every tick
after through 198 (the brief: "at tick 100 and every tick after"). -/
def vectors : List Vec :=
  let after := (List.range 99).map (· + 100)
  [ ⟨"pollution 1e20 sum", .sum, 100, f e20 :: ones 198, after, some 0x4059000000000000⟩
  , ⟨"pollution 1e20 mean", .mean, 100, f e20 :: ones 198, after, some one⟩
  , ⟨"pollution 1e20 std", .std, 100, f e20 :: ones 198, after, some 0⟩
  , ⟨"pollution 1e200 sum", .sum, 100, f e200 :: ones 198, after, some 0x4059000000000000⟩
  , ⟨"pollution 1e200 mean", .mean, 100, f e200 :: ones 198, after, some one⟩
  , ⟨"pollution 1e200 std", .std, 100, f e200 :: ones 198, after, some 0⟩
  , ⟨"alternating n=100 sum", .sum, 100, alternating 100, [99], some 0x42374876e8320000⟩
  , ⟨"alternating n=100 mean", .mean, 100, alternating 100, [99], some 0x41cdcd6500400000⟩
  , ⟨"alternating n=100 std", .std, 100, alternating 100, [99], some 0x3fe0000000211616⟩
  , ⟨"alternating n=2 std", .std, 2, alternating 200, (List.range 199).map (· + 1), some 0x3fe0000000000000⟩
  , ⟨"constant 1e200 n=100 sum", .sum, 100, List.replicate 100 (f e200), [99], some 0x69e0548b68a044cf⟩
  , ⟨"constant 1e200 n=100 mean", .mean, 100, List.replicate 100 (f e200), [99], some 0x6974e718d7d7625a⟩
  , ⟨"constant 1e200 n=100 std", .std, 100, List.replicate 100 (f e200), [99], some 0⟩
  , ⟨"[1e308,-1e308] sum", .sum, 2, [f e308, some (-Float.ofBits e308)], [1], some 0⟩
  , ⟨"[1e308,-1e308] mean", .mean, 2, [f e308, some (-Float.ofBits e308)], [1], some 0⟩
  , ⟨"[1e308,-1e308] std", .std, 2, [f e308, some (-Float.ofBits e308)], [1], none⟩
  , ⟨"[-0.0] n=1 sum", .sum, 1, [f negZero], [0], some negZero⟩
  , ⟨"[-0.0] n=1 mean", .mean, 1, [f negZero], [0], some negZero⟩
  , ⟨"[-0.0] n=1 std", .std, 1, [f negZero], [0], some 0⟩
  , ⟨"[-0.0,-0.0] n=2 sum", .sum, 2, [f negZero, f negZero], [1], some negZero⟩
  , ⟨"[-0.0,-0.0] n=2 mean", .mean, 2, [f negZero, f negZero], [1], some 0⟩
  , ⟨"[-0.0,-0.0] n=2 std", .std, 2, [f negZero, f negZero], [1], some 0⟩
  , ⟨"split phase 0 zeros sum", .sum, 3, splitPhase 0, [2], some 0⟩
  , ⟨"split phase 0 zeros mean", .mean, 3, splitPhase 0, [2], some 0⟩
  , ⟨"split phase 1 zero sum", .sum, 3, splitPhase 1, [3], some one⟩
  , ⟨"split phase 1 zero mean", .mean, 3, splitPhase 1, [3], some 0x3fd5555555555556⟩ ]

def vectorsOk : Bool := constantsOk && vectors.all (·.misses.isEmpty)

#guard vectorsOk

/-! ### Diagnostic: binary64 against the exact oracle rounded once -/

/-- A dyadic `p / 2^e` as binary64 (exact for the small values generated here). -/
def dyFloat : Option (Int × Nat) → Option Float
  | none => none
  | some (p, e) => some (Float.ofInt p / Float.ofNat (2 ^ e))

/-- The oracle's rational as binary64 when it is a dyadic with a small numerator (then exact). -/
def ratToFloat (q : Rat) : Option Float :=
  if q.den &&& (q.den - 1) == 0 && q.num.natAbs < 2 ^ 53 then some (Float.ofInt q.num / Float.ofNat q.den)
  else none

/-- For each kind, `(compared, disagreed)` ticks of binary64 SWAG against the exact oracle, over
`trials` random sequences per power-of-two window length. `std` is compared as `√` of the exact
variance rounded once (correctly rounded, so bit-identical iff the queue's `m2 / n` is exact). -/
def floatOracleReport (trials : Nat) : List (Window × Nat × Nat) :=
  [Window.sum, .mean, .std].map fun k =>
    let (c, d) := windowLengths.foldl (fun acc n =>
      (List.range trials).foldl (fun (c, d) i =>
        let raw := randomSeq (UInt64.ofNat (7000 * n + i)) (3 * n + 7)
        let got := pushSeries floatOps k n (raw.map dyFloat)
        let want := ratOracle (if k == .std then .mean else k) n (raw.map toRat)
        let wantVar := if k == .std then
            (List.range raw.length).map fun t =>
              if t + 1 < n then none else
              let vs := (((raw.map toRat).take (t + 1)).drop (t + 1 - n)).filterMap id
              if vs.length < n then none else
              let m := vs.foldl (· + ·) 0 / (n : Rat)
              some ((vs.map fun v => (v - m) * (v - m)).foldl (· + ·) 0 / (n : Rat))
          else want
        (got.zip wantVar).foldl (fun (c, d) (g, w) =>
          match w with
          | none => (c + 1, if g.isNone then d else d + 1)
          | some q => match ratToFloat q with
            | none => (c, d)
            | some wf =>
              let wf := if k == .std then Float.sqrt wf else wf
              (c + 1, if g.map Float.toBits == some wf.toBits then d else d + 1)) (c, d)) acc) (0, 0)
    (k, c, d)

end SwagV2Test
end Ref
