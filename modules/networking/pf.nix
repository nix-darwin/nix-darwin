{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.networking.pf;

  # com.apple/* evaluates child anchors in name order.
  anchor = "com.apple/000.nix-darwin";
  rules = lib.escapeShellArg config.environment.etc."pf.anchors/nix-darwin".source;
  reference = "/var/run/nix-darwin-pf.ref";
  apply = "/usr/bin/lockf -kt 30 /var/run/nix-darwin-pf.lock ${lib.getExe config.system.build.pf} ${reference}";
in
{
  meta.maintainers = [ lib.maintainers.r4v3n6101 ];

  options.networking.pf = {
    enable = lib.mkEnableOption "the macOS packet filter (PF)";

    rules = lib.mkOption {
      type = lib.types.lines;
      default = "";
      example = ''
        pass out inet6 to 2001:db8::/32 keep state
        block drop in quick inet6 from 2001:db8::/32
      '';
      description = ''
        {manpage}`pf.conf(5)` filter rules for `${anchor}`, required when
        {option}`networking.pf.enable` is true. NAT and global options are ignored.

        Rules load at boot and on activation under the default
        `anchor "com.apple/*"`. A matching `quick` rule skips later
        anchors, including AirDrop and Application Firewall.

        Disabling the module clears its rules. Other services can keep PF enabled.
      '';
    };
  };

  config = {
    assertions = [
      {
        assertion = cfg.enable -> lib.trim cfg.rules != "";
        message = "networking.pf.rules must be non-empty when networking.pf.enable is set.";
      }
    ];

    # pfctl requires a newline after the last rule.
    environment.etc."pf.anchors/nix-darwin" = lib.mkIf cfg.enable {
      text = lib.removeSuffix "\n" cfg.rules + "\n";
    };

    system.checks.text = lib.mkIf cfg.enable "/sbin/pfctl -a ${anchor} -nR -o none -f ${rules}";

    system.build.pf = pkgs.writeShellApplication {
      name = "nix-darwin-pf";
      runtimeEnv = { inherit anchor; };
      text = builtins.readFile ./pf.sh;
    };

    system.activationScripts.etc.text = lib.mkAfter (
      if cfg.enable then
        "${apply} ${rules}"
      else
        ''
          if [[ -f ${reference} ]]; then
            ${apply}
          fi
        ''
    );
  };
}
