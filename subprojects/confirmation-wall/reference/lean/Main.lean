import Ref

/-!
refmm: the Lean reference kernel's executable, on binary64.
  refmm check PROGRAM                 the verdict: `ok` or the rejection code
  refmm run PROGRAMS MARKET OUT_DIR   on a market exported by reference/mmdump, each program listed in PROGRAMS
                                      (one path per line): the i-th's output to OUT_DIR/i.json, its node streams to
                                      OUT_DIR/i.bin
  refmm bench PROGRAM MARKET REPS     evaluator-only milliseconds of REPS runs (`null` if not completed)
                                      written in mmdump's format (every float as its bits)
  refmm run-v2 PROGRAMS MARKET OUT_DIR  as `run`, on B4's version-2 machine (Ref/SimV2.lean: `sum`, `mean` and `std`
                                      by Ref/SwagV2's SWAG + Chan); built with reference/c/ref_mpfr.c (refmm-mpfr)
                                      this is B4's v2 reference, stage 6 + MPFR + SWAG/Chan
  refmm exp-log                       reads lines `OP BITS` (OP 0 = exp, 1 = log; BITS a binary64 as an unsigned
                                      integer) and prints the result's bits: which `exp` and `log` this binary links
  refmm swag-v2-check                B4 v2 SWAG + Chan windows: the brief's 64-bit vectors and the exact-rational
                                      oracle (Ref/SwagV2Test.lean); exit 0 iff all pass
-/

open Ref Json

def int! : Value → Int
  | .int i => i
  | _ => panic! "expected an integer"

def bits! (v : Value) : Float := Float.ofBits (int! v).toNat.toUInt64

def arr! : Value → Array Value
  | .arr xs => xs
  | _ => panic! "expected an array"

def get! (v : Value) (k : String) : Value := (v.get? k).get!

def market (v : Value) : Market Float × Venue Float × Policy × Int :=
  let f := (arr! (get! v "funding")).map fun r => let r := arr! r
    ({ coin := (int! r[0]!).toNat, event := int! r[1]!, known := int! r[2]!, rate := bits! r[3]!, premium := bits! r[4]! } : FundingRow Float)
  let b := (arr! (get! v "bars")).map fun r => let r := arr! r
    ({ coin := (int! r[0]!).toNat, openTime := int! r[1]!, event := int! r[2]!, known := int! r[3]!, o := bits! r[4]!,
       h := bits! r[5]!, l := bits! r[6]!, c := bits! r[7]!, v := bits! r[8]!, trades := int! r[9]! } : BarRow Float)
  let e := (arr! (get! v "events")).map fun r => let r := arr! r
    ({ slot := (int! r[0]!).toNat, coin := (int! r[1]!).toNat, event := int! r[2]!, known := int! r[3]!, count := bits! r[4]! } : EventRow Float)
  let iv := (arr! (get! v "intervals")).map fun r => let r := arr! r; (int! r[0]!, int! r[1]!)
  let ven := get! v "venue"
  let venue : Venue Float :=
    { takerFee := bits! (get! ven "taker_fee"), minNotional := bits! (get! ven "min_notional")
      szDecimals := (arr! (get! ven "sz_decimals")).map fun x => (int! x).toNat
      minTierLeverage := (arr! (get! ven "min_tier_leverage")).map bits!
      costBps := (arr! (get! ven "cost_bps")).map fun c => (arr! c).map fun s => (arr! s).map bits! }
  let pol := get! v "policy"
  ({ funding := f, bars := b, events := e, bound := (arr! (get! v "present")).toList.map fun x => (int! x).toNat, intervals := iv },
   venue, { delta := int! (get! pol "delta"), wStart := int! (get! pol "w_start") }, int! (get! pol "end"))

def fb (x : Float) : String := toString x.toBits.toNat

def eventJson : Ref.Event Float → String
  | .decision t c w q => s!"[\"decision\",{t},{c},{fb w},{fb q}]"
  | .hold t c why => s!"[\"hold\",{t},{c},\"{why}\"]"
  | .fill f =>
    let why := match f.why with | .fill => "fill" | .liquidation => "liquidation" | .delisting => "delisting"
    s!"[\"fill\",\"{why}\",{f.coin},{fb f.qty},{f.inputsKnown},{fb f.decisionPrice},{f.decided},{f.submitted},{f.filled},{f.sourceOpen},{fb f.reference},{fb f.price},{fb f.fee}]"
  | .unfilled t c q => s!"[\"unfilled\",{t},{c},{fb q}]"
  | .funding t c r p paid => s!"[\"funding\",{t},{c},{fb r},{fb p},{fb paid}]"
  | .equity t e r => s!"[\"equity\",{t},{fb e},{fb r}]"

