import Lake
open Lake DSL System

def envFlags (var : String) (prefixes : Array String) : IO (Array String) := do
  let some val ← IO.getEnv var | return #[]
  let tokens := val.splitOn " " |>.filter (!·.isEmpty) |>.toArray
  let mut out : Array String := #[]
  let mut takeNext := false
  for tok in tokens do
    if takeNext then
      out := out.push tok
      takeNext := false
    else if tok == "-isystem" || tok == "-I" || tok == "-L" then
      out := out.push tok
      takeNext := true
    else if prefixes.any (tok.startsWith ·) then
      out := out.push tok
  return out

def envLinkArgs : IO (Array String) := do
  let ldirs ← envFlags "NIX_LDFLAGS" #["-L"]
  let rpaths := ldirs.map fun f =>
    if f.startsWith "-L" then s!"-Wl,-rpath,{f.drop 2}" else f
  return ldirs ++ rpaths ++ #["-lmpfr", "-lgmp"]

package engine where
  leanOptions := #[⟨`warningAsError, true⟩]
  moreLinkArgs := run_io envLinkArgs

/-- The tracked policy file (A13). Lake hashes it, so a release rebuilds `Engine.Policy`, which compiles it in. -/
input_file protectedWindows where
  path := "../protected-windows.json"
  text := true

target mpfrOpsO pkg : FilePath := do
  let oFile := pkg.buildDir / "c" / "mpfr_ops.o"
  let srcJob ← inputTextFile <| pkg.dir / "c" / "mpfr_ops.c"
  let cflags ← envFlags "NIX_CFLAGS_COMPILE" #["-I", "-isystem"]
  buildO oFile srcJob (#["-I", (← getLeanIncludeDir).toString] ++ cflags) #["-O2", "-fPIC", "-ffp-contract=off"]

extern_lib mpfrOps pkg := do
  let oJob ← mpfrOpsO.fetch
  buildStaticLib (pkg.staticLibDir / nameToStaticLib "mpfrOps") #[oJob]

lean_lib Engine where
  globs := #[.one `Engine]
  needs := #[protectedWindows]
  moreLinkObjs := #[mpfrOpsO]
  moreLinkArgs := #["-lmpfr", "-lgmp"]

-- Lake's built-in `olean` facet also emits C. Use its import DAG and
-- compiler action, requesting only the olean outside the runtime closure.
@[default_target]
target proofs : Unit := do
  let some root ← findModule? `Engine.Proofs | error "missing Engine.Proofs"
  let runtime ← (← root.lib.modules.fetch).await
  let mut jobs : Lean.NameMap (Job Unit) := {}
  for m in (← (← root.transImports.fetch).await).push root do
    if runtime.contains m then
      jobs := jobs.insert m.name (Job.nil.mix (← m.leanArts.fetch))
    else
      let mut deps := Job.nil.mix (← inputTextFile m.leanFile)
      for i in ← (← m.imports.fetch).await do
        let some dep := jobs.find? i.name | error s!"missing dependency {i.name}"
        deps := deps.mix dep
      let job ← withRegisterJob m.name.toString do
        deps.mapM fun _ => do
          addLeanTrace
          let setup : Lean.ModuleSetup := {name := m.name, package? := m.pkg.id?, options := m.leanOptions}
          addPureTrace (Lean.toJson (setup, m.leanArgs)).compress
          let inputs ← getTrace
          discard <| buildArtifactUnlessUpToDate m.oleanFile (restore := true) do
            compileLeanModule m.leanFile m.relLeanFile setup m.setupFile
              {olean? := some m.oleanFile} m.leanArgs (← getLeanPath) (← getLean)
          -- An import-only module's bytes need not change when its imports do.
          addTrace inputs.withoutInputs
      jobs := jobs.insert m.name job
  let some job := jobs.find? root.name | error "missing proof job"
  return job
