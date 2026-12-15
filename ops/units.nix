# Home Manager module for the recording guard timers (wiki/cluster.md §5).
# The guard's exit status (ops/ocaml/capacity.ml, `run`): 0 healthy, 1 an alarm raised and delivered, anything
# else (2 a notification that failed, a crash, a missing program) a failure. So 1 counts as success, and a
# failure starts mm-diskguard-failed, which says the guard could not run
# (audit/program/python-extinction.md, section 2.7). Its notification goes through the same session bus, so
# a dead bus silences both, and a timer that never fires is seen by nobody. Tested by ops/ocaml/units_test.ml.
{ diskguard }:
{ config, lib, pkgs, ... }:
let
  checkout = config.services.moneymachine.checkout;
  timer = description: onCalendar: {
    Unit.Description = description;
    Timer = { OnCalendar = onCalendar; Persistent = true; };
    Install.WantedBy = [ "timers.target" ];
  };
  service = description: app: {
    Unit.Description = description;
    Service = { Type = "oneshot"; WorkingDirectory = checkout; ExecStart = lib.getExe app; };
  };
  failed = "mm-diskguard-failed";
  # Plain words only: systemd reads ExecStart's double quotes, `%` specifiers and `$` expansions.
  failedTitle = "moneymachine: disk guard could not run";
  failedBody = "mm-diskguard.service failed: no capacity check ran or its alarm was not delivered. See journalctl --user -u mm-diskguard.service";
in
{
  options.services.moneymachine.checkout = lib.mkOption {
    type = lib.types.str;
    default = "${config.home.homeDirectory}/repos/moneymachine";
    description = "The main checkout, whose data/ the timers read and write.";
  };
  config.systemd.user = {
    services.mm-diskguard = let s = service "moneymachine disk-space guard" diskguard; in {
      Unit = s.Unit // { OnFailure = "${failed}.service"; };
      Service = s.Service // { SuccessExitStatus = "1"; };
    };
    services.${failed} = {
      Unit.Description = "moneymachine disk-space guard failure alarm";
      Service = {
        Type = "oneshot";
        ExecStart = ''${pkgs.libnotify}/bin/notify-send --urgency=critical --expire-time=0 "${failedTitle}" "${failedBody}"'';
        # notify-send can block on a wedged bus; the guard bounds its own with timeout(1).
        TimeoutStartSec = "60";
      };
    };
    timers.mm-diskguard = timer "moneymachine disk-space guard, hourly" "hourly";
  };
}
