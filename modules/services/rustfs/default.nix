{ config, lib, pkgs, ... }:

let
  cfg = config.services.rustfs;
in

{
  options.services.rustfs = {
    enable = lib.mkEnableOption "RustFS Object Storage Server";

    package = lib.mkPackageOption pkgs "rustfs" { };

    settings = lib.mkOption {
      default = { };
      description = ''
        Options for RustFS configuration, passed to the server as environment
        variables. Refer to
        <https://docs.rustfs.com/installation/linux/single-node-single-disk.html#_5-configure-environment-variables>
        for details on supported values.
      '';
      example = lib.literalExpression ''
        {
          RUSTFS_CONSOLE_ENABLE = "true";
          RUSTFS_ADDRESS = ":9000";
          RUSTFS_VOLUMES = "/Users/alice/rustfs";
        }
      '';
      type = lib.types.submodule {
        freeformType = lib.types.attrsOf (
          lib.types.oneOf [
            lib.types.str
            lib.types.int
          ]
        );
        options = {
          RUSTFS_VOLUMES = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/rustfs";
            description = ''
              The directory where RustFS stores its data.

              The server runs as a launchd user agent, so this directory must be
              writable by {option}`system.primaryUser`. It is created on startup
              if possible, otherwise the sysadmin is responsible for creating it
              with appropriate ownership and permissions.
            '';
          };
        };
      };
    };

    environmentFile = lib.mkOption {
      type = lib.types.str;
      description = ''
        Path to an environment file containing secrets like `RUSTFS_ACCESS_KEY`
        or `RUSTFS_SECRET_KEY`. It is sourced by the shell before starting the
        server, so it uses `KEY=value` lines.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !(cfg.settings ? RUSTFS_ACCESS_KEY);
        message = "RUSTFS_ACCESS_KEY must not be set in services.rustfs.settings. Use environmentFile instead.";
      }
      {
        assertion = !(cfg.settings ? RUSTFS_SECRET_KEY);
        message = "RUSTFS_SECRET_KEY must not be set in services.rustfs.settings. Use environmentFile instead.";
      }
    ];

    environment.systemPackages = [ cfg.package ];

    launchd.user.agents.rustfs = {
      script = ''
        set -a
        . ${lib.escapeShellArg cfg.environmentFile}
        set +a

        if [ -z "$RUSTFS_ACCESS_KEY" ] || [ -z "$RUSTFS_SECRET_KEY" ]; then
          echo "RustFS uses well-known default values for RUSTFS_ACCESS_KEY and RUSTFS_SECRET_KEY,"
          echo "please configure them using services.rustfs.environmentFile."
          exit 1
        fi

        ${pkgs.coreutils}/bin/mkdir -p "$RUSTFS_VOLUMES"

        exec ${lib.getExe cfg.package}
      '';

      serviceConfig.KeepAlive = true;
      serviceConfig.RunAtLoad = true;
      serviceConfig.EnvironmentVariables = lib.mapAttrs (_: toString) cfg.settings;
      managedBy = "services.rustfs.enable";
    };
  };
}
