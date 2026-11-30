{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.hydra-builder;

  user = config.users.users.hydra-builder;

  format = pkgs.formats.toml { };

  otel = import ./otel.nix { inherit lib; };
in
{
  options.services.hydra-builder = {
    enable = lib.mkEnableOption "the Hydra build agent, which connects to the queue runner over gRPC and executes builds";

    package = otel.mkPackageOption {
      inherit pkgs;
      name = "hydra-builder";
      otelCfg = cfg.otel;
      otelPath = "services.hydra-builder.otel";
    };

    otel = otel.mkOtelOption {
      component = "the builder";
      binary = "hydra-builder";
    };

    queueRunnerAddr = lib.mkOption {
      type = lib.types.singleLineStr;
      example = "http://hydra.example.org:50051";
      description = ''
        Address of the queue runner's gRPC endpoint, see
        {option}`services.hydra.queueRunner.grpc`.
      '';
    };

    settings = lib.mkOption {
      description = ''
        Builder settings, written to {file}`/etc/hydra/builder.toml`.
      '';
      default = { };
      type = lib.types.submodule {
        options = {
          pingInterval = lib.mkOption {
            type = lib.types.ints.positive;
            default = 10;
            description = "Interval in seconds at which pings are sent to the queue runner.";
          };

          speedFactor = lib.mkOption {
            type = lib.types.oneOf [
              lib.types.ints.positive
              lib.types.float
            ];
            default = 1;
            description = "Speed factor of this machine, relative to the other builders.";
          };

          maxJobs = lib.mkOption {
            type = lib.types.ints.positive;
            default = 4;
            description = ''
              Maximum number of concurrent jobs. Only honoured when the queue
              runner's {option}`services.hydra.queueRunner.settings.machineFreeFn`
              takes job limits into account.
            '';
          };

          buildCores = lib.mkOption {
            type = lib.types.ints.unsigned;
            default = config.nix.settings.cores;
            defaultText = lib.literalExpression "config.nix.settings.cores";
            description = ''
              Cores made available to each build (`NIX_BUILD_CORES`). 0 means
              all available cores.
            '';
          };

          buildDirAvailThreshold = lib.mkOption {
            type = lib.types.float;
            default = 10.0;
            description = ''
              Percentage of free space on the Nix build directory below which
              jobs stop being scheduled on this machine.
            '';
          };

          storeAvailThreshold = lib.mkOption {
            type = lib.types.float;
            default = 10.0;
            description = ''
              Percentage of free space on {file}`/nix/store` below which jobs
              stop being scheduled on this machine.
            '';
          };

          load1Threshold = lib.mkOption {
            type = lib.types.float;
            default = 8.0;
            description = ''
              Load1 above which jobs stop being scheduled on this machine. Only
              used when PSI is unavailable.
            '';
          };

          cpuPsiThreshold = lib.mkOption {
            type = lib.types.float;
            default = 75.0;
            description = "CPU PSI over the last 10s above which jobs stop being scheduled on this machine.";
          };

          memPsiThreshold = lib.mkOption {
            type = lib.types.float;
            default = 80.0;
            description = "Memory PSI over the last 10s above which jobs stop being scheduled on this machine.";
          };

          ioPsiThreshold = lib.mkOption {
            type = lib.types.nullOr lib.types.float;
            default = null;
            description = ''
              IO PSI over the last 10s above which jobs stop being scheduled on
              this machine. `null` disables this check.
            '';
          };

          systems = lib.mkOption {
            type = lib.types.nullOr (lib.types.listOf lib.types.singleLineStr);
            default = null;
            example = [ "x86_64-linux" ];
            description = ''
              Systems this builder can build for. `null` reads `system` and
              `extra-platforms` from Nix; an empty list advertises none.
            '';
          };

          supportedFeatures = lib.mkOption {
            type = lib.types.nullOr (lib.types.listOf lib.types.singleLineStr);
            default = null;
            example = [ "big-parallel" ];
            description = ''
              Features this builder supports. `null` reads `system-features`
              from Nix; an empty list advertises none.
            '';
          };

          mandatoryFeatures = lib.mkOption {
            type = lib.types.listOf lib.types.singleLineStr;
            default = [ ];
            example = [ "FOD" ];
            description = "Features a step must request to be scheduled on this builder.";
          };

          useSubstitutes = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Whether the builder substitutes paths instead of fetching them from the queue runner.";
          };
        };
      };
    };

    authorizationFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = ''
        Path to a file holding the authorization token, as an alternative to
        {option}`mtls`. The token has to be listed in the queue runner's
        {option}`services.hydra.queueRunner.settings.tokenPaths`.
      '';
    };

    mtls = lib.mkOption {
      default = null;
      description = "mTLS material used to authenticate against the queue runner.";
      type = lib.types.nullOr (
        lib.types.submodule {
          options = {
            serverRootCaCertPath = lib.mkOption {
              type = lib.types.path;
              description = "Server root CA certificate path.";
            };

            clientCertPath = lib.mkOption {
              type = lib.types.path;
              description = "Client certificate path.";
            };

            clientKeyPath = lib.mkOption {
              type = lib.types.path;
              description = "Client key path.";
            };

            domainName = lib.mkOption {
              type = lib.types.singleLineStr;
              description = "Domain name the server certificate is validated against.";
            };
          };
        }
      );
    };
    logFile = lib.mkOption {
      type = lib.types.path;
      default = "/var/log/hydra-builder.log";
      description = "The logfile to use for the hydra-builder service.";
    };
  };

  config = lib.mkIf cfg.enable {
    launchd.daemons.hydra-builder = {
      script = ''
        exec ${
          lib.escapeShellArgs (
            [
              (lib.getExe cfg.package)
              "--gateway-endpoint"
              cfg.queueRunnerAddr
              "--config-path"
              "/etc/hydra/builder.toml"
            ]
            ++ lib.optionals (cfg.authorizationFile != null) [
              "--authorization-file"
              cfg.authorizationFile
            ]
            ++ lib.optionals (cfg.mtls != null) [
              "--server-root-ca-cert-path"
              cfg.mtls.serverRootCaCertPath
              "--client-cert-path"
              cfg.mtls.clientCertPath
              "--client-key-path"
              cfg.mtls.clientKeyPath
              "--domain-name"
              cfg.mtls.domainName
            ]
          )
        }
      '';

      environment = {
        NIX_REMOTE = "daemon";
        RUST_BACKTRACE = "1";
        inherit (config.environment.variables) NIX_SSL_CERT_FILE;
        # Hydra finds the programs it runs through these variables, not `PATH`.
        HYDRA_PROGRAM_NIX = lib.getExe' config.nix.package "nix";
      }
      // otel.otelEnv cfg.otel;

      serviceConfig = {
        KeepAlive = true;
        StandardErrorPath = cfg.logFile;
        StandardOutPath = cfg.logFile;

        GroupName = "hydra";
        UserName = user.name;
        WorkingDirectory = user.home;
      };
    };

    environment.etc."hydra/builder.toml".source = format.generate "builder.toml" (
      lib.filterAttrsRecursive (_: v: v != null) cfg.settings
    );

    nix.settings.trusted-users = [ user.name ];

    users = {
      users.hydra-builder = {
        uid = lib.mkDefault 535;
        gid = lib.mkDefault config.users.groups.hydra.gid;
        home = lib.mkDefault "/var/lib/hydra-builder";
        shell = "/bin/bash";
        description = "hydra-builder service user";
      };
      knownUsers = [ "hydra-builder" ];
      groups.hydra = {
        gid = lib.mkDefault 535;
        description = "Nix group for hydra-builder service";
      };
      knownGroups = [ "hydra" ];
    };

    system.activationScripts.preActivation.text = ''
      mkdir -p '${user.home}'
      touch '${cfg.logFile}'
      chown ${toString user.uid}:${toString user.gid} '${user.home}' '${cfg.logFile}'

      # create gcroots
      mkdir -p /nix/var/nix/gcroots/per-user/hydra-builder
      chown ${toString user.uid}:${toString user.gid} /nix/var/nix/gcroots/per-user/hydra-builder
      chmod 0755 /nix/var/nix/gcroots/per-user/hydra-builder
    '';
  };
}
