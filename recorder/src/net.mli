(** WebSocket client transport with TLS verification and RFC 6455 handshake validation (wiki/systems/recorder.md). *)

open Async

type t =
  { reader : Reader.t
  ; writer : Writer.t
  ; close : unit -> unit Deferred.t
  }

(** Connects and performs the RFC 6455 WebSocket upgrade within 30 s, verifying TLS peer/hostname and the
    server's [Sec-WebSocket-Accept] header. [connected] receives each transport layer as soon as it exists so
    the caller can close it on failure.

    [headers] (default none) are sent after the standard upgrade headers, in order: OPRA answers only an
    upgrade carrying [Content-Type: application/msgpack]. A name that is empty or holds a separator, a value
    with CR, LF or NUL, or a name the upgrade itself sets ([Host], [Upgrade], [Connection],
    [Sec-WebSocket-Key], [Sec-WebSocket-Version]) raises before anything is sent. [opcode] (default [`Text])
    frames what the caller writes; received frames of either kind are delivered as they are. *)
val websocket
  :  ?headers:(string * string) list
  -> ?opcode:[ `Text | `Binary ]
  -> string
  -> connected:(t -> unit)
  -> Websocket.t Deferred.t
