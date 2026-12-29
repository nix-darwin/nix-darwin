{ config, pkgs, ... }:

{
  services.openssh.enable = true;
  services.openssh.prependConfig = ''
    KexAlgorithms mlkem768x25519-sha256
  '';
  environment.etc."ssh/sshd_config.d/100-macos.conf".text = ''
    KexAlgorithms ^ecdh-sha2-nistp256
  '';
  services.openssh.extraConfig = ''
    StreamLocalBindUnlink yes
  '';
  services.openssh.hostKeys = [
    {
      type = "ed25519";
      path = "/etc/ssh/custom_host_ed25519_key";
      comment = "my-host";
    }
    {
      type = "rsa";
      path = "/etc/ssh/custom_host_rsa_key";
      bits = 4096;
    }
    {
      type = "mldsa44-ed25519";
      path = "/etc/ssh/custom_host_mldsa44_ed25519_key";
    }
  ];

  test = ''
    ${pkgs.openssh}/bin/sshd -G -f /dev/stdin <<< 'Include ${config.out}/etc/ssh/sshd_config.d/*' > sshd-config
    grep -Fxi 'KexAlgorithms mlkem768x25519-sha256' sshd-config
    grep -Fxi 'StreamLocalBindUnlink yes' sshd-config

    echo >&2 "checking for HostKey directives in /etc/ssh/sshd_config.d/099-host-keys.conf"
    grep 'HostKey /etc/ssh/custom_host_ed25519_key' ${config.out}/etc/ssh/sshd_config.d/099-host-keys.conf
    grep 'HostKey /etc/ssh/custom_host_rsa_key' ${config.out}/etc/ssh/sshd_config.d/099-host-keys.conf
    grep 'HostKey /etc/ssh/custom_host_mldsa44_ed25519_key' ${config.out}/etc/ssh/sshd_config.d/099-host-keys.conf

    echo >&2 "checking that default keys are absent from config"
    (! grep 'HostKey /etc/ssh/ssh_host_rsa_key' ${config.out}/etc/ssh/sshd_config.d/099-host-keys.conf)
    (! grep 'HostKey /etc/ssh/ssh_host_ecdsa_key' ${config.out}/etc/ssh/sshd_config.d/099-host-keys.conf)
    (! grep 'HostKey /etc/ssh/ssh_host_ed25519_key' ${config.out}/etc/ssh/sshd_config.d/099-host-keys.conf)

    echo >&2 "checking for ssh-keygen commands in activation script"
    grep 'ssh-keygen.*keygenArgs' ${config.out}/activate

    echo >&2 "checking for keygenArgs in activation script"
    grep '\-t ed25519' ${config.out}/activate
    grep '\-C my-host' ${config.out}/activate
    grep '\-f /etc/ssh/custom_host_ed25519_key' ${config.out}/activate
    grep '\-t rsa' ${config.out}/activate
    grep '\-b 4096' ${config.out}/activate
    grep '\-f /etc/ssh/custom_host_rsa_key' ${config.out}/activate
    grep '\-t mldsa44-ed25519' ${config.out}/activate
    grep '\-f /etc/ssh/custom_host_mldsa44_ed25519_key' ${config.out}/activate
  '';
}
