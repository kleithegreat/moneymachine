import Fabric.Ledger

/-!
# Replaying OCaml ledger traces through the Lean model

`ledger-trace` (`fabric/transition/ledger_trace.ml`) drives the real writer and prints one
tab-separated record per line; this executable (`ledger-spec TRACE`) replays each script
through `Fabric.Ledger.step` and `Fabric.Ledger.verify` with symbolic hashes and exits
non-zero on the first disagreement. Record kinds are documented in `ledger_trace.ml`.

Digests: the genesis digest is bound to `Sym.genesis`. Every digest the writer returns is
bound to the term the model predicts, and the binding must stay one-to-one, so the
writer's linkage and the absence of observed collisions are checked, not assumed.
Legacy rows are bound the same way when loaded: the trace's legacy rows are written
honestly, and their SHA-256 values are rechecked by the Python differential test.
-/

namespace Fabric.LedgerReplay

open Fabric.Ledger

abbrev S := Sym String
abbrev St := State String S

def genesisHex : String := "".pushn '0' 64

def errName : Err → String
  | .badOutcome => "bad-outcome"
  | .unknownForecast => "unknown-forecast"
  | .legacyForecast => "legacy-forecast"
  | .clockBackwards => "clock-backwards"
  | .horizonNotAfterSubmission => "horizon-not-after-submission"
  | .resolutionWindow => "resolution-window"
  | .duplicate => "duplicate"

structure Ctx where
  script : String := "?"
  opened : Bool := false
  state : St := ⟨0, [], []⟩
  binds : List (String × S) := [(genesisHex, .genesis)]
  dumpF : List (Row String S) := []
  dumpR : List Resolution := []
  writes : Nat := 0
  rejects : Nat := 0
  tampers : Nat := 0
  mutations : Nat := 0

structure Totals where
  scripts : Nat := 0
  writes : Nat := 0
  rejects : Nat := 0
  tampers : Nat := 0
  mutations : Nat := 0

abbrev M := ExceptT String (StateM Ctx)

def fail {α : Type} (msg : String) : M α := throw msg

def int (field : String) (v : String) : M Int :=
  match v.toInt? with
  | some n => pure n
  | none => fail s!"{field}: not an integer: {v}"

/-- The term a digest stands for; unseen digests stay foreign. -/
def symOf (hex : String) : M S := do
  match (← get).binds.find? (·.1 == hex) with
  | some (_, t) => pure t
  | none => pure (.foreign hex)

/-- Bind a digest the writer returned to the predicted term, keeping the binding injective. -/
def bind (hex : String) (t : S) : M Unit := do
  let c ← get
  match c.binds.find? (·.1 == hex) with
  | some (_, t') => if t' = t then pure () else fail s!"digest {hex} names two different rows"
  | none =>
    if c.binds.any (·.2 == t) then fail s!"two digests for one row (new digest {hex})"
    else set { c with binds := (hex, t) :: c.binds }

def expectPrev (hex : String) (t : S) : M Unit := do
  if (← symOf hex) = t then pure () else fail s!"prev_hash {hex} does not link to the chain head"

def outcome (what : String) (expected : Except Err St) (rest : List String) : M Unit := do
  match expected, rest with
  | .error e, ["err", kind] =>
    if errName e = kind then modify fun c => { c with rejects := c.rejects + 1 }
    else fail s!"{what}: model rejects with {errName e}, writer with {kind}"
  | .error e, _ => fail s!"{what}: model rejects with {errName e}, writer committed"
  | .ok _, ["err", kind] => fail s!"{what}: model commits, writer rejects with {kind}"
  | .ok s', _ => modify fun c => { c with state := s', writes := c.writes + 1 }

def boolOf (v : String) : M Bool :=
  match v with
  | "true" => pure true
  | "false" => pure false
  | _ => fail s!"not a boolean: {v}"

