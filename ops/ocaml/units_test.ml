(* The guard's units against its exit status (audit/program/python-extinction.md, section 2.7; plan step 3c).
   [units-tests --contract] (dune's runtest, in the operations check) needs nothing outside this directory:
   the statuses [Capacity.run] gives are the ones the unit is written for. [units-tests], from the repository
   root with nix on PATH (nix shell .#mmops -c units-tests), also evaluates ops/units.nix through the flake's
   Git-filtered [homeManagerModules.default], with a stub configuration (lib, pkgs, a home and a checkout),
   and checks what the module gives: the guard's unit with SuccessExitStatus=1 and OnFailure= the failure
   unit, and the failure unit a notification that the guard could not run. Nothing is built or started. *)

let failures = ref 0

let expect name ok =
  if ok
  then Printf.printf "ok   %s\n%!" name
  else (
    incr failures;
    Printf.eprintf "FAIL %s\n%!" name)
;;

let contains s sub =
  let n = String.length s
  and m = String.length sub in
  let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
  go 0
;;

(* What ops/units.nix declares; checked against the module below and against the program here. *)
let success_statuses = [ 1 ]
let failure_unit = "mm-diskguard-failed"

let contract () =
  let healthy = Capacity.run ~alarms:[] ~log:ignore ~notify:(fun _ -> Ok ())
  and delivered = Capacity.run ~alarms:[ "x" ] ~log:ignore ~notify:(fun _ -> Ok ())
  and undelivered =
    Capacity.run ~alarms:[ "x" ] ~log:ignore ~notify:(fun _ -> Error "no bus")
  in
  expect "contract: healthy is 0" (healthy = 0);
  expect
    "contract: an alarm raised and delivered is a declared success"
    (delivered <> 0 && List.mem delivered success_statuses);
  expect
    "contract: an alarm not delivered is a failure, so it starts the failure unit"
    (undelivered <> 0 && not (List.mem undelivered success_statuses))
;;

(* ExecStart's words as systemd splits them, for the subset the module may use: plain words and
   double-quoted strings; a backslash, single quote, [%] specifier, [$] expansion or [;] is refused. *)
let exec_words s =
  if String.exists (fun c -> String.contains "\\'%$;" c) s
  then None
  else (
    let words = ref []
    and cur = Buffer.create 64
    and quoted = ref false
    and started = ref false in
    let flush () =
      if !started then words := Buffer.contents cur :: !words;
      Buffer.clear cur;
      started := false
    in
    String.iter
      (fun c ->
         match c with
         | '"' ->
           quoted := not !quoted;
           started := true
         | (' ' | '\t') when not !quoted -> flush ()
         | c ->
           Buffer.add_char cur c;
           started := true)
      s;
    if !quoted
    then None
    else (
      flush ();
      Some (List.rev !words)))
;;

let stub =
  {|m: let
  lib = {
    mkOption = o: o;
    types.str = "str";
  };
  module = m {
    config = { home.homeDirectory = "/stub/home"; services.moneymachine.checkout = "/stub/checkout"; };
    inherit lib;
    pkgs = { libnotify = "/stub/libnotify"; coreutils = "/stub/coreutils"; };
  };
in {
  inherit (module.config.systemd) user;
  checkout = module.options.services.moneymachine.checkout.default;
}|}
;;

let evaluate () =
  let argv =
    [| "nix"; "eval"; "--json"; ".#homeManagerModules.default"; "--apply"; stub |]
  in
  let ic = Unix.open_process_args_in "nix" argv in
  let out = In_channel.input_all ic in
  match Unix.close_process_in ic with
  | Unix.WEXITED 0 -> Yojson.Safe.from_string out
  | _ -> failwith "nix eval of homeManagerModules.default failed"
;;

let module_ () =
  let open Yojson.Safe.Util in
  let j = evaluate () in
  let user = member "user" j in
  let services = member "services" user
  and timers = member "timers" user in
  let str path v = List.fold_left (fun v k -> member k v) v path |> to_string_option in
  let guard = member "mm-diskguard" services
  and failed = member failure_unit services in
  let verify = member "mm-mirror-verify" services
  and daily = member "mm-mirror-verify" timers in
  expect
    "module: local verification runs daily, catching missed runs"
    (str [ "Timer"; "OnCalendar" ] daily = Some "daily"
     && member "Persistent" (member "Timer" daily) = `Bool true
     && member "WantedBy" (member "Install" daily) = `List [ `String "timers.target" ]);
  expect
    "module: only a successful local verification refreshes the guard's stamp"
    (match str [ "Service"; "ExecStart" ] verify with
     | Some e ->
       String.starts_with ~prefix:"/nix/store/" e
       && String.ends_with ~suffix:"/bin/mirror verify" e
       && member "SuccessExitStatus" (member "Service" verify) = `Null
       && str [ "Service"; "StateDirectory" ] verify = Some "moneymachine"
       && str [ "Service"; "ExecStartPost" ] verify
          = Some "/stub/coreutils/bin/touch %S/moneymachine/verified"
     | None -> false);
  expect
    "module: verification failure has its own critical alarm"
    (str [ "Unit"; "OnFailure" ] verify = Some "mm-mirror-verify-failed.service"
     &&
     match str [ "mm-mirror-verify-failed"; "Service"; "ExecStart" ] services with
     | Some e -> contains e "--urgency=critical" && contains e "mm-mirror-verify.service"
     | None -> false);
  expect
    "module: the checkout defaults to the home's repos/moneymachine"
    (member "checkout" j = `String "/stub/home/repos/moneymachine");
  expect
    "module: the guard is a oneshot in the checkout"
    (str [ "Service"; "Type" ] guard = Some "oneshot"
     && str [ "Service"; "WorkingDirectory" ] guard = Some "/stub/checkout");
  expect
    "module: the guard runs the pinned program by its store path"
    (match str [ "Service"; "ExecStart" ] guard with
     | Some e ->
       String.starts_with ~prefix:"/nix/store/" e
       && String.ends_with ~suffix:"/bin/diskguard --verified %S/moneymachine/verified" e
     | None -> false);
  expect
    "module: SuccessExitStatus is the delivered alarm's status, as declared here"
    (match str [ "Service"; "SuccessExitStatus" ] guard with
     | Some s ->
       List.map int_of_string_opt (String.split_on_char ' ' s)
       = List.map Option.some success_statuses
     | None -> false);
  expect
    "module: the guard's failure starts the failure unit"
    (str [ "Unit"; "OnFailure" ] guard = Some (failure_unit ^ ".service"));
  expect
    "module: the failure unit is a bounded oneshot, started by nothing else"
    (str [ "Service"; "Type" ] failed = Some "oneshot"
     && str [ "Service"; "TimeoutStartSec" ] failed <> None
     && member "Install" failed = `Null);
  expect
    "module: the failure unit has no failure unit of its own"
    (member "OnFailure" (member "Unit" failed) = `Null);
  expect
    "module: the failure unit sends one critical, lasting notification that the guard \
     could not run"
    (match Option.bind (str [ "Service"; "ExecStart" ] failed) exec_words with
     | Some [ prog; "--urgency=critical"; "--expire-time=0"; title; body ] ->
       prog = "/stub/libnotify/bin/notify-send"
       && contains title "could not run"
       && contains body "mm-diskguard.service"
     | _ -> false);
  let timer = member "mm-diskguard" timers in
  expect
    "module: the guard's timer is hourly, persistent, wanted by timers.target"
    (str [ "Timer"; "OnCalendar" ] timer = Some "hourly"
     && member "Persistent" (member "Timer" timer) = `Bool true
     && member "WantedBy" (member "Install" timer) = `List [ `String "timers.target" ])
;;

let () =
  expect
    "exec_words: quotes, and refusals"
    (exec_words {|/a "b c" d|} = Some [ "/a"; "b c"; "d" ]
     && exec_words {|/a "b|} = None
     && exec_words "/a 100%" = None
     && exec_words "/a $HOME" = None);
  contract ();
  (match Array.to_list Sys.argv with
   | [ _; "--contract" ] -> ()
   | [ _ ] ->
     if not (Sys.file_exists "flake.nix" && Sys.file_exists "ops/units.nix")
     then (
       prerr_endline "units-tests: run from the repository root";
       exit 2);
     module_ ()
   | _ ->
     prerr_endline "usage: units-tests [--contract]";
     exit 2);
  if !failures > 0 then exit 1
;;
