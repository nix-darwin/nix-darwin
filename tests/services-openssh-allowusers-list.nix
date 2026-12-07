{ config, lib, ... }:
{
  services.openssh.allowUsers = [
    "alice"
    "bob"
  ];

  test = ''
    echo >&2 "checking for com.apple.access_ssh group manipulation in activation script"
    grep -v 'dscl . -change /Groups/com.apple.access_ssh-disabled RecordName com.apple.access_ssh-disabled com.apple.access_ssh' ${config.out}/activate

    echo >&2 "checking com.apple.access_ssh group members"
    test "${lib.concatStringsSep " " config.users.groups."com.apple.access_ssh".members}" = "alice bob"
  '';
}
