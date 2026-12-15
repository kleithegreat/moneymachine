open! Core

(* Length of the line boundary starting at [pos], or 0. Every multi-byte boundary starts
   with a byte that can never be a UTF-8 continuation byte, so scanning bytes finds
   exactly the boundaries a decoder (with [surrogateescape]) would. *)
let boundary_length s pos =
  let len = String.length s in
  let byte_is k c = pos + k < len && Char.equal s.[pos + k] c in
  match s.[pos] with
  | '\n' | '\x0b' | '\x0c' | '\x1c' | '\x1d' | '\x1e' -> 1
  | '\r' -> if byte_is 1 '\n' then 2 else 1
  | '\xc2' -> if byte_is 1 '\x85' then 2 else 0
  | '\xe2' -> if byte_is 1 '\x80' && (byte_is 2 '\xa8' || byte_is 2 '\xa9') then 3 else 0
  | _ -> 0
;;

let splitlines s =
  let len = String.length s in
  let rec go ~start ~pos acc =
    if pos >= len
    then (
      let acc =
        if start < len then String.sub s ~pos:start ~len:(len - start) :: acc else acc
      in
      List.rev acc)
    else (
      match boundary_length s pos with
      | 0 -> go ~start ~pos:(pos + 1) acc
      | k ->
        let line = String.sub s ~pos:start ~len:(pos - start) in
        go ~start:(pos + k) ~pos:(pos + k) (line :: acc))
  in
  go ~start:0 ~pos:0 []
;;

module Match = struct
  type t =
    { a : int
    ; b : int
    ; size : int
    }
  [@@deriving compare, equal, sexp_of]
end

module Opcode = struct
  type tag =
    | Replace
    | Delete
    | Insert
    | Equal
  [@@deriving compare, equal, sexp_of]

  type t =
    { tag : tag
    ; i1 : int
    ; i2 : int
    ; j1 : int
    ; j2 : int
    }
  [@@deriving compare, equal, sexp_of]
end

