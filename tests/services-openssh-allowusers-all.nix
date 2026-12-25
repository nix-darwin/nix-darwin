{ config, ... }:
{
  services.openssh.allowUsers = "all";

  test = ''
    echo >&2 "checking for com.apple.access_ssh group manipulation in activation script"
    grep -v 'dscl . -change /Groups/com.apple.access_ssh RecordName com.apple.access_ssh com.apple.access_ssh-disabled' ${config.out}/activate
  '';
}
