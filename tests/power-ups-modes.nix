{ lib, pkgs, ... }:

let
  evaluate =
    settings:
    (import ../eval-config.nix {
      inherit lib;
      modules = [
        {
          nixpkgs.pkgs = pkgs;
          system.stateVersion = 6;
          power.ups = {
            enable = lib.mkDefault true;
            ups.local = {
              driver = "dummy-ups";
              port = "auto";
            };
            users.monitor.passwordFile = "/var/run/secrets/ups";
            upsmon.monitor.local.user = "monitor";
          };
        }
        settings
      ];
    }).config;

  jobs =
    settings: lib.filter (lib.hasPrefix "ups") (builtins.attrNames (evaluate settings).launchd.daemons);

  customGroup = evaluate {
    power.ups.upsmon.group = "monitoring";
    users.groups.monitoring.gid = 600;
    users.knownGroups = [ "monitoring" ];
  };
  insufficientPower = evaluate { power.ups.upsmon.settings.MINSUPPLIES = 2; };
in
{
  test =
    assert lib.all (assertion: assertion.assertion) (evaluate { }).assertions;
    assert jobs { power.ups.enable = false; } == [ ];
    assert jobs { power.ups.mode = "none"; } == [ ];
    assert jobs { power.ups.mode = "netclient"; } == [ "upsmon" ];
    assert
      jobs { power.ups.mode = "standalone"; } == [
        "upsd"
        "upsdrv-local"
        "upsmon"
      ];
    assert
      jobs { power.ups.mode = "netserver"; } == [
        "upsd"
        "upsdrv-local"
        "upsmon"
      ];
    assert
      jobs { power.ups.upsmon.enable = false; } == [
        "upsd"
        "upsdrv-local"
      ];
    assert jobs { power.ups.upsd.enable = false; } == [ "upsmon" ];
    assert customGroup.users.users.nutmon.gid == 600;
    assert lib.all (assertion: assertion.assertion) customGroup.assertions;
    assert !(builtins.hasAttr "nutmon" customGroup.users.groups);
    assert !(lib.all (assertion: assertion.assertion) insufficientPower.assertions);
    "";
}
