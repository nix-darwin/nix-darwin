# Adapted from nixos/modules/services/monitoring/ups.nix in Nixpkgs.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.power.ups;
  defaultPort = 3493;

  envVars = {
    NUT_CONFPATH = "/etc/nut";
    NUT_STATEPATH = "/var/lib/nut";
  };

  nutFormat = {

    type =
      with lib.types;
      let

        singleAtom =
          nullOr (oneOf [
            bool
            int
            float
            str
          ])
          // {
            description = "atom (null, bool, int, float or string)";
          };

      in
      attrsOf (oneOf [
        singleAtom
        (listOf (nonEmptyListOf singleAtom))
      ]);

    generate =
      name: value:
      let
        normalizedValue = lib.mapAttrs (
          key: val:
          if lib.isList val then
            lib.forEach val (elem: if lib.isList elem then elem else [ elem ])
          else if val == null then
            [ ]
          else
            [ [ val ] ]
        ) value;

        mkValueString = lib.concatMapStringsSep " " (
          v:
          let
            str = lib.generators.mkValueStringDefault { } v;
          in
          # Quote the value if it has spaces and isn't already quoted.
          if (lib.hasInfix " " str) && !(lib.hasPrefix "\"" str && lib.hasSuffix "\"" str) then
            "\"${str}\""
          else
            str
        );

      in
      pkgs.writeText name (
        lib.generators.toKeyValue {
          mkKeyValue = lib.generators.mkKeyValueDefault { inherit mkValueString; } " ";
          listsAsDuplicateKeys = true;
        } normalizedValue
      );

  };

  installSecrets = source: target: owner: secrets: ''
    # Check the inputs before replacing configuration, as LoadCredential does
    # before ExecStartPre in the NixOS module.
    ${lib.concatLines (
      lib.forEach secrets (secret: ''
        test -r ${lib.escapeShellArg secret.path}
      '')
    )}
    install -m0600 -o ${lib.escapeShellArg owner} -D ${source} "${target}"
    # Both templates quote passwords. An unescaped quote can make upsmon
    # read the rest of the password as the monitor role.
    # https://github.com/networkupstools/nut/blob/v2.8.5/docs/config-notes.txt#L68-L69
    ${lib.concatLines (
      lib.forEach secrets (secret: ''
        ${lib.getExe pkgs.gnused} 's/[\\"#]/\\&/g' ${lib.escapeShellArg secret.path} |
          ${lib.getExe pkgs.replace-secret} '@${secret.name}@' /dev/stdin "${target}"
      '')
    )}
    chmod u-w "${target}"
  '';

  # upsmon and upssched write state after dropping to the monitor user.
  runtimeDirectories = ''
    install -d -m0700 -o ${lib.escapeShellArg cfg.upsmon.user} -g ${lib.escapeShellArg cfg.upsmon.group} /var/lib/nut
  '';

  upsmonConf = nutFormat.generate "upsmon.conf" cfg.upsmon.settings;

  upsdUsers = pkgs.writeText "upsd.users" (
    let
      # This looks like INI, but it's not quite because the
      # 'upsmon' option lacks an '='. See: man upsd.users(5)
      userConfig =
        name: user:
        lib.concatStringsSep "\n      " (
          lib.concatLists [
            [
              "[${name}]"
              "password = \"@upsdusers_password_${name}@\""
            ]
            (lib.optional (user.upsmon != null) "upsmon ${user.upsmon}")
            (lib.forEach user.actions (action: "actions = ${action}"))
            (lib.forEach user.instcmds (instcmd: "instcmds = ${instcmd}"))
          ]
        );
    in
    lib.concatStringsSep "\n\n" (lib.mapAttrsToList userConfig cfg.users)
  );

  upsOptions =
    { name, config, ... }:
    {
      options = {
        # The NUT package's share/driver.list maps UPS models to drivers.
        driver = lib.mkOption {
          type = lib.types.str;
          description = ''
            Specify the program to run to talk to this UPS.  apcsmart,
            bestups, and usbhid-ups are some examples.
          '';
        };

        port = lib.mkOption {
          type = lib.types.str;
          description = ''
            The serial port to which your UPS is connected, or a driver-specific
            value such as `auto` for USB devices.
          '';
        };

        shutdownOrder = lib.mkOption {
          default = 0;
          type = lib.types.int;
          description = ''
            When you have multiple UPSes on your system, you usually need to
            turn them off in a certain order.  upsdrvctl shuts down all the
            0s, then the 1s, 2s, and so on.  To exclude a UPS from the
            shutdown sequence, set this to -1.
          '';
        };

        description = lib.mkOption {
          default = "";
          type = lib.types.str;
          description = ''
            Description of the UPS.
          '';
        };

        directives = lib.mkOption {
          default = [ ];
          type = lib.types.listOf lib.types.str;
          description = ''
            List of configuration directives for this UPS.
          '';
        };

        summary = lib.mkOption {
          default = "";
          type = lib.types.lines;
          description = ''
            Lines which would be added inside {file}`ups.conf` for handling this UPS.
          '';
        };

      };

      config = {
        directives = lib.mkOrder 10 [
          "driver = ${config.driver}"
          "port = ${config.port}"
          ''desc = "${config.description}"''
          "sdorder = ${toString config.shutdownOrder}"
        ];

        summary = lib.concatStringsSep "\n      " ([ "[${name}]" ] ++ config.directives);
      };
    };

  listenOptions = {
    options = {
      address = lib.mkOption {
        type = lib.types.str;
        description = ''
          Address of the interface for `upsd` to listen on.
          See {manpage}`upsd.conf(5)` for details.
        '';
      };

      port = lib.mkOption {
        type = lib.types.port;
        default = defaultPort;
        description = ''
          TCP port for `upsd` to listen on.
          See {manpage}`upsd.conf(5)` for details.
        '';
      };
    };
  };

  upsdOptions = {
    options = {
      enable = lib.mkOption {
        type = lib.types.bool;
        defaultText = lib.literalMD "`true` if `mode` is one of `standalone`, `netserver`";
        description = "Whether to enable `upsd`.";
      };

      listen = lib.mkOption {
        type = with lib.types; listOf (submodule listenOptions);
        default = [ ];
        example = [
          {
            address = "192.168.50.1";
          }
          {
            address = "::1";
            port = 5923;
          }
        ];
        description = ''
          Address of the interface for `upsd` to listen on.
          See {manpage}`upsd(8)` for details.
        '';
      };

      extraConfig = lib.mkOption {
        type = lib.types.lines;
        default = "";
        description = ''
          Additional lines to add to {file}`upsd.conf`.
        '';
      };
    };

    config = {
      enable = lib.mkDefault (
        lib.elem cfg.mode [
          "standalone"
          "netserver"
        ]
      );
    };
  };

  monitorOptions =
    { name, config, ... }:
    {
      options = {
        system = lib.mkOption {
          type = lib.types.str;
          default = name;
          description = ''
            Identifier of the UPS to monitor, in this form: `<upsname>[@<hostname>[:<port>]]`
            See {manpage}`upsmon.conf(5)` for details.
          '';
        };

        powerValue = lib.mkOption {
          type = lib.types.int;
          default = 1;
          description = ''
            Number of power supplies that the UPS feeds on this system.
            See {file}`upsmon.conf` for details.
          '';
        };

        user = lib.mkOption {
          type = lib.types.str;
          description = ''
            Username from `upsd.users` for accessing this UPS.
            See {manpage}`upsmon.conf(5)` for details.
          '';
        };

        passwordFile = lib.mkOption {
          type = lib.types.str;
          defaultText = lib.literalMD "power.ups.users.\${user}.passwordFile";
          description = ''
            The full path to a file containing the password from
            `upsd.users` for accessing this UPS. The password file
            is read on service start.
            See {manpage}`upsmon.conf(5)` for details.
          '';
        };

        type = lib.mkOption {
          type = lib.types.str;
          default = "master";
          description = ''
            The relationship with `upsd`.
            See {manpage}`upsmon.conf(5)` for details.
          '';
        };
      };

      config = {
        passwordFile = lib.mkDefault cfg.users.${config.user}.passwordFile;
      };
    };

  upsmonOptions = {
    options = {
      enable = lib.mkOption {
        type = lib.types.bool;
        defaultText = lib.literalMD "`true` if `mode` is one of `standalone`, `netserver`, `netclient`";
        description = "Whether to enable `upsmon`.";
      };

      user = lib.mkOption {
        type = lib.types.str;
        default = "nutmon";
        description = ''
          User to run `upsmon` as. {file}`upsmon.conf` will have its owner set to this
          user. If not specified, a default user will be created.
        '';
      };
      group = lib.mkOption {
        type = lib.types.str;
        default = "nutmon";
        description = ''
          Group for the default `nutmon` user. If the default user is created
          and this is not specified, a default group will be created.

          A custom group must be declared in {option}`users.groups` and either
          already exist or be listed in {option}`users.knownGroups`.
        '';
      };

      monitor = lib.mkOption {
        type = with lib.types; attrsOf (submodule monitorOptions);
        default = { };
        description = ''
          Set of UPSes to monitor. See {manpage}`upsmon.conf(5)` for details.
        '';
      };

      settings = lib.mkOption {
        type = nutFormat.type;
        default = { };
        defaultText = lib.literalMD ''
          {
            MINSUPPLIES = 1;
            MONITOR = <generated from config.power.ups.upsmon.monitor>;
            NOTIFYCMD = "''${cfg.package}/bin/upssched";
            POWERDOWNFLAG = "/var/run/killpower";
            SHUTDOWNCMD = "/sbin/shutdown -h now";
          }
        '';
        description = ''
          Additional settings to add to {file}`upsmon.conf`.
          This module does not automatically cut UPS output power during shutdown.
        '';
        example = lib.literalMD ''
          {
            MINSUPPLIES = 2;
            NOTIFYFLAG = [
              [ "ONLINE" "SYSLOG+EXEC" ]
              [ "ONBATT" "SYSLOG+EXEC" ]
            ];
          }
        '';
      };
    };

    config = {
      enable = lib.mkDefault (
        lib.elem cfg.mode [
          "standalone"
          "netserver"
          "netclient"
        ]
      );
      settings = {
        MINSUPPLIES = lib.mkDefault 1;
        MONITOR = lib.flip lib.mapAttrsToList cfg.upsmon.monitor (
          name: monitor: with monitor; [
            system
            powerValue
            user
            "\"@upsmon_password_${name}@\""
            type
          ]
        );
        NOTIFYCMD = lib.mkDefault "${cfg.package}/bin/upssched";
        POWERDOWNFLAG = lib.mkDefault "/var/run/killpower";
        SHUTDOWNCMD = lib.mkDefault "/sbin/shutdown -h now";
      };
    };
  };

  userOptions = {
    options = {
      passwordFile = lib.mkOption {
        type = lib.types.str;
        description = ''
          The full path to a file that contains the user's (clear text)
          password. The password file is read on service start.
        '';
      };

      actions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [ ];
        description = ''
          Allow the user to do certain things with upsd.
          See {manpage}`upsd.users(5)` for details.
        '';
      };

      instcmds = lib.mkOption {
        type = with lib.types; listOf str;
        default = [ ];
        description = ''
          Let the user initiate specific instant commands. Use "ALL" to grant all commands automatically. For the full list of what your UPS supports, use "upscmd -l".
          See {manpage}`upsd.users(5)` for details.
        '';
      };

      upsmon = lib.mkOption {
        type =
          with lib.types;
          nullOr (enum [
            "primary"
            "secondary"
          ]);
        default = null;
        description = ''
          Add the necessary actions for a upsmon process to work.
          See {manpage}`upsd.users(5)` for details.
        '';
      };
    };
  };

