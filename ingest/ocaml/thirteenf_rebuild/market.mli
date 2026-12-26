(** A random invented market in the extract's format over three quarters of 2025 filings, for load measurements and
    for comparing two programs on many events. Portfolios persist between quarters, and mislabelled quarters, early
    and repeated originals, odd CUSIPs, split rows and changes of exactly a tenth all occur. Not a model of real
    filers. *)

type size =
  { managers : int
  ; rows : int (** roughly the mean rows per report *)
  ; cusips : int
  ; decimals : bool (** one share count in twenty has decimal places *)
  }

val write : seed:int -> dir:string -> size -> unit
