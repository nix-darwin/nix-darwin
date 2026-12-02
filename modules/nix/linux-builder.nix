{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.nix.linux-builder;

  # With `onDemand`, the nix-daemon still connects to `listenPort` (written
  # into the ssh config below), where a socket-activated proxy job listens.
  # QEMU forwards the guest's sshd to `vmPort` instead. The approach (launchd
  # socket activation, stop when idle) follows cpick/nix-rosetta-builder:
  # https://github.com/cpick/nix-rosetta-builder/blob/50e6070082e0b4fbaf67dd8f346892a1a9ed685c/module.nix
  # QEMU cannot take over a socket from launchd, hence the proxy, and the idle
  # check runs on the host so the guest image stays the cached one.
  listenPort = 31022;
  vmPort = 31023;

  builderJob = "system/${config.launchd.daemons.linux-builder.serviceConfig.Label}";
  activityFile = "${cfg.workingDirectory}/last-activity";
  onDemandLog = "/var/log/linux-builder-on-demand.log";

  # True while the builder job runs. Only the job's own top-level `state`
  # (one tab deep); nested entries in `launchctl print` have states too.
  isRunning = ''
    is_running() {
      /bin/launchctl print ${builderJob} 2>/dev/null \
        | /usr/bin/awk '/^\tstate = running/ { f = 1 } END { exit !f }'
    }
  '';

  # Only QEMU's arguments change, so the guest system stays the one the
  # binary cache has. Loopback only, as nixpkgs' default forward since
  # NixOS/nixpkgs#582263: the proxy is the way in.
  onDemandGuestModule = { lib, ... }: {
    virtualisation.forwardPorts = lib.mkForce [
      {
        from = "host";
        host.address = "127.0.0.1";
        host.port = vmPort;
        guest.port = 22;
      }
    ];
  };
in

{
  imports = [
    (mkRemovedOptionModule [ "nix" "linux-builder" "modules" ] "This option has been replaced with `nix.linux-builder.config` which allows setting options directly like `nix.linux-builder.config.networking.hostName = \"banana\";.")
  ];

  options.nix.linux-builder = {
    enable = mkEnableOption "Linux builder";

    package = mkOption {
      type = types.package;
      default = pkgs.darwin.linux-builder;
      defaultText = "pkgs.darwin.linux-builder";
      apply = pkg: pkg.override (old: {
        # the linux-builder package requires `modules` as an argument, so it's
        # always non-null.
        modules = old.modules ++ [ cfg.config ] ++ optional cfg.onDemand onDemandGuestModule;
      });
      description = ''
        This option specifies the Linux builder to use.
      '';
    };

    config = mkOption {
      type = types.deferredModule;
      default = { };
      example = literalExpression ''
        ({ pkgs, ... }:

        {
          environment.systemPackages = [ pkgs.neovim ];
        })
      '';
      description = ''
        This option specifies extra NixOS configuration for the builder. You should first use the Linux builder
        without changing the builder configuration otherwise you may not be able to build the Linux builder.
      '';
    };

    mandatoryFeatures = mkOption {
      type = types.listOf types.str;
      default = [];
      defaultText = literalExpression ''[]'';
      example = literalExpression ''[ "big-parallel" ]'';
      description = ''
        A list of features mandatory for the Linux builder. The builder will
        be ignored for derivations that don't require all features in
        this list. All mandatory features are automatically included in
        {var}`supportedFeatures`.

        This sets the corresponding `nix.buildMachines.*.mandatoryFeatures` option.
      '';
    };

    maxJobs = mkOption {
      type = types.ints.positive;
      default = cfg.package.nixosConfig.virtualisation.cores;
      defaultText = ''
        The `virtualisation.cores` of the build machine's final NixOS configuration.
      '';
      example = 2;
      description = ''
        Instead of setting this directly, you should set
        {option}`nix.linux-builder.config.virtualisation.cores` to configure
        the amount of cores the Linux builder should have.

        The number of concurrent jobs the Linux builder machine supports. The
        build machine will enforce its own limits, but this allows hydra
        to schedule better since there is no work-stealing between build
        machines.

        This sets the corresponding `nix.buildMachines.*.maxJobs` option.
      '';
    };

    protocol = mkOption {
      type = types.str;
      default = "ssh-ng";
      defaultText = literalExpression ''"ssh-ng"'';
      example = literalExpression ''"ssh"'';
      description = ''
        The protocol used for communicating with the build machine.  Use
        `ssh-ng` if your remote builder and your local Nix version support that
        improved protocol.

        Use `null` when trying to change the special localhost builder without a
        protocol which is for example used by hydra.
      '';
    };

    speedFactor = mkOption {
      type = types.ints.positive;
      default = 1;
      defaultText = literalExpression ''1'';
      description = ''
        The relative speed of the Linux builder. This is an arbitrary integer
        that indicates the speed of this builder, relative to other
        builders. Higher is faster.

        This sets the corresponding `nix.buildMachines.*.speedFactor` option.
      '';
    };

    supportedFeatures = mkOption {
      type = types.listOf types.str;
      default = [ "kvm" "benchmark" "big-parallel" ];
      defaultText = literalExpression ''[ "kvm" "benchmark" "big-parallel" ]'';
      example = literalExpression ''[ "kvm" "big-parallel" ]'';
      description = ''
        A list of features supported by the Linux builder. The builder will
        be ignored for derivations that require features not in this
        list.

        This sets the corresponding `nix.buildMachines.*.supportedFeatures` option.
      '';
    };

    systems = mkOption {
      type = types.listOf types.str;
      default = [ cfg.package.nixosConfig.nixpkgs.hostPlatform.system ];
      defaultText = ''
        The `nixpkgs.hostPlatform.system` of the build machine's final NixOS configuration.
      '';
      example = literalExpression ''
        [
          "x86_64-linux"
          "aarch64-linux"
        ]
      '';
      description = ''
        This option specifies system types the build machine can execute derivations on.

        This sets the corresponding `nix.buildMachines.*.systems` option.
      '';
    };


    workingDirectory = mkOption {
      type = types.str;
      default = "/var/lib/linux-builder";
      description = ''
        The working directory of the Linux builder daemon process.
      '';
    };

    ephemeral = mkEnableOption ''
      Whether to wipe the builder's filesystem on every restart.

      This is disabled by default as maintaining the builder's Nix Store reduces
      rebuilds. You can enable this if you don't want your builder to accumulate
      state.
    '';

    onDemand = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Whether to run the builder only while it is used.

        By default the builder VM starts at boot and keeps running, holding the
        memory it once touched. With this option it is started by the first build
        that needs it: a socket-activated launchd job listens on port ${toString listenPort},
        starts the VM, waits for its sshd and passes the connection on to QEMU, which
        then listens on 127.0.0.1:${toString vmPort}. That build waits for the boot.
        After {option}`nix.linux-builder.onDemandIdleMinutes` without a connection
        to the VM, it is stopped again.

        This sets the builder's `virtualisation.forwardPorts`. Both jobs log to
        {file}`${onDemandLog}`.
      '';
    };

    onDemandIdleMinutes = mkOption {
      type = types.ints.positive;
      default = 180;
      example = 15;
      description = ''
        With {option}`nix.linux-builder.onDemand`, the number of minutes without a
        connection to the builder after which it is stopped.
      '';
    };
  };

  config = mkMerge [
    (mkIf (!cfg.enable) {
      system.activationScripts.preActivation.text = ''
        rm -rf ${cfg.workingDirectory}
      '';
    })
    (mkIf cfg.enable {
      assertions = [
        {
          assertion = config.nix.enable;
          message = ''`nix.linux-builder.enable` requires `nix.enable`'';
        }
      ];

      system.activationScripts.preActivation.text = ''
        # Migrate if using the old working directory
        if [ -e /var/lib/darwin-builder ] && [ ! -e ${cfg.workingDirectory} ]; then
          mv /var/lib/darwin-builder ${cfg.workingDirectory}
        fi

        mkdir -p ${cfg.workingDirectory}
      '';

      launchd.daemons.linux-builder = {
        environment = {
          inherit (config.environment.variables) NIX_SSL_CERT_FILE;
        };

        # create-builder uses TMPDIR to share files with the builder, notably certs.
        # macOS will clean up files in /tmp automatically that haven't been accessed in 3+ days.
        # If we let it use /tmp, leaving the computer asleep for 3 days makes the certs vanish.
        # So we'll use /run/org.nixos.linux-builder instead and clean it up ourselves.
        script = ''
          export TMPDIR=/run/org.nixos.linux-builder USE_TMPDIR=1
          rm -rf $TMPDIR
          mkdir -p $TMPDIR
          trap "rm -rf $TMPDIR" EXIT
          ${lib.optionalString cfg.ephemeral ''
            rm -f ${cfg.workingDirectory}/${cfg.package.nixosConfig.networking.hostName}.qcow2
          ''}
          ${cfg.package}/bin/create-builder
        '';

        serviceConfig = {
          KeepAlive = !cfg.onDemand;
          RunAtLoad = !cfg.onDemand;
          WorkingDirectory = cfg.workingDirectory;
        };
      };

      # One process per connection (inetd mode); stdin/stdout are the client
      # socket, so nothing may be printed to stdout before the pipe. Runs as
      # root for the kickstart; the pipe itself runs as nobody.
      launchd.daemons.linux-builder-proxy = mkIf cfg.onDemand {
        script = ''
          set -u
          ${isRunning}
          /usr/bin/touch ${activityFile}
          if ! is_running; then
            echo "$(/bin/date '+%F %T') proxy: starting the VM" >&2
            /bin/launchctl kickstart ${builderJob} >&2 || exit 1
          fi
          for _ in $(/usr/bin/seq 60); do
            if /usr/bin/ssh-keyscan -T 2 -p ${toString vmPort} 127.0.0.1 >/dev/null 2>&1; then
              exec /usr/bin/sudo -u nobody /usr/bin/nc 127.0.0.1 ${toString vmPort}
            fi
            /bin/sleep 2
          done
          echo "$(/bin/date '+%F %T') proxy: no sshd on :${toString vmPort} after 120 s" >&2
          exit 1
        '';
        serviceConfig = {
          inetdCompatibility.Wait = false;
          Sockets.Listener = {
            SockNodeName = "127.0.0.1";
            SockServiceName = toString listenPort;
            SockFamily = "IPv4";
          };
          StandardErrorPath = onDemandLog;
        };
      };

      # Every minute: an open connection to the VM counts as activity (builds
      # hold theirs for their whole run); after onDemandIdleMinutes without
      # one, stop the VM. launchd ends QEMU together with the job.
      launchd.daemons.linux-builder-idle = mkIf cfg.onDemand {
        script = ''
          set -u
          ${isRunning}
          is_running || exit 0
          if /usr/sbin/netstat -an -p tcp | /usr/bin/awk -v p=127.0.0.1.${toString vmPort} \
              '($4 == p || $5 == p) && $6 == "ESTABLISHED" { f = 1 } END { exit !f }'; then
            /usr/bin/touch ${activityFile}
            exit 0
          fi
          last=$(/usr/bin/stat -f %m ${activityFile} 2>/dev/null || echo 0)
          if (( $(/bin/date +%s) - last >= ${toString (cfg.onDemandIdleMinutes * 60)} )); then
            echo "$(/bin/date '+%F %T') idle: no connection for ${toString cfg.onDemandIdleMinutes} min, stopping the VM" >&2
            /bin/launchctl kill SIGTERM ${builderJob} >&2
          fi
        '';
        serviceConfig = {
          StartInterval = 60;
          StandardErrorPath = onDemandLog;
        };
      };

      environment.etc."ssh/ssh_config.d/100-linux-builder.conf".text = ''
        Host linux-builder
          User builder
          Hostname localhost
          HostKeyAlias linux-builder
          Port ${toString listenPort}
          IdentityFile /etc/nix/builder_ed25519
      '';

      nix.distributedBuilds = true;

      nix.buildMachines = [{
        hostName = "linux-builder";
        sshUser = "builder";
        sshKey = "/etc/nix/builder_ed25519";
        publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUpCV2N4Yi9CbGFxdDFhdU90RStGOFFVV3JVb3RpQzVxQkorVXVFV2RWQ2Igcm9vdEBuaXhvcwo=";
        inherit (cfg) mandatoryFeatures maxJobs protocol speedFactor supportedFeatures systems;
      }];

      nix.settings.builders-use-substitutes = true;
    })
  ];
}
