{
  config,
  lib,
  pkgs,
  ...
}:

let
  claude = pkgs.runCommand "claude-0.0.0" { } ''
    mkdir -p $out/bin
    touch $out/bin/claude
  '';
  t3code = pkgs.runCommand "t3code-0.0.0" { passthru.runtimePackages = [ claude ]; } ''
    mkdir -p $out/bin
    touch $out/bin/t3
  '';
  agent = "${config.out}/user/Library/LaunchAgents/org.nixos.t3code.plist";
in
{
  system.primaryUser = "test-t3code-user";

  services.t3code = {
    enable = true;
    package = t3code;
    host = "0.0.0.0";
    port = 3774;
  };

  test = ''
    echo >&2 "checking t3 in /sw/bin"
    test "$(readlink -f ${config.out}/sw/bin/t3)" = "${t3code}/bin/t3"

    echo >&2 "checking the runtime packages of t3code in /sw/bin"
    test "$(readlink -f ${config.out}/sw/bin/claude)" = "${claude}/bin/claude"

    echo >&2 "checking t3code service in ~/Library/LaunchAgents"
    grep -F 'org.nixos.t3code' ${agent}
    grep -F '<key>KeepAlive</key>' ${agent}
    grep -F '<string>Interactive</string>' ${agent}

    echo >&2 "checking t3code server arguments"
    script=$(grep -o '/nix/store/[^<]*-t3code-start' ${agent})
    grep -F 'cd "$HOME"' "$script"
    grep -F "exec ${t3code}/bin/t3 serve --host 0.0.0.0 --port 3774" "$script"
  '';
}