in

{
  options = {
    power.ups = {
      enable = lib.mkEnableOption ''
        support for Power Devices, such as Uninterruptible Power
        Supplies, Power Distribution Units and Solar Controllers
      '';

      package = lib.mkPackageOption pkgs "nut" { };

      mode = lib.mkOption {
        default = "standalone";
        type = lib.types.enum [
          "none"
          "standalone"
          "netserver"
          "netclient"
        ];
        description = ''
          The MODE determines which part of the NUT is to be started, and
          which configuration files must be modified.

          The values of MODE can be:

          - none: NUT is not configured, or use the Integrated Power
            Management, or use some external system to start up NUT
            components. So nothing is to be started.

          - standalone: This mode addresses a local only configuration, with 1
            UPS protecting the local system. This implies to start the 3 NUT
            layers (driver, upsd and upsmon) and the matching configuration
            files. This mode can also address UPS redundancy.

          - netserver: same as for the standalone configuration, but also
            needs some more ACLs and possibly a specific LISTEN directive in
            upsd.conf.  Since this MODE is opened to the network, a special
            care should be applied to security concerns.

          - netclient: this mode only requires upsmon.
        '';
      };

      schedulerRules = lib.mkOption {
        example = "/etc/upssched.conf";
        type = lib.types.str;
        description = ''
          File which contains the rules to handle UPS events.
        '';
      };

      upsmon = lib.mkOption {
        default = { };
        description = ''
          Options for the {file}`upsmon.conf` configuration file.
        '';
        type = lib.types.submodule upsmonOptions;
      };

      upsd = lib.mkOption {
        default = { };
        description = ''
          Options for the {file}`upsd.conf` configuration file.
        '';
        type = lib.types.submodule upsdOptions;
      };

      ups = lib.mkOption {
        default = { };
        # see nut/etc/ups.conf.sample
        description = ''
          This is where you configure all the UPSes that this system will be
          monitoring directly.  These are usually attached to serial ports,
          but USB devices are also supported.
        '';
        type = with lib.types; attrsOf (submodule upsOptions);
      };

      users = lib.mkOption {
        default = { };
        description = ''
          Users that can access upsd. See {manpage}`upsd.users(5)`.
        '';
        type = with lib.types; attrsOf (submodule userOptions);
      };

    };
  };

  config = lib.mkIf cfg.enable {

    assertions = [
      (
        let
          totalPowerValue = lib.foldl' lib.add 0 (
            map (monitor: monitor.powerValue) (lib.attrValues cfg.upsmon.monitor)
          );
          minSupplies = cfg.upsmon.settings.MINSUPPLIES;
        in
        lib.mkIf cfg.upsmon.enable {
          assertion = totalPowerValue >= minSupplies;
          message = ''
            `power.ups.upsmon`: Total configured power value (${toString totalPowerValue}) must be at least MINSUPPLIES (${toString minSupplies}).
          '';
        }
      )
    ];

    # For interactive use.
    environment.systemPackages = [ cfg.package ];
    environment.variables = envVars;

    launchd.daemons = lib.mkMerge [
      {
        upsmon = lib.mkIf cfg.upsmon.enable (
          let
            secrets = lib.mapAttrsToList (name: monitor: {
              name = "upsmon_password_${name}";
              path = monitor.passwordFile;
            }) cfg.upsmon.monitor;
            createUpsmonConf = installSecrets upsmonConf "/var/run/nut/upsmon.conf" cfg.upsmon.user secrets;
          in
          {
            script = ''
              set -eo pipefail
              ${runtimeDirectories}
              ${createUpsmonConf}
              exec ${cfg.package}/sbin/upsmon -F -u ${lib.escapeShellArg cfg.upsmon.user}
            '';
            # upsmon invokes wall by name; macOS provides it in /usr/bin.
            path = [
              pkgs.coreutils
              "/usr/bin"
            ];
            serviceConfig.RunAtLoad = true;
            serviceConfig.KeepAlive.SuccessfulExit = false;
            environment = envVars;
          }
        );

        upsd = lib.mkIf cfg.upsd.enable (
          let
            secrets = lib.mapAttrsToList (name: user: {
              name = "upsdusers_password_${name}";
              path = user.passwordFile;
            }) cfg.users;
            createUpsdUsers = installSecrets upsdUsers "/var/run/nut/upsd.users" "root" secrets;
          in
          {
            script = ''
              set -eo pipefail
              ${runtimeDirectories}
              # launchd reloads jobs only when their plist changes. Include both
              # configuration files so changes to listeners or UPS definitions apply.
              : ${config.environment.etc."nut/upsd.conf".source}
              : ${config.environment.etc."nut/ups.conf".source}
              ${createUpsdUsers}
              exec ${cfg.package}/sbin/upsd -F -u root
            '';
            path = [ pkgs.coreutils ];
            serviceConfig.RunAtLoad = true;
            serviceConfig.KeepAlive.SuccessfulExit = false;
            environment = envVars;
          }
        );
      }

      (lib.mkIf cfg.upsd.enable (
        lib.mapAttrs' (
          name: _:
          lib.nameValuePair "upsdrv-${name}" {
            # A shared foreground controller stops every driver when one exits.
            # Separate jobs preserve the independent drivers used by NixOS.
            script = ''
              set -e
              ${runtimeDirectories}
              : ${config.environment.etc."nut/ups.conf".source}
              exec ${cfg.package}/bin/upsdrvctl -FF -u root start ${lib.escapeShellArg name}
            '';
            path = [ pkgs.coreutils ];
            serviceConfig.RunAtLoad = true;
            serviceConfig.KeepAlive.SuccessfulExit = false;
            environment = envVars;
          }
        ) cfg.ups
      ))
    ];

    environment.etc = {
      "nut/nut.conf".source = pkgs.writeText "nut.conf" ''
        MODE = ${cfg.mode}
      '';
      "nut/ups.conf".source = pkgs.writeText "ups.conf" ''
        ${lib.concatStringsSep "\n\n" (lib.forEach (lib.attrValues cfg.ups) (ups: ups.summary))}
      '';
      "nut/upsd.conf".source = pkgs.writeText "upsd.conf" ''
        ${lib.concatStringsSep "\n" (
          lib.forEach cfg.upsd.listen (listen: "LISTEN ${listen.address} ${toString listen.port}")
        )}
        ${cfg.upsd.extraConfig}
      '';
      "nut/upssched.conf".source = cfg.schedulerRules;
      "nut/upsd.users".source = "/var/run/nut/upsd.users";
      "nut/upsmon.conf".source = "/var/run/nut/upsmon.conf";
    };

    power.ups.schedulerRules = lib.mkDefault "${cfg.package}/etc/upssched.conf.sample";

    users.users.nutmon = lib.mkIf (cfg.upsmon.user == "nutmon") {
      uid = config.ids.uids.nutmon;
      gid = config.users.groups.${cfg.upsmon.group}.gid;
    };
    users.groups.nutmon = lib.mkIf (cfg.upsmon.user == "nutmon" && cfg.upsmon.group == "nutmon") {
      gid = config.ids.gids.nutmon;
    };
    users.knownUsers = lib.mkIf (cfg.upsmon.user == "nutmon") [ "nutmon" ];
    users.knownGroups = lib.mkIf (cfg.upsmon.user == "nutmon" && cfg.upsmon.group == "nutmon") [
      "nutmon"
    ];

  };
}
