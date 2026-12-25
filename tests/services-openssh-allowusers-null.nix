{ config, ... }:
{
  services.openssh.allowUsers = null;

  test = ''
    echo >&2 "checking for com.apple.access_ssh group manipulation in activation script"
    grep -v 'com.apple.access_ssh' ${config.out}/activate
  '';
}
