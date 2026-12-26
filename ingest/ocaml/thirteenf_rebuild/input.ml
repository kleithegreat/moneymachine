exception Refused of string

let refuse fmt = Printf.ksprintf (fun m -> raise (Refused m)) fmt

type filing =
  { accession : string
  ; cik : string
  ; filed : Day.t
  ; period : Day.t
  ; form : string
  ; cover_amendment : string
  ; cover_report : string
  }

module Flag = struct
  let readable = 1
  let positive = 2
  let sh = 4
  let sh_fold = 8
  let no_option = 16
  let sole = 32
  let sole_fold = 64
  let no_other = 128
  let zero_other = 256
  let cusip = 512
  let com = 1024
  let com_fold = 2048
  let well_formed = 4096
end

type names =
  { ids : (string, int) Hashtbl.t
  ; mutable by_id : string array
  ; mutable count : int
  }

let names () = { ids = Hashtbl.create 65536; by_id = Array.make 1024 ""; count = 0 }

let intern t s =
  match Hashtbl.find_opt t.ids s with
  | Some i -> i
  | None ->
    let i = t.count in
    if i = Array.length t.by_id
    then t.by_id <- Array.append t.by_id (Array.make (max 1 i) "");
    t.by_id.(i) <- s;
    t.count <- i + 1;
    Hashtbl.replace t.ids s i;
    i
;;

let name t i = t.by_id.(i)

type 'k column = (int, 'k, Bigarray.c_layout) Bigarray.Array1.t

type rows =
  { mutable shares : Bigarray.int_elt column
  ; mutable cusips : Bigarray.int_elt column
  ; mutable titles : Bigarray.int_elt column
  ; mutable flags : Bigarray.int16_unsigned_elt column
  ; mutable used : int
  }

type t =
  { period : Day.t
  ; prior : Day.t
  ; filings : filing list
  ; rows : rows
  ; scale : int
  ; spans : (string, int * int) Hashtbl.t
  ; cusip_names : names
  ; submissions_read : int
  ; submissions_unreadable : int
  ; submissions_conflicting : int
  ; holdings_read : int
  }

let reserved_from = Day.of_ymd 2025 12 31
let protected_from = Day.of_ymd 2026 11 1
let column kind n = Bigarray.Array1.create kind Bigarray.c_layout n

let grow kind old =
  let n = Bigarray.Array1.dim old in
  let fresh = column kind (2 * n) in
  Bigarray.Array1.blit old (Bigarray.Array1.sub fresh 0 n);
  fresh
;;

let new_rows () =
  let n = 1 lsl 16 in
  { shares = column Bigarray.int n
  ; cusips = column Bigarray.int n
  ; titles = column Bigarray.int n
  ; flags = column Bigarray.int16_unsigned n
  ; used = 0
  }
;;

let push r ~shares ~cusip ~title ~flags =
  if r.used = Bigarray.Array1.dim r.shares
  then (
    r.shares <- grow Bigarray.int r.shares;
    r.cusips <- grow Bigarray.int r.cusips;
    r.titles <- grow Bigarray.int r.titles;
    r.flags <- grow Bigarray.int16_unsigned r.flags);
  r.shares.{r.used} <- shares;
  r.cusips.{r.used} <- cusip;
  r.titles.{r.used} <- title;
  r.flags.{r.used} <- flags;
  r.used <- r.used + 1
;;

let contains ~sub s =
  let n = String.length sub in
  let rec at i = i + n <= String.length s && (String.sub s i n = sub || at (i + 1)) in
  at 0
;;

(* Header of a table: the index of each wanted column, the width, and whether [VALUE] is absent. *)
let header what ic wanted =
  match In_channel.input_line ic with
  | None -> refuse "%s: empty" what
  | Some h ->
    let cols = String.split_on_char '\t' h in
    if List.mem "VALUE" cols then refuse "%s: a VALUE column is present" what;
    ( List.map
        (fun c ->
           match List.find_index (( = ) c) cols with
           | Some i -> i
           | None -> refuse "%s: no column %s" what c)
        wanted
    , List.length cols )
;;

let is_original_form f = f = "13F-HR" || f = "13F-HR/A"

let ten_digits cik =
  let n = String.length cik in
  if n > 0 && n < 10 && String.for_all (fun c -> c >= '0' && c <= '9') cik
  then String.make (10 - n) '0' ^ cik
  else cik
;;

