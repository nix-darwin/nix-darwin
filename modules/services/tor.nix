{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.services.tor;

  stateDir = "/var/lib/tor";
  dataDir = "${stateDir}/data";

  onionServiceOpts = { name, ... }: {
    options = {
      version = mkOption {
        type = types.enum [ 3 ];
        default = 3;
        description = "Onion service protocol version. Only v3 is supported.";
      };

      path = mkOption {
        type = types.path;
        default = "${stateDir}/onion/${name}";
        defaultText = literalExpression ''"${stateDir}/onion/<name>"'';
        description = "`HiddenServiceDir` path for this onion service.";
      };

      map = mkOption {
        type = types.listOf (types.submodule {
          options = {
            port = mkOption {
              type = types.port;
              description = "Virtual port advertised on the onion address.";
            };
            target = mkOption {
              type = types.nullOr (types.submodule {
                options = {
                  addr = mkOption {
                    type = types.str;
                    default = "127.0.0.1";
                    description = "Local address the onion port forwards to.";
                  };
                  port = mkOption {
                    type = types.port;
                    description = "Local port the onion port forwards to.";
                  };
                };
              });
              default = null;
              description = ''
                Local endpoint traffic to this onion port is forwarded to.
                When `null`, Tor forwards to `127.0.0.1` on the same port as
                the virtual port.
              '';
            };
          };
        });
        default = [ ];
        description = ''
          `HiddenServicePort` entries. Each entry maps an onion-side virtual
          port to a local target address and port.
        '';
      };

      authorizedClients = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "descriptor:x25519:D36W263P4L27TFGHQAVBGKE5DLGUMUTI3BOHBWB3RIM5R77KYYVA" ];
        description = ''
          v3 client authorization public keys. Each entry is written as a
          separate `.auth` file under `<path>/authorized_clients/`.
        '';
      };
    };
  };

  mkOnionBlock = name: svc:
    let
      portLines = concatMapStringsSep "\n" (m:
        if m.target == null
        then "HiddenServicePort ${toString m.port}"
        else "HiddenServicePort ${toString m.port} ${m.target.addr}:${toString m.target.port}"
      ) svc.map;
    in ''
      HiddenServiceDir ${svc.path}
      HiddenServiceVersion ${toString svc.version}
      ${portLines}
    '';

  mkSettingLines = k: v:
    if v == null then [ ]
    else if isList v then map (x: "${k} ${toString x}") v
    else [ "${k} ${toString v}" ];

  settingsLines = concatStringsSep "\n" (
    concatLists (mapAttrsToList mkSettingLines cfg.settings)
  );

  onionBlocks = concatStringsSep "\n\n" (
    mapAttrsToList mkOnionBlock cfg.relay.onionServices
  );

  torrc = pkgs.writeText "torrc" ''
    DataDirectory ${dataDir}
    ${settingsLines}

    ${onionBlocks}
  '';
