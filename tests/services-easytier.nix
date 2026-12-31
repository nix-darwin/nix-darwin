{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.easytier;
  easytier_dir = config.launchd.daemons."easytier-test".serviceConfig.WorkingDirectory;
in
{
  services.easytier.enable = true;

  services.easytier.package = pkgs.writeShellScriptBin "easytier-core" "exit 0" // {
    meta.mainProgram = "easytier-core";
  };
  services.easytier.allowSystemForward = true;

  services.easytier.instances.test = {
    enable = true;
    environmentFiles = [
      "/run/secrets/easytier.env"
      "-/etc/default/easytier"
    ];
    settings = {
      network_name = "test_network";
      network_secret = "test_secret";
      ipv4 = "10.144.144.1/24";
      dhcp = true;
      peers = [ "tcp://example.com:11010" ];
    };
  };

  test = ''
    echo >&2 "checking easytier service in Library/LaunchDaemons"

    # Check that the plist file was generated and contains the expected Label and envfile chain
    plist=${config.out}/Library/LaunchDaemons/org.nixos.easytier-test.plist
    grep "org.nixos.easytier-test" "$plist"
    grep "envfile /run/secrets/easytier.env .*/bin/envfile -I /etc/default/easytier" "$plist"

    # Extract the generated .toml config file path
    conf=$(grep -oE '/nix/store/[a-zA-Z0-9.-]+easytier-test\.toml' "$plist" | head -n 1)

    echo >&2 "checking config in $conf"
    grep 'network_name = "${cfg.instances.test.settings.network_name}"' "$conf"
    grep 'network_secret = "${cfg.instances.test.settings.network_secret}"' "$conf"
    grep 'ipv4 = "${cfg.instances.test.settings.ipv4}"' "$conf"
    grep 'dhcp = ${lib.boolToString cfg.instances.test.settings.dhcp}' "$conf"
    grep 'uri = "${builtins.head cfg.instances.test.settings.peers}"' "$conf"

    echo >&2 "checking easytier state directory setup in activate script"

    # Verify the activation script has the postActivation hook to create the directory
    grep "Setting up EasyTier directory for test" ${config.out}/activate
    grep ${lib.escapeShellArg "install -dm700 ${lib.escapeShellArg easytier_dir}"} ${config.out}/activate

    echo >&2 "checking sysctl config"

    # Verify that the system forward properties are written to /etc/sysctl.conf
    grep "net.inet.ip.forwarding=1" ${config.out}/etc/sysctl.conf
    grep "net.inet6.ip6.forwarding=1" ${config.out}/etc/sysctl.conf
  '';
}
