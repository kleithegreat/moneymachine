# Home Manager module for the recording guard timers (wiki/cluster.md §5).
# The guard's exit status (ops/maintenance/capacity.ml, `run`): 0 healthy, 1 an alarm raised and delivered, anything
# else (2 a notification that failed, a crash, a missing program) a failure. So 1 counts as success, and a
# failure starts mm-diskguard-failed, which says the guard could not run
# (audit/program/python-extinction.md, section 2.7). Its notification goes through the same session bus, so
# a dead bus silences both, and a timer that never fires is seen by nobody. Tested by ops/maintenance/units_test.ml.
{ mmops }:
{ config, lib, pkgs, ... }:
let
  checkout = config.services.moneymachine.checkout;
  timer = description: onCalendar: {
    Unit.Description = description;
    Timer = { OnCalendar = onCalendar; Persistent = true; };
    Install.WantedBy = [ "timers.target" ];
  };
  state = "moneymachine";
  verified = "%S/${state}/verified";
  failure = name: title: {
    Unit.Description = "moneymachine: ${title}";
    Service = {
      Type = "oneshot";
      ExecStart = ''${pkgs.libnotify}/bin/notify-send --urgency=critical --expire-time=0 "moneymachine: ${title}" "Check journalctl --user -u ${name}.service"'';
      TimeoutStartSec = "60";
    };
  };
in
{
  options.services.moneymachine.checkout = lib.mkOption {
    type = lib.types.str;
    default = "${config.home.homeDirectory}/repos/moneymachine";
    description = "The main checkout, whose data/ the timers read and write.";
  };
  config.systemd.user = {
    services.mm-diskguard = {
      Unit.Description = "moneymachine recording health guard";
      Unit.OnFailure = "mm-diskguard-failed.service";
      Service = {
        Type = "oneshot";
        WorkingDirectory = checkout;
        ExecStart = "${mmops}/bin/diskguard --verified ${verified}";
        SuccessExitStatus = "1";
      };
    };
    services.mm-diskguard-failed = failure "mm-diskguard" "disk guard could not run";
    timers.mm-diskguard = timer "moneymachine recording health, hourly" "hourly";
    services.mm-mirror-verify = {
      Unit.Description = "Verify local recording mirror";
      Unit.OnFailure = "mm-mirror-verify-failed.service";
      Service = {
        Type = "oneshot";
        ExecStart = "${mmops}/bin/mirror verify";
        StateDirectory = state;
        ExecStartPost = "${pkgs.coreutils}/bin/touch ${verified}";
        TimeoutStartSec = "2h";
      };
    };
    services.mm-mirror-verify-failed = failure "mm-mirror-verify" "mirror verification failed";
    timers.mm-mirror-verify = timer "Verify local recording mirror daily" "daily";
  };
}
