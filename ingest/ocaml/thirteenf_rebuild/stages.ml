exception Refused of string

let refuse fmt = Printf.ksprintf (fun m -> raise (Refused m)) fmt
let format = "13f-stages/2"
let hidden = "-"

type column =
  | Text of string
  | Ratio of string

type owner =
  | Manager of int
  | Cusip of int
  | Nobody

type stage =
  { file : string
  ; key : string list
  ; values : column list
  ; owner : owner
  }

let stage file key values owner = { file; key; values; owner }

let stages =
  [ stage
      "1-managers"
      [ "cik" ]
      [ Text "status"
      ; Text "current_accession"
      ; Text "current_filed"
      ; Text "prior_accession"
      ; Text "prior_filed"
      ; Text "current_rows"
      ; Text "prior_rows"
      ]
      (Manager 0)
  ; stage "2-holdings" [ "cik"; "side"; "cusip" ] [ Text "shares" ] (Manager 0)
  ; stage
      "3-positions"
      [ "cik" ]
      [ Text "continuing"; Text "entries"; Text "exits" ]
      (Manager 0)
  ; stage "4-medians" [ "cik" ] [ Ratio "median" ] (Manager 0)
  ; stage
      "5-votes"
      [ "cusip"; "date"; "cik" ]
      [ Text "kind"; Text "adjusted"; Text "raw" ]
      (Manager 2)
  ; stage "6-breadth" [ "cusip"; "date" ] [ Text "adjusted"; Text "raw" ] (Cusip 0)
  ; stage
      "7-crossings"
      [ "cusip" ]
      [ Text "date"; Text "day"; Text "adjusted"; Text "raw" ]
      (Cusip 0)
  ; stage
      "8-outcomes"
      [ "cusip" ]
      [ Text "imbalance"; Text "adjusted_right"; Text "raw_right"; Text "raw_tie" ]
      (Cusip 0)
  ; stage "9-totals" [ "name" ] [ Text "count" ] Nobody
  ]
;;

let column_name = function
  | Text n | Ratio n -> n
;;

let header s = s.key @ List.map column_name s.values
let path dir s = Filename.concat dir (s.file ^ ".tsv")

(* --- Writing ------------------------------------------------------------------------------------------- *)

let sha256_file p =
  In_channel.with_open_bin p (fun ic ->
    let buf = Bytes.create 65536 in
    let rec go ctx =
      match In_channel.input ic buf 0 65536 with
      | 0 -> Digestif.SHA256.(to_hex (get ctx))
      | n -> go (Digestif.SHA256.feed_bytes ctx ~len:n buf)
    in
    go Digestif.SHA256.empty)
;;

let inputs_hash data =
  let h f = sha256_file (Filename.concat data f) in
  Digestif.SHA256.(to_hex (digest_string (h "submissions.tsv" ^ h "holdings.tsv")))
;;

let totals_rows (r : Core.result) =
  let t = Core.totals r in
  let managers =
    List.map
      (fun (s, name) ->
         ( "managers." ^ name
         , List.length
             (List.filter
                (fun (m : Core.manager) -> m.status = s)
                r.prepared.Core.managers) ))
      Core.statuses
  in
  let tied_events =
    List.length (List.filter (fun (e : Core.event) -> e.at.raw = 0) r.events)
  in
  List.sort
    compare
    ([ "events", t.events
     ; "decided", t.decided
     ; "undecided", t.events - t.decided
     ; "adjusted_correct", t.adjusted_correct
     ; "raw_correct", t.raw_correct
     ; "raw_ties", t.raw_ties
     ; "raw_ties_all_events", tied_events
     ; "votes", Array.length r.votes
     ]
     @ managers
     @ r.prepared.exclusions)
;;

let kind_name = function
  | Core.Continuing -> "continuing"
  | Entry -> "entry"
  | Exit -> "exit"
;;

