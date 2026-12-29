{
  config,
  pkgs,
  ...
}:

let
  tor = pkgs.runCommand "tor-0.0.0" { } "mkdir $out";
in
{
  services.tor = {
    enable = true;
    package = tor;
    client.enable = true;
    client.dns = {
      enable = true;
      listenAddress = "127.0.0.1:9999";
    };
    settings = {
      ControlPort = 9051;
      Log = [ "notice stdout" ];
      DisableNetwork = null;
    };
    relay.onionServices.example = {
      map = [
        { port = 80; target = { port = 8080; }; }
        { port = 22; }
      ];
      authorizedClients = [
        "descriptor:x25519:XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX"
      ];
    };
  };

  test = ''
    plist=${config.out}/Library/LaunchDaemons/org.nixos.tor.plist

    echo >&2 "checking tor daemon registration"
    grep -q "org.nixos.tor" -- "$plist"
    grep -q "/bin/wait4path /nix/store &amp;&amp; exec /usr/bin/sandbox-exec" -- "$plist"
    grep -q "${tor}/bin/tor" -- "$plist"

    echo >&2 "checking _tor service user/group"
    grep -q "<string>_tor</string>" -- "$plist"

    echo >&2 "checking torrc path is wired into launchd"
    grep -qE "/nix/store/[^<]*-torrc" -- "$plist"

    echo >&2 "checking sandbox profile path is wired into launchd"
    grep -qE "/nix/store/[^<]*-sandbox\.sb" -- "$plist"

    echo >&2 "checking log paths"
    grep -q "/var/lib/tor/tor.log" -- "$plist"

    echo >&2 "checking tor runs from its state dir"
    grep -A1 "<key>WorkingDirectory</key>" -- "$plist" | grep -q "<string>/var/lib/tor</string>"

    echo >&2 "checking state dir is created on activation"
    grep -q 'install -d -o _tor -g _tor -m 0700 "/var/lib/tor"$' -- ${config.out}/activate
    grep -q 'install -d -o _tor -g _tor -m 0700 "/var/lib/tor/onion"$' -- ${config.out}/activate

    echo >&2 "checking stale authorized clients are removed before rewriting"
    clients=/var/lib/tor/onion/example/authorized_clients
    rmLine=$(grep -n "rm -rf \"$clients\"$" -- ${config.out}/activate | cut -d: -f1)
    mkLine=$(grep -n "install -d -o _tor -g _tor -m 0700 \"$clients\"$" -- ${config.out}/activate | cut -d: -f1)
    [ -n "$rmLine" ] && [ -n "$mkLine" ] && [ "$rmLine" -lt "$mkLine" ]

    echo >&2 "checking client keys are written without following symlinks"
    src=$(grep -oE "^install -o _tor -g _tor -m 0400 /nix/store/[^ ]*-tor-onion-example-authorized-clients/\* \"$clients/\"$" -- ${config.out}/activate | cut -d' ' -f8)
    [ "$(cat "''${src%/\*}/client-0.auth")" = "descriptor:x25519:XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX" ]
    (! grep -q "/dev/stdin" -- ${config.out}/activate)
    (! grep -q "> \"$clients/" -- ${config.out}/activate)

    echo >&2 "checking client keys are written before tor is (re)loaded"
    keyLine=$(grep -n "\"$clients/\"$" -- ${config.out}/activate | cut -d: -f1)
    loadLine=$(grep -n "launchctl load -w '/Library/LaunchDaemons/org.nixos.tor.plist'" -- ${config.out}/activate | cut -d: -f1)
    [ -n "$keyLine" ] && [ -n "$loadLine" ] && [ "$keyLine" -lt "$loadLine" ]

    echo >&2 "checking client list changes alter the plist"
    grep -q "TOR_AUTHORIZED_CLIENTS_HASH" -- "$plist"

    echo >&2 "checking sandbox allows writes to the resolved state dir"
    sb=$(grep -oE "/nix/store/[^<]*-sandbox\.sb" -- "$plist")
    grep -qF '(allow file-read* file-write* (subpath "/private/var/lib/tor"))' -- "$sb"

    echo >&2 "checking sandbox reads are path-limited"
    (! grep -qxE '[[:space:]]*\(allow file-read\*\)' -- "$sb")

    echo >&2 "checking other sandbox allows are scoped"
    (! grep -qxE '[[:space:]]*\(allow (file-ioctl|mach-lookup|system-info|ipc-posix-shm\*)\)' -- "$sb")
    [ "$(grep -o 'ipc-posix-shm[^ ]* (ipc-posix-name "[^"]*")' -- "$sb")" = 'ipc-posix-shm-read-data (ipc-posix-name "apple.shm.notification_center")' ]
    [ "$(grep -o 'global-name "[^"]*"' -- "$sb")" = 'global-name "com.apple.system.notification_center"' ]
    grep -qF '(allow file-ioctl (subpath "/private/var/lib/tor"))' -- "$sb"
    torrc=$(grep -oE "/nix/store/[^ <]*-torrc" -- "$plist" | head -1)
    grep -qF "(subpath \"$torrc\")" -- "$sb"
  '';

  assertions = [
    {
      assertion = config.services.tor.settings.SOCKSPort == 9050;
      message = "client.enable should default SOCKSPort to 9050";
    }
    {
      assertion = config.services.tor.settings.DNSPort == "127.0.0.1:9999";
      message = "client.dns.enable should set DNSPort to listenAddress";
    }
    {
      assertion = config.services.tor.settings.ControlPort == 9051;
      message = "freeform settings should pass ControlPort through";
    }
    {
      assertion = config.users.users._tor.home == "/var/lib/tor";
      message = "_tor service user's home should be /var/lib/tor";
    }
    {
      assertion =
        let svc = config.services.tor.relay.onionServices.example;
            e0 = builtins.elemAt svc.map 0;
            e1 = builtins.elemAt svc.map 1;
        in e0.target.port == 8080 && e1.target == null;
      message = "onion map should accept both explicit target and null (default) target";
    }
  ];
}
