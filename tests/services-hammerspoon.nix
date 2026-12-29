{ config, pkgs, ... }:

let
  hammerspoon = pkgs.runCommand "hammerspoon-0.0.0" { } "mkdir -p $out/Applications/Hammerspoon.app/Contents/MacOS";
in
{
  system.primaryUser = "test-hammerspoon-user";

  services.hammerspoon = {
    enable = true;
    package = hammerspoon;
    config = ''
      hs.alert.show("hello from nix-darwin")
    '';
  };

  test = ''
    echo >&2 "checking hammerspoon service in ~/Library/LaunchAgents"
    serviceFile=${config.out}/user/Library/LaunchAgents/org.nixos.hammerspoon.plist
    grep -q "org.nixos.hammerspoon" "$serviceFile"
    grep -q "${hammerspoon}/Applications/Hammerspoon.app/Contents/MacOS/Hammerspoon" "$serviceFile"

    echo >&2 "checking hammerspoon config in /etc/hammerspoon/init.lua"
    grep -q 'hs.alert.show("hello from nix-darwin")' ${config.out}/etc/hammerspoon/init.lua

    echo >&2 "checking MJConfigFile user preference"
    grep -q "org.hammerspoon.Hammerspoon" ${config.out}/activate
    grep -q "MJConfigFile" ${config.out}/activate
    grep -q "/etc/hammerspoon/init.lua" ${config.out}/activate
  '';
}
