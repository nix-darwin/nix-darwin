{ config, pkgs, ... }:
{
  services.hydra-builder = {
    enable = true;
    queueRunnerAddr = "https://some.example.com";
  };

  test = ''
    echo >&2 "checking Hydra builder service in /Library/LaunchDaemons"
    grep "org.nixos.hydra-builder" ${config.out}/Library/LaunchDaemons/org.nixos.hydra-builder.plist
    grep "<string>hydra-builder</string>" ${config.out}/Library/LaunchDaemons/org.nixos.hydra-builder.plist

    echo >&2 "checking for user in /activate"
    grep "hydra-builder service user" ${config.out}/activate
  '';
}
