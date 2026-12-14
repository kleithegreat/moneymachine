# Things the tooling cannot tell you

- A Nix flake sees only tracked files. Register new source paths with `git add -N` first. Avoid impure `getFlake (toString ./.)`: it can copy the ignored `data/` tree into the Nix store.
- Use `--builders ''` for local-only builds. A shared recording host (`prodesk7`) is a poor place for a memory spike, and Kubernetes `local-path` PVC sizes are not enforced disk quotas.
- The Global Database of Events, Language, and Tone (GDELT) can advertise a file before it is downloadable. A later fetch does not give us earlier knowledge of the body. Count status, gaps, and bytes; a healthy process alone does not show coverage.
- Masking entity names cannot hide a recognizable historical crisis or a model's training-set knowledge. Treat historical agent replays as exploratory unless out-of-sample independence is established.
