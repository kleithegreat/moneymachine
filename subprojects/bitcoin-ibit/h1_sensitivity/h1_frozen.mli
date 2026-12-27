(** The outcomes behind a judged H-1 verdict, read again for {!H1_sens} (Wave 26F).

    The judge's report keeps no single outcome, so they are rebuilt from the frozen manifest
    and the same quote files with the registered label and cost code. This never comes
    before the judge: without a finished [judge.json] whose economics were judged, no quote
    is asked for. A HOLD therefore stays blind. The rebuilt endpoints must equal the
    judge's, or nothing is reported. *)

module I := Ibit_infer

type side =
  [ `Earlier
  | `Later
  ]

(** One matched control of one S event, both complete. *)
type leg =
  { s : float
  ; c : float
  ; side : side
  ; clear_ms : int (** time between the two holding intervals *)
  }

type study =
  { net_s : H1_sens.study
  ; s_b0 : H1_sens.study
  ; s_b1 : H1_sens.study
  ; s_r : H1_sens.study
  ; r_pairs : I.pair list
  ; legs_b0 : leg list (** on the common B0 and B1 support, as the judge's endpoints *)
  ; legs_b1 : leg list
  ; legs_r : leg list
  }

(** Why the economics may not be read: the judge did not reach them, used a clock that can
    only HOLD, or judged another manifest. [judge] is the parsed report. *)
val blinded : Ibit_manifest.t -> judge:Yojson.Safe.t -> string list

(** [Error] without one call of [quotes] when {!blinded} is not empty. [additions] are the
    sealed extra costs. *)
val read
  :  Ibit_manifest.t
  -> judge:Yojson.Safe.t
  -> additions:Ibit_cost.addition list
  -> quotes:(int -> (Ibit_quote_file.day, string) result)
  -> (study, string list) result
