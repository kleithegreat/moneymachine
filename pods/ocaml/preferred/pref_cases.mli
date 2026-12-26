(** One small invented history per event type. Issuers, terms and documents are
    made up. [mmpreferred cases] runs them and [mmpreferred case NAME] prints one
    as a ledger file. *)

open Pref_ledger

type check =
  | Series_is of day * string * Pref_screen.status
  | Par_25_is of day * string * Pref_screen.status
  | Independent of day * int * int (** low and high independent issuers *)
  | Tier of day * Pref_screen.tier * int * int (** low and high issuers with a pair *)
  | Accrual_gap of day * string * string * float (** bp, first less second *)
  | Unaffected_before of day (** facts public after that day's count don't change it *)

type case =
  { name : string
  ; about : string
  ; facts : fact list
  ; checks : check list
  }

val all : case list

(** Empty when every check holds. *)
val failures : case -> string list

(** {1 Building histories} *)

(** One fact from [known_at], [effective] and a value in the file's vocabulary. *)
val fact : ?source:string -> string -> string -> string -> string -> string -> fact

(** A listed, paying, fixed-rate, $25 series with every field settled. Days are
    [YYYY-MM-DD]. [ex] lists ex-dates known from the prospectus. *)
val clean_series
  :  ?coupon:string
  -> ?rank:string
  -> ?first_call:string
  -> ?ex:string list
  -> issuer:string
  -> from:string
  -> string
  -> fact list

(** An independent issuer with no petition. *)
val clean_issuer : ?parent:string -> ?sector:string -> from:string -> string -> fact list

(** Fresh listing, dividend, bankruptcy and notice checks on each of the days. *)
val refresh : issuer:string -> days:string list -> string -> fact list
