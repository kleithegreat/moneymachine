(* See thirteenf_relations.mli. *)

module T = Thirteenf
module F = Thirteenf_family
module SM = Map.Make (String)
module SS = Set.Make (String)

type table =
  | Reports_for_filer
  | Included_in_report

type row =
  { line : int
  ; table : table
  ; accession : string
  ; seq : int option
  ; cik : string option
  ; file_number : string option
  ; crd : string option
  ; name : string
  }

exception Invalid_row of string

let digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s

let strip_zeros s =
  let n = String.length s in
  let rec first i = if i < n && s.[i] = '0' then first (i + 1) else i in
  let i = first 0 in
  String.sub s i (n - i)
;;

(* Identifiers as compared. Zero or blank is none: filers write "0" and "N/A" where they have no number. *)
let norm_cik s =
  if digits s && String.length s <= 10 && strip_zeros s <> ""
  then Some (Printf.sprintf "%010d" (int_of_string s))
  else None
;;

let norm_crd s = if digits s && strip_zeros s <> "" then Some (strip_zeros s) else None

let norm_file_number s =
  match String.split_on_char '-' (String.trim s) with
  | [ a; b ] when digits a && digits b && strip_zeros a <> "" && strip_zeros b <> "" ->
    Some (strip_zeros a ^ "-" ^ strip_zeros b)
  | _ -> None
;;

let columns =
  [ "SOURCE_TABLE"
  ; "ACCESSION_NUMBER"
  ; "SEQUENCENUMBER"
  ; "CIK"
  ; "FORM13FFILENUMBER"
  ; "CRDNUMBER"
  ; "NAME"
  ]
;;

let load_rows (next : T.source) =
  let bad line fmt =
    Printf.ksprintf
      (fun m -> raise (Invalid_row (Printf.sprintf "other managers line %d: %s" line m)))
      fmt
  in
  (match next () with
   | Some h when String.split_on_char '\t' h = columns -> ()
   | _ -> bad 1 "header must be %s" (String.concat ", " columns));
  let rec go line acc =
    match next () with
    | None -> List.rev acc
    | Some "" -> go (line + 1) acc
    | Some l ->
      (match List.map String.trim (String.split_on_char '\t' l) with
       | [ table; accession; seq; cik; file_no; crd; name ] ->
         let table, seq =
           match table, seq with
           | "OTHERMANAGER", "" -> Reports_for_filer, None
           | "OTHERMANAGER2", s when digits s && String.length s <= 6 ->
             Included_in_report, Some (int_of_string s)
           | _ -> bad line "SOURCE_TABLE %S with SEQUENCENUMBER %S" table seq
         in
         go
           (line + 1)
           ({ line
            ; table
            ; accession
            ; seq
            ; cik = norm_cik cik
            ; file_number = norm_file_number file_no
            ; crd = norm_crd crd
            ; name
            }
            :: acc)
       | f -> bad line "%d fields" (List.length f))
  in
  go 2 []
;;

(* --- Policy -------------------------------------------------------------------------------------------- *)

type rule =
  | No_link
  | Any_listing
  | Mutual_listing

type policy =
  { shared_crd : bool
  ; notice_manager : rule
  ; included_manager : rule
  ; shared_discretion : rule
  }

let rule_code = function
  | No_link -> "no_link"
  | Any_listing -> "any_listing"
  | Mutual_listing -> "mutual_listing"
;;

let policy_codes p =
  [ ("shared_crd", if p.shared_crd then "link" else "no_link")
  ; "notice_manager", rule_code p.notice_manager
  ; "included_manager", rule_code p.included_manager
  ; "shared_discretion", rule_code p.shared_discretion
  ]
;;

