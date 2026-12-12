{
  config,
  pkgs,
  lib,
  ...
}:
{
  networking.applicationFirewall = {
    enable = true;
    blockAllIncoming = true;
    allowSignedApp = false;
    enableStealthMode = null;
    allowApps = [ "/path/to/good/app" ];
    blockApps = [ pkgs.bash ];
  };

  test = ''
    echo "checking socketfilterfw calls in /activate" >&2
    grep "/usr/libexec/ApplicationFirewall/socketfilterfw --setglobalstate on" ${config.out}/activate
    grep "/usr/libexec/ApplicationFirewall/socketfilterfw --setblockall on" ${config.out}/activate
    grep "/usr/libexec/ApplicationFirewall/socketfilterfw --setallowsignedapp off" ${config.out}/activate
    (! grep "/usr/libexec/ApplicationFirewall/socketfilterfw --setstealthmode" ${config.out}/activate)
    grep "/usr/libexec/ApplicationFirewall/socketfilterfw --add /path/to/good/app --unblock /path/to/good/app" ${config.out}/activate
    grep "/usr/libexec/ApplicationFirewall/socketfilterfw --add ${lib.getExe pkgs.bash} --block ${lib.getExe pkgs.bash}" ${config.out}/activate
  '';
}
