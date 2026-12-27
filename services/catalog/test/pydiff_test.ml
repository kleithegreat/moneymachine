(* Expected outputs were produced by CPython 3.13 [str.splitlines] and [difflib]; the port
   was also cross-checked against it on tens of thousands of random inputs. *)
open! Core
open Mmcatalog

let print_lines lines = print_s [%sexp (lines : string list)]

let%expect_test "splitlines" =
  List.iter
    [ ""
    ; "\n"
    ; "a"
    ; "a\n"
    ; "a\n\nb"
    ; "a\r\nb\rc\x0bd\x0ce\x1cf\x1dg\x1eh\xc2\x85i\xe2\x80\xa8j\xe2\x80\xa9k"
    ; "x\r\r\ny\n\n"
    ; (* U+2027 is not a boundary; a lone 0x85 byte is not U+0085. *)
      "a\xe2\x80\xa7b\x85c"
    ]
    ~f:(fun s -> print_lines (Pydiff.splitlines s));
  [%expect
    {|
    ()
    ("")
    (a)
    (a)
    (a "" b)
    (a b c d e f g h i j k)
    (x "" y "")
    ("a\226\128\167b\133c")
    |}]
;;

let diff ?n a b = Pydiff.unified_diff ~fromfile:"a" ~tofile:"b" ?n ~lineterm:"" a b

let%expect_test "unified_diff basics" =
  print_lines (diff [ "one"; "two"; "three"; "four" ] [ "zero"; "one"; "tree"; "four" ]);
  [%expect
    {| ("--- a" "+++ b" "@@ -1,4 +1,4 @@" +zero " one" -two -three +tree " four") |}];
  print_lines (diff [] [ "x"; "y" ]);
  print_lines (diff [ "x"; "y" ] []);
  print_lines (diff [ "same" ] [ "same" ]);
  print_lines (diff [] []);
  [%expect
    {|
    ("--- a" "+++ b" "@@ -0,0 +1,2 @@" +x +y)
    ("--- a" "+++ b" "@@ -1,2 +0,0 @@" -x -y)
    ()
    ()
    |}]
;;

let%expect_test "unified_diff hunks and context width" =
  let a = List.init 20 ~f:(sprintf "l%d") in
  let b =
    List.filter_mapi a ~f:(fun i line ->
      match i with
      | 2 -> Some "L2"
      | 15 -> None
      | _ -> Some line)
  in
  print_lines (diff ~n:1 a b);
  print_lines (diff ~n:0 a b);
  [%expect
    {|
    ("--- a" "+++ b" "@@ -2,3 +2,3 @@" " l1" -l2 +L2 " l3" "@@ -15,3 +15,2 @@"
     " l14" -l15 " l16")
    ("--- a" "+++ b" "@@ -3 +3 @@" -l2 +L2 "@@ -16 +15,0 @@" -l15)
    |}]
;;

let%expect_test "autojunk drops popular lines from the index of b" =
  let a = Array.init 210 ~f:(fun i -> if i % 2 = 0 then "" else "x") in
  (* Python: [b = list(a); b.insert(196, ""); del b[203]]. *)
  let b =
    Array.concat
      [ Array.sub a ~pos:0 ~len:196
      ; [| "" |]
      ; Array.sub a ~pos:196 ~len:6
      ; Array.sub a ~pos:203 ~len:7
      ]
  in
  let show ?autojunk () =
    print_s
      [%sexp
        (Pydiff.Sequence_matcher.(opcodes (create ?autojunk a b)) : Pydiff.Opcode.t list)]
  in
  show ();
  show ~autojunk:false ();
  print_lines (diff (Array.to_list a) (Array.to_list b));
  [%expect
    {|
    (((tag Equal) (i1 0) (i2 197) (j1 0) (j2 197))
     ((tag Replace) (i1 197) (i2 210) (j1 197) (j2 210)))
    (((tag Equal) (i1 0) (i2 197) (j1 0) (j2 197))
     ((tag Insert) (i1 197) (i2 197) (j1 197) (j2 203))
     ((tag Equal) (i1 197) (i2 204) (j1 203) (j2 210))
     ((tag Delete) (i1 204) (i2 210) (j1 210) (j2 210)))
    ("--- a" "+++ b" "@@ -195,16 +195,16 @@" " " " x" " " -x - -x - -x - -x - -x
     - -x - -x + +x + +x + +x +x + +x + +x + +x)
    |}]
;;
