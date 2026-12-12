{ config, pkgs, ... }:

{
  system.primaryUser = "test-launchd-user";

  launchd.envVariables.FOO = "42";
  launchd.user.envVariables.BAR = "43";

  test = ''
    echo checking launchd setenv in /activate >&2
    grep "launchctl setenv FOO '42'" ${config.out}/activate

    echo checking launchd user setenv targets the user domain in /activate >&2
    grep -F "launchctl asuser \"\$(id -u -- test-launchd-user)\" sudo --user=test-launchd-user -- launchctl setenv BAR '43'" ${config.out}/activate
  '';
}
