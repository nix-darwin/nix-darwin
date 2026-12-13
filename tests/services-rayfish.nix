{ config, pkgs, ... }:

let
  rayfish = pkgs.runCommand "rayfish-0.0.0" { meta.mainProgram = "ray"; } ''
    mkdir -p $out/bin
    cat <<'EOF' > $out/bin/ray
    #!/bin/sh
    exit 0
    EOF
    chmod +x $out/bin/ray
  '';
in
{
  services.rayfish = {
    enable = true;
    package = rayfish;
  };

  test = ''
    echo "checking rayfish daemon in /Library/LaunchDaemons" >&2
    grep "<string>com.rayfish.vpn</string>" ${config.out}/Library/LaunchDaemons/com.rayfish.vpn.plist
    grep "<string>${rayfish}/bin/ray</string>" ${config.out}/Library/LaunchDaemons/com.rayfish.vpn.plist
    grep "<string>daemon</string>" ${config.out}/Library/LaunchDaemons/com.rayfish.vpn.plist
    grep "<key>RunAtLoad</key>" ${config.out}/Library/LaunchDaemons/com.rayfish.vpn.plist
    grep "<key>KeepAlive</key>" ${config.out}/Library/LaunchDaemons/com.rayfish.vpn.plist
  '';
}
