(* pipeline13f.mli. Keep the order and formatting of writes in step with ../thirteenf/mm13f.ml. *)

type sinks =
  { holdings : string -> unit
  ; exclusions : string -> unit
  ; summary : string -> unit
  }

type phase =
  | Submissions_loaded
  | Splits_loaded

let run ?(after = ignore) ?splits ~submissions ~holdings sinks =
  let on_exclusion x =
    sinks.exclusions (Yojson.Safe.to_string (Thirteenf.exclusion_to_json x));
    sinks.exclusions "\n"
  in
  let subs = Thirteenf.load_submissions submissions ~on_exclusion in
  after Submissions_loaded;
  let splits = Option.map (fun src -> Thirteenf.load_splits src ~on_exclusion) splits in
  after Splits_loaded;
  sinks.holdings Thirteenf.holding_header;
  sinks.holdings "\n";
  let summary =
    Thirteenf.stream_holdings subs ?splits holdings ~on_exclusion ~on_holding:(fun h ->
      sinks.holdings (Thirteenf.holding_to_tsv h);
      sinks.holdings "\n")
  in
  sinks.summary (Yojson.Safe.pretty_to_string (Thirteenf.summary_to_json summary));
  sinks.summary "\n"
;;