def list (xs : Array String) : String := "[" ++ ",".intercalate xs.toList ++ "]"

def tyJson : Ty → String
  | .bool => "\"bool\""
  | .num u => "\"num:" ++ ",".intercalate (u.e.map toString) ++ "\""

/-- A value as bytes: 0 if undefined, else 1 and its eight bytes, low byte first. -/
def pushVal (b : ByteArray) : Option Float → ByteArray
  | none => b.push 0
  | some x => Id.run do
    let mut b := b.push 1
    for i in [0:8] do
      b := b.push (x.toBits >>> (8 * i).toUInt64).toUInt8
    return b

/-- One tick's node values (nodes in order, each coin in order) as bytes, and how many are defined. -/
def tickBytes (ms : MState Float) : ByteArray × Nat :=
  ms.vals.foldl (fun acc row => row.foldl (fun (b, n) x => (pushVal b x, if x.isSome then n + 1 else n)) acc) (ByteArray.empty, 0)

/-- Every node's value for every coin at every tick of the machine's schedule (wStart, then each hour of every
step: `Ctx.machineAfter`'s schedule over the run's steps), written to `h`; returns how many were defined. -/
def writeStreams (h : IO.FS.Handle) (p : Program) (m : Market Float) (v : Venue Float) (pol : Policy) (stop : Int) :
    IO (Except Abort Nat) := do
  let c := Ctx.make p m v pol stop
  let mut s ← match c.start floatOps with
    | .error a => return .error a
    | .ok s => pure s
  let (b0, n0) := tickBytes s.machine
  h.write b0
  let mut n := n0
  for k in [1:4 * c.bounds.length + 1] do
    let hr := pol.wStart + (k : Int) * HOUR
    match c.deliver s (hr + pol.delta) with
    | .error a => return .error a
    | .ok s' => s := { s' with machine := s'.machine.tick floatOps p (c.mask hr) hr }
    let (b, d) := tickBytes s.machine
    h.write b
    n := n + d
  return .ok n

