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
    enableSandbox = false;
  };

  test = ''
    plist=${config.out}/Library/LaunchDaemons/org.nixos.tor.plist

    echo >&2 "checking tor runs directly after waiting for the store"
    grep -q "/bin/wait4path /nix/store &amp;&amp; exec ${tor}/bin/tor -f /nix/store/[^<]*-torrc" -- "$plist"

    echo >&2 "checking sandbox-exec is not used"
    (! grep -q "sandbox-exec" -- "$plist")
    (! grep -qE "/nix/store/[^<]*-sandbox\.sb" -- "$plist")

    echo >&2 "checking state dir is still created on activation"
    grep -q 'install -d -o _tor -g _tor -m 0700 "/var/lib/tor"$' -- ${config.out}/activate

    echo >&2 "checking onion dir is skipped without onion services"
    (! grep -q '"/var/lib/tor/onion"' -- ${config.out}/activate)
    (! grep -q "TOR_AUTHORIZED_CLIENTS_HASH" -- "$plist")
  '';

  assertions = [
    {
      assertion = !(config.security.sandbox.profiles ? tor);
      message = "enableSandbox = false should not define a tor sandbox profile";
    }
  ];
}
