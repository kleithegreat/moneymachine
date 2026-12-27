(** The Alpaca market-data collector behind [mmalpaca] (wiki/systems/recorder.md for the shared storage). It reuses
    the recorder's [.jsonl.zst] writer, backoff, liveness and [events] channel, so [mmrec check] reads its gaps.

    One process records one feed over one connection under a root that it holds with a [flock] writer lock. Every
    received frame is stored as received, beside its UTC and monotonic receipt times; exchange times stay inside
    the frame. Nothing it sends (the credentials above all) is ever recorded. *)

open Async

(** The feeds: the paid SIP stocks stream, the free [FAKEPACA] test stream (both JSON) and the OPRA options stream,
    which Alpaca serves only as MsgPack. *)
type feed =
  | Sip
  | Test
  | Opra
[@@deriving sexp_of, compare, equal]

val feed_of_string : string -> feed option
val feed_to_string : feed -> string

(** [wss://stream.data.alpaca.markets/v2/sip], [.../v2/test] and [.../v1beta1/opra]. *)
val default_url : feed -> string

type encoding =
  | Json
  | Msgpack
[@@deriving sexp_of, equal]

val encoding : feed -> encoding

(** The recording's directory under the root: [alpaca-sip], [alpaca-test] or [alpaca-opra]. *)
val dir : feed -> string

(** The extra upgrade request headers: [Content-Type: application/msgpack] for OPRA, none for JSON feeds. *)
val upgrade_headers : feed -> (string * string) list

(** The subset of MsgPack the feeds use, enough to frame requests and read control messages. Decoding is exact
    and bounded (depth at most 64); it never feeds what is stored, which is the frame's own bytes. *)
module Msgpack : sig
  type t =
    | Nil
    | Bool of bool
    | Int of int
    | Float of float
    | Str of string
    | Bin of string
    | Array of t list
    | Map of (t * t) list
    | Ext of int * string
  [@@deriving sexp_of, equal]

  (** The shortest standard encoding of each value; floats as float 64. *)
  val encode : t -> string

  (** Exactly one value filling the whole string. Raises [Failure] otherwise, and on an unsigned integer beyond
      [max_int]. *)
  val decode : string -> t
end

(** What to subscribe to, by channel. *)
type subscription =
  { trades : string list
  ; quotes : string list
  ; bars : string list
  }
[@@deriving sexp_of, equal]

(** 1000: Alpaca's OPRA quote limit, kept client-side. *)
val max_opra_quotes : int

(** The hard guards, checked before anything is sent: something to subscribe to; on OPRA at most
    [max_opra_quotes] distinct quote symbols, no [*] quote wildcard and no bars (OPRA has none). [Error] gives the
    reason in the collector's words. *)
val check_subscription : feed -> subscription -> (unit, string) result

(** The auth request [{"action":"auth","key":...,"secret":...}], as JSON text or MsgPack by the feed. *)
val auth_message : feed -> key:string -> secret:string -> string

(** The subscribe request [{"action":"subscribe",...}] with the non-empty channels in the order trades, quotes,
    bars; each symbol list deduplicated keeping first occurrences. It does not check the guards. *)
val subscribe_message : feed -> subscription -> string

(** A control message from the server, among the data it sends. *)
type control =
  | Connected
  | Authenticated
  | Subscription of
      { trades : int
      ; quotes : int
      ; bars : int
      }
  | Server_error of
      { code : int
      ; msg : string
      }
[@@deriving sexp_of, equal]

(** The control messages in a received frame, in order; [[]] for a data frame or one that does not parse. *)
val controls : feed -> string -> control list

(** Whether an Alpaca error code ends the run: [Fatal] for those a reconnect would only repeat (400, 401, 402,
    405 symbol limit, 409, 410, 412, 413 option-quote wildcard); [Continue] for the rest (406 connection limit
    and 407 slow client among them: the server closes, and the collector reopens after its backoff). *)
type severity =
  | Fatal
  | Continue
[@@deriving sexp_of, equal]

val classify : int -> severity

(** Counts of server error codes; 405, 406, 407 and 413 are always reported. *)
module Error_counts : sig
  type t

  val create : unit -> t

  (** Counts one more [code] and returns its new count. *)
  val bump : t -> int -> int

  val get : t -> int -> int

  (** [{"405":n,"406":n,"407":n,"413":n,...}] with any other code seen, by code. *)
  val to_json : t -> Yojson.Safe.t
end

(** One connection's protocol: wait for [connected], authenticate, then subscribe once authenticated. *)
module Session : sig
  type t

  type action =
    | Send of string (** a request, framed for the feed *)
    | Subscribed of
        { trades : int
        ; quotes : int
        ; bars : int
        }
    | Alpaca_error of
        { code : int
        ; msg : string
        ; severity : severity
        }
    | Refused of string (** the subscription breaks a guard; nothing was sent *)
  [@@deriving sexp_of, equal]

  val create : feed -> key:string -> secret:string -> subscription -> t

  (** The actions for one received control message. The subscription is checked again before it is sent. *)
  val step : t -> control -> action list

  (** [step] over [controls] of a received frame. *)
  val on_frame : t -> string -> action list
end

(** A receipt time: UTC and monotonic ([CLOCK_MONOTONIC]) nanoseconds. *)
type stamp =
  { utc_ns : int
  ; mono_ns : int
  }
[@@deriving sexp_of, equal]

val now : unit -> stamp

(** A stored frame. *)
module Envelope : sig
  type t =
    { recv_ms : int (** [utc_ns / 1_000_000] *)
    ; conn : int
    ; stamp : stamp
    ; payload : string (** the frame's bytes, exactly *)
    }
  [@@deriving sexp_of, equal]

  (** The ["\n"]-terminated line: [{"recv":ms,"conn":n,"recv_ns":ns,"mono_ns":ns,...}] then, for a JSON feed's
      frame that is strict JSON with no CR or LF, ["msg":<the frame spliced byte for byte>]; for any other frame
      (all of OPRA's) ["len":n,"bin":"<base64 of the frame>"]. Its first two fields are those [Line.envelope] and
      [mmrec check] read. *)
  val line : feed -> conn:int -> stamp -> string -> string

  (** The envelope of a line made by [line] (with or without its ["\n"]); [None] if it is not one. *)
  val read : string -> t option
end

(** When connections were down. The gap is measured on the monotonic clock. *)
module Gaps : sig
  type t

  val create : unit -> t

  (** The connection went down; a second call before [reconnected] keeps the first time. *)
  val disconnected : t -> stamp -> unit

  (** The connection is up again: [Some (gap_ms, down_utc_ms)] after a [disconnected], else [None]. *)
  val reconnected : t -> stamp -> (int * int) option
end

type config =
  { root : string
  ; feed : feed
  ; url : string
  ; key : string
  ; secret : string
  ; subscription : subscription
  }

(** [<root>/.writer.lock], held by [flock] for the run. *)
val lock_path : root:string -> string

(** [<root>/alpaca-health.jsonl]: one plain JSON line per start, stop, disconnect, reconnect, server error
    (including each 407 slow client) and refusal, written at once and never compressed, so that it can be followed
    while the run goes on. Every line carries [utc_ms], [mono_ns], [kind] and the error [counts]. *)
val health_path : root:string -> string

(** Records until [stop] is determined (by default on SIGTERM or SIGINT), then flushes and ends every stream.
    [Error] without recording when the guards refuse the subscription or another writer holds the root; [Error]
    after a graceful stop when a [Fatal] server error or a refusal ended the run. *)
val run : ?stop:unit Deferred.t -> config -> (unit, string) result Deferred.t
