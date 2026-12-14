(* refreplay: B4's version-2 reference over the frozen C6.4 corpus. See
   wiki/research/confirmation-wall/b4-v2-reference.md.

     refreplay run REFMM AUDIT MARKETS STAGE6 OUT [SHARD COUNT]
     refreplay seal REFMM AUDIT MARKETS STAGE6 OUT
     refreplay verify V2 OLD AUDIT [counts-only]

   REFMM is the refmm-mpfr package (bin/refmm, share/refmm/{numeric-policy,SOURCE_SHA256SUMS}).
   AUDIT holds c64-corpus.jsonl and c64-manifest.json. MARKETS/<market>/mk-*.json are the market
   exports (the stored MPFR reference's out/ directory has them). STAGE6 is stage 6's stored glibc
   reference (data/stage6/c64-reference); the manifest records the hash of its SHA256SUMS as
   old_reference_sha256. `run` without a shard seals OUT;
   with one it writes only that shard's items, and `seal` checks and seals the merged directory. *)

open Replay

let setup refmm_dir audit markets_dir =
  let refmm = refmm refmm_dir in
  check
    ("refmm's numeric policy is mpfr-binary64, not " ^ refmm.numeric_policy)
    (refmm.numeric_policy = "mpfr-binary64");
  let corpus_sha256, items = corpus audit in
  let markets =
    List.filter (fun m -> Sys.file_exists (path markets_dir m)) (corpus_markets items)
  in
  check "at least one corpus market under MARKETS" (markets <> []);
  refmm, corpus_sha256, items, markets
;;

let seal_out refmm corpus_sha256 items markets markets_dir stage6 out =
  let manifest = manifest ~refmm ~corpus_sha256 ~markets ~markets_dir ~stage6 in
  let hash = seal ~out ~manifest ~items ~markets in
  Printf.printf "B4 v2 reference SHA256SUMS: %s\n%!" hash
;;

let () =
  match List.tl (Array.to_list Sys.argv) with
  | [ "run"; refmm_dir; audit; markets_dir; stage6; out ] ->
    let refmm, corpus_sha256, items, markets = setup refmm_dir audit markets_dir in
    check "OUT must be fresh" (not (Sys.file_exists out));
    check "STAGE6/SHA256SUMS exists" (Sys.file_exists (path stage6 "SHA256SUMS"));
    mkdir_p out;
    replay
      ~exe:refmm.exe
      ~command:"run-v2"
      ~markets_dir
      ~out
      (jobs items markets ~shard:0 ~count:1);
    seal_out refmm corpus_sha256 items markets markets_dir stage6 out
  | [ "run"; refmm_dir; audit; markets_dir; stage6; out; shard; count ] ->
    let refmm, _, items, markets = setup refmm_dir audit markets_dir in
    check "STAGE6/SHA256SUMS exists" (Sys.file_exists (path stage6 "SHA256SUMS"));
    let shard = int_of_string shard
    and count = int_of_string count in
    check "0 <= SHARD < COUNT" (0 <= shard && shard < count);
    mkdir_p out;
    replay
      ~exe:refmm.exe
      ~command:"run-v2"
      ~markets_dir
      ~out
      (jobs items markets ~shard ~count)
  | [ "seal"; refmm_dir; audit; markets_dir; stage6; out ] ->
    let refmm, corpus_sha256, items, markets = setup refmm_dir audit markets_dir in
    check "OUT not sealed yet" (not (Sys.file_exists (path out "SHA256SUMS")));
    seal_out refmm corpus_sha256 items markets markets_dir stage6 out
  | "verify" :: v2 :: old :: audit :: rest ->
    let counts_only =
      match rest with
      | [] -> false
      | [ "counts-only" ] -> true
      | _ -> fail "verify: unknown option"
    in
    ignore (verify_sums v2 : string list);
    ignore (verify_sums old : string list);
    let corpus_sha256, items = corpus audit in
    let m = Yojson.Safe.from_file (path v2 "manifest.json") in
    check "v2 manifest's corpus" (to_string (member "corpus_sha256" m) = corpus_sha256);
    check "v2 manifest's machine" (to_string (member "machine" m) = "v2");
    check
      "v2 manifest's numeric policy"
      (to_string (member "numeric_policy" m) = "mpfr-binary64");
    let markets =
      List.filter
        (fun mk -> Sys.file_exists (path (path v2 "out") mk))
        (corpus_markets items)
    in
    let c = compare_refs ~v2 ~old ~items ~markets in
    Printf.printf
      "without sum/mean/std: %d identical, %d differ; with sum/mean/std: %d identical, \
       %d differ (printed, not judged)\n"
      c.equal_plain
      (List.length c.differ_plain)
      c.equal_swag
      c.differ_swag;
    List.iter
      (fun (m, n) -> Printf.printf "differs: %s/%s\n" m n)
      (List.rev c.differ_plain);
    if c.differ_plain <> [] && not counts_only then exit 1
  | _ ->
    prerr_endline
      "usage: refreplay run REFMM AUDIT MARKETS STAGE6 OUT [SHARD COUNT] | refreplay \
       seal REFMM AUDIT MARKETS STAGE6 OUT | refreplay verify V2 OLD AUDIT [counts-only]";
    exit 2
;;
