{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.t3code;
in
{
  options.services.t3code = {
    enable = lib.mkEnableOption "T3 Code, a web GUI for coding agents";

    package = lib.mkPackageOption pkgs "t3code" {
      example = "pkgs.t3code.override { enableClaude = true; }";
    };

    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      example = "0.0.0.0";
      description = ''
        Host or interface to bind to. Anyone who reaches a non-loopback address
        can drive agents with the permissions of {option}`system.primaryUser`,
        so restrict it to trusted networks.
      '';
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3773;
      description = "Port for the HTTP/WebSocket server.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Also install the tools that the package gives its agents, such as claude
    # with enableClaude, since T3 Code asks the user to run them, for example
    # to sign in with `claude auth login`.
    environment.systemPackages = [ cfg.package ] ++ cfg.package.runtimePackages or [ ];

    # A user agent of {option}`system.primaryUser`, so that the agents T3 Code
    # launches reach the user's repositories, credentials and keychain. T3 Code
    # stores its state in ~/.t3 of that user. Pair a client by running
    # `t3 auth pairing create` as that user.
    launchd.user.agents.t3code = {
      script = ''
        cd "$HOME"
        exec ${lib.getExe' cfg.package "t3"} serve --host ${lib.escapeShellArg cfg.host} --port ${toString cfg.port}
      '';
      serviceConfig = {
        KeepAlive = true;
        RunAtLoad = true;
        # Keep the server responsive when the agents compete for CPU or disk.
        ProcessType = "Interactive";
        ThrottleInterval = 5;
      };
    };
  };

  meta.maintainers = with lib.maintainers; [ yiyu ];
}
