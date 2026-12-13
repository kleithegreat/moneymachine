# Home Manager module for the recording guard timers (wiki/cluster.md §5).
{ diskguard }:
{ config, lib, ... }:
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
in
{
  options.services.moneymachine.checkout = lib.mkOption {
    type = lib.types.str;
    default = "${config.home.homeDirectory}/repos/moneymachine";
    description = "The main checkout, whose data/ the timers read and write.";
  };
  config.systemd.user = {
    services.mm-diskguard = service "moneymachine disk-space guard" diskguard;
    timers.mm-diskguard = timer "moneymachine disk-space guard, hourly" "hourly";
  };
}
