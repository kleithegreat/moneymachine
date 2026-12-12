# Exercise the same contract on a directory of rendered or mutated manifests.
{ dir, lib ? (builtins.getFlake "git+file://${toString ../.}").inputs.nixpkgs.lib }:
let
  entries = builtins.readDir dir;
  parse = file: kind:
    if kind != "regular" || !(lib.hasSuffix ".json" file)
    then throw "unexpected manifest entry: ${file}"
    else lib.nameValuePair (lib.removeSuffix ".json" file)
      (builtins.fromJSON (builtins.readFile "${dir}/${file}"));
in
import ./validate-workloads.nix { inherit lib; } (lib.mapAttrs' parse entries)
