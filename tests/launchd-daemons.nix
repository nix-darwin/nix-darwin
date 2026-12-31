{ config, pkgs, ... }:

{
  system.primaryUser = "test-launchd-user";

  launchd.daemons.foo = {
    command = "foo";
    environmentFiles = [
      "/run/secrets/foo.env"
      "-/Library/Application Support/foo/optional.env"
    ];
  };
  launchd.agents.bar.command = "bar";
  launchd.user.agents.baz.command = "baz";

  test = ''
    echo "checking launchd load in /activate" >&2
    grep "launchctl load .* '/Library/LaunchDaemons/org.nixos.foo.plist" ${config.out}/activate
    grep "launchctl load .* '/Library/LaunchAgents/org.nixos.bar.plist" ${config.out}/activate
    echo "checking launchd environmentFiles in plist" >&2
    grep "envfile /run/secrets/foo.env .*/bin/envfile -I &apos;/Library/Application Support/foo/optional.env&apos; foo" ${config.out}/Library/LaunchDaemons/org.nixos.foo.plist
    echo "checking launchd user agent load in /activate" >&2
    grep "sudo --user=test-launchd-user -- launchctl load .* ~test-launchd-user/Library/LaunchAgents/org.nixos.baz.plist" ${config.out}/activate
    echo "checking LaunchAgents creation /activate" >&2
    grep "sudo --user=test-launchd-user -- mkdir -p ~test-launchd-user/Library/LaunchAgents" ${config.out}/activate
    echo "checking launchd user agent removal in /activate" >&2
    grep -F "launchctl asuser \"\$(id -u -- test-launchd-user)\" sudo --user=test-launchd-user -- launchctl unload ~test-launchd-user/Library/LaunchAgents/\"\$f\"" ${config.out}/activate
  '';
}
