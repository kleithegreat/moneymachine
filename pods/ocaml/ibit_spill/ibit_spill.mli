(** Bounded-memory external sort over a private directory.

    Records are buffered up to a run size, sorted and written as compressed run files.
    Runs are merged in cascades of at most [fan_in] files, so the number of runs, open
    files and buffers stays bounded whatever the input length. The sorted sequence depends
    only on the records and their order relation, never on the run size, the fan-in or
    how the input was chunked, provided the relation is total.

    {b Crash safety.} In a durable store every run is synced before it is named in a
    {!Make.state}, and a run that a merge has consumed is only deleted at the next
    {!Store.commit}. A state saved before a crash therefore still finds its files. *)

(** {1 Files} *)

type run =
  { file : string (** name inside the store's directory *)
  ; records : int
  ; bytes : int
  ; sha256 : string
  }

module Store : sig
  type t

  (** An existing directory that this process owns. [durable] (default false) syncs runs
      and defers deletions to {!commit}. [on_event] is called with a short label before
      each file-system step; tests raise or kill the process there. Every run file's name
      starts with [prefix] (default empty), and {!sweep} touches no other. *)
  val create
    :  ?durable:bool
    -> ?prefix:string
    -> ?on_event:(string -> unit)
    -> string
    -> t

  val dir : t -> string

  (** Delete the runs released since the last commit. Call it once the state that no
      longer names them is safely stored. *)
  val commit : t -> unit

  (** Delete every run file of this [prefix] in the directory that [keep] does not name, and continue
      numbering after the highest name seen. *)
  val sweep : t -> keep:run list -> unit

  (** Whether a run's file still has the recorded size and hash. *)
  val check : t -> run -> (unit, string) result

  (** Bytes written to run files so far, and the largest total held at once. *)
  val written : t -> int

  val peak : t -> int
end

(** {1 Records} *)

module Put : sig
  (** nonnegative *)
  val int : Buffer.t -> int -> unit

  val bool : Buffer.t -> bool -> unit
  val string : Buffer.t -> string -> unit
end

module Get : sig
  type t

  (** Raise [Ibit_codec.Corrupt] past the end of the record. *)

  val int : t -> int
  val bool : t -> bool
  val string : t -> string
end

module type Record = sig
  type t

  (** A total order: records that compare equal must be interchangeable. *)
  val compare : t -> t -> int

  val put : Buffer.t -> t -> unit
  val get : Get.t -> t
end

(** {1 Sorting} *)

(** 131,072 records *)
val default_run : int

(** 64 *)
val default_fan_in : int

module Make (R : Record) : sig
  type t

  (** [name] prefixes the run files. [run] (at least 1) is the most records held in
      memory; [fan_in] (at least 2) the most runs merged at once. *)
  val create : ?run:int -> ?fan_in:int -> name:string -> Store.t -> t

  val add : t -> R.t -> unit

  (** Records added so far. *)
  val length : t -> int

  (** Every record in order, each once. Runs are released as they are consumed; the
      sorter must not be used again. *)
  val drain : t -> (R.t -> unit) -> unit

  (** Plain data naming the runs that hold every record added so far. *)
  type state

  val runs : state -> run list

  (** Write out the buffer and describe the sorter. *)
  val save : t -> state

  val restore : ?run:int -> ?fan_in:int -> name:string -> Store.t -> state -> t
end
