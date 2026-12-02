{ config, lib, pkgs, ... }:

let
  # Stand-in for pkgs.darwin.linux-builder, so the test needs no NixOS VM.
  # It records the modules it is given, to check the port forward.
  builder = modules:
    let
      nixosConfig = (lib.evalModules {
        modules = modules ++ [
          {
            options.virtualisation.forwardPorts = lib.mkOption {
              type = lib.types.listOf lib.types.attrs;
              default = [ ];
            };
            options.virtualisation.cores = lib.mkOption { default = 1; };
            options.nixpkgs.hostPlatform.system = lib.mkOption { default = "aarch64-linux"; };
            options.networking.hostName = lib.mkOption { default = "nixos"; };
            config.virtualisation.forwardPorts = [
              { from = "host"; host.port = 31022; guest.port = 22; }
            ];
          }
        ];
      }).config;
    in
    (pkgs.writeTextDir "forward-ports.json" (builtins.toJSON nixosConfig.virtualisation.forwardPorts)) // {
      inherit nixosConfig;
      override = f: builder (f { inherit modules; }).modules;
    };
in

{
  nix.linux-builder = {
    enable = true;
    package = builder [ ];
    onDemand = true;
    onDemandIdleMinutes = 15;
  };

  test = ''
    daemons=${config.out}/Library/LaunchDaemons

    echo "checking that the builder does not start at load" >&2
    grep -A1 "<key>KeepAlive</key>" $daemons/org.nixos.linux-builder.plist | grep "<false/>"
    grep -A1 "<key>RunAtLoad</key>" $daemons/org.nixos.linux-builder.plist | grep "<false/>"

    echo "checking the socket-activated proxy" >&2
    grep "<key>inetdCompatibility</key>" $daemons/org.nixos.linux-builder-proxy.plist
    grep "<string>31022</string>" $daemons/org.nixos.linux-builder-proxy.plist
    grep "<string>127.0.0.1</string>" $daemons/org.nixos.linux-builder-proxy.plist

    echo "checking the idle job" >&2
    grep -A1 "<key>StartInterval</key>" $daemons/org.nixos.linux-builder-idle.plist | grep "<integer>60</integer>"
    grep "no connection for 15 min" ${config.launchd.daemons.linux-builder-idle.command}

    echo "checking that QEMU forwards on loopback only, to the inner port" >&2
    grep '"address":"127.0.0.1"' ${config.nix.linux-builder.package}/forward-ports.json
    grep '"port":31023' ${config.nix.linux-builder.package}/forward-ports.json
    (! grep '"port":31022' ${config.nix.linux-builder.package}/forward-ports.json)
  '';
}