/-- `writeStreams` on the version-2 machine (`Ctx.startV2`, `V2.tickV2`): the same schedule and bytes. -/
def writeStreamsV2 (h : IO.FS.Handle) (p : Program) (m : Market Float) (v : Venue Float) (pol : Policy) (stop : Int) :
    IO (Except Abort Nat) := do
  let c := Ctx.make p m v pol stop
  let (s0, side0) ← match c.startV2 floatOps with
    | .error a => return .error a
    | .ok s => pure s
  let mut s := s0
  let mut side := side0
  let (b0, n0) := tickBytes s.machine
  h.write b0
  let mut n := n0
  for k in [1:4 * c.bounds.length + 1] do
    let hr := pol.wStart + (k : Int) * HOUR
    match c.deliver s (hr + pol.delta) with
    | .error a => return .error a
    | .ok s' =>
      let (mach, side') := V2.tickV2 floatOps p s'.machine side (c.mask hr) hr
      s := { s' with machine := mach }
      side := side'
    let (b, d) := tickBytes s.machine
    h.write b
    n := n + d
  return .ok n

/-- `refmm run` (stage 6's machine) or `refmm run-v2` (B4's version-2 machine). -/
def runPrograms (v2 : Bool) (programs mkt outDir : String) : IO UInt32 := do
  let some v := (Json.parse (← IO.FS.readFile mkt)).toOption | IO.eprintln "bad market"; return 3
  let (m, venue, pol, stop) := market v
  let paths := (← IO.FS.readFile programs).splitOn "\n" |>.filter (· ≠ "")
  let mut i := 0
  for prog in paths do
    let streams : System.FilePath := outDir ++ s!"/{i}.bin"
    let result ← match Ref.check (← IO.FS.readFile prog) with
      | .error c => pure s!"\{\"reject\":\"{c.name}\"}"
      | .ok p =>
        let run := if v2 then Ref.runV2 floatOps p m venue pol stop else Ref.run floatOps p m venue pol stop
        match run with
        | .error a => pure s!"\{\"abort\":\"{a.code}\"}"
        | .ok r => do
          let defined ← IO.FS.withFile streams .write fun h =>
            if v2 then writeStreamsV2 h p m venue pol stop else writeStreams h p m venue pol stop
          let nodes := match defined with
            | .ok n => s!"\{\"defined\":{n}}"
            | .error a => s!"\"{a.code}\""
          pure s!"\{\"trace\":{list (r.trace.map eventJson)},\"returns\":{list (r.returns.map fb)},\"gross_returns\":{list (r.grossReturns.map fb)},\"types\":{list (p.types.map tyJson)},\"nodes\":{nodes}}"
    IO.FS.writeFile (outDir ++ s!"/{i}.json") result
    i := i + 1
  return 0

/-- `refmm exp-log`: `exp` and `log` as this binary computes them (`floatOps`, so the C library's, or
MPFR's where reference/c/ref_mpfr.c wraps them at link time). -/
def expLog : IO UInt32 := do
  let stdin ← IO.getStdin
  let stdout ← IO.getStdout
  repeat
    let line ← stdin.getLine
    if line.isEmpty then break
    match (line.trimAscii.toString.splitOn " ").filter (· ≠ "") with
    | [op, bits] =>
      let x := Float.ofBits bits.toNat!.toUInt64
      let y := if op == "0" then floatOps.exp x else floatOps.log x
      stdout.putStrLn (toString y.toBits.toNat)
    | _ => IO.eprintln s!"bad line: {line}"; return 2
  stdout.flush
  return 0

open SwagV2Test in
/-- `refmm swag-v2-check`: every vector with its verdict, the random exact-oracle count, and (diagnostic,
not a gate) binary64 against the exact oracle rounded once. -/
def swagV2Check : IO UInt32 := do
  let hex (b : UInt64) : String := s!"0x{String.ofList ((Nat.toDigits 16 b.toNat).leftpad 16 '0')}"
  let word : Option UInt64 → String := fun w => (w.map hex).getD "none"
  IO.println s!"constants (1e20, 1e200, 1e308, 1e9, 1.0, -0.0 as literals): {if constantsOk then "ok" else "FAIL"}"
  for v in vectors do
    let miss := v.misses
    let verdict := if miss.isEmpty then "ok" else s!"FAIL at {miss.map fun (t, g) => (t, (g.map word).getD "missing")}"
    IO.println s!"{v.name}: {word v.want} at {v.ticks.length} tick(s): {verdict}"
  let bad := ratRandomFailures 400
  IO.println s!"exact oracle, 400 random dyadic sequences per n in {windowLengths}: {bad} disagreeing"
  IO.println "kernel-checked (lake build): fixed_cases_agree, flip_schedule_4, n1_drops_evicted, push_len_le, push_len"
  for (k, c, d) in floatOracleReport 400 do
    IO.println s!"diagnostic, binary64 vs exact oracle rounded once, {repr k}: {d} of {c} ticks differ"
  let ok := constantsOk && vectorsOk && bad == 0
  IO.println (if ok then "swag-v2-check: PASS" else "swag-v2-check: FAIL")
  return (if ok then 0 else 1)

def main (args : List String) : IO UInt32 := do
  match args with
  | ["check", path] =>
    match Ref.check (← IO.FS.readFile path) with
    | .ok _ => IO.println "ok"; return 0
    | .error c => IO.println c.name; return 1
  | ["run", programs, mkt, outDir] => runPrograms false programs mkt outDir
  | ["run-v2", programs, mkt, outDir] => runPrograms true programs mkt outDir
  | ["exp-log"] => expLog
  | ["bench", prog, mkt, reps] =>
    let some v := (Json.parse (← IO.FS.readFile mkt)).toOption | IO.eprintln "bad market"; return 3
    let (m, venue, pol, stop) := market v
    let .ok p := Ref.check (← IO.FS.readFile prog) | IO.println "null"; return 0
    let mut ms := #[]
    for i in [0:reps.toNat!] do
      let t0 ← IO.monoNanosNow
      let .ok r := Ref.run floatOps p m venue pol (stop + if i > reps.toNat! then 1 else 0) | IO.println "null"; return 0
      if r.returns.isEmpty then IO.println "null"; return 0
      ms := ms.push (toString (((← IO.monoNanosNow) - t0).toFloat / 1e6))
    IO.println (list ms)
    return 0
  | ["swag-v2-check"] => swagV2Check
  | _ => IO.eprintln "usage: refmm check PROGRAM | refmm run PROGRAMS MARKET OUT_DIR | refmm run-v2 PROGRAMS MARKET OUT_DIR | refmm exp-log | refmm bench PROGRAM MARKET REPS | refmm swag-v2-check"; return 2
