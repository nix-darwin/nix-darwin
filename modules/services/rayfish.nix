{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.rayfish;
in
{
  options.services.rayfish = {
    enable = lib.mkEnableOption "Rayfish P2P mesh VPN daemon";

    package = lib.mkPackageOption pkgs "rayfish" { };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];

    launchd.daemons.rayfish = {
      serviceConfig = {
        Label = "com.rayfish.vpn";
        ProgramArguments = [
          (lib.getExe cfg.package)
          "daemon"
        ];
        RunAtLoad = true;
        KeepAlive = true;
        StandardOutPath = "/var/log/rayfish.log";
        StandardErrorPath = "/var/log/rayfish.log";
      };
    };
  };

  meta.maintainers = [
    (lib.maintainers.malix or "malix")
  ];
}