(* Every stage's rows, in ascending key order, handed one at a time to [emit]. *)
let rows (r : Core.result) name emit =
  let p = r.prepared in
  let cusip = Core.cusip_name p in
  let int = string_of_int in
  let by_name name_of l =
    List.stable_sort
      (fun (a, _) (b, _) -> String.compare a b)
      (List.map (fun x -> name_of x, x) l)
  in
  let managers f = List.iter f p.managers in
  match name with
  | "1-managers" ->
    managers (fun m ->
      let accession, filed =
        match m.before with
        | Some b -> b.accession, Day.to_string b.filed
        | None -> "none", "none"
      in
      emit
        [ m.cik
        ; Core.status_name m.status
        ; m.current.accession
        ; Day.to_string m.current.filed
        ; accession
        ; filed
        ; int m.current_rows
        ; int m.prior_rows
        ])
  | "2-holdings" ->
    managers (fun m ->
      List.iter
        (fun (side, a) ->
           List.iter
             (fun (c, (x : Core.position)) ->
                emit [ m.cik; side; c; Exact.quantity_to_string x.shares ])
             (by_name (fun (x : Core.position) -> cusip x.cusip) (Array.to_list a)))
        [ "current", m.now; "prior", m.earlier ])
  | "3-positions" ->
    managers (fun m ->
      match m.status with
      | Eligible | Few_continuing ->
        emit [ m.cik; int m.continuing; int m.entries; int m.exits ]
      | _ -> ())
  | "4-medians" ->
    managers (fun m ->
      Option.iter (fun x -> emit [ m.cik; Exact.ratio_to_string x.Core.value ]) m.median)
  | "5-votes" ->
    let a =
      Array.map
        (fun (v : Core.vote) ->
           ( (cusip v.cusip, Day.to_string v.date, v.cik)
           , (kind_name v.kind, v.adjusted, v.raw) ))
        r.votes
    in
    Array.sort (fun (a, _) (b, _) -> compare a b) a;
    Array.iter
      (fun ((c, d, cik), (kind, adjusted, raw)) ->
         emit [ c; d; cik; kind; int adjusted; int raw ])
      a
  | "6-breadth" ->
    (* stable, so each CUSIP keeps its dates in order *)
    List.iter
      (fun (c, (s : Core.step)) ->
         emit [ c; Day.to_string s.date; int s.adjusted; int s.raw ])
      (by_name (fun (s : Core.step) -> cusip s.cusip) r.breadth)
  | "7-crossings" ->
    List.iter
      (fun (c, (e : Core.event)) ->
         emit [ c; Day.to_string e.at.date; int e.day; int e.at.adjusted; int e.at.raw ])
      (by_name (fun (e : Core.event) -> cusip e.at.cusip) r.events)
  | "8-outcomes" ->
    let yes b = if b then "yes" else "no" in
    List.iter
      (fun (c, (e : Core.event)) ->
         let adjusted, raw =
           match Core.score e with
           | `Undecided -> "undecided", "undecided"
           | `Decided (a, r, _) -> yes a, yes r
         in
         emit [ c; int e.imbalance; adjusted; raw; yes (e.at.raw = 0) ])
      (by_name (fun (e : Core.event) -> cusip e.at.cusip) r.events)
  | "9-totals" -> List.iter (fun (n, c) -> emit [ n; int c ]) (totals_rows r)
  | other -> invalid_arg other
;;

type about =
  { producer : string
  ; period : string
  ; convention : string
  ; options : string
  ; inputs : string
  }

let about_file dir = Filename.concat dir "0-about.tsv"

let write_about dir a =
  Out_channel.with_open_gen
    [ Open_wronly; Open_creat; Open_excl; Open_binary ]
    0o644
    (about_file dir)
    (fun oc ->
       List.iter
         (fun (k, v) -> Printf.fprintf oc "%s\t%s\n" k v)
         [ "format", format
         ; "producer", a.producer
         ; "period", a.period
         ; "convention", a.convention
         ; "options", a.options
         ; "inputs", a.inputs
         ])
;;

let write_stage dir s fill =
  Out_channel.with_open_gen
    [ Open_wronly; Open_creat; Open_excl; Open_binary ]
    0o644
    (path dir s)
    (fun oc ->
       let line l =
         output_string oc (String.concat "\t" l);
         output_char oc '\n'
       in
       line (header s);
       fill line)
;;

let write ~dir ~inputs (r : Core.result) =
  (try Sys.mkdir dir 0o755 with
   | Sys_error m -> refuse "%s: the output directory must not exist yet" m);
  let files =
    List.map
      (fun s ->
         let n = ref 0 in
         write_stage dir s (fun line ->
           rows r s.file (fun l ->
             incr n;
             line l));
         s.file, !n, sha256_file (path dir s))
      stages
  in
  (* last: its presence says the directory is complete *)
  write_about
    dir
    { producer = "mm13frebuild"
    ; period = Day.to_string r.prepared.input.period
    ; convention = r.convention.name
    ; options = Recipe.to_string r.prepared.options
    ; inputs
    };
  files
;;

(* --- Comparing ----------------------------------------------------------------------------------------- *)

let read_about dir =
  let f = about_file dir in
  if not (Sys.file_exists f) then refuse "%s: no 0-about.tsv" dir;
  let fields =
    List.filter_map
      (fun l ->
         Option.map
           (fun i -> String.sub l 0 i, String.sub l (i + 1) (String.length l - i - 1))
           (String.index_opt l '\t'))
      (In_channel.with_open_bin f In_channel.input_lines)
  in
  let get k =
    match List.assoc_opt k fields with
    | Some v -> v
    | None -> refuse "%s: 0-about.tsv has no %s" dir k
  in
  if get "format" <> format
  then
    refuse
      "%s: format %s, and this program compares %s: write it again"
      dir
      (get "format")
      format;
  { producer = get "producer"
  ; period = get "period"
  ; convention = get "convention"
  ; options = get "options"
  ; inputs = get "inputs"
  }
;;

type stage_report =
  { stage : string
  ; exposed : bool
  ; left_rows : int
  ; right_rows : int
  ; only_left : int
  ; only_right : int
  ; changed : (string * int) list
  ; hidden_values : int
  ; new_here : int
  }

type report =
  { left : about
  ; right : about
  ; compared : stage_report list
  ; first : string option
  ; unseen : string list
  }

(* A reader of (key, values), refusing rows out of order: a merge over them would misreport. *)
let reader dir s ic =
  let width = List.length (header s)
  and keys = List.length s.key in
  let previous = ref []
  and line = ref 1 in
  (match In_channel.input_line ic with
   | Some h when String.split_on_char '\t' h = header s -> ()
   | _ -> refuse "%s: %s has another header" dir s.file);
  fun () ->
    match In_channel.input_line ic with
    | None -> None
    | Some l ->
      incr line;
      let f = String.split_on_char '\t' l in
      if List.length f <> width
      then refuse "%s: %s line %d: %d columns expected" dir s.file !line width;
      let key = List.filteri (fun i _ -> i < keys) f in
      if compare key !previous <= 0
      then refuse "%s: %s line %d: keys must ascend" dir s.file !line;
      previous := key;
      Some (key, List.filteri (fun i _ -> i >= keys) f)
;;

let same_value file column a b =
  match column with
  | Text _ -> a = b
  | Ratio n ->
    let read x =
      match Exact.ratio_of_string x with
      | Some r -> r
      | None -> refuse "%s: %s %S is not a fraction n/d" file n x
    in
    Exact.equal_ratio (read a) (read b)
;;

let compare_dirs ?detail left right =
  let a = read_about left
  and b = read_about right in
  if a.period <> b.period then refuse "the two sides are for different periods";
  if a.convention <> b.convention
  then refuse "the two sides are for different conventions";
  if a.inputs <> b.inputs then refuse "the two sides read different inputs";
  let managers = Hashtbl.create 1024
  and cusips = Hashtbl.create 1024 in
  let note l =
    Option.iter (fun oc -> output_string oc (String.concat "\t" l ^ "\n")) detail
  in
  note [ "stage"; "key"; "column"; "left"; "right" ];
  let one s =
    if not (Sys.file_exists (path left s) && Sys.file_exists (path right s))
    then
      { stage = s.file
      ; exposed = false
      ; left_rows = 0
      ; right_rows = 0
      ; only_left = 0
      ; only_right = 0
      ; changed = []
      ; hidden_values = 0
      ; new_here = 0
      }
    else
      In_channel.with_open_bin (path left s) (fun li ->
        In_channel.with_open_bin (path right s) (fun ri ->
          let next_left = reader left s li
          and next_right = reader right s ri in
          let left_rows = ref 0
          and right_rows = ref 0
          and only_left = ref 0
          and only_right = ref 0
          and hidden_values = ref 0
          and new_here = ref 0 in
          let changed = Array.make (List.length s.values) 0 in
          let touched = ref [] in
          let differs key =
            touched := key :: !touched;
            let known =
              match s.owner with
              | Manager i -> Hashtbl.mem managers (List.nth key i)
              | Cusip i -> Hashtbl.mem cusips (List.nth key i)
              | Nobody -> true
            in
            if not known then incr new_here
          in
          let alone side count key values =
            (* a name only one program counts is something the other does not expose *)
            if s.owner = Nobody
            then incr hidden_values
            else (
              incr count;
              differs key;
              let v = String.concat " " values in
              note
                ([ s.file; String.concat " " key; "row" ]
                 @ if side = `Left then [ v; "" ] else [ ""; v ]))
          in
          let both key l r =
            let any = ref false in
            List.iteri
              (fun i column ->
                 let x = List.nth l i
                 and y = List.nth r i in
                 if x = hidden || y = hidden
                 then incr hidden_values
                 else if not (same_value s.file column x y)
                 then (
                   any := true;
                   changed.(i) <- changed.(i) + 1;
                   note [ s.file; String.concat " " key; column_name column; x; y ]))
              s.values;
            if !any then differs key
          in
          let pull next count =
            let r = next () in
            if r <> None then incr count;
            r
          in
          let rec merge l r =
            match l, r with
            | None, None -> ()
            | Some (k, v), None ->
              alone `Left only_left k v;
              merge (pull next_left left_rows) None
            | None, Some (k, v) ->
              alone `Right only_right k v;
              merge None (pull next_right right_rows)
            | Some (k, v), Some (k', v') ->
              (match compare k k' with
               | 0 ->
                 both k v v';
                 merge (pull next_left left_rows) (pull next_right right_rows)
               | c when c < 0 ->
                 alone `Left only_left k v;
                 merge (pull next_left left_rows) r
               | _ ->
                 alone `Right only_right k' v';
                 merge l (pull next_right right_rows))
          in
          merge (pull next_left left_rows) (pull next_right right_rows);
          List.iter
            (fun key ->
               (match s.owner with
                | Manager i -> Hashtbl.replace managers (List.nth key i) ()
                | Cusip i -> Hashtbl.replace cusips (List.nth key i) ()
                | Nobody -> ());
               if s.file = "5-votes" then Hashtbl.replace cusips (List.hd key) ())
            !touched;
          { stage = s.file
          ; exposed = true
          ; left_rows = !left_rows
          ; right_rows = !right_rows
          ; only_left = !only_left
          ; only_right = !only_right
          ; changed = List.mapi (fun i c -> column_name c, changed.(i)) s.values
          ; hidden_values = !hidden_values
          ; new_here = !new_here
          }))
  in
  let compared = List.map one stages in
  Option.iter (fun oc -> output_string oc "# complete\n") detail;
  let differs r =
    r.only_left + r.only_right > 0 || List.exists (fun (_, n) -> n > 0) r.changed
  in
  let rec before acc = function
    | [] -> None, []
    | r :: _ when differs r -> Some r.stage, List.rev acc
    | r :: rest ->
      before (if r.exposed && r.hidden_values = 0 then acc else r.stage :: acc) rest
  in
  let first, unseen = before [] compared in
  { left = a; right = b; compared; first; unseen }
;;

let report_to_json r =
  let about a : Yojson.Safe.t =
    `Assoc [ "producer", `String a.producer; "options", `String a.options ]
  in
  `Assoc
    [ "format", `String "13f-stage-comparison/2"
    ; "period", `String r.left.period
    ; "convention", `String r.left.convention
    ; "inputs", `String r.left.inputs
    ; "left", about r.left
    ; "right", about r.right
    ; ( "first_disagreement"
      , match r.first with
        | Some s -> `String s
        | None -> `Null )
    ; "earlier_stages_not_fully_exposed", `List (List.map (fun s -> `String s) r.unseen)
    ; ( "stages"
      , `List
          (List.map
             (fun s : Yojson.Safe.t ->
                if not s.exposed
                then `Assoc [ "stage", `String s.stage; "exposed", `Bool false ]
                else
                  `Assoc
                    [ "stage", `String s.stage
                    ; "exposed", `Bool true
                    ; "left_rows", `Int s.left_rows
                    ; "right_rows", `Int s.right_rows
                    ; "only_left", `Int s.only_left
                    ; "only_right", `Int s.only_right
                    ; "changed", `Assoc (List.map (fun (c, n) -> c, `Int n) s.changed)
                    ; "values_not_exposed", `Int s.hidden_values
                    ; "rows_not_traced_to_an_earlier_stage", `Int s.new_here
                    ])
             r.compared) )
    ]
;;
