let first_after ~holding ~events ~candidates ~time ~eligible =
  let _, _, pairs =
    List.fold_left
      (fun (waiting, last, pairs) c ->
         let t = time c in
         let held d = d <= t && t <= d + holding in
         let taken = Option.fold ~none:false ~some:held last in
         if taken || List.exists held events
         then waiting, last, pairs
         else (
           match List.find_opt (fun d -> d < t && eligible d c) waiting with
           | None -> waiting, last, pairs
           | Some d -> List.filter (( <> ) d) waiting, Some t, (d, c) :: pairs))
      (events, None, [])
      candidates
  in
  List.sort (fun (a, _) (b, _) -> compare a b) pairs
;;
