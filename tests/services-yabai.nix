{
  config,
  extendModules,
  lib,
  pkgs,
  ...
}:

with lib;

let
  runJob = import ./run-launchd-job.nix { inherit lib pkgs; };
  yabai = pkgs.writeShellScriptBin "yabai" ''
    [[ $# == 2 && $1 == -c ]] || exit 1
    cat "$2"
  '';
  withPackagePath = extendModules {
    modules = [ { services.yabai.package = lib.mkForce yabai.outPath; } ];
  };
  withScriptingAddition = extendModules {
    modules = [ { services.yabai.enableScriptingAddition = true; } ];
  };
  withScriptingAdditionOnly = extendModules {
    modules = [
      {
        services.yabai = {
          enableScriptingAddition = true;
          config = lib.mkForce { };
          extraConfig = lib.mkForce "";
        };
      }
    ];
  };
in

{
  system.primaryUser = "test-yabai-user";

  services.yabai.enable = true;
  services.yabai.package = yabai;
  services.yabai.config = {
    focus_follows_mouse = "autoraise";
  };
  services.yabai.extraConfig = "yabai -m rule --add app='System Preferences' manage=off";

  test = ''
    echo >&2 "checking yabai service in ~/Library/LaunchAgents"
    grep "org.nixos.yabai" ${config.out}/user/Library/LaunchAgents/org.nixos.yabai.plist
    grep -F "${lib.getExe yabai}" ${config.out}/user/Library/LaunchAgents/org.nixos.yabai.plist

    ${runJob config.launchd.user.agents.yabai} > yabairc
    diff -u - yabairc <<'CONFIG'
    yabai -m config focus_follows_mouse autoraise
    yabai -m rule --add app='System Preferences' manage=off
    CONFIG

    ${runJob withPackagePath.config.launchd.user.agents.yabai} > yabairc-from-path
    cmp yabairc yabairc-from-path

    ${runJob withScriptingAddition.config.launchd.user.agents.yabai} > yabairc-sa
    diff -u - yabairc-sa <<CONFIG
    yabai -m signal --add event=dock_did_restart action="sudo ${lib.getExe yabai} --load-sa"
    sudo ${lib.getExe yabai} --load-sa
    yabai -m config focus_follows_mouse autoraise
    yabai -m rule --add app='System Preferences' manage=off
    CONFIG

    ${runJob withScriptingAdditionOnly.config.launchd.user.agents.yabai} > yabairc-sa-only
    diff -u - yabairc-sa-only <<CONFIG
    yabai -m signal --add event=dock_did_restart action="sudo ${lib.getExe yabai} --load-sa"
    sudo ${lib.getExe yabai} --load-sa
    CONFIG
  '';
}
