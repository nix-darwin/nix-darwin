{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.hammerspoon;
  hasConfig = cfg.config != "" || cfg.configFile != null;
  etcConfigPath = "/etc/hammerspoon/init.lua";
in
{
  options.services.hammerspoon = {
    enable = lib.mkEnableOption "Hammerspoon, a macOS desktop automation tool";

    package = lib.mkPackageOption pkgs "hammerspoon" { };

    config = lib.mkOption {
      type = lib.types.lines;
      default = "";
      example = lib.literalExpression ''
        '''
          hs.hotkey.bind({ "cmd", "alt", "ctrl" }, "W", function()
            hs.alert.show("Hello World!")
          end)
        '''
      '';
      description = ''
        Lua configuration written to {file}`/etc/hammerspoon/init.lua` and
        configured via `org.hammerspoon.Hammerspoon`'s `MJConfigFile` default.
        Leave empty (and {option}`services.hammerspoon.configFile` unset) to let
        Hammerspoon load its default {file}`~/.hammerspoon/init.lua`.
      '';
    };

    configFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = lib.literalExpression "./init.lua";
      description = ''
        Path to a Lua configuration file to install at
        {file}`/etc/hammerspoon/init.lua` and configure via `MJConfigFile`.
        Mutually exclusive with {option}`services.hammerspoon.config`.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !(cfg.config != "" && cfg.configFile != null);
        message = "Cannot set both services.hammerspoon.config and services.hammerspoon.configFile.";
      }
    ];

    environment.systemPackages = [ cfg.package ];

    environment.etc."hammerspoon/init.lua" = lib.mkIf hasConfig (
      if cfg.configFile != null then { source = cfg.configFile; } else { text = cfg.config; }
    );

    system.defaults.CustomUserPreferences."org.hammerspoon.Hammerspoon" = lib.mkIf hasConfig {
      MJConfigFile = etcConfigPath;
    };

    launchd.user.agents.hammerspoon = {
      serviceConfig = {
        ProgramArguments = [
          "${cfg.package}/Applications/Hammerspoon.app/Contents/MacOS/Hammerspoon"
        ];
        KeepAlive = true;
        RunAtLoad = true;
        ProcessType = "Interactive";
      };
      managedBy = "services.hammerspoon.enable";
    };
  };
}