module Sequence_matcher = struct
  type t =
    { a : string array
    ; b : string array
    ; (* Indices of each non-popular element of [b], ascending. With [isjunk=None] the
         junk set is empty, so popular elements are simply absent here. *)
      b2j : (string, int array) Hashtbl.t
    ; matching_blocks : Match.t list Lazy.t
    ; opcodes : Opcode.t list Lazy.t
    }

  let chain_b ~autojunk b =
    let rev_indices = Hashtbl.create (module String) in
    Array.iteri b ~f:(fun j elt -> Hashtbl.add_multi rev_indices ~key:elt ~data:j);
    let n = Array.length b in
    let ntest = (n / 100) + 1 in
    let popular idxs = autojunk && n >= 200 && List.length idxs > ntest in
    Hashtbl.filter_map rev_indices ~f:(fun idxs ->
      if popular idxs then None else Some (Array.of_list_rev idxs))
  ;;

  let find_longest_match_in ~a ~b ~b2j ~alo ~ahi ~blo ~bhi : Match.t =
    let besti = ref alo
    and bestj = ref blo
    and bestsize = ref 0 in
    (* [j2len] maps j to the length of the longest match ending at a.(i - 1), b.(j). *)
    let j2len = ref (Hashtbl.create (module Int)) in
    for i = alo to ahi - 1 do
      let newj2len = Hashtbl.create (module Int) in
      (match Hashtbl.find b2j a.(i) with
       | None -> ()
       | Some js ->
         let rec scan idx =
           if idx < Array.length js
           then (
             let j = js.(idx) in
             if j < blo
             then scan (idx + 1)
             else if j < bhi
             then (
               let k = Option.value (Hashtbl.find !j2len (j - 1)) ~default:0 + 1 in
               Hashtbl.set newj2len ~key:j ~data:k;
               if k > !bestsize
               then (
                 besti := i - k + 1;
                 bestj := j - k + 1;
                 bestsize := k);
               scan (idx + 1)))
         in
         scan 0);
      j2len := newj2len
    done;
    (* Extend over equal neighbours that the index skipped (popular elements). Python's
       second pair of loops only extends over junk, which is empty here. *)
    while !besti > alo && !bestj > blo && String.equal a.(!besti - 1) b.(!bestj - 1) do
      decr besti;
      decr bestj;
      incr bestsize
    done;
    while
      !besti + !bestsize < ahi
      && !bestj + !bestsize < bhi
      && String.equal a.(!besti + !bestsize) b.(!bestj + !bestsize)
    do
      incr bestsize
    done;
    { a = !besti; b = !bestj; size = !bestsize }
  ;;

  let compute_matching_blocks ~a ~b ~b2j =
    let la = Array.length a
    and lb = Array.length b in
    let rec explore queue acc =
      match queue with
      | [] -> acc
      | (alo, ahi, blo, bhi) :: queue ->
        let (({ a = i; b = j; size = k } : Match.t) as x) =
          find_longest_match_in ~a ~b ~b2j ~alo ~ahi ~blo ~bhi
        in
        if k = 0
        then explore queue acc
        else (
          let queue = if alo < i && blo < j then (alo, i, blo, j) :: queue else queue in
          let queue =
            if i + k < ahi && j + k < bhi
            then (i + k, ahi, j + k, bhi) :: queue
            else queue
          in
          explore queue (x :: acc))
    in
    let blocks = List.sort (explore [ 0, la, 0, lb ] []) ~compare:Match.compare in
    let merged, (last : Match.t) =
      List.fold
        blocks
        ~init:([], ({ a = 0; b = 0; size = 0 } : Match.t))
        ~f:(fun (acc, (cur : Match.t)) (next : Match.t) ->
          if cur.a + cur.size = next.a && cur.b + cur.size = next.b
          then acc, { cur with size = cur.size + next.size }
          else (if cur.size > 0 then cur :: acc else acc), next)
    in
    let merged = if last.size > 0 then last :: merged else merged in
    List.rev ({ Match.a = la; b = lb; size = 0 } :: merged)
  ;;

  let compute_opcodes matching_blocks =
    let _, _, rev_codes =
      List.fold
        matching_blocks
        ~init:(0, 0, [])
        ~f:(fun (i, j, acc) ({ a = ai; b = bj; size } : Match.t) ->
          let tag : Opcode.tag option =
            if i < ai && j < bj
            then Some Replace
            else if i < ai
            then Some Delete
            else if j < bj
            then Some Insert
            else None
          in
          let acc =
            match tag with
            | Some tag -> ({ tag; i1 = i; i2 = ai; j1 = j; j2 = bj } : Opcode.t) :: acc
            | None -> acc
          in
          let i = ai + size
          and j = bj + size in
          let acc =
            if size > 0
            then { Opcode.tag = Equal; i1 = ai; i2 = i; j1 = bj; j2 = j } :: acc
            else acc
          in
          i, j, acc)
    in
    List.rev rev_codes
  ;;

  let create ?(autojunk = true) a b =
    let b2j = chain_b ~autojunk b in
    let matching_blocks = lazy (compute_matching_blocks ~a ~b ~b2j) in
    let opcodes = lazy (compute_opcodes (Lazy.force matching_blocks)) in
    { a; b; b2j; matching_blocks; opcodes }
  ;;

  let find_longest_match { a; b; b2j; _ } ~alo ~ahi ~blo ~bhi =
    find_longest_match_in ~a ~b ~b2j ~alo ~ahi ~blo ~bhi
  ;;

  let matching_blocks t = Lazy.force t.matching_blocks
  let opcodes t = Lazy.force t.opcodes

  let grouped_opcodes ?(n = 3) t =
    let codes =
      match opcodes t with
      | [] -> [| { Opcode.tag = Equal; i1 = 0; i2 = 1; j1 = 0; j2 = 1 } |]
      | codes -> Array.of_list codes
    in
    let trim_front (c : Opcode.t) =
      { c with i1 = Int.max c.i1 (c.i2 - n); j1 = Int.max c.j1 (c.j2 - n) }
    in
    let trim_back (c : Opcode.t) =
      { c with i2 = Int.min c.i2 (c.i1 + n); j2 = Int.min c.j2 (c.j1 + n) }
    in
    let is_equal (c : Opcode.t) = Opcode.equal_tag c.tag Equal in
    let last = Array.length codes - 1 in
    if is_equal codes.(0) then codes.(0) <- trim_front codes.(0);
    if is_equal codes.(last) then codes.(last) <- trim_back codes.(last);
    let groups, group =
      Array.fold codes ~init:([], []) ~f:(fun (groups, group) c ->
        if is_equal c && c.i2 - c.i1 > n + n
        then List.rev (trim_back c :: group) :: groups, [ trim_front c ]
        else groups, c :: group)
    in
    let groups =
      match group with
      | [] | [ { tag = Equal; _ } ] -> groups
      | _ -> List.rev group :: groups
    in
    List.rev groups
  ;;
end

let format_range_unified start stop =
  let beginning = start + 1
  and length = stop - start in
  if length = 1
  then Int.to_string beginning
  else (
    (* Empty ranges begin at the line just before the range. *)
    let beginning = if length = 0 then beginning - 1 else beginning in
    sprintf "%d,%d" beginning length)
;;

let unified_diff ~fromfile ~tofile ?n ~lineterm a b =
  let a = Array.of_list a
  and b = Array.of_list b in
  let groups = Sequence_matcher.grouped_opcodes ?n (Sequence_matcher.create a b) in
  let prefixed prefix lines ~lo ~hi =
    List.init (hi - lo) ~f:(fun k -> prefix ^ lines.(lo + k))
  in
  let hunk (group : Opcode.t list) =
    match group, List.last group with
    | first :: _, Some last ->
      let header =
        sprintf
          "@@ -%s +%s @@%s"
          (format_range_unified first.i1 last.i2)
          (format_range_unified first.j1 last.j2)
          lineterm
      in
      header
      :: List.concat_map group ~f:(fun { tag; i1; i2; j1; j2 } ->
        match tag with
        | Equal -> prefixed " " a ~lo:i1 ~hi:i2
        | Delete -> prefixed "-" a ~lo:i1 ~hi:i2
        | Insert -> prefixed "+" b ~lo:j1 ~hi:j2
        | Replace -> prefixed "-" a ~lo:i1 ~hi:i2 @ prefixed "+" b ~lo:j1 ~hi:j2)
    | _ -> []
  in
  match groups with
  | [] -> []
  | groups ->
    ("--- " ^ fromfile ^ lineterm)
    :: ("+++ " ^ tofile ^ lineterm)
    :: List.concat_map groups ~f:hunk
;;