def tamper (rows : List (Row String S)) (i : Nat) (field v : String) :
    M (List (Row String S)) := do
  if h : i < rows.length then
    let r := rows[i]
    let fc := r.fc
    let r' ← match field with
      | "id" => pure { r with fc := { fc with id := v } }
      | "submitted" => do pure { r with fc := { fc with submittedAt := ← int field v } }
      | "horizon" => do pure { r with fc := { fc with horizonEnd := ← int field v } }
      | "content" => pure { r with fc := { fc with content := v } }
      | "prev" => do pure { r with prevHash := ← symOf v }
      | "entry" => do pure { r with entryHash := ← symOf v }
      | "delete" => pure r
      | _ => fail s!"unknown tamper field {field}"
    if field = "delete" then pure (rows.eraseIdx i) else pure (rows.set i r')
  else fail s!"tamper index {i} out of range"

def record (fields : List String) : M Unit := do
  let c ← get
  let st := c.state
  match fields with
  | ["legacy-forecast", id, sub, hor, content, prev, entry] =>
    if c.opened then fail "legacy row after open"
    let fc : Forecast String := ⟨id, ← int "submitted" sub, ← int "horizon" hor, content⟩
    let p ← symOf prev
    let t : S := .node fc p
    bind entry t
    modify fun c => { c with state := { st with forecasts := st.forecasts ++ [⟨fc, p, t⟩] } }
  | ["legacy-resolution", id, at_, o] =>
    if c.opened then fail "legacy resolution after open"
    let x : Resolution := ⟨id, ← int "resolved" at_, ← int "outcome" o⟩
    modify fun c => { c with state := { st with resolutions := st.resolutions ++ [x] } }
  | ["open", seq] =>
    let n := st.forecasts.length
    if (← int "legacy_seq" seq) ≠ n then fail s!"legacy_seq {seq}, model expects {n}"
    if !(decide (ids st.forecasts).Nodup && decide (st.resolutions.map (·.id)).Nodup &&
        st.resolutions.all (fun x => decide (x.id ∈ ids st.forecasts))) then
      fail "legacy rows violate the assumptions of good_init"
    modify fun c => { c with opened := true, state := { st with legacy := n } }
  | "submit" :: now :: id :: hor :: content :: rest =>
    let now ← int "now" now
    let hor ← int "horizon" hor
    let expected := step Sym.node .genesis st (.submit now id hor content)
    outcome s!"submit {id}" expected (rest.take 2)
    match expected, rest with
    | .ok _, ["ok", prev, entry] =>
      let fc : Forecast String := ⟨id, now, hor, content⟩
      let p := headFrom .genesis st.forecasts
      expectPrev prev p
      bind entry (.node fc p)
    | .ok _, _ => fail "submit: malformed ok record"
    | .error _, _ => pure ()
  | ["resolve", now, id, o, "ok"] =>
    outcome s!"resolve {id}"
      (step Sym.node .genesis st (.resolve (← int "now" now) id (← int "outcome" o))) ["ok"]
  | ["resolve", now, id, o, "err", kind] =>
    outcome s!"resolve {id}"
      (step Sym.node .genesis st (.resolve (← int "now" now) id (← int "outcome" o)))
      ["err", kind]
  | ["verify", b] =>
    if verify Sym.node .genesis st.forecasts ≠ (← boolOf b) then
      fail s!"verify_chain returned {b} on an untampered ledger"
  | ["mutate", what, result] =>
    if result ≠ "rejected" then fail s!"{what} was committed on an append-only table"
    modify fun c => { c with mutations := c.mutations + 1 }
  | ["tamper", i, field, v, "verify", b] =>
    let rows ← tamper st.forecasts (← int "index" i).toNat field v
    let model := verify Sym.node .genesis rows
    if model ≠ (← boolOf b) then
      fail s!"tamper {field} at {i}: model verify {model}, writer {b}"
    modify fun c => { c with tampers := c.tampers + 1 }
  | ["forecast-row", id, sub, hor, content, prev, entry] =>
    let fc : Forecast String := ⟨id, ← int "submitted" sub, ← int "horizon" hor, content⟩
    let r : Row String S := ⟨fc, ← symOf prev, ← symOf entry⟩
    modify fun c => { c with dumpF := c.dumpF ++ [r] }
  | ["resolution-row", id, at_, o] =>
    let x : Resolution := ⟨id, ← int "resolved" at_, ← int "outcome" o⟩
    modify fun c => { c with dumpR := c.dumpR ++ [x] }
  | ["end"] =>
    if c.dumpF ≠ st.forecasts then fail "stored forecasts differ from the model"
    if c.dumpR ≠ st.resolutions then fail "stored resolutions differ from the model"
  | _ => fail s!"unknown record: {"\t".intercalate fields}"

def runTrace (text : String) : Except String Totals := Id.run do
  let mut totals : Totals := {}
  let mut ctx : Ctx := {}
  let mut lineNo := 0
  for line in text.splitOn "\n" do
    lineNo := lineNo + 1
    if line.isEmpty then continue
    match line.splitOn "\t" with
    | ["begin", name] =>
      ctx := { script := name }
    | ["end"] =>
      let (r, c) := (record ["end"]).run ctx
      if let .error m := r then return .error s!"script {c.script}, line {lineNo}: {m}"
      totals := { scripts := totals.scripts + 1, writes := totals.writes + c.writes,
                  rejects := totals.rejects + c.rejects, tampers := totals.tampers + c.tampers,
                  mutations := totals.mutations + c.mutations }
      ctx := {}
    | fields =>
      let (r, c) := (record fields).run ctx
      if let .error m := r then return .error s!"script {c.script}, line {lineNo}: {m}"
      ctx := c
  return .ok totals

end Fabric.LedgerReplay

def main (args : List String) : IO UInt32 := do
  match args with
  | [path] =>
    match Fabric.LedgerReplay.runTrace (← IO.FS.readFile path) with
    | .ok t =>
      if t.scripts = 0 then
        IO.eprintln "ledger-spec: empty trace"
        return 1
      IO.println s!"ledger-spec: {t.scripts} scripts agree ({t.writes} commits, \
        {t.rejects} rejections, {t.tampers} tampered copies, {t.mutations} refused mutations)"
      return 0
    | .error m =>
      IO.eprintln s!"ledger-spec: {m}"
      return 1
  | _ =>
    IO.eprintln "usage: ledger-spec TRACE"
    return 2
