# Things the tooling cannot tell you

- A Nix flake sees tracked files. Register new source paths with `git add -N`
  first. Avoid impure `getFlake (toString ./.)`: it can copy the data tree.
- Use `--builders ''` for local-only builds. A shared recorder host is a poor
  place for a memory spike. Its local-path volume size is not a disk quota.
- GDELT can advertise a file before it is downloadable. A later fetch does
  not give us earlier knowledge of the body. Count status, gaps and bytes;
  a healthy process alone does not show coverage.
- Masking names cannot hide a recognizable crisis or a model's training set.
  Treat historical agent replays as exploratory unless independence is established.
