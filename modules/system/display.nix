{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.system.display;
in

{
  options = {
    system.display.autoBrightness = lib.mkOption {
      type = lib.types.nullOr lib.types.bool;
      default = null;
      example = false;
      description = ''
        Whether to automatically adjust display brightness based on ambient light
        using {package}`autobright-ctl`.

        When `null`, this option leaves the setting unmanaged.
      '';
    };

    system.display.package = lib.mkPackageOption pkgs "autobright-ctl" { };
  };

  config = {
    system.activationScripts.display.text = lib.optionalString (cfg.autoBrightness != null) ''
      echo "configuring display..." >&2
      ${lib.getExe cfg.package} ${if cfg.autoBrightness then "1" else "0"}
    '';
  };
}