let policy_of_codes l =
  let ( let* ) = Result.bind in
  let keys =
    [ "shared_crd"; "notice_manager"; "included_manager"; "shared_discretion" ]
  in
  let get k =
    match List.filter (fun (k', _) -> k' = k) l with
    | [ (_, v) ] -> Ok v
    | [] -> Error ("no value for " ^ k)
    | _ -> Error (k ^ " is given twice")
  in
  let rule k =
    let* v = get k in
    match v with
    | "no_link" -> Ok No_link
    | "any_listing" -> Ok Any_listing
    | "mutual_listing" -> Ok Mutual_listing
    | v -> Error (Printf.sprintf "%s: unknown rule %s" k v)
  in
  let* () =
    match List.find_opt (fun (k, _) -> not (List.mem k keys)) l with
    | Some (k, _) -> Error ("unknown policy field " ^ k)
    | None -> Ok ()
  in
  let* shared_crd =
    let* v = get "shared_crd" in
    match v with
    | "link" -> Ok true
    | "no_link" -> Ok false
    | v -> Error ("shared_crd: unknown rule " ^ v)
  in
  let* notice_manager = rule "notice_manager" in
  let* included_manager = rule "included_manager" in
  let* shared_discretion = rule "shared_discretion" in
  Ok { shared_crd; notice_manager; included_manager; shared_discretion }
;;

type report =
  { facts : int
  ; crd_facts : int
  ; file_number_facts : int
  ; listings : (string * int) list
  ; links : (string * int) list
  ; ended : int
  ; unnamed_rows : int
  ; self_rows : int
  ; unmatched_accessions : int
  ; mutual_unresolved : int
  }

type kind =
  | Notice_manager
  | Included_manager
  | Shared

let kinds = [ Notice_manager; Included_manager; Shared ]

let kind_code = function
  | Notice_manager -> "notice"
  | Included_manager -> "included"
  | Shared -> "shared_discretion"
;;

let rule_of p = function
  | Notice_manager -> p.notice_manager
  | Included_manager -> p.included_manager
  | Shared -> p.shared_discretion
;;

(* --- Intervals ----------------------------------------------------------------------------------------- *)

let period_utc p =
  match F.parse_utc (p ^ "T00:00:00Z") with
  | Some t -> t
  | None -> invalid_arg ("Thirteenf_relations: period " ^ p)
;;

(* A statement that held from one filing on, until a later period's report stopped making it. *)
type spell =
  { from_ : int
  ; first : T.submission (* the filing that states it *)
  ; stop : (int * T.submission) option
  }

let by_known (a : T.submission) (b : T.submission) =
  compare
    (a.availability.hi, a.availability.lo, a.accession)
    (b.availability.hi, b.availability.lo, b.accession)
;;

(* [spells filings says]: [filings] is one filer's submissions; [says s] the statements (keys) in [s], or [None]
   when [s] is silent (it neither makes nor ends any).

   Nothing known later may change what was known earlier, so late filings only ever add. A statement is dropped as
   a repeat only of one known no later than it. A period is a silence about a key when its first original, by known
   time, lacks the key and nothing of that period known by then had it: a later amendment that adds the key starts
   a new spell and leaves the silence. Of the silences after a statement, the one known first ends it, even when a
   period in between turns out, later, to have been silent too. *)
let spells (filings : T.submission list) says =
  let by_period =
    List.fold_left
      (fun m (s : T.submission) ->
         SM.update s.period (fun l -> Some (s :: Option.value l ~default:[])) m)
      SM.empty
      filings
    |> SM.map (List.sort by_known)
  in
  let statements = ref SM.empty in
  (* key -> (period, filing) list, latest first *)
  let originals = ref [] in
  (* period, its first original, the keys stated in the period by then *)
  SM.iter
    (fun period filings ->
       let so_far = ref SS.empty in
       let ended = ref false in
       List.iter
         (fun (s : T.submission) ->
            match says s with
            | None -> ()
            | Some keys ->
              List.iter
                (fun k ->
                   so_far := SS.add k !so_far;
                   statements
                   := SM.update
                        k
                        (fun l -> Some ((period, s) :: Option.value l ~default:[]))
                        !statements)
                keys;
              if s.amendment = T.Original && not !ended
              then (
                ended := true;
                originals := (period, s, !so_far) :: !originals))
         filings)
    by_period;
  let originals = List.rev !originals in
  SM.fold
    (fun k stated acc ->
       let silences =
         List.filter_map
           (fun (p, s, keys) -> if SS.mem k keys then None else Some (p, s))
           originals
       in
       let kept =
         List.fold_left
           (fun kept (p, (s : T.submission)) ->
              let repeats (p1, (s1 : T.submission)) =
                s1.availability.hi <= s.availability.hi
                && not (List.exists (fun (q, _) -> p1 < q && q <= p) silences)
              in
              if List.exists repeats kept then kept else (p, s) :: kept)
           []
           (List.rev stated)
       in
       List.fold_left
         (fun acc (p, s) ->
            let stop =
              List.filter (fun (q, _) -> q > p) silences
              |> List.sort (fun (_, a) (_, b) -> by_known a b)
              |> function
              | [] -> None
              | (q, e) :: _ -> Some (period_utc q, e)
            in
            (k, { from_ = period_utc p; first = s; stop }) :: acc)
         acc
         kept)
    !statements
    []
  |> List.sort (fun (a, x) (b, y) ->
    compare (a, x.from_, x.first.T.accession) (b, y.from_, y.first.T.accession))
;;

(* --- Facts --------------------------------------------------------------------------------------------- *)

let later (a : T.availability) (b : T.availability) : T.availability =
  { basis = (if (a.hi, a.lo) >= (b.hi, b.lo) then a.basis else b.basis)
  ; lo = max a.lo b.lo
  ; hi = max a.hi b.hi
  }
;;

(* A reference as one key: the CIK when given, else the file number, else the CRD. *)
let reference_key r =
  match r.cik, r.file_number, r.crd with
  | Some c, _, _ -> Some ("cik:" ^ c)
  | None, Some f, _ -> Some ("file:" ^ f)
  | None, None, Some c -> Some ("crd:" ^ c)
  | None, None, None -> None
;;

let split_key k =
  let i = String.index k ':' in
  String.sub k 0 i, String.sub k (i + 1) (String.length k - i - 1)
;;

let facts policy submissions rows ~shared =
  let by_cik =
    List.fold_left
      (fun m (s : T.submission) ->
         SM.update s.cik (fun l -> Some (s :: Option.value l ~default:[])) m)
      SM.empty
      submissions
  in
  let known_accessions =
    List.fold_left
      (fun m (s : T.submission) -> SM.add s.accession s m)
      SM.empty
      submissions
  in
  let out = ref [] in
  let ended = ref 0 in
  let emit id relation (sp : spell) known source =
    out
    := { F.id; relation; valid_from = sp.from_; valid_until = None; known; source }
       :: !out;
    match sp.stop with
    | None -> ()
    | Some (at, (s : T.submission)) ->
      incr ended;
      out
      := { F.id = id ^ "/end"
         ; relation = F.End { target = id; at }
         ; valid_from = at
         ; valid_until = None
         ; known = s.availability
         ; source = "not repeated in " ^ s.accession
         }
         :: !out
  in
  (* Identifiers. A filing without one says nothing about it. *)
  let identifiers scheme tag norm get =
    let n = ref 0 in
    SM.iter
      (fun cik filings ->
         let says s = Option.map (fun v -> [ v ]) (norm (get s)) in
         List.iter
           (fun (value, sp) ->
              incr n;
              emit
                (Printf.sprintf "%s:%s:%s" tag cik sp.first.T.accession)
                (F.Identifier { cik; scheme; value })
                sp
                sp.first.T.availability
                ("reported by " ^ sp.first.T.accession))
           (spells filings says))
      by_cik;
    !n
  in
  let file_number_facts =
    identifiers F.File_number "file" norm_file_number (fun (s : T.submission) ->
      s.file_number)
  in
  let crd_facts =
    if policy.shared_crd
    then identifiers F.Crd "crd" norm_crd (fun (s : T.submission) -> s.crd)
    else 0
  in
  (* Listings, by filing. *)
  let unnamed = ref 0
  and self = ref 0
  and unmatched = ref 0 in
  let counts = Hashtbl.create 3 in
  let bump t k =
    Hashtbl.replace t k (1 + Option.value (Hashtbl.find_opt t k) ~default:0)
  in
  let listed = Hashtbl.create 256 in
  (* accession -> (kind, key) list *)
  let shared_cache = Hashtbl.create 64 in
  let shared_of acc =
    match Hashtbl.find_opt shared_cache acc with
    | Some l -> l
    | None ->
      let l = shared acc in
      Hashtbl.replace shared_cache acc l;
      l
  in
  List.iter
    (fun r ->
       match SM.find_opt r.accession known_accessions with
       | None -> incr unmatched
       | Some s ->
         let kind =
           match r.table, r.seq with
           | Reports_for_filer, _ -> Notice_manager
           | Included_in_report, Some n when List.mem n (shared_of r.accession) -> Shared
           | Included_in_report, _ -> Included_manager
         in
         bump counts kind;
         (match reference_key r with
          | None -> incr unnamed
          | Some key ->
            let is_self =
              match split_key key with
              | "cik", c -> c = s.cik
              | "file", f -> norm_file_number s.file_number = Some f
              | _, c -> norm_crd s.crd = Some c
            in
            if is_self
            then incr self
            else
              Hashtbl.replace
                listed
                r.accession
                ((kind, key)
                 :: Option.value (Hashtbl.find_opt listed r.accession) ~default:[])))
    rows;
  let kind_index k =
    match k with
    | Notice_manager -> "n"
    | Included_manager -> "i"
    | Shared -> "s"
  in
  let listing_spells cik kind =
    spells (SM.find cik by_cik) (fun (s : T.submission) ->
      Some
        (List.filter_map
           (fun (k, key) -> if k = kind then Some key else None)
           (Option.value (Hashtbl.find_opt listed s.accession) ~default:[])
         |> List.sort_uniq compare))
  in
  let filers = List.map fst (SM.bindings by_cik) in
  let links = Hashtbl.create 3 in
  let relation filer key =
    match split_key key with
    | "cik", c -> F.Other_manager { filer; other = F.Ref_cik c }
    | "file", f -> F.Other_manager { filer; other = F.Ref_id (F.File_number, f) }
    | _, c -> F.Other_manager { filer; other = F.Ref_id (F.Crd, c) }
  in
  let has_listing =
    let s = Hashtbl.create 64 in
    Hashtbl.iter
      (fun acc _ -> Hashtbl.replace s (SM.find acc known_accessions).T.cik ())
      listed;
    fun cik -> Hashtbl.mem s cik
  in
  let filers = List.filter has_listing filers in
  List.iter
    (fun kind ->
       if rule_of policy kind = Any_listing
       then
         List.iter
           (fun cik ->
              List.iter
                (fun (key, sp) ->
                   bump links kind;
                   emit
                     (Printf.sprintf
                        "list:%s:%s:%s:%s"
                        (kind_index kind)
                        cik
                        sp.first.T.accession
                        key)
                     (relation cik key)
                     sp
                     sp.first.T.availability
                     (kind_code kind ^ " listing in " ^ sp.first.T.accession))
                (listing_spells cik kind))
           filers)
    kinds;
  (* Mutual listings: resolve every reference to a CIK first. File numbers and CRDs resolve through what filers
     report of themselves anywhere in the input, and the link is known no earlier than that report. *)
  let mutual_unresolved = ref 0 in
  if List.exists (fun k -> rule_of policy k = Mutual_listing) kinds
  then (
    (* A number resolves to whoever was first known to hold it. A later second holder is ignored here: letting it
       undo the link would change what an earlier decision saw. *)
    let holders norm get =
      let t = Hashtbl.create 256 in
      List.iter
        (fun (s : T.submission) ->
           match norm (get s) with
           | Some v when not (Hashtbl.mem t v) -> Hashtbl.replace t v s
           | _ -> ())
        (List.sort by_known submissions);
      t
    in
    let files = holders norm_file_number (fun (s : T.submission) -> s.file_number) in
    let crds = holders norm_crd (fun (s : T.submission) -> s.crd) in
    let resolve key =
      let holder t v =
        Option.map
          (fun (s : T.submission) -> s.cik, Some s.availability)
          (Hashtbl.find_opt t v)
      in
      match split_key key with
      | "cik", c -> Some (c, None)
      | "file", f -> holder files f
      | _, c -> holder crds c
    in
    (* The other side's entry counts whatever its kind, so keep every kind's spells. *)
    let resolved = Hashtbl.create 256 in
    List.iter
      (fun cik ->
         List.iter
           (fun kind ->
              List.iter
                (fun (key, sp) ->
                   match resolve key with
                   | Some (other, a) when other <> cik ->
                     let known =
                       match a with
                       | None -> sp.first.T.availability
                       | Some a -> later sp.first.T.availability a
                     in
                     Hashtbl.replace
                       resolved
                       (cik, other)
                       ((kind, sp, known)
                        :: Option.value
                             (Hashtbl.find_opt resolved (cik, other))
                             ~default:[])
                   | Some _ -> ()
                   | None ->
                     if rule_of policy kind = Mutual_listing then incr mutual_unresolved)
                (listing_spells cik kind))
           kinds)
      filers;
    let seen = Hashtbl.create 64 in
    let pairs = List.sort compare (Hashtbl.fold (fun p _ l -> p :: l) resolved []) in
    List.iter
      (fun (a, b) ->
         List.iter
           (fun (kind, sa, ka) ->
              if rule_of policy kind = Mutual_listing
              then
                List.iter
                  (fun (_, sb, kb) ->
                     let from_ = max sa.from_ sb.from_ in
                     (* the end known first; one that precedes the start still ends the link once known *)
                     let stop =
                       (match sa.stop, sb.stop with
                        | None, s | s, None -> s
                        | Some (_, x), Some (_, y) ->
                          if by_known x y <= 0 then sa.stop else sb.stop)
                       |> Option.map (fun (at, s) -> max at (from_ + 1), s)
                     in
                     let x = min sa.first.T.accession sb.first.T.accession
                     and y = max sa.first.T.accession sb.first.T.accession in
                     let id =
                       Printf.sprintf "mutual:%s:%s:%s:%s" (min a b) (max a b) x y
                     in
                     if not (Hashtbl.mem seen id)
                     then (
                       Hashtbl.replace seen id ();
                       bump links kind;
                       emit
                         id
                         (F.Shared_discretion { a = min a b; b = max a b })
                         { from_; first = sa.first; stop }
                         (later ka kb)
                         (Printf.sprintf "mutual listing, %s and %s" x y)))
                  (Option.value (Hashtbl.find_opt resolved (b, a)) ~default:[]))
           (Hashtbl.find resolved (a, b)))
      pairs);
  let tally t =
    List.map (fun k -> kind_code k, Option.value (Hashtbl.find_opt t k) ~default:0) kinds
  in
  let facts = List.sort (fun (a : F.fact) b -> compare a.id b.id) !out in
  ( facts
  , { facts = List.length facts
    ; crd_facts
    ; file_number_facts
    ; listings = tally counts
    ; links = tally links
    ; ended = !ended
    ; unnamed_rows = !unnamed
    ; self_rows = !self
    ; unmatched_accessions = !unmatched
    ; mutual_unresolved = !mutual_unresolved
    } )
;;

(* --- Near-identical portfolios ------------------------------------------------------------------------- *)

type measure =
  | Same_cusips
  | Same_cusips_and_shares

type near_identical =
  { measure : measure
  ; num : int
  ; den : int
  ; min_positions : int
  }

type portfolio =
  { p_sub : T.submission
  ; holdings : (string * string) list
  }

(* "1000", "1000.0" and "01000" are one count. *)
let norm_shares s =
  let whole, frac =
    match String.index_opt s '.' with
    | None -> s, ""
    | Some i -> String.sub s 0 i, String.sub s (i + 1) (String.length s - i - 1)
  in
  let rec trim f =
    if String.ends_with ~suffix:"0" f
    then trim (String.sub f 0 (String.length f - 1))
    else f
  in
  strip_zeros whole ^ "." ^ trim frac
;;

(* |a & b| for sorted int arrays. *)
let common a b =
  let na = Array.length a
  and nb = Array.length b in
  let rec go i j n =
    if i >= na || j >= nb
    then n
    else if a.(i) = b.(j)
    then go (i + 1) (j + 1) (n + 1)
    else if a.(i) < b.(j)
    then go (i + 1) j n
    else go i (j + 1) n
  in
  go 0 0 0
;;

let near_identical_facts r portfolios =
  if r.den <= 0 || r.num <= 0 || r.num > r.den || r.den > 1_000_000 || r.min_positions < 1
  then invalid_arg "Thirteenf_relations.near_identical_facts: threshold";
  let by_period =
    List.fold_left
      (fun m p ->
         SM.update p.p_sub.T.period (fun l -> Some (p :: Option.value l ~default:[])) m)
      SM.empty
      portfolios
  in
  SM.fold
    (fun period ps acc ->
       let ciks = List.map (fun p -> p.p_sub.T.cik) ps in
       if List.length (List.sort_uniq compare ciks) <> List.length ciks
       then invalid_arg "Thirteenf_relations.near_identical_facts: repeated CIK";
       let token (cusip, shares) =
         match r.measure with
         | Same_cusips -> cusip
         | Same_cusips_and_shares -> cusip ^ "=" ^ norm_shares shares
       in
       let sets =
         List.filter_map
           (fun p ->
              let l = List.sort_uniq compare (List.map token p.holdings) in
              if List.length l >= r.min_positions then Some (p, l) else None)
           ps
         |> List.sort (fun (a, _) (b, _) -> compare a.p_sub.T.cik b.p_sub.T.cik)
         |> Array.of_list
       in
       (* Rare tokens first: two sets within the threshold share one of each other's first few tokens. *)
       let freq = Hashtbl.create 4096 in
       Array.iter
         (fun (_, l) ->
            List.iter
              (fun t ->
                 Hashtbl.replace
                   freq
                   t
                   (1 + Option.value (Hashtbl.find_opt freq t) ~default:0))
              l)
         sets;
       let order = Hashtbl.fold (fun t n l -> (n, t) :: l) freq [] |> List.sort compare in
       let rank = Hashtbl.create (List.length order) in
       List.iteri (fun i (_, t) -> Hashtbl.replace rank t i) order;
       let arrays =
         Array.map
           (fun (_, l) ->
              let a = Array.of_list (List.map (Hashtbl.find rank) l) in
              Array.sort compare a;
              a)
           sets
       in
       let index = Hashtbl.create 4096 in
       let pairs = ref [] in
       Array.iteri
         (fun i a ->
            let n = Array.length a in
            (* a partner shares at least ceil(num/den * n) of these n *)
            let need = ((r.num * n) + r.den - 1) / r.den in
            let prefix = n - need + 1 in
            let candidates = Hashtbl.create 8 in
            for k = 0 to prefix - 1 do
              let l = Option.value (Hashtbl.find_opt index a.(k)) ~default:[] in
              List.iter (fun j -> Hashtbl.replace candidates j ()) l;
              Hashtbl.replace index a.(k) (i :: l)
            done;
            Hashtbl.iter
              (fun j () ->
                 let b = arrays.(j) in
                 let inter = common a b in
                 let union = n + Array.length b - inter in
                 if inter * r.den >= r.num * union then pairs := (j, i) :: !pairs)
              candidates)
         arrays;
       (* A spanning forest in the order links become known keeps, at every instant, the groups all pairs give. *)
       let sub i = (fst sets.(i)).p_sub in
       let known (i, j) = later (sub i).T.availability (sub j).T.availability in
       let parent = Array.init (Array.length sets) Fun.id in
       let rec find i = if parent.(i) = i then i else find parent.(i) in
       let ordered =
         List.sort
           (fun p q ->
              let a = known p
              and b = known q in
              compare (a.T.hi, a.lo, p) (b.T.hi, b.lo, q))
           !pairs
       in
       List.fold_left
         (fun acc (i, j) ->
            let a = find i
            and b = find j in
            if a = b
            then acc
            else (
              parent.(max a b) <- min a b;
              { F.id = Printf.sprintf "same:%s:%s:%s" period (sub i).T.cik (sub j).T.cik
              ; relation = F.Shared_discretion { a = (sub i).T.cik; b = (sub j).T.cik }
              ; valid_from = period_utc period
              ; valid_until = None
              ; known = known (i, j)
              ; source =
                  Printf.sprintf
                    "near-identical portfolios in %s and %s"
                    (sub i).T.accession
                    (sub j).T.accession
              }
              :: acc))
         acc
         ordered)
    by_period
    []
  |> List.sort (fun (a : F.fact) b -> compare a.id b.id)
;;

(* --- Output -------------------------------------------------------------------------------------------- *)

let report_to_json r =
  let counts l = `Assoc (List.map (fun (k, n) -> k, `Int n) l) in
  `Assoc
    [ "facts", `Int r.facts
    ; "crd_facts", `Int r.crd_facts
    ; "file_number_facts", `Int r.file_number_facts
    ; "listings", counts r.listings
    ; "links", counts r.links
    ; "ended", `Int r.ended
    ; "unnamed_rows", `Int r.unnamed_rows
    ; "self_rows", `Int r.self_rows
    ; "unmatched_accessions", `Int r.unmatched_accessions
    ; "mutual_unresolved", `Int r.mutual_unresolved
    ]
;;

let basis_code = function
  | T.Local_receipt -> "local_receipt"
  | T.Edgar_acceptance -> "edgar_acceptance"
  | T.Filing_date_proxy -> "filing_date_proxy"
;;

let fact_line (f : F.fact) =
  let id_kind = function
    | F.Crd -> "crd"
    | F.File_number -> "file_number"
  in
  let kind, subject, obj, from_ =
    match f.relation with
    | F.Identifier { cik; scheme; value } ->
      "identifier_" ^ id_kind scheme, cik, value, f.valid_from
    | F.Name { cik; name } -> "name", cik, name, f.valid_from
    | F.Other_manager { filer; other = F.Ref_cik c } ->
      "other_manager_cik", filer, c, f.valid_from
    | F.Other_manager { filer; other = F.Ref_id (s, v) } ->
      "other_manager_" ^ id_kind s, filer, v, f.valid_from
    | F.Shared_discretion { a; b } -> "shared_discretion", a, b, f.valid_from
    | F.Merger { absorbed; successor } -> "merger", absorbed, successor, f.valid_from
    | F.Separate { a; b } -> "separate", a, b, f.valid_from
    | F.Retract { target } -> "retract", "", target, f.valid_from
    | F.End { target; at } -> "end", "", target, at
  in
  String.concat
    "\t"
    [ f.id
    ; kind
    ; subject
    ; obj
    ; T.iso_of_utc from_
    ; (match f.valid_until with
       | Some t -> T.iso_of_utc t
       | None -> "")
    ; basis_code f.known.basis
    ; T.iso_of_utc f.known.lo
    ; T.iso_of_utc f.known.hi
    ; f.source
    ]
;;

let facts_to_tsv facts =
  String.concat "\n" (String.concat "\t" F.fact_columns :: List.map fact_line facts)
  ^ "\n"
;;