let read_submissions path ~period ~prior =
  In_channel.with_open_bin path (fun ic ->
    let what = "submissions.tsv" in
    let ix, width =
      header
        what
        ic
        [ "ACCESSION_NUMBER"
        ; "CIK"
        ; "FILING_DATE"
        ; "PERIODOFREPORT"
        ; "SUBMISSIONTYPE"
        ; "ISAMENDMENT"
        ; "REPORTTYPE"
        ]
    in
    let seen = Hashtbl.create 32768 in
    let unreadable = ref 0
    and conflicting = ref 0 in
    let rec go line kept =
      match In_channel.input_line ic with
      | None -> line - 1, !unreadable, !conflicting, List.rev kept
      | Some l ->
        let line = line + 1 in
        let a = Array.of_list (String.split_on_char '\t' l) in
        let field i = if i < Array.length a then a.(i) else "" in
        (match List.map field ix with
         | [ accession; cik; filed; reported; form; cover_amendment; cover_report ] ->
           let cik = ten_digits cik in
           let filed = Day.of_string filed
           and period' = Day.of_string reported in
           List.iter
             (function
               | Some d when d >= protected_from ->
                 refuse "%s line %d: a date in the protected window" what line
               | _ -> ())
             [ filed; period' ];
           (match filed, period' with
            | Some filed, Some reported when Array.length a = width ->
              let f =
                { accession
                ; cik
                ; filed
                ; period = reported
                ; form
                ; cover_amendment
                ; cover_report
                }
              in
              (match Hashtbl.find_opt seen accession with
               | Some g ->
                 if g <> f then incr conflicting;
                 go line kept
               | None ->
                 Hashtbl.replace seen accession f;
                 go
                   line
                   (if is_original_form form && (reported = period || reported = prior)
                    then f :: kept
                    else kept))
            | _ ->
              incr unreadable;
              go line kept)
         | _ -> assert false)
    in
    go 1 [])
;;

(* Raised at the first count with more decimals than the scale of this read holds. *)
exception More_decimals of int

let rec ten_to k = if k = 0 then 1 else 10 * ten_to (k - 1)

type count =
  | Shares of int
  | Not_a_number
  | Needs of int
  | Too_long

(* [text] is a whole or decimal number of shares, held as an exact count of 1/[scale] shares. *)
let count_of ~scale text =
  let digits s = s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s in
  let whole, decimals =
    match String.index_opt text '.' with
    | None -> text, "0"
    | Some i -> String.sub text 0 i, String.sub text (i + 1) (String.length text - i - 1)
  in
  if not (digits whole && digits decimals)
  then Not_a_number
  else (
    let places = ref (String.length decimals) in
    while !places > 0 && decimals.[!places - 1] = '0' do
      decr places
    done;
    if !places > 18
    then Too_long
    else if ten_to !places > scale
    then Needs !places
    else (
      (* at most eighteen digits, so that no intermediate value can wrap *)
      let next n c =
        match n with
        | Some n when n < ten_to 17 -> Some ((10 * n) + Char.code c - 48)
        | _ -> None
      in
      let n = String.fold_left next (Some 0) (whole ^ String.sub decimals 0 !places) in
      let unit = scale / ten_to !places in
      match n with
      | Some n when n <= max_int / unit -> Shares (n * unit)
      | _ -> Too_long))
;;

let read_holdings path ~scale wanted rows cusip_names spans =
  In_channel.with_open_bin path (fun ic ->
    let what = "holdings.tsv" in
    let ix, width =
      header
        what
        ic
        [ "ACCESSION_NUMBER"
        ; "TITLEOFCLASS"
        ; "CUSIP"
        ; "SSHPRNAMT"
        ; "SSHPRNAMTTYPE"
        ; "PUTCALL"
        ; "INVESTMENTDISCRETION"
        ; "OTHERMANAGER"
        ]
    in
    let i_acc, i_title, i_cusip, i_shares, i_type, i_put, i_disc, i_other =
      match ix with
      | [ a; b; c; d; e; f; g; h ] -> a, b, c, d, e, f, g, h
      | _ -> assert false
    in
    if i_acc <> 0 then refuse "%s: ACCESSION_NUMBER must be the first column" what;
    let titles = names () in
    let title_flags = Hashtbl.create 65536 in
    let current = ref ""
    and start = ref 0
    and keep = ref false in
    let close () = if !keep then Hashtbl.replace spans !current (!start, rows.used) in
    let row line l =
      let a = Array.of_list (String.split_on_char '\t' l) in
      if Array.length a <> width
      then push rows ~shares:0 ~cusip:(intern cusip_names "") ~title:0 ~flags:0
      else (
        let title = intern titles a.(i_title) in
        let title_bits =
          match Hashtbl.find_opt title_flags title with
          | Some b -> b
          | None ->
            let t = a.(i_title) in
            let b =
              (if contains ~sub:"COM" t then Flag.com else 0)
              lor
              if contains ~sub:"COM" (String.uppercase_ascii t) then Flag.com_fold else 0
            in
            Hashtbl.replace title_flags title b;
            b
        in
        let shares =
          match count_of ~scale a.(i_shares) with
          | Shares n -> Some n
          | Not_a_number -> None
          | Needs places -> raise (More_decimals places)
          | Too_long ->
            refuse
              "%s line %d: a share count with too many digits to hold exactly beside the \
               others"
              what
              line
        in
        let bit b v = if b then v else 0 in
        let fold = String.uppercase_ascii in
        let flags =
          List.fold_left
            ( lor )
            title_bits
            [ bit (shares <> None) Flag.readable
            ; bit (Option.value shares ~default:0 > 0) Flag.positive
            ; bit (a.(i_type) = "SH") Flag.sh
            ; bit (fold a.(i_type) = "SH") Flag.sh_fold
            ; bit (a.(i_put) = "") Flag.no_option
            ; bit (a.(i_disc) = "SOLE") Flag.sole
            ; bit (fold a.(i_disc) = "SOLE") Flag.sole_fold
            ; bit (a.(i_other) = "") Flag.no_other
            ; bit
                (a.(i_other) <> "" && String.for_all (( = ) '0') a.(i_other))
                Flag.zero_other
            ; bit (a.(i_cusip) <> "") Flag.cusip
            ; bit
                (String.length a.(i_cusip) = 9
                 && String.for_all
                      (function
                        | '0' .. '9' | 'A' .. 'Z' | 'a' .. 'z' -> true
                        | _ -> false)
                      a.(i_cusip))
                Flag.well_formed
            ]
        in
        push
          rows
          ~shares:(Option.value shares ~default:0)
          ~cusip:(intern cusip_names a.(i_cusip))
          ~title
          ~flags)
    in
    let rec go n =
      match In_channel.input_line ic with
      | None ->
        close ();
        n
      | Some l ->
        let cut = Option.value (String.index_opt l '\t') ~default:(String.length l) in
        if
          not
            (String.length !current = cut
             && String.starts_with ~prefix:!current l
             && n > 0)
        then (
          close ();
          let acc = String.sub l 0 cut in
          if n > 0 && acc <= !current
          then refuse "%s row %d: accessions are not in ascending order" what (n + 1);
          current := acc;
          start := rows.used;
          keep := Hashtbl.mem wanted acc);
        if !keep then row (n + 2) l;
        go (n + 1)
    in
    go 0)
;;

let load ~data ~period =
  if period >= reserved_from
  then refuse "period %s belongs to the reserved validation" (Day.to_string period);
  let prior =
    match Day.previous_quarter_end period with
    | Some d -> d
    | None -> refuse "%s is not a quarter end" (Day.to_string period)
  in
  let submissions_read, submissions_unreadable, submissions_conflicting, filings =
    read_submissions (Filename.concat data "submissions.tsv") ~period ~prior
  in
  List.iter
    (fun d ->
       if not (List.exists (fun (f : filing) -> f.period = d) filings)
       then refuse "no 13F-HR for period %s" (Day.to_string d))
    [ period; prior ];
  let wanted = Hashtbl.create 32768 in
  List.iter (fun (f : filing) -> Hashtbl.replace wanted f.accession ()) filings;
  let rec read places =
    let rows = new_rows ()
    and cusip_names = names ()
    and spans = Hashtbl.create 32768
    and scale = ten_to places in
    let path = Filename.concat data "holdings.tsv" in
    match read_holdings path ~scale wanted rows cusip_names spans with
    | n -> rows, scale, cusip_names, spans, n
    | exception More_decimals more -> read more
  in
  let rows, scale, cusip_names, spans, holdings_read = read 0 in
  { period
  ; prior
  ; filings
  ; rows
  ; scale
  ; spans
  ; cusip_names
  ; submissions_read
  ; submissions_unreadable
  ; submissions_conflicting
  ; holdings_read
  }
;;