in
{
  meta.maintainers = [ lib.maintainers.master-hax or "master-hax" ];

  options.services.tor = {
    enable = mkEnableOption "the Tor daemon";

    package = mkPackageOption pkgs "tor" { };

    enableSandbox = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Whether to run the Tor daemon under `sandbox-exec`, limiting it to
        its state directory and the system resources it needs.
      '';
    };

    settings = mkOption {
      type = types.attrsOf (types.nullOr (types.oneOf [
        types.str
        types.int
        types.bool
        (types.listOf types.str)
      ]));
      default = { };
      example = {
        SOCKSPort = 9050;
        Log = [ "notice stdout" ];
      };
      description = ''
        Raw `torrc` key/value entries. Each attribute is written as
        `<key> <value>` on its own line; a list value emits one line
        per element, and `null` omits the entry entirely.
      '';
    };

    relay.onionServices = mkOption {
      type = types.attrsOf (types.submodule onionServiceOpts);
      default = { };
      description = "Onion services exposed by this Tor daemon.";
    };

    client = {
      enable = mkEnableOption ''
        the Tor client: opens a local SOCKS proxy that routes connections
        through the Tor network.
      '';

      dns = {
        enable = mkEnableOption ''
          the Tor DNS resolver: resolves DNS queries anonymously through
          the Tor network.
        '';

        listenAddress = mkOption {
          type = types.str;
          default = "127.0.0.1:9053";
          example = "0.0.0.0:9053";
          description = ''
            `DNSPort` value used when {option}`services.tor.client.dns.enable`
            is `true`.
          '';
        };
      };
    };
  };

  config = mkIf cfg.enable {
    services.tor.settings = {
      SOCKSPort = mkDefault (if cfg.client.enable then 9050 else 0);
      DNSPort = mkIf cfg.client.dns.enable (mkDefault cfg.client.dns.listenAddress);
    };

    security.sandbox.profiles.tor = mkIf cfg.enableSandbox {
      closure = [ cfg.package torrc ];
      allowNetworking = true;
      # dyld reads / and the cryptex paths; tz files and notification_center give local-time logs
      profile = mkAfter ''
        (allow file-read-data
               (literal "/")
               (literal "/System/Volumes/Preboot/Cryptexes/OS")
               (literal "/System/Volumes/Preboot/Cryptexes/Rosetta"))
        (allow file-read-metadata
               (literal "/nix")
               (literal "/System/Cryptexes/OS")
               (literal "/System/Cryptexes/Rosetta"))
        (allow file-read* (subpath "/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld"))
        (allow file-read* file-write* (subpath "/private${stateDir}"))
        (allow file-read-metadata (literal "/private/etc/localtime"))
        (allow file-read* (subpath "/private/var/db/timezone"))
        (allow mach-lookup (global-name "com.apple.system.notification_center"))
        (allow ipc-posix-shm-read-data (ipc-posix-name "apple.shm.notification_center"))
        (allow file-ioctl (subpath "/private${stateDir}"))
        (allow sysctl-read)
        (allow network-outbound (remote unix-socket (path-literal "/private/var/run/syslog")))
        (allow system-info (info-type "net.link.addr") (info-type "vfs.disk-space"))
      '';
    };

    users.users._tor = {
      uid = config.ids.uids._tor;
      gid = config.ids.gids._tor;
      home = "/var/lib/tor";
      createHome = true;
      shell = "/usr/bin/false";
      description = "System user for the Tor daemon";
    };

    users.groups._tor = {
      gid = config.ids.gids._tor;
      description = "System group for the Tor daemon";
    };

    users.knownUsers = [ "_tor" ];
    users.knownGroups = [ "_tor" ];

    launchd.daemons.tor = {
      # ignored by tor; changes the plist so launchd reloads it when clients change
      environment = mkIf (cfg.relay.onionServices != { }) {
        TOR_AUTHORIZED_CLIENTS_HASH = builtins.hashString "sha256"
          (builtins.toJSON (mapAttrs (_: svc: svc.authorizedClients) cfg.relay.onionServices));
      };
      command =
        optionalString cfg.enableSandbox
          "/usr/bin/sandbox-exec -f ${config.security.sandbox.profiles.tor.profile} "
        + "${cfg.package}/bin/tor -f ${torrc}";
      serviceConfig =
        let
          logPath = stateDir + "/tor.log";
        in
        {
          RunAtLoad = true;
          KeepAlive = true;
          StandardOutPath = logPath;
          StandardErrorPath = logPath;
          GroupName = "_tor";
          UserName = "_tor";
          WorkingDirectory = stateDir;
        };
    };

    # before launchd (re)loads tor, so it starts with current dirs and keys
    system.activationScripts.launchd.text = mkBefore (''
      echo >&2 "setting up tor..."
      install -d -o _tor -g _tor -m 0700 "${stateDir}"
    '' + optionalString (cfg.relay.onionServices != { }) ''
      install -d -o _tor -g _tor -m 0700 "${stateDir}/onion"
    '' + concatMapStrings (name:
      let
        svc = cfg.relay.onionServices.${name};
        clients = pkgs.runCommandLocal "tor-onion-${name}-authorized-clients" { } (''
          mkdir $out
        '' + concatStrings (imap0 (i: c: ''
          printf '%s\n' ${escapeShellArg c} > $out/client-${toString i}.auth
        '') svc.authorizedClients));
      # rm -rf drops stale clients so removed keys lose access
      in ''
        install -d -o _tor -g _tor -m 0700 "${svc.path}"
        rm -rf "${svc.path}/authorized_clients"
      '' + optionalString (svc.authorizedClients != [ ]) ''
        install -d -o _tor -g _tor -m 0700 "${svc.path}/authorized_clients"
        install -o _tor -g _tor -m 0400 ${clients}/* "${svc.path}/authorized_clients/"
      ''
    ) (attrNames cfg.relay.onionServices));
  };
}
