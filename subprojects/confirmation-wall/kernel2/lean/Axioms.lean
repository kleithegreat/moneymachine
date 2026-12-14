import Lean
import Lean.Compiler.ImplementedByAttr
import Engine.Proofs
open Lean

def allowed : List Name := [`propext, `Classical.choice, `Quot.sound]
def allowedExterns : List Name := [`Engine.Exact.exp, `Engine.Exact.log]

def engineModule (m : Name) : Bool := m == `Engine || Name.isPrefixOf `Engine m

#eval show CoreM Unit from do
  let env ← getEnv
  let mut bad := false
  for i in [0:env.header.moduleNames.size] do
    unless engineModule env.header.moduleNames[i]! do continue
    for name in env.header.moduleData[i]!.constNames do
      let some info := env.find? name | continue
      if Compiler.getImplementedBy? env name |>.isSome then
        bad := true
        IO.println s!"FAIL: {name} uses @[implemented_by]"
      if isExtern env name && !allowedExterns.contains name then
        bad := true
        IO.println s!"FAIL: {name} uses unapproved @[extern]"
      if info.isUnsafe then
        bad := true
        IO.println s!"FAIL: {name} is unsafe"
      if info matches .axiomInfo _ then
        bad := true
        IO.println s!"FAIL: {name} is a declared axiom"
      let .thmInfo _ := info | continue
      let axioms ← collectAxioms name
      IO.println s!"{name}: {axioms.toList}"
      if axioms.any (fun a => !allowed.contains a) then
        bad := true
        IO.println s!"FAIL: {name} rests on an axiom outside the allowed three"
  if bad then throwError "engine proofs rest on a forbidden axiom or escape hatch"
